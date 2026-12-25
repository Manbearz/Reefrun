extends Node

# Orchestrates Supabase stages. Safe no-op when config is empty or the network fails.

const ConfigScript := preload("res://scripts/backend/supabase_config.gd")
const AccountDeletion := preload("res://scripts/account/account_deletion.gd")
const ClientScript := preload("res://scripts/backend/supabase_client.gd")
const AuthScript := preload("res://scripts/backend/supabase_auth.gd")
const ProfileScript := preload("res://scripts/backend/profile_service.gd")
const CourseSeedScript := preload("res://scripts/backend/course_seed_service.gd")
const LeaderboardScript := preload("res://scripts/backend/leaderboard_repository.gd")
const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const DailyAttemptScript := preload("res://scripts/daily_attempt.gd")
const DailyTestModeScript := preload("res://scripts/daily_test_mode.gd")
const CourseBuilderScript := preload("res://scripts/course_builder.gd")
const GhostMatchScript := preload("res://scripts/ghost_match.gd")
const FallbackScript := preload("res://scripts/fallback_ghost_factory.gd")
const ShareRewardScript := preload("res://scripts/backend/share_reward_repository.gd")
const DailyMissionRepoScript := preload("res://scripts/backend/daily_mission_repository.gd")
const DailyMissionsScript := preload("res://scripts/daily_missions.gd")
const GhostBankScript := preload("res://scripts/ghost_bank.gd")
const ReferralRulesScript := preload("res://scripts/share/referral_rules.gd")
const MissionDiagScript := preload("res://scripts/mission_diagnostics.gd")
const SupabaseGhostScript := preload("res://scripts/backend/supabase_ghost_repository.gd")

signal signed_in(user_id: String)
signal identity_ready
signal daily_status_refresh_requested
signal leaderboards_ready
signal share_rewards_changed
signal daily_missions_changed
signal mission_reward_granted(slot: String, coins: int, mission_date: String)

var auth = null
var _client = null
var _profiles = null
var _seeds = null
var _leaderboards = null
var _share_rewards = null
var _missions = null
var _mission_busy := false
var _mission_flush_again := false
var _mission_deferred := false
var _force_mission_block := false
var _mission_legacy_record := false
var _mission_auto_claim := false
var _mission_claim_blocked := ""
var _mission_claim_date := ""
var mission_note := ""
var _share_reward_busy := false
var global_daily: Array = []
var global_weekly: Array = []
var global_monthly: Array = []
var _lb_busy := false
var _ghost_cache: Dictionary = {}
var _roster: Dictionary = {}
var _pending_uploads: Array = []
var _ghost_flushing := false
var _ghost_flush_again := false
var _ghost_inflight := {}
var _mission_wait := {}
var _challenge: Dictionary = {}
var _server_as_of := 0
var _local_at_fetch := 0
var _clock_ticks := 0
var _mission_sync_ticks := 0
var _resume_sync_ticks := 0
const MISSION_SYNC_MSEC := 5 * 60 * 1000
const RESUME_SYNC_MSEC := 2000
var _busy := false
var _auth_logged := false
var _refresh_busy := false
var _daily_busy := false
var _daily_stop := false
var _life_request := false
var _lb_period_date := ""
var _lb_checked_date := ""
var _daily_roll_checked := ""
var _lb_needs_refresh := false
var leaderboard_meta: Dictionary = {}
var daily_submit_error := ""
var _followup_busy := false
var _finalize_running := false
var _account_delete_busy := false
var _finalize_confirmed := {}
var anonymous_signup_attempts := 0

const FINALIZE_TRIES := 3
const FINALIZE_RETRY_SEC := 0.6


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	auth = AuthScript.new()
	_client = ClientScript.new(self)
	_profiles = ProfileScript.new()
	_seeds = CourseSeedScript.new()
	_leaderboards = LeaderboardScript.new()
	_share_rewards = ShareRewardScript.new()
	_missions = DailyMissionRepoScript.new()
	if not ConfigScript.is_configured():
		_resolve_identity()
		_log_daily_auth("unconfigured")
		return
	_bootstrap()


func is_configured() -> bool:
	return ConfigScript.is_configured()


func has_session() -> bool:
	return auth != null and auth.has_session()


func has_usable_session() -> bool:
	return auth != null and auth.has_session() and auth.access_token_fresh()


func auth_source_label() -> String:
	return "Supabase Anonymous" if has_session() else "Local Fallback"


func supabase_status_label() -> String:
	return "Connected" if has_usable_session() else "Not Connected"


func has_shared_seed() -> bool:
	return int(_challenge.get("course_seed", 0)) != 0


func shared_course_seed() -> int:
	return int(_challenge.get("course_seed", 0))


func challenge_for_new_match() -> Dictionary:
	var now := estimated_server_unix()
	if now <= 0:
		if DailyChallengeScript.may_submit(_challenge):
			return _challenge.duplicate(true)
		return {}
	return DailyChallengeScript.choose_for_new_match(_challenge, _server_as_of, _server_as_of, now)


func estimated_server_unix() -> int:
	return DailyChallengeScript.monotonic_server_unix(_server_as_of, _clock_ticks, Time.get_ticks_msec())


func note_server_unix(server_unix: int) -> void:
	_anchor_server_clock(server_unix)


func prepared_roster(challenge: Dictionary) -> Array:
	var key := DailyChallengeScript.cache_key(challenge)
	if not _roster.has(key):
		return []
	var rows: Variant = _roster[key]
	if rows is Array and rows.size() >= RR.GHOST_COUNT:
		return rows
	return []


func may_upload_ghost(run) -> bool:
	if run == null or GameSession.practice_daily or GameSession.diagnostic_daily_active():
		return false
	if not DailyChallengeScript.may_submit(GameSession.current_challenge()):
		return false
	return str(run.challenge_id) == GameSession.current_challenge_id()


func leaderboard_period_stale() -> bool:
	if _lb_period_date == "":
		return false
	var est := _estimated_server_date()
	if est == "" or est == _lb_period_date or est == _lb_checked_date:
		return false
	return true


func daily_refresh_due() -> bool:
	if _daily_busy or not is_configured() or not has_session():
		return false
	if not _pre_match_network_allowed():
		return false
	var est := _estimated_server_date()
	if est == "" or _challenge.is_empty():
		return false
	if est == str(_challenge.get("challenge_date", "")) or est == _daily_roll_checked:
		return false
	return true


func daily_challenge_ready() -> bool:
	return _seeds != null and _seeds.has_method("parse_challenge") and _seeds.has_method("challenge_url")


func prepare_for_daily_play() -> void:
	_daily_stop = false
	while _daily_busy:
		await get_tree().process_frame
		if _daily_stop:
			return
	if _daily_stop:
		return
	await _prepare_daily_match()


func prepare_claimed_daily(challenge: Dictionary) -> void:
	_daily_stop = false
	while _daily_busy:
		await get_tree().process_frame
		if _daily_stop:
			return
	if _daily_stop:
		return
	_daily_busy = true
	_adopt_server_challenge(challenge)
	_log_daily_stage("prepare", {
		"attempt_id": str(challenge.get("attempt_id", "")),
		"seed": int(challenge.get("course_seed", 0)),
		"date": str(challenge.get("challenge_date", "")),
		"id": str(challenge.get("challenge_id", "")),
	})
	if _daily_stop or not _pre_match_network_allowed():
		_daily_busy = false
		return
	await _prefetch_challenge_ghosts()
	if _daily_stop or not _pre_match_network_allowed():
		_daily_busy = false
		return
	await _build_roster()
	_daily_busy = false


func fetch_daily_attempt_status() -> Dictionary:
	if _daily_busy:
		var busy := {"ok": false, "status": 0, "error": "busy", "attempted": false}
		_log_daily_stage("get_daily_attempt_status", busy)
		return busy
	if not is_configured() or not has_session():
		var missing := {"ok": false, "status": 0, "error": "no_session", "attempted": false}
		_log_rpc("get_daily_attempt_status", missing)
		_log_daily_stage("get_daily_attempt_status", missing)
		return missing
	_daily_busy = true
	var status_key := str(GameSession.pending_claim_key).strip_edges()
	var status_body := JSON.stringify({
		"p_idempotency_key": status_key if status_key != "" else null,
	})
	var result: Dictionary = await _authed_request("POST", _leaderboards.status_url(), status_body, false, false)
	_daily_busy = false
	_log_rpc("get_daily_attempt_status", result)
	var parsed: Dictionary = DailyAttemptScript.parse_status(result)
	if not parsed.get("ok", false):
		parsed["error"] = _useful_rpc_error(str(parsed.get("error", "")), result)
	_log_daily_stage("get_daily_attempt_status", _with_postgrest({
		"status": int(parsed.get("status", 0)),
		"ok": bool(parsed.get("ok", false)),
		"attempted": bool(parsed.get("attempted", false)),
		"recoverable": bool(parsed.get("recoverable", false)),
		"attempts_used": str(parsed.get("attempts_used", "absent")),
		"attempts_remaining": str(parsed.get("attempts_remaining", "absent")),
		"challenge_id": str(parsed.get("challenge_id", "")),
		"method": "POST",
		"params": "p_idempotency_key",
		"error": str(parsed.get("error", "")),
	}, result))
	if (
		not parsed.get("ok", false)
		and not parsed.get("attempted", false)
		and GameSession.has_method("clear_claim_key")
		and not DailyAttemptScript.keep_claim_key(int(parsed.get("status", 0)))
	):
		GameSession.clear_claim_key()
	if parsed.get("ok", false) and int(parsed.get("as_of_unix", 0)) > 0:
		_anchor_server_clock(int(parsed.get("as_of_unix", 0)))
	return parsed


func fetch_practice_course() -> Dictionary:
	if not DailyTestModeScript.enabled():
		return {}
	while _daily_busy:
		await get_tree().process_frame
		if not DailyTestModeScript.enabled():
			return {}
	_daily_busy = true
	await _fetch_daily_challenge()
	_daily_busy = false
	if not DailyChallengeScript.may_submit(_challenge):
		return {}
	return DailyTestModeScript.practice_course(_challenge)


func delete_account() -> Dictionary:
	var out := {"decision": "", "phase": GameSession.account_deletion_phase, "recorded": ""}
	if _account_delete_busy:
		out.decision = "busy"
		return out
	if GameSession.account_deletion_phase == AccountDeletion.PHASE_WIPE:
		out.recorded = "wiped" if GameSession.finish_confirmed_account_wipe() else "wipe_failed"
		out.decision = AccountDeletion.CONFIRMED if out.recorded == "wiped" else AccountDeletion.AMBIGUOUS
		out.phase = GameSession.account_deletion_phase
		return out
	var recovering := (
		AccountDeletion.receipt_key_valid(str(GameSession.account_deletion_receipt))
		and GameSession.account_deletion_phase == AccountDeletion.PHASE_AMBIGUOUS
	)
	if not has_session() and not recovering:
		out.decision = AccountDeletion.REJECTED
		return out
	if GameSession.account_deletion_phase == AccountDeletion.PHASE_DELETING:
		out.decision = "busy"
		out.phase = GameSession.account_deletion_phase
		return out
	if not GameSession.begin_account_deletion():
		out.decision = AccountDeletion.REJECTED
		out.phase = GameSession.account_deletion_phase
		return out
	_account_delete_busy = true
	var result: Dictionary = await _authed_request(
		"POST",
		ConfigScript.project_url() + "/functions/v1/delete-account",
		JSON.stringify({"receipt_key": str(GameSession.account_deletion_receipt)}),
		false,
		false,
		false
	)
	var body: Dictionary = result.get("data", {}) if typeof(result.get("data", null)) == TYPE_DICTIONARY else {}
	var decision := AccountDeletion.decide(int(result.get("status", 0)), body, _is_transport_failure(result))
	out.recorded = GameSession.record_account_deletion_decision(decision)
	out.decision = decision
	out.phase = GameSession.account_deletion_phase
	_account_delete_busy = false
	return out


func claim_daily_attempt() -> Dictionary:
	var denied := {"ok": false, "already_used": false, "status": 0, "challenge": {}, "resets_at_unix": 0}
	_daily_stop = false
	while _daily_busy:
		await get_tree().process_frame
		if _daily_stop:
			denied["cancelled"] = true
			denied["error"] = "cancelled"
			_log_claim(denied)
			return denied
	if not is_configured() or not has_session():
		_log_rpc("claim_daily_attempt", {"ok": false, "status": 0, "error": "no_session"})
		denied["error"] = "no_session"
		_log_claim(denied)
		return denied
	_daily_busy = true
	var key := str(GameSession.pending_claim_key).strip_edges()
	if key == "":
		key = DailyAttemptScript.new_idempotency_key()
	if GameSession.has_method("remember_claim_key"):
		GameSession.remember_claim_key(key)
	if not DailyChallengeScript.may_submit(_challenge):
		await _fetch_daily_challenge()
	var claim_layout := DailyChallengeScript.claim_layout_version(_challenge)
	if claim_layout == 0:
		_daily_busy = false
		denied["error"] = "client_incompatible"
		denied["status"] = 0
		_log_claim(denied)
		return denied
	var parsed := denied.duplicate(true)
	var last_http: Dictionary = {}
	for _try in 3:
		if _daily_stop:
			parsed = denied.duplicate(true)
			parsed["cancelled"] = true
			parsed["error"] = "cancelled"
			break
		var result: Dictionary = await _authed_request(
			"POST",
			_leaderboards.claim_url(),
			JSON.stringify({
				"p_idempotency_key": key,
				"p_layout_version": claim_layout,
			}),
			false,
			false
		)
		last_http = result
		_log_rpc("claim_daily_attempt", result)
		parsed = DailyAttemptScript.parse_claim(result)
		if parsed.get("cancelled", false):
			break
		if parsed.get("ok", false) or parsed.get("already_used", false):
			break
		var status := int(parsed.get("status", 0))
		if not DailyAttemptScript.keep_claim_key(status):
			break
	if parsed.get("ok", false) and typeof(parsed.get("challenge", {})) == TYPE_DICTIONARY:
		_adopt_server_challenge(parsed["challenge"])
	elif GameSession.has_method("clear_claim_key") and (
		parsed.get("already_used", false)
		or not DailyAttemptScript.keep_claim_key(int(parsed.get("status", 0)))
	):
		# already_used means the server row exists. A definite 4xx means it does not.
		# Neither case may leave a local key that pretends this day was completed.
		GameSession.clear_claim_key()
	_daily_busy = false
	if not parsed.get("ok", false) and not last_http.is_empty():
		parsed["error"] = _useful_rpc_error(str(parsed.get("error", "")), last_http)
	_log_claim(parsed, last_http)
	return parsed


func start_daily_attempt(attempt_id: String) -> Dictionary:
	var denied := {"ok": false, "started": false, "already_started": false, "status": 0}
	var clean_id := attempt_id.strip_edges()
	if clean_id == "" or not is_configured() or not has_session():
		denied["error"] = "missing_attempt" if clean_id == "" else "no_session"
		_log_rpc("start_daily_attempt", denied)
		_log_start(clean_id, denied)
		return denied
	var parsed := denied.duplicate(true)
	var last_http: Dictionary = {}
	var saw_uncertain := false
	for _try in 3:
		if _daily_stop:
			parsed = denied.duplicate(true)
			parsed["cancelled"] = true
			parsed["error"] = "cancelled"
			break
		var result: Dictionary = await _authed_request(
			"POST",
			_leaderboards.start_url(),
			JSON.stringify({"p_attempt_id": clean_id}),
			false,
			false
		)
		last_http = result
		_log_rpc("start_daily_attempt", result)
		# The HTTP helper retries a lost response before this loop sees it.
		# That retry can come back already_started and is still this one run.
		saw_uncertain = DailyAttemptScript.start_attempt_uncertain(saw_uncertain, result)
		parsed = DailyAttemptScript.recover_lost_start(saw_uncertain, DailyAttemptScript.parse_start(result))
		if parsed.get("started", false) or parsed.get("already_started", false):
			break
		if saw_uncertain:
			continue
		break
	if (
		parsed.get("already_started", false)
		and not parsed.get("started", false)
		and GameSession.has_method("clear_claim_key")
		and GameSession.pending_daily_phase() != "start"
	):
		GameSession.clear_claim_key()
	if not bool(last_http.get("ok", false)) and not last_http.is_empty():
		parsed["error"] = _useful_rpc_error(str(parsed.get("error", "")), last_http)
	_log_start(clean_id, parsed, last_http)
	return parsed


func refresh_daily_after_rollover() -> void:
	var est := _estimated_server_date()
	if est != "":
		_daily_roll_checked = est
	if _daily_busy or not is_configured() or not has_session() or not _pre_match_network_allowed():
		return
	_daily_busy = true
	await _fetch_daily_challenge()
	_daily_busy = false


func _resolve_identity() -> void:
	if not has_session():
		GameSession.ensure_local_fallback_id()
	_auth_logged = true
	identity_ready.emit()
	call_deferred("flush_daily_missions")


func _adopt_supabase_user(uid: String) -> void:
	if uid.is_empty() or uid.begins_with("local_"):
		return
	GameSession.adopt_supabase_id(uid)
	signed_in.emit(uid)


func _safe_auth_error(result: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if int(result.get("status", 0)) != 0:
		parts.append("http_%d" % int(result.status))
	var data: Variant = result.get("data", null)
	if typeof(data) == TYPE_DICTIONARY:
		for key in ["code", "error", "error_description", "message", "msg", "msg_code", "details", "hint"]:
			var value := str(data.get(key, "")).strip_edges()
			if value.is_empty():
				continue
			if value.begins_with("eyJ") or value.contains("sb_secret") or value.contains("service_role"):
				continue
			if value.length() > 180:
				value = value.substr(0, 180)
			parts.append(value)
	elif typeof(data) == TYPE_STRING:
		var text := str(data).strip_edges()
		if not text.is_empty() and not text.begins_with("eyJ") and text.length() < 240:
			parts.append(text)
	var fallback := str(result.get("error", "")).strip_edges()
	if not fallback.is_empty() and not fallback.begins_with("eyJ"):
		parts.append(fallback)
	if int(result.get("status", 0)) == 0 and int(result.get("godot_http_result", -1)) >= 0:
		parts.append("transport_%d" % int(result.godot_http_result))
	return ", ".join(parts)


func _log_rpc(rpc_name: String, result: Dictionary) -> void:
	var status := int(result.get("status", 0))
	if bool(result.get("ok", false)):
		print("[rpc] %s status=%d" % [rpc_name, status])
		return
	var body := _postgrest_fields(result)
	var message := str(body.message)
	if message == "":
		message = _safe_auth_error(result)
	push_warning("[rpc] %s status=%d code=%s message=%s details=%s hint=%s" % [
		rpc_name,
		status,
		str(body.code),
		message,
		str(body.details),
		str(body.hint),
	])
	var raw := str(result.get("body_text", "")).strip_edges()
	print("[rpc] %s response_body=%s content_type=%s authorization=%s apikey=%s" % [
		rpc_name,
		raw if raw != "" else "(empty)",
		str(result.get("content_type", "")),
		str(result.get("authorization", "")),
		str(result.get("apikey", "")),
	])


func _log_daily_stage(stage: String, fields: Dictionary) -> void:
	var parts: PackedStringArray = PackedStringArray()
	for key in fields.keys():
		parts.append("%s=%s" % [str(key), str(fields[key])])
	print("[daily] %s %s" % [stage, " ".join(parts)])


func _log_daily_auth(stage: String) -> void:
	var kind := "empty"
	var id := str(GameSession.player_id).strip_edges()
	if id.begins_with("local_"):
		kind = "local_fallback"
	elif not id.is_empty():
		kind = "supabase"
	_log_daily_stage("auth", {
		"stage": stage,
		"configured": is_configured(),
		"session": _auth_state_label(),
		"player": kind,
	})


func _postgrest_text(value: Variant) -> String:
	if value == null:
		return ""
	var text := str(value).strip_edges()
	if text.is_empty() or text == "<null>" or text.to_lower() == "null":
		return ""
	if text.begins_with("eyJ") or text.contains("sb_secret") or text.contains("service_role"):
		return ""
	if text.length() > 240:
		text = text.substr(0, 240)
	return text


func _postgrest_fields(result: Dictionary) -> Dictionary:
	var out := {"code": "", "message": "", "details": "", "hint": ""}
	var data: Variant = result.get("data", null)
	if typeof(data) != TYPE_DICTIONARY:
		return out
	out.code = _postgrest_text(data.get("code", data.get("error_code", "")))
	out.message = _postgrest_text(data.get("message", data.get("msg", "")))
	if str(out.message) == "":
		out.message = _postgrest_text(data.get("error_description", data.get("error", "")))
	out.details = _postgrest_text(data.get("details", ""))
	out.hint = _postgrest_text(data.get("hint", ""))
	return out


func _with_postgrest(fields: Dictionary, result: Dictionary) -> Dictionary:
	var body := _postgrest_fields(result)
	fields["code"] = body.code
	fields["message"] = body.message
	fields["details"] = body.details
	fields["hint"] = body.hint
	return fields


func _generic_http_error(text: String) -> bool:
	return text.begins_with("http_") and text.substr(5).is_valid_int()


func _useful_rpc_error(parsed_error: String, result: Dictionary) -> String:
	var generic := parsed_error.strip_edges()
	if bool(result.get("ok", false)) and not _generic_http_error(generic) and generic != "":
		return generic
	if not _generic_http_error(generic) and generic != "" and generic != "0":
		return generic
	var body := _postgrest_fields(result)
	var parts: PackedStringArray = PackedStringArray()
	if str(body.code) != "":
		parts.append("code=%s" % str(body.code))
	if str(body.message) != "":
		parts.append(str(body.message))
	if str(body.details) != "":
		parts.append(str(body.details))
	if str(body.hint) != "":
		parts.append("hint=%s" % str(body.hint))
	if not parts.is_empty():
		return " ".join(parts)
	if generic != "":
		return generic
	return _safe_auth_error(result)


func _log_claim(parsed: Dictionary, http: Dictionary = {}) -> void:
	var challenge: Variant = parsed.get("challenge", {})
	var attempt_id := ""
	var seed := 0
	if typeof(challenge) == TYPE_DICTIONARY:
		attempt_id = str(challenge.get("attempt_id", ""))
		seed = int(challenge.get("course_seed", 0))
	_log_daily_stage("claim_daily_attempt", _with_postgrest({
		"status": int(parsed.get("status", 0)),
		"ok": bool(parsed.get("ok", false)),
		"already_used": bool(parsed.get("already_used", false)),
		"attempt_id": attempt_id,
		"seed": seed,
		"method": "POST",
		"params": "p_idempotency_key",
		"error": _stage_error(parsed, http),
	}, http))


func _log_start(attempt_id: String, parsed: Dictionary, http: Dictionary = {}) -> void:
	_log_daily_stage("start_daily_attempt", _with_postgrest({
		"attempt_id": attempt_id,
		"status": int(parsed.get("status", 0)),
		"started": bool(parsed.get("started", false)),
		"already_started": bool(parsed.get("already_started", false)),
		"method": "POST",
		"params": "p_attempt_id",
		"error": _stage_error(parsed, http),
	}, http))


func _stage_error(parsed: Dictionary, http: Dictionary) -> String:
	if http.is_empty():
		return str(parsed.get("error", "")).strip_edges()
	if bool(parsed.get("ok", false)) or bool(parsed.get("started", false)):
		var kept := str(parsed.get("error", "")).strip_edges()
		if _generic_http_error(kept):
			return ""
		return kept
	return _useful_rpc_error(str(parsed.get("error", "")), http)


func cached_ghost_runs(course_seed: int) -> Array:
	var key := "seed:%d" % course_seed
	return DailyChallengeScript.cached_rows(_ghost_cache, key, int(Time.get_unix_time_from_system()))


func cached_ghost_runs_for_challenge(challenge_id: String) -> Array:
	var now := int(Time.get_unix_time_from_system())
	for key in _ghost_cache.keys():
		if not str(key).begins_with(challenge_id + "|"):
			continue
		var rows := DailyChallengeScript.cached_rows(_ghost_cache, str(key), now)
		if not rows.is_empty() or DailyChallengeScript.ghost_cache_fresh(_ghost_cache, str(key), now):
			return rows
	return []


func upload_ghost_run(run) -> void:
	if run == null or not is_configured():
		return
	if not _remember_ghost_upload(run):
		return
	call_deferred("_flush_uploads")


# submit_ghost_run is idempotent on player_id and client_run_id.
# The same payload is acknowledged again. A different payload is terminal.
# Rows already marked terminal or unacked are not posted again.
func classify_ghost_upload(result: Dictionary) -> String:
	var status := int(result.get("status", 0))
	if status >= 200 and status < 300 and bool(result.get("ok", false)):
		return "acked"
	if status == 401 or status == 403:
		return "auth"
	if status == 408 or status == 429 or status >= 500:
		return "unacked"
	if status == 400 or status == 404 or status == 409 or status == 422:
		return "terminal"
	if status == 0:
		var code := int(result.get("godot_http_result", -1))
		if code == HTTPRequest.RESULT_CANT_RESOLVE or code == HTTPRequest.RESULT_CANT_CONNECT or code == HTTPRequest.RESULT_CONNECTION_ERROR or code == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "retry"
		if code == HTTPRequest.RESULT_NO_RESPONSE or code == HTTPRequest.RESULT_TIMEOUT:
			return "unacked"
		return "retry"
	return "unacked"


func begin_life_request() -> void:
	_life_request = true
	_daily_stop = false


func end_life_request() -> void:
	_life_request = false


func life_request_active() -> bool:
	return _life_request


func cancel_pre_match_requests() -> void:
	# A claim or start may already have consumed a life. Closing the sheet
	# must not abort that request or drop its result.
	if _life_request:
		return
	_daily_stop = true
	if _client != null and _client.has_method("cancel"):
		_client.cancel()


func prepare_menu() -> void:
	if not is_configured():
		return
	if _busy:
		return
	if auth != null and auth.needs_refresh() and _pre_match_network_allowed():
		_ensure_fresh_session()
		return
	if has_session() or _auth_logged:
		return
	_bootstrap()


func _bootstrap() -> void:
	if _busy:
		return
	_busy = true
	if auth.load_session():
		if _loaded_identity_matches():
			if not auth.user_id.is_empty() and not auth.user_id.begins_with("local_"):
				_adopt_supabase_user(auth.user_id)
			if not auth.access_token_fresh() and _pre_match_network_allowed() and auth.has_refresh_token():
				await _refresh_session()
	# A saved refresh token, an established profile id, or a session that cannot
	# be read means this device already belongs to someone. Do not sign up again.
	if _may_sign_up_anonymous():
		await _sign_in_anonymous()
	if auth.has_session() and _loaded_identity_matches():
		_adopt_supabase_user(auth.user_id)
	_busy = false
	_resolve_identity()
	_log_daily_auth("bootstrap")
	_menu_followup()


func _loaded_identity_matches() -> bool:
	if auth == null:
		return false
	var uid := str(auth.user_id).strip_edges()
	if uid.is_empty() or uid.begins_with("local_"):
		return not auth.identity_held and not auth.identity_mismatch
	if GameSession.has_method("has_established_supabase_id") and GameSession.has_established_supabase_id():
		if GameSession.player_id != uid:
			# The file stays where it is. Online calls stop until the session
			# user and the saved profile are the same account.
			push_error("[auth] session does not match the saved profile")
			auth.identity_mismatch = true
			return false
	auth.identity_mismatch = false
	return true


func _may_sign_up_anonymous() -> bool:
	if not _pre_match_network_allowed() or auth == null:
		return false
	if auth.session_unrecoverable or auth.identity_held or auth.identity_mismatch or auth.refresh_rejected:
		return false
	if GameSession.has_method("deletion_blocks_new_account") and GameSession.deletion_blocks_new_account():
		return false
	if GameSession.has_method("has_established_supabase_id") and GameSession.has_established_supabase_id():
		return false
	if not auth.user_id.is_empty() or auth.has_refresh_token():
		return false
	return true


func _ensure_fresh_session() -> void:
	if _busy or auth == null:
		return
	_busy = true
	if auth.needs_refresh() and _pre_match_network_allowed():
		await _refresh_session()
	if auth.has_session():
		_adopt_supabase_user(auth.user_id)
	_busy = false


func _sign_in_anonymous() -> void:
	if not _may_sign_up_anonymous():
		return
	anonymous_signup_attempts += 1
	var result: Dictionary = await _client.request_json(
		"POST",
		auth.signup_url(),
		_client.auth_headers(),
		JSON.stringify({"data": {}})
	)
	var applied: bool = bool(result.ok) and auth.apply_payload(result.data)
	if result.ok and not applied and auth != null and not auth.access_token.is_empty():
		await _fetch_auth_user()
		applied = auth.has_session()
	if applied:
		_adopt_supabase_user(auth.user_id)
	elif not result.ok:
		push_warning("[auth] sign-in failed: %s" % _safe_auth_error(result))
		# A sealed test never gets a board. Leave it unavailable so the lobby
		# countdown is not held for a load that cannot finish.
		if str(result.get("error", "")) == "sealed" and GameSession.mission_board.is_empty():
			mission_note = "error"


func _fetch_auth_user() -> void:
	if auth == null or auth.access_token.is_empty():
		return
	var result: Dictionary = await _client.request_json(
		"GET",
		auth.user_url(),
		_client.auth_headers(auth.access_token)
	)
	if not result.ok or typeof(result.data) != TYPE_DICTIONARY:
		return
	var uid := str(result.data.get("id", "")).strip_edges()
	auth.apply_user_id(uid)


func _refresh_session() -> bool:
	if auth == null:
		return false
	if _refresh_busy:
		while _refresh_busy:
			await get_tree().process_frame
		return auth.has_session() and auth.access_token_fresh()
	if auth.identity_mismatch or auth.refresh_rejected or not auth.has_refresh_token():
		return false
	_refresh_busy = true
	var result: Dictionary = await _client.request_json_independent(
		"POST",
		auth.refresh_url(),
		_client.auth_headers(),
		JSON.stringify({"refresh_token": auth.refresh_token})
	)
	# Keep the new token in memory until the profile id agrees. A mismatch
	# restores the previous file so another account cannot be stored or used.
	var applied: bool = bool(result.ok) and auth.apply_payload(result.data, false)
	if applied:
		if _loaded_identity_matches():
			auth.save_session()
			_adopt_supabase_user(auth.user_id)
			_refresh_busy = false
			return true
		auth.restore_disk_credentials()
		push_warning("[auth] session refresh blocked identity mismatch")
		_refresh_busy = false
		return false
	if auth.identity_mismatch:
		push_warning("[auth] session refresh blocked identity mismatch")
		_refresh_busy = false
		return false
	var kind := _refresh_failure_kind(result)
	if kind == "rejected":
		auth.refresh_rejected = true
	# Keep the stored credentials. A timeout, an outage, or a rejected refresh
	# must not delete them or start a second anonymous account.
	push_warning("[auth] session refresh %s status=%d detail=%s" % [
		kind,
		int(result.get("status", 0)),
		_redact_secret(_safe_auth_error(result)),
	])
	_refresh_busy = false
	return false


func _refresh_failure_kind(result: Dictionary) -> String:
	var status := int(result.get("status", 0))
	if _is_transport_failure(result) or status == 0 or status == 408 or status == 429 or status >= 500:
		return "temporary"
	if status == 400 or status == 401 or status == 403:
		return "rejected"
	return "temporary"


func _redact_secret(text: String) -> String:
	var out := text
	if auth == null:
		return out
	var refresh := str(auth.refresh_token)
	var access := str(auth.access_token)
	if refresh.length() >= 8:
		out = out.replace(refresh, "[redacted]")
	if access.length() >= 8:
		out = out.replace(access, "[redacted]")
	return out


func _is_jwt_expired(result: Dictionary) -> bool:
	if int(result.get("status", 0)) != 401:
		return false
	if _is_jwt_issued_in_future(result):
		return false
	var data: Variant = result.get("data", null)
	if typeof(data) == TYPE_DICTIONARY:
		var code := str(data.get("code", data.get("error_code", ""))).to_lower()
		if code == "pgrst301" or code.find("jwt") >= 0:
			return true
	var err := _safe_auth_error(result).to_lower()
	return err.find("jwt expired") >= 0 or err.find("invalid jwt") >= 0


func _is_jwt_issued_in_future(result: Dictionary) -> bool:
	if int(result.get("status", 0)) != 401:
		return false
	var data: Variant = result.get("data", null)
	if typeof(data) == TYPE_DICTIONARY:
		var code := str(data.get("code", data.get("error_code", ""))).to_upper()
		if code == "PGRST303":
			return true
	return _safe_auth_error(result).to_lower().find("issued at future") >= 0


func _is_transport_failure(result: Dictionary) -> bool:
	if int(result.get("status", 0)) != 0:
		return false
	var code := int(result.get("godot_http_result", -1))
	return (
		code == HTTPRequest.RESULT_CANT_RESOLVE
		or code == HTTPRequest.RESULT_CANT_CONNECT
		or code == HTTPRequest.RESULT_CONNECTION_ERROR
		or code == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR
		or code == HTTPRequest.RESULT_NO_RESPONSE
		or code == HTTPRequest.RESULT_TIMEOUT
	)


func _send_authed(method: String, url: String, body: String, independent: bool, prefer_minimal: bool) -> Dictionary:
	var headers: PackedStringArray = _client.auth_headers(auth.access_token)
	if prefer_minimal:
		headers.append("Prefer: return=minimal")
	if independent:
		return await _client.request_json_independent(method, url, headers, body)
	return await _client.request_json(method, url, headers, body)


func _authed_request(method: String, url: String, body: String = "", independent := false, prefer_minimal := true, retry_transport := true) -> Dictionary:
	if auth != null and auth.needs_refresh():
		await _refresh_session()
	var result := await _send_with_clock_retry(method, url, body, independent, prefer_minimal)
	# Ghost inserts are not idempotent. A lost response must not be posted again here.
	if retry_transport and _is_transport_failure(result):
		await get_tree().create_timer(0.8).timeout
		result = await _send_with_clock_retry(method, url, body, independent, prefer_minimal)
		result["retried_after_transport"] = true
	if not _is_jwt_expired(result):
		return result
	if not await _refresh_session():
		return result
	return await _send_with_clock_retry(method, url, body, independent, prefer_minimal)


func _send_with_clock_retry(method: String, url: String, body: String, independent: bool, prefer_minimal: bool) -> Dictionary:
	var result: Dictionary = await _send_authed(method, url, body, independent, prefer_minimal)
	# A token minted a moment ago can be rejected once with PGRST303 while
	# PostgREST's clock is still behind the auth server. Refreshing again
	# mints another future token, so wait and resend the same one.
	if _is_jwt_issued_in_future(result):
		print("[auth] jwt issued at future status=401, retrying same token")
		await get_tree().create_timer(1.2).timeout
		result = await _send_authed(method, url, body, independent, prefer_minimal)
	return result


func _ensure_profile() -> void:
	if not _pre_match_network_allowed():
		return
	var got: Dictionary = await _authed_request("GET", _profiles.profiles_url(auth.user_id), "", false, true)
	if got.ok and got.data is Array and not got.data.is_empty():
		return
	await get_tree().create_timer(0.25).timeout
	if not _pre_match_network_allowed():
		return
	await _authed_request("GET", _profiles.profiles_url(auth.user_id), "", false, true)


func _prepare_daily_match() -> void:
	_daily_busy = true
	await _fetch_daily_challenge()
	if _daily_stop or not _pre_match_network_allowed():
		_daily_busy = false
		return
	await _prefetch_challenge_ghosts()
	if _daily_stop or not _pre_match_network_allowed():
		_daily_busy = false
		return
	await _build_roster()
	_daily_busy = false


func _adopt_server_challenge(challenge: Dictionary) -> void:
	_challenge = challenge.duplicate(true)
	_anchor_server_clock(int(challenge.get("as_of_unix", 0)))
	_daily_roll_checked = ""


func _fetch_daily_challenge() -> void:
	if not _pre_match_network_allowed() or auth == null or not auth.has_session():
		_log_daily_stage("get_daily_challenge", {"status": 0, "ok": false, "error": "no_session", "session": _auth_state_label()})
		return
	var result: Dictionary = await _authed_request("POST", _seeds.challenge_url(), "{}", false, false)
	_log_rpc("get_daily_challenge", result)
	if not result.ok:
		_log_daily_stage("get_daily_challenge", {
			"status": int(result.get("status", 0)),
			"ok": false,
			"error": _safe_auth_error(result),
		})
		return
	var parsed: Dictionary = _seeds.parse_challenge(result.data)
	if parsed.is_empty():
		_log_daily_stage("get_daily_challenge", {
			"status": int(result.get("status", 0)),
			"ok": false,
			"error": "challenge_rejected",
		})
		return
	_log_daily_stage("get_daily_challenge", {
		"status": int(result.get("status", 0)),
		"ok": true,
		"date": str(parsed.get("challenge_date", "")),
		"seed": int(parsed.get("course_seed", 0)),
		"id": str(parsed.get("challenge_id", "")),
	})
	_challenge = parsed
	_anchor_server_clock(int(parsed.get("as_of_unix", 0)))
	_daily_roll_checked = ""


func _prefetch_challenge_ghosts() -> void:
	if not DailyChallengeScript.may_submit(_challenge):
		return
	if not _pre_match_network_allowed() or auth == null or not auth.has_session():
		return
	var key := DailyChallengeScript.cache_key(_challenge)
	var now := int(Time.get_unix_time_from_system())
	if not DailyChallengeScript.should_download_ghosts(_ghost_cache, key, now):
		return
	# Ask for recordings of the layout the server published.
	var cid := str(_challenge.get("challenge_id", ""))
	var published := DailyChallengeScript.published_layout_version(_challenge)
	var events := published >= DailyChallengeScript.EVENTS_LAYOUT_VERSION
	var ghost_course := RR.COURSE_VERSION
	if published >= DailyChallengeScript.WIDE_LAYOUT_VERSION:
		ghost_course = GhostRun.COURSE_VERSION_WIDE
	elif events:
		ghost_course = GhostRun.COURSE_VERSION_EVENTS
	var body := {
		"p_challenge_id": cid,
		"p_course_seed": int(_challenge.get("course_seed", 0)),
		"p_course_version": ghost_course,
		"p_physics_version": RR.PHYSICS_VERSION,
	}
	var result: Dictionary
	var source := "event recordings"
	if events:
		result = await _authed_request(
			"POST",
			ConfigScript.project_url() + "/rest/v1/rpc/get_event_ghost_runs",
			JSON.stringify(body),
			false,
			true
		)
		if int(result.get("status", 0)) == 404:
			source = "server not ready for events"
			result = {"ok": false, "status": 404, "data": []}
	else:
		source = "layout 5 recordings"
		body["p_layout_version"] = published if cid.ends_with(":lv5") else 0
		result = await _authed_request(
			"POST",
			ConfigScript.project_url() + "/rest/v1/rpc/get_ghost_runs",
			JSON.stringify(body),
			false,
			true
		)
	if result.ok and result.data is Array:
		var usable := 0
		var reader = SupabaseGhostScript.new()
		var world_course := ghost_course
		var world_layout := published if events else 0
		for row in result.data:
			var run = reader._from_row(row)
			if run != null and run.is_valid() and run.matches_course(int(_challenge.get("course_seed", 0)), world_course, world_layout, RR.PHYSICS_VERSION):
				usable += 1
		MissionDiagScript.ghosts_fetched("ok, " + source, result.data.size(), usable)
		DailyChallengeScript.remember_ghosts(_ghost_cache, key, result.data, int(Time.get_unix_time_from_system()))
		_roster.erase(key)
	else:
		MissionDiagScript.ghosts_fetched("failed %d, %s" % [int(result.get("status", 0)), source], 0, 0)


func _build_roster() -> void:
	if not DailyChallengeScript.may_submit(_challenge):
		return
	var key := DailyChallengeScript.cache_key(_challenge)
	if _roster.has(key) and _roster[key] is Array and _roster[key].size() >= RR.GHOST_COUNT:
		return
	var seed := int(_challenge.get("course_seed", 0))
	var challenge_id := str(_challenge.get("challenge_id", ""))
	var roster_layout := DailyChallengeScript.published_layout_version(_challenge)
	var placement := CourseBuilderScript.PLACEMENT_WIDE if roster_layout >= DailyChallengeScript.WIDE_LAYOUT_VERSION else CourseBuilderScript.PLACEMENT_LEGACY
	var built: Dictionary = CourseBuilderScript.generate(seed, RR.PIPE_COUNT, 0, placement)
	var layout: Array = built["layout"]
	var lanes: PackedInt32Array = built["harpoon_lanes"]
	_log_daily_stage("layout", {
		"seed": seed,
		"pipes": layout.size(),
		"harpoons": lanes.size(),
		"id": challenge_id,
	})
	var match = GhostMatchScript.new()
	var picked: Array = match.collect_reals(seed, GameSession.player_id, "", challenge_id)
	var slot := 0
	var made := 0
	while picked.size() < RR.GHOST_COUNT:
		if _daily_stop or not _pre_match_network_allowed():
			_log_daily_stage("roster", {"count": picked.size(), "error": "cancelled"})
			return
		var published := DailyChallengeScript.published_layout_version(_challenge)
		var fill_layout := published if published >= DailyChallengeScript.EVENTS_LAYOUT_VERSION else 0
		picked.append(FallbackScript.make(seed, slot, layout, challenge_id, fill_layout))
		slot += 1
		made += 1
		if made % 8 == 0:
			await get_tree().process_frame
	_roster[key] = picked
	_log_daily_stage("roster", {"count": picked.size(), "seed": seed})


func _estimated_server_date() -> String:
	var unix := estimated_server_unix()
	if unix <= 0:
		return ""
	return DailyChallengeScript.challenge_date_from_unix(unix)


func _anchor_server_clock(server_unix: int) -> void:
	if server_unix <= 0:
		return
	_server_as_of = server_unix
	_clock_ticks = Time.get_ticks_msec()
	if _clock_ticks <= 0:
		_clock_ticks = 1
	_local_at_fetch = server_unix


func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_RESUMED and what != NOTIFICATION_APPLICATION_FOCUS_IN:
		return
	var now := Time.get_ticks_msec()
	if _resume_sync_ticks > 0 and now - _resume_sync_ticks < RESUME_SYNC_MSEC:
		return
	_resume_sync_ticks = now
	if not is_configured() or not has_session():
		return
	if not _pre_match_network_allowed():
		_mission_deferred = true
		return
	refresh_daily_missions()
	_daily_roll_checked = ""
	# One status read after resume. The menu applies it. This is not a poll.
	daily_status_refresh_requested.emit()


func _process(_delta: float) -> void:
	if not is_configured() or not has_session():
		return
	var now := Time.get_ticks_msec()
	if _mission_sync_ticks <= 0:
		_mission_sync_ticks = now
		return
	var due := now - _mission_sync_ticks >= MISSION_SYNC_MSEC
	if not _mission_sync_allowed():
		if due:
			_mission_deferred = true
		return
	if not _mission_deferred and not due:
		return
	_mission_deferred = false
	_mission_sync_ticks = now
	refresh_daily_missions()
	_daily_roll_checked = ""


func _flush_uploads() -> void:
	if _ghost_flushing:
		_ghost_flush_again = true
		return
	_ghost_flushing = true
	var rows: Array = GameSession.pending_ghost_uploads.duplicate(true)
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var key := str(row.get("key", ""))
		var state := str(row.get("state", ""))
		if key == "" or state == "terminal" or state == "unacked" or _ghost_inflight.has(key):
			continue
		var owner := str(row.get("player_id", "")).strip_edges()
		if owner != "" and (not has_session() or auth.user_id != owner):
			continue
		if not has_session():
			break
		_ghost_inflight[key] = true
		var outcome := await _upload_ghost_row(row)
		MissionDiagScript.ghost_upload("sent" if outcome == "acked" else "not sent yet (%s)" % outcome)
		_ghost_inflight.erase(key)
		_settle_ghost_upload(key, outcome)
	_ghost_flushing = false
	if _ghost_flush_again:
		_ghost_flush_again = false
		call_deferred("_flush_uploads")


func set_mission_sync_blocked(blocked: bool) -> void:
	_force_mission_block = blocked


func gameplay_blocks_mission_sync(scene_path: String) -> bool:
	return scene_path.ends_with("scenes/game/game.tscn")


func _pre_match_network_allowed() -> bool:
	if _force_mission_block:
		return false
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return true
	return not gameplay_blocks_mission_sync(str(tree.current_scene.scene_file_path))


# Missions also upload from the game scene while no swim is running: the
# lobby board and the result card, including every Unlimited retry.
func _mission_sync_allowed() -> bool:
	if _force_mission_block:
		return false
	if _pre_match_network_allowed():
		return true
	var scene := get_tree().current_scene
	return scene != null and scene.has_method("mission_sync_safe") and bool(scene.mission_sync_safe())


func _remember_ghost_upload(run) -> bool:
	if run == null or not run.has_method("is_valid") or not run.is_valid():
		return false
	if str(run.challenge_id).strip_edges() == "" or str(run.run_id).strip_edges() == "":
		return false
	var key := str(run.run_id).strip_edges()
	for row in GameSession.pending_ghost_uploads:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("key", "")) == key:
			return false
	GameSession.pending_ghost_uploads.append({
		"key": key,
		"run_id": key,
		"player_id": str(run.player_id).strip_edges(),
		"challenge_id": str(run.challenge_id).strip_edges(),
		"course_seed": int(run.course_seed),
		"score": int(run.score),
		"death_tick": int(run.death_tick),
		"physics_version": int(run.physics_version),
		"course_version": int(run.course_version),
		"state": "pending",
		"detail": "",
	})
	_pending_uploads = GameSession.pending_ghost_uploads
	GameSession._save()
	return true


func ghost_upload_request(replay) -> Dictionary:
	var challenge_id := str(replay.challenge_id)
	var events := int(replay.layout_version) >= DailyChallengeScript.EVENTS_LAYOUT_VERSION
	var body := {
		"p_client_run_id": str(replay.run_id),
		"p_challenge_id": challenge_id,
		"p_course_seed": int(replay.course_seed),
		"p_course_version": int(replay.course_version),
		"p_physics_version": int(replay.physics_version),
		"p_layout_version": DailyChallengeScript.current_layout_version() if challenge_id.ends_with(":lv5") else 0,
		"p_display_name": replay.label(),
		# The server stores the skin as its index.
		"p_fish_id": maxi(0, RR.FISH_IDS.find(str(replay.fish_id))),
		"p_hat_id": int(replay.hat_id),
		"p_flap_ticks": _ticks_array(replay.legacy_flap_ticks()),
		"p_death_tick": int(replay.death_tick),
		"p_score": int(replay.score),
	}
	if events:
		# Event replays are read back with the ticks as recorded, not the old
		# numbering, and need the cave holds.
		body["p_layout_version"] = int(replay.layout_version)
		body["p_flap_ticks"] = _ticks_array(replay.flap_ticks)
		body["p_hold_spans"] = _ticks_array(replay.hold_spans)
	return {"rpc": "submit_event_ghost_run" if events else "submit_ghost_run", "body": body, "events": events}


func _upload_ghost_row(row: Dictionary) -> String:
	var replay = _load_queued_replay(row)
	if replay == null:
		return "terminal:missing_replay"
	if str(replay.player_id).strip_edges() != str(row.get("player_id", "")).strip_edges():
		return "terminal:player_mismatch"
	if int(replay.score) != int(row.get("score", -1)) or int(replay.course_seed) != int(row.get("course_seed", -1)):
		return "terminal:replay_mismatch"
	var request := ghost_upload_request(replay)
	var events: bool = request.events
	var result: Dictionary = await _authed_request(
		"POST",
		ConfigScript.project_url() + "/rest/v1/rpc/" + str(request.rpc),
		JSON.stringify(request.body),
		true,
		true,
		false
	)
	# Keep the recording queued until the server has the event upload.
	if events and int(result.get("status", 0)) == 404:
		return "retry"
	var payload: Dictionary = result.get("data", {}) if typeof(result.get("data", null)) == TYPE_DICTIONARY else {}
	if bool(result.get("ok", false)) and not bool(payload.get("ok", true)):
		var reason := str(payload.get("reason", ""))
		if reason == "rate_limited":
			return "retry"
		return "terminal:%s" % reason
	var kind := classify_ghost_upload(result)
	if kind == "auth":
		await _restore_finalize_session()
		return "auth"
	if kind == "unacked":
		return "unacked:%d" % int(result.get("retry_after", 0))
	if kind == "terminal":
		return "terminal:%s" % str(result.get("error", "rejected"))
	if kind == "acked":
		return "acked"
	return "retry"


func _load_queued_replay(row: Dictionary):
	var bank = GhostBankScript.new()
	for run in bank.get_runs(int(row.get("course_seed", 0))):
		if str(run.run_id) == str(row.get("run_id", "")):
			return run
	return null


func _settle_ghost_upload(key: String, outcome: String) -> void:
	var kept: Array = []
	var changed := false
	for row in GameSession.pending_ghost_uploads:
		if typeof(row) != TYPE_DICTIONARY or str(row.get("key", "")) != key:
			kept.append(row)
			continue
		changed = true
		if outcome == "acked":
			continue
		row["state"] = outcome.get_slice(":", 0)
		row["detail"] = outcome
		if row["state"] != "pending" and row["state"] != "retry" and row["state"] != "auth" and row["state"] != "unacked" and row["state"] != "terminal":
			row["state"] = "retry"
		kept.append(row)
	if not changed:
		return
	GameSession.pending_ghost_uploads = kept
	_pending_uploads = kept
	GameSession._save()
	if outcome != "acked":
		push_warning("[backend] ghost upload %s: %s" % [key, outcome])


func _ticks_array(ticks: PackedInt32Array) -> Array:
	var out: Array = []
	for t in ticks:
		out.append(int(t))
	return out


func _rest_headers() -> PackedStringArray:
	var headers: PackedStringArray = _client.auth_headers(auth.access_token)
	headers.append("Prefer: return=minimal")
	return headers


func leaderboard_busy() -> bool:
	return _lb_busy


func fetch_leaderboards() -> void:
	if not _pre_match_network_allowed():
		_lb_needs_refresh = true
		leaderboards_ready.emit()
		return
	if not is_configured() or not has_session():
		if _busy:
			_lb_needs_refresh = true
			return
		for period in ["daily", "weekly", "monthly"]:
			_log_leaderboard(period, {"ok": false, "status": 0, "error": "no_session"}, [])
		leaderboards_ready.emit()
		return
	if _lb_busy:
		_lb_needs_refresh = true
		leaderboards_ready.emit()
		return
	_lb_needs_refresh = false
	_fetch_leaderboards()


func on_menu_ready() -> void:
	_menu_followup()


func finalize_daily_attempt(attempt_id: String, score: int, display_name: String) -> void:
	var clean_id := attempt_id.strip_edges()
	if clean_id != "" and bool(_finalize_confirmed.get(clean_id, false)):
		if GameSession.has_method("clear_pending_finalize"):
			GameSession.clear_pending_finalize(clean_id)
		return
	if _finalize_running:
		while _finalize_running:
			await get_tree().process_frame
		if bool(_finalize_confirmed.get(clean_id, false)):
			if GameSession.has_method("clear_pending_finalize"):
				GameSession.clear_pending_finalize(clean_id)
			return
	_finalize_running = true
	if clean_id == "":
		_log_rpc("finalize_daily_attempt", {"ok": false, "status": 0, "error": "no_attempt"})
		_set_daily_submit_error("no_attempt")
		_finalize_running = false
		return
	if GameSession.has_method("remember_pending_finalize"):
		GameSession.remember_pending_finalize(clean_id, score, display_name)
	if _finalize_owner_mismatch(clean_id):
		_log_rpc("finalize_daily_attempt", {"ok": false, "status": 0, "error": "identity_mismatch"})
		_set_daily_submit_error("identity_mismatch")
		_finalize_running = false
		return
	if not is_configured():
		_log_rpc("finalize_daily_attempt", {"ok": false, "status": 0, "error": "not_configured"})
		_set_daily_submit_error("not_configured")
		_finalize_running = false
		return
	if not await _restore_finalize_session():
		_log_rpc("finalize_daily_attempt", {"ok": false, "status": 0, "error": "no_session"})
		_set_daily_submit_error("no_session")
		_finalize_running = false
		return
	var result: Dictionary = {}
	var parsed: Dictionary = {}
	for attempt in FINALIZE_TRIES:
		result = await _authed_request(
			"POST",
			_leaderboards.finalize_url(),
			JSON.stringify({
				"p_attempt_id": clean_id,
				"p_score": score,
				"p_display_name": display_name,
			}),
			true,
			false
		)
		_log_rpc("finalize_daily_attempt", result)
		parsed = DailyAttemptScript.parse_finalize(result)
		if parsed.get("stored", false) or not DailyAttemptScript.finalize_retryable(result, parsed):
			break
		if attempt < FINALIZE_TRIES - 1:
			await get_tree().create_timer(FINALIZE_RETRY_SEC).timeout
	print("[rpc] finalize_daily_attempt status=%d stored=%d accepted=%d duplicate=%d score=%d error=%s" % [
		int(result.get("status", 0)),
		1 if parsed.get("stored", false) else 0,
		1 if parsed.get("accepted", false) else 0,
		1 if parsed.get("duplicate", false) else 0,
		int(parsed.get("score", 0)),
		_safe_auth_error(result) if not parsed.get("stored", false) else "",
	])
	if not parsed.get("stored", false):
		if _finalize_error_is_terminal(result, parsed):
			_mark_finalize_terminal(clean_id, str(parsed.get("error", result.get("error", ""))))
		_set_daily_submit_error(str(parsed.get("error", result.get("error", "not_stored"))))
		_finalize_running = false
		return
	_finalize_confirmed[clean_id] = true
	if GameSession.has_method("clear_pending_finalize"):
		GameSession.clear_pending_finalize(clean_id)
	if _has_pending_finalize():
		daily_submit_error = "pending_finalize"
	else:
		daily_submit_error = ""
	_lb_needs_refresh = true
	_finalize_running = false
	fetch_leaderboards()


func _restore_finalize_session() -> bool:
	if has_session() and auth != null and auth.access_token_fresh():
		return true
	if auth != null and auth.has_refresh_token():
		await _refresh_session()
	return has_session()


func _set_daily_submit_error(reason: String) -> void:
	var clean := reason.strip_edges()
	if clean == "" or clean == "0":
		clean = "not_stored"
	if clean.length() > 80:
		clean = clean.substr(0, 80)
	daily_submit_error = clean
	push_warning("[rpc] finalize_daily_attempt not stored: %s" % clean)


func submit_unlimited_score(score: int, display_name: String, run_id: String = "") -> void:
	if score <= 0:
		return
	var clean_name := display_name.strip_edges().substr(0, 7)
	if clean_name == "":
		clean_name = "YOU"
	if score > DailyChallengeScript.unlimited_score_cap():
		if GameSession.has_method("mark_pending_unlimited_terminal"):
			GameSession.mark_pending_unlimited_terminal()
		_log_rpc("submit_leaderboard_score", {"ok": false, "status": 400, "error": "score out of range"})
		return
	if not is_configured() or not has_session():
		_log_rpc("submit_leaderboard_score", {"ok": false, "status": 0, "error": "no_session"})
		return
	var payload := {
		"p_score": score,
		"p_display_name": clean_name,
		"p_layout_version": GhostRun.LAYOUT_WIDE,
		"p_course_version": GhostRun.COURSE_VERSION_WIDE,
	}
	var clean_run := run_id.strip_edges()
	if clean_run != "":
		payload["p_run_id"] = clean_run
	var result: Dictionary = await _authed_request(
		"POST",
		_leaderboards.submit_url(),
		JSON.stringify(payload),
		true,
		false
	)
	_log_rpc("submit_leaderboard_score", result)
	if not bool(result.get("ok", false)):
		var detail := JSON.stringify(result).to_lower()
		if detail.find("score out of range") >= 0 or detail.find("score exceeds recorded run") >= 0 or detail.find("client_incompatible") >= 0:
			if GameSession.has_method("mark_pending_unlimited_terminal"):
				GameSession.mark_pending_unlimited_terminal()
		# course pending stays queued only while this score's weekly and
		# monthly boards are still the ones it was earned on. A later period
		# or an incompatible client does not keep retrying.
		return
	if GameSession.has_method("clear_pending_unlimited_if"):
		GameSession.clear_pending_unlimited_if(score)
	_lb_needs_refresh = true
	fetch_leaderboards()


func _fetch_leaderboards() -> void:
	_lb_busy = true
	var est := _estimated_server_date()
	if est != "":
		_lb_checked_date = est
	var day: Dictionary = await _authed_request(
		"POST",
		_leaderboards.list_url(),
		JSON.stringify({"p_period": "daily"}),
		true,
		false
	)
	var week: Dictionary = await _authed_request(
		"POST",
		_leaderboards.list_url(),
		JSON.stringify({"p_period": "weekly"}),
		true,
		false
	)
	var month: Dictionary = await _authed_request(
		"POST",
		_leaderboards.list_url(),
		JSON.stringify({"p_period": "monthly"}),
		true,
		false
	)
	day = _leaderboard_payload(day)
	week = _leaderboard_payload(week)
	month = _leaderboard_payload(month)
	var day_rows: Array = _leaderboards.parse_rows(day.data) if day.ok else []
	var week_rows: Array = _leaderboards.parse_rows(week.data) if week.ok else []
	var month_rows: Array = _leaderboards.parse_rows(month.data) if month.ok else []
	if day.ok:
		global_daily = day_rows
	if week.ok:
		global_weekly = week_rows
	if month.ok:
		global_monthly = month_rows
	_log_leaderboard("daily", day, day_rows)
	_log_leaderboard("weekly", week, week_rows)
	_log_leaderboard("monthly", month, month_rows)
	if day.ok or week.ok or month.ok:
		var finished_est := _estimated_server_date()
		if finished_est != "":
			_lb_period_date = finished_est
	_lb_busy = false
	leaderboards_ready.emit()
	if _lb_needs_refresh:
		fetch_leaderboards()


func _leaderboard_payload(result: Dictionary) -> Dictionary:
	if not bool(result.get("ok", false)):
		return result
	var data: Variant = result.get("data", null)
	if data is Array or (typeof(data) == TYPE_DICTIONARY and not data.is_empty()):
		return result
	var failed := result.duplicate(true)
	failed["ok"] = false
	failed["error"] = "empty_payload"
	return failed


func _log_leaderboard(period: String, result: Dictionary, rows: Array) -> void:
	var ok := bool(result.get("ok", false))
	var first_name := ""
	var first_score := 0
	if ok and not rows.is_empty() and typeof(rows[0]) == TYPE_DICTIONARY:
		first_name = str(rows[0].get("name", rows[0].get("display_name", "")))
		first_score = int(rows[0].get("score", 0))
	leaderboard_meta[period] = {
		"ok": ok,
		"status": int(result.get("status", 0)),
		"count": rows.size() if ok else 0,
		"name": first_name,
		"score": first_score,
	}
	print("[leaderboard] rpc=get_leaderboard params=p_period=%s status=%d transport=%s auth=%s rows=%d first=%s score=%d" % [
		period,
		int(result.get("status", 0)),
		_transport_label(result),
		_auth_state_label(),
		int(leaderboard_meta[period]["count"]),
		first_name,
		first_score,
	])
	if not ok:
		push_warning("[leaderboard] fail rpc=get_leaderboard params=p_period=%s status=%d transport=%s auth=%s error=%s" % [
			period,
			int(result.get("status", 0)),
			_transport_label(result),
			_auth_state_label(),
			_safe_auth_error(result),
		])


func _menu_followup() -> void:
	if _followup_busy or not _pre_match_network_allowed():
		return
	_followup_busy = true
	if not has_session() and auth != null and auth.has_refresh_token():
		await _refresh_session()
	if has_session():
		await _retry_pending_finalize()
		await _retry_pending_unlimited()
		_flush_uploads()
		if _share_network_allowed():
			await refresh_share_rewards()
		if _lb_needs_refresh and _pre_match_network_allowed():
			fetch_leaderboards()
	_followup_busy = false


func _retry_pending_finalize() -> void:
	if not _has_pending_finalize() or not is_configured():
		return
	if not await _restore_finalize_session():
		return
	var queued: Array = GameSession.pending_finalize_entries() if GameSession.has_method("pending_finalize_entries") else [{
		"attempt_id": GameSession.pending_finalize_attempt,
		"score": int(GameSession.pending_finalize_score),
		"name": str(GameSession.pending_finalize_name),
	}]
	for row in queued:
		if typeof(row) != TYPE_DICTIONARY or bool(row.get("terminal", false)):
			continue
		await finalize_daily_attempt(
			str(row.get("attempt_id", "")),
			int(row.get("score", 0)),
			str(row.get("name", ""))
		)


func _has_pending_finalize() -> bool:
	return GameSession.has_method("has_pending_finalize") and GameSession.has_pending_finalize()


func _finalize_owner_mismatch(attempt_id: String) -> bool:
	if not has_session():
		return false
	for row in GameSession.pending_finalize_entries():
		if str(row.get("attempt_id", "")) != attempt_id:
			continue
		var owner := str(row.get("player_id", "")).strip_edges()
		return owner != "" and not owner.begins_with("local_") and owner != auth.user_id
	return false


func _finalize_error_is_terminal(result: Dictionary, parsed: Dictionary) -> bool:
	var status := int(result.get("status", parsed.get("status", 0)))
	if status != 400 and status != 422:
		return false
	var err := str(parsed.get("error", result.get("error", ""))).to_lower()
	return err.find("invalid score") >= 0 or err.find("missing attempt") >= 0


func _mark_finalize_terminal(attempt_id: String, detail: String) -> void:
	var changed := false
	for row in GameSession.pending_finalizes:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if str(row.get("attempt_id", "")).strip_edges() != attempt_id:
			continue
		row["terminal"] = true
		row["detail"] = detail.substr(0, 80)
		changed = true
	if changed:
		GameSession._save()


func _retry_pending_unlimited() -> void:
	if not GameSession.has_method("has_pending_unlimited") or not GameSession.has_pending_unlimited():
		return
	if not is_configured() or not has_session():
		return
	if GameSession.has_method("pending_unlimited_period_open") and not GameSession.pending_unlimited_period_open():
		return
	var score := int(GameSession.pending_unlimited_score)
	var run_id := str(GameSession.get("pending_unlimited_run_id")).strip_edges()
	# A score the mission recorder can store has to land in that log before
	# the leaderboard row. The run itself already finished offline.
	if run_id != "" and score <= DailyMissionsScript.MAX_PIPES_PER_RUN:
		await flush_daily_missions()
	await submit_unlimited_score(score, str(GameSession.pending_unlimited_name), run_id)


func refresh_share_rewards() -> void:
	if _share_reward_busy or not is_configured() or not has_session():
		return
	if not _share_network_allowed():
		return
	_share_reward_busy = true
	var completed: bool = GameSession.pending_first_run
	var code := ""
	if completed or GameSession.pending_referral_code != "":
		code = GameSession.pending_referral_code
		var result: Dictionary = await _authed_request(
			"POST",
			_share_rewards.sync_url(),
			_share_rewards.sync_body(code, completed),
			true,
			false
		)
		_apply_share_result(result)
		_log_share("sync_share_progress", result)
	else:
		var result: Dictionary = await _authed_request(
			"POST",
			_share_rewards.status_url(),
			"{}",
			true,
			false
		)
		_apply_share_result(result)
		_log_share("get_share_reward_status", result)
	_share_reward_busy = false
	share_rewards_changed.emit()


func note_referral_link(url: String) -> void:
	var code := ReferralRulesScript.parse_ref(url)
	if code == "" or not GameSession.has_method("remember_referral_code"):
		return
	GameSession.remember_referral_code(code)


func _share_network_allowed() -> bool:
	if _pre_match_network_allowed():
		return true
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return false
	return bool(tree.current_scene.get("finished"))


func _apply_share_result(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		return
	var parsed := ReferralRulesScript.parse_status(result.get("data", {}))
	if GameSession.has_method("apply_share_result"):
		var delta: int = GameSession.apply_share_result(parsed, int(result.get("status", 0)), true)
		if delta > 0:
			print("[share] granted_coins=%d" % delta)


func _auth_state_label() -> String:
	if auth == null:
		return "no_auth"
	if not auth.has_session():
		return "refresh_only" if auth.has_refresh_token() else "no_session"
	return "fresh" if auth.access_token_fresh() else "stale"


func _transport_label(result: Dictionary) -> String:
	var code := int(result.get("godot_http_result", -1))
	if code < 0:
		return "none"
	var name := "other"
	match code:
		HTTPRequest.RESULT_SUCCESS:
			name = "success"
		HTTPRequest.RESULT_CANT_CONNECT:
			name = "cant_connect"
		HTTPRequest.RESULT_CANT_RESOLVE:
			name = "cant_resolve"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			name = "connection_error"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			name = "tls"
		HTTPRequest.RESULT_NO_RESPONSE:
			name = "no_response"
		HTTPRequest.RESULT_TIMEOUT:
			name = "timeout"
	return "%s(%d)" % [name, code]


func _log_share(rpc_name: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		_log_rpc(rpc_name, result)
		return
	var parsed := ReferralRulesScript.parse_status(result.get("data", {}))
	print("[share] %s status=%d attach=%s qualified=%d granted=%d first_run=%s" % [
		rpc_name,
		int(result.get("status", 0)),
		str(parsed.get("attach", "")),
		int(parsed.get("qualified", 0)),
		int(parsed.get("granted_coins", 0)),
		str(bool(parsed.get("first_run", false))),
	])


func mission_busy() -> bool:
	return _mission_busy


func inflight_label() -> String:
	return "mission=%d finalize=%d boards=%d" % [1 if _mission_busy else 0, 1 if _finalize_running else 0, 1 if _lb_busy else 0]


func refresh_daily_missions() -> void:
	flush_daily_missions()


func _mission_schema_mismatch(result: Dictionary) -> bool:
	if int(result.get("status", 0)) == 404:
		return true
	var text := JSON.stringify(result).to_lower()
	return text.contains("pgrst202") or text.contains("could not find the function")


func _mission_run_has_dive_facts(run: Dictionary) -> bool:
	for key in ["dives_entered", "dives_completed", "dive_seconds", "lane_changes", "lanes_left", "lanes_right", "obstacles", "mines"]:
		if int(run.get(key, 0)) > 0:
			return true
	return _mission_run_has_event_facts(run)


func _mission_run_has_event_facts(run: Dictionary) -> bool:
	for key in DailyMissionsScript.EVENT_FACT_KEYS:
		if int(run.get(key, 0)) > 0:
			return true
	return false


func flush_daily_missions() -> void:
	if not _mission_sync_allowed():
		_mission_deferred = true
		if not GameSession.pending_mission_runs.is_empty():
			MissionDiagScript.request("upload held: swim in progress")
		return
	if _mission_busy:
		_mission_flush_again = true
		return
	if not is_configured() or _missions == null:
		if GameSession.mission_board.is_empty():
			mission_note = "error"
			daily_missions_changed.emit()
		return
	if not has_session():
		if not GameSession.pending_mission_runs.is_empty():
			MissionDiagScript.error("no signed-in session; queued runs are waiting")
		if GameSession.mission_board.is_empty():
			# Sealed tests will not sign in. A live build still waits for auth.
			mission_note = "error" if OS.get_environment("REEFRUN_SEAL_NETWORK") == "1" else "loading"
			daily_missions_changed.emit()
		return
	_mission_claim_blocked = ""
	_mission_busy = true
	if GameSession.mission_board.is_empty():
		mission_note = "loading"
		daily_missions_changed.emit()
	var pending: Array = GameSession.pending_mission_runs.duplicate()
	var stopped := false
	var record_error := false
	var sent := 0
	var waiting := 0
	for run in pending:
		if typeof(run) != TYPE_DICTIONARY:
			continue
		if sent >= 4:
			break
		var run_id := str(run.get("id", ""))
		var owner := str(run.get("player_id", "")).strip_edges()
		if owner != "" and not owner.begins_with("local_") and auth.user_id != owner:
			MissionDiagScript.error("a queued run belongs to another player and is not uploaded")
			continue
		if int(_mission_wait.get(run_id, 0)) > int(Time.get_unix_time_from_system()):
			waiting += 1
			continue
		var pipes := int(run.get("pipes", 0))
		var seconds := int(run.get("seconds", 0))
		var coins := int(run.get("coins", 0))
		sent += 1
		# The RPC stamps the server's Eastern date and is idempotent on
		# (player_id, run_id). mission_date on the row is kept for recovery.
		# A retry after midnight cannot move that run onto the previous day.
		var body: String = _missions.record_body(run_id, pipes, seconds, coins, run)
		var result: Dictionary = await _authed_request("POST", _missions.record_url(), body, true, false)
		var used_legacy := false
		if _mission_schema_mismatch(result):
			# Production still scores the 12-argument Deep Dive recorder. Retry
			# that signature so pipe and dive missions keep recording until the
			# event arguments are deployed. Event-only progress waits for that
			# migration and is not written as zero on a dropped run.
			push_warning("[missions] event recorder missing; retrying run %s pipes=%d with Deep Dive arguments" % [run_id, pipes])
			if _mission_run_has_event_facts(run):
				push_warning("[missions] run %s omitted event facts from the upload; production cannot store Harpoon, Shark Attack, or Coral Caverns progress yet" % run_id)
			if _missions.dive_facts_reduced(pipes, run):
				push_warning("[missions] run %s dive facts were fitted to the live recorder pipes=%d entered=%d" % [run_id, pipes, int(run.get("dives_entered", 0))])
			result = await _authed_request(
				"POST",
				_missions.record_url(),
				_missions.dive_record_body(run_id, pipes, seconds, coins, run),
				true,
				false
			)
		if _mission_schema_mismatch(result):
			if _mission_run_has_dive_facts(run):
				push_warning("[missions] recorder is missing event or Deep Dive arguments; run %s stayed pending so those fields were not dropped" % run_id)
				mission_note = "error"
				record_error = true
				continue
			push_warning("[missions] 12-argument recorder missing; retrying pipe-only run %s with the same run id" % run_id)
			used_legacy = true
			result = await _authed_request(
				"POST",
				_missions.record_url(),
				_missions.legacy_record_body(run_id, pipes, seconds, coins),
				true,
				false
			)
		var data: Variant = result.get("data", {})
		var reason := ""
		var accepted := false
		if typeof(data) == TYPE_DICTIONARY:
			reason = str(data.get("reason", ""))
			accepted = bool(data.get("ok", false))
		MissionDiagScript.request("record run pipes=%d coins=%d -> HTTP %d %s" % [pipes, coins, int(result.get("status", 0)), "accepted" if accepted else reason])
		if not accepted and reason != "duplicate":
			MissionDiagScript.error("record run HTTP %d %s %s" % [int(result.get("status", 0)), reason, str(result.get("error", ""))])
		if used_legacy and reason == "rejected" and pipes > 80:
			push_warning("[missions] server still rejects runs above 80 pipes; run %s stayed pending" % run_id)
			mission_note = "error"
			record_error = true
			continue
		if reason == "rejected" or reason == "duplicate" or accepted:
			if reason == "rejected":
				push_warning("[missions] server rejected run %s pipes=%d seconds=%d coins=%d dives=%d; the queued run was dropped" % [run_id, pipes, seconds, coins, int(run.get("dives_entered", 0))])
			elif accepted:
				print("[missions] recorded run=%s pipes=%d coins=%d queued_dives=%d queued_events=%d" % [run_id, pipes, coins, int(run.get("dives_entered", 0)), int(run.get("events_completed", 0))])
			GameSession.drop_mission_run(str(run.get("id", "")))
			if accepted:
				GameSession.apply_mission_board(data)
			continue
		push_warning("[missions] record failed run=%s status=%d reason=%s" % [run_id, int(result.get("status", 0)), reason])
		var status := int(result.get("status", 0))
		var wait := int(result.get("retry_after", 0))
		if wait > 0:
			_mission_wait[run_id] = int(Time.get_unix_time_from_system()) + wait
		if status == 401 or status == 403:
			mission_note = "error"
			record_error = true
			stopped = true
			break
		mission_note = "error"
		record_error = true
		continue
	# Rows that cannot upload here (another player's) must not freeze the board.
	if not stopped and (sent > 0 or waiting == 0):
		var board_result: Dictionary = await _authed_request("POST", _missions.board_url(), "{}", true, false)
		var board: Variant = board_result.get("data", {})
		MissionDiagScript.request("get_daily_missions -> HTTP %d" % int(board_result.get("status", 0)))
		if not bool(board_result.get("ok", false)):
			MissionDiagScript.error("get_daily_missions HTTP %d %s" % [int(board_result.get("status", 0)), str(board_result.get("error", ""))])
		if bool(board_result.get("ok", false)) and typeof(board) == TYPE_DICTIONARY and bool(board.get("ok", false)):
			GameSession.apply_mission_board(board)
			if not record_error:
				mission_note = ""
		elif GameSession.mission_board.is_empty():
			mission_note = "error"
	elif GameSession.mission_board.is_empty():
		mission_note = "error"
	_mission_busy = false
	daily_missions_changed.emit()
	_finish_mission_flush()


func claim_daily_mission(slot: String) -> void:
	if _mission_busy:
		_mission_auto_claim = true
		return
	var board: Dictionary = GameSession.mission_board if GameSession.mission_board is Dictionary else {}
	var wanted := DailyMissionsScript.next_auto_claim(board, _mission_claim_blocked)
	if wanted == "":
		return
	slot = wanted
	if not is_configured() or not has_session() or _missions == null:
		_mission_claim_blocked = slot
		return
	_mission_busy = true
	var result: Dictionary = await _authed_request(
		"POST",
		_missions.claim_url(),
		_missions.claim_body(slot),
		true,
		false
	)
	var data: Variant = result.get("data", {})
	var credited := bool(result.get("ok", false)) and typeof(data) == TYPE_DICTIONARY and bool(data.get("ok", false))
	var reason := ""
	var granted := 0
	if typeof(data) == TYPE_DICTIONARY:
		reason = str(data.get("reason", ""))
		granted = int(data.get("granted_now", 0))
	if credited:
		var delta := GameSession.apply_mission_board(data)
		mission_note = ""
		var follow := DailyMissionsScript.next_auto_claim(GameSession.mission_board)
		# The same slot still being eligible means the board did not record the claim.
		_mission_claim_blocked = slot if follow == slot else ""
		if delta > 0:
			print("[missions] claimed slot=%s coins=%d" % [slot, delta])
		# "already" and board refreshes credit nothing new, so they stay silent.
		if reason == "claimed" and granted > 0:
			var mission_date := str(GameSession.mission_board.get("mission_date", ""))
			mission_reward_granted.emit(slot, granted, mission_date)
	else:
		_mission_claim_blocked = slot
		if not bool(result.get("ok", false)):
			_log_rpc("claim_daily_mission", result)
		if GameSession.mission_board.is_empty():
			mission_note = "error"
	_mission_busy = false
	daily_missions_changed.emit()
	_finish_mission_flush()


func _schedule_auto_claim() -> void:
	if _mission_busy:
		_mission_auto_claim = true
		return
	var board: Dictionary = GameSession.mission_board if GameSession.mission_board is Dictionary else {}
	var date := str(board.get("mission_date", ""))
	if date != _mission_claim_date:
		if _mission_claim_date != "":
			_mission_claim_blocked = ""
		_mission_claim_date = date
	var slot := DailyMissionsScript.next_auto_claim(board, _mission_claim_blocked)
	if slot == "":
		return
	claim_daily_mission(slot)


func _finish_mission_flush() -> void:
	if _mission_flush_again:
		_mission_flush_again = false
		_mission_auto_claim = false
		call_deferred("flush_daily_missions")
		return
	_mission_auto_claim = false
	_schedule_auto_claim()
