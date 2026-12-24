extends SceneTree

# Isolated Daily start protection. The mock commits or refuses locally.
# It never opens a socket and never touches a live attempt.

const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const DailyAttemptScript := preload("res://scripts/daily_attempt.gd")
const StoreScript := preload("res://scripts/atomic_config_store.gd")

const PLAYER_A := "11111111-1111-4111-8111-111111111111"
const PLAYER_B := "22222222-2222-4222-8222-222222222222"

var mock: DayMock
var _failed := 0


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	OS.set_environment("REEFRUN_SKIP_GAME_SCENE", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var backend := root.get_node_or_null("Backend")
	var session := root.get_node_or_null("GameSession")
	if backend == null or session == null:
		print("[daily-start] FAIL autoload_missing")
		quit(1)
		return
	mock = DayMock.new()
	mock.tree = self
	mock.now_unix = DailyChallengeScript.unix_utc(2026, 10, 12, 16)
	backend.call("cancel_pre_match_requests")
	backend._client = mock
	backend._life_request = false
	for _i in 6:
		await process_frame
	_install(backend, PLAYER_A)
	var menu_script: GDScript = load("res://scenes/menu/main_menu.gd")
	var menu = menu_script.new()
	root.add_child(menu)
	for _i in 8:
		await process_frame
	await _settle(menu, backend)
	_check("older_day_does_not_replace_lives", _older_day_keeps_newer_cache(session))
	await _test_normal_start(menu, backend, session)
	await _test_double_tap(menu, backend, session)
	await _test_close_during_claim(menu, backend, session)
	await _test_close_during_start(menu, backend, session)
	await _test_loss_before_commit(menu, backend, session)
	await _test_loss_after_commit(menu, backend, session)
	await _test_http_uncertain(menu, backend, session)
	await _test_same_key_and_duplicate(menu, backend, session)
	await _test_background(menu, backend, session)
	await _test_restart_unresolved(menu, backend, session)
	await _test_save_fails_before_dispatch(menu, backend, session)
	await _test_auth_and_mismatch(menu, backend, session)
	await _test_eastern_midnight(menu, backend, session)
	await _test_three_lives_and_no_replay(menu, backend, session)
	await _test_unlimited_during_outage(menu, backend, session)
	print("[daily-start] failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[daily-start] %s=ok" % name)
	else:
		_failed += 1
		print("[daily-start] %s=FAIL %s" % [name, detail])


func _install(backend, uid: String) -> void:
	backend.auth.access_token = "test-token"
	backend.auth.refresh_token = ""
	backend.auth.user_id = uid
	backend.auth.expires_at = int(Time.get_unix_time_from_system()) + 7200
	backend.auth.identity_mismatch = false
	backend.auth.identity_held = false
	backend.auth.refresh_rejected = false
	var session := root.get_node("GameSession")
	session.player_id = uid


func _reset(menu, backend, session) -> void:
	StoreScript.fault = ""
	mock.reset_rows()
	mock.fault = ""
	mock.fault_only = ""
	mock.fault_once = false
	mock.commit_on_fault = false
	mock.stall_on = ""
	mock.release_stall = false
	mock.fail_save_after_claim = false
	backend._life_request = false
	backend._daily_stop = false
	backend._daily_busy = false
	session.pending_claim_key = ""
	session.pending_daily_start = {}
	session.pending_finalizes = []
	session.pending_finalize_attempt = ""
	session.daily_attempt_challenge = ""
	session.daily_attempt_used = 0
	session.match_mode = ""
	session.active_challenge = {}
	menu._mode_busy = false
	menu._daily_outcome_pending = false
	menu._daily_close_requested = false
	menu._daily_backgrounded = false
	menu._launching = false
	menu._sealed_game_enters = 0
	menu._daily_locked = false
	menu._daily_checking = false
	menu._status_busy = false
	menu._daily_lives = 3
	menu._set_mode_note("")
	_install(backend, PLAYER_A)


func _settle(menu, backend) -> void:
	var guard := 0
	while guard < 40 and (menu._status_busy or menu._daily_checking or backend._daily_busy):
		await process_frame
		guard += 1
	menu._daily_checking = false
	menu._status_busy = false
	menu._mode_busy = false
	menu._daily_locked = false


func _arm(menu) -> void:
	menu._launching = false
	menu._mode_busy = false
	menu._daily_outcome_pending = false
	menu._daily_close_requested = false
	menu._daily_locked = false
	menu._daily_checking = false
	menu._status_busy = false
	if menu._daily_lives <= 0:
		menu._daily_lives = 3
	if menu._daily_button:
		menu._daily_button.disabled = false


func _older_day_keeps_newer_cache(session) -> bool:
	var today := "daily:2026-10-13:cv1:pv1"
	var yesterday := "daily:2026-10-12:cv1:pv1"
	session.daily_attempt_challenge = today
	session.daily_attempt_used = 1
	var merged: Dictionary = DailyAttemptScript.merge_lives(today, 1, {
		"ok": true,
		"attempts_counted": true,
		"attempts_used": 3,
		"attempts_remaining": 0,
		"challenge_id": yesterday,
	})
	session.note_ranked_attempts(yesterday, 3, -1, true)
	var kept: bool = (
		int(merged.get("lives", -1)) == 2
		and str(merged.get("challenge_id", "")) == today
		and not bool(merged.get("store", true))
		and session.daily_attempt_challenge == today
		and session.daily_attempt_used == 1
	)
	session.daily_attempt_challenge = ""
	session.daily_attempt_used = 0
	return kept


func _test_normal_start(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	await menu._choose_daily()
	_check(
		"normal_start",
		menu._sealed_game_enters == 1
		and mock.started_count(PLAYER_A) == 1
		and mock.attempt_count(PLAYER_A) == 1
		and session.pending_daily_phase() == "entered"
		and menu._daily_lives == 2
		and not backend.life_request_active(),
		"enters=%d started=%d lives=%d phase=%s" % [
			menu._sealed_game_enters, mock.started_count(PLAYER_A), menu._daily_lives, session.pending_daily_phase(),
		]
	)


func _test_double_tap(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.stall_on = "claim"
	menu._choose_daily()
	await _until_stalled()
	var first_claims := mock.count_url("/claim_daily_attempt")
	menu._choose_daily()
	await process_frame
	mock.release_stall = true
	await _until_idle(menu)
	_check(
		"double_tap_one_claim",
		first_claims == 1
		and mock.count_url("/claim_daily_attempt") == 1
		and mock.started_count(PLAYER_A) == 1
		and menu._sealed_game_enters == 1,
		"claims=%d starts=%d" % [mock.count_url("/claim_daily_attempt"), mock.started_count(PLAYER_A)]
	)


func _test_close_during_claim(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.stall_on = "claim"
	menu._choose_daily()
	await _until_stalled()
	var key := str(session.pending_claim_key)
	menu._close_modes()
	var closed_early: bool = bool(menu._daily_close_requested) and bool(menu._modes.visible) and bool(backend.life_request_active())
	mock.release_stall = true
	await _until_idle(menu)
	_check(
		"close_during_claim_keeps_unstarted",
		closed_early
		and mock.attempt_count(PLAYER_A) == 1
		and mock.started_count(PLAYER_A) == 0
		and session.pending_daily_phase() == "claim"
		and str(session.pending_claim_key) == key
		and key != ""
		and menu._sealed_game_enters == 0
		and not backend.life_request_active(),
		"phase=%s started=%d enters=%d" % [session.pending_daily_phase(), mock.started_count(PLAYER_A), menu._sealed_game_enters]
	)


func _test_close_during_start(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.stall_on = "start"
	menu._choose_daily()
	await _until_stalled()
	menu._close_modes()
	var still_open: bool = bool(backend.life_request_active()) and str(session.pending_daily_phase()) == "start"
	mock.release_stall = true
	await _until_idle(menu)
	_check(
		"close_during_start_still_enters",
		still_open
		and menu._sealed_game_enters == 1
		and mock.started_count(PLAYER_A) == 1
		and session.pending_daily_phase() == "entered"
		and menu._daily_lives == 2,
		"enters=%d phase=%s lives=%d" % [menu._sealed_game_enters, session.pending_daily_phase(), menu._daily_lives]
	)


func _test_loss_before_commit(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "offline"
	var lives: int = int(menu._daily_lives)
	await menu._choose_daily()
	_check(
		"loss_before_commit_starts_nothing",
		mock.attempt_count(PLAYER_A) == 0
		and mock.started_count(PLAYER_A) == 0
		and session.pending_daily_phase() == "claim"
		and session.pending_claim_key != ""
		and menu._daily_lives == lives
		and menu._sealed_game_enters == 0
		and not menu._mode_busy
		and menu._daily_status_text == "NOT CONNECTED",
		"phase=%s lives=%d note=%s" % [session.pending_daily_phase(), menu._daily_lives, menu._daily_status_text]
	)


func _test_loss_after_commit(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "timeout"
	mock.fault_only = "start"
	mock.commit_on_fault = true
	await menu._choose_daily()
	var after_loss: bool = mock.started_count(PLAYER_A) == 1 and str(session.pending_daily_phase()) == "start" and int(menu._sealed_game_enters) == 0 and int(menu._daily_lives) == 3
	mock.fault = ""
	mock.commit_on_fault = false
	_arm(menu)
	menu._daily_lives = 3
	await menu._choose_daily()
	_check(
		"loss_after_commit_resumes_same_life",
		after_loss
		and mock.started_count(PLAYER_A) == 1
		and mock.attempt_count(PLAYER_A) == 1
		and menu._sealed_game_enters == 1
		and session.pending_daily_phase() == "entered"
		and menu._daily_lives == 2,
		"started=%d attempts=%d enters=%d lives=%d" % [
			mock.started_count(PLAYER_A), mock.attempt_count(PLAYER_A), menu._sealed_game_enters, menu._daily_lives,
		]
	)


func _test_http_uncertain(menu, backend, session) -> void:
	for code in ["408", "429", "500"]:
		_reset(menu, backend, session)
		_arm(menu)
		mock.fault = code
		mock.fault_only = "start"
		mock.fault_once = true
		mock.commit_on_fault = true
		await menu._choose_daily()
		_check(
			"http_%s_same_life" % code,
			mock.started_count(PLAYER_A) == 1
			and mock.attempt_count(PLAYER_A) == 1
			and menu._sealed_game_enters == 1
			and menu._daily_lives == 2,
			"started=%d attempts=%d enters=%d" % [mock.started_count(PLAYER_A), mock.attempt_count(PLAYER_A), menu._sealed_game_enters]
		)


func _test_same_key_and_duplicate(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "408"
	mock.fault_only = "claim"
	await menu._choose_daily()
	var key := str(session.pending_claim_key)
	var claims_before := mock.count_url("/claim_daily_attempt")
	mock.fault = ""
	_arm(menu)
	await menu._choose_daily()
	var keys_same := true
	var first := ""
	for row in mock.requests:
		if not str(row.get("url", "")).ends_with("/claim_daily_attempt"):
			continue
		var body_key := str(row.get("json", {}).get("p_idempotency_key", ""))
		if first == "":
			first = body_key
		elif body_key != first:
			keys_same = false
	_check(
		"reuses_original_idempotency_key",
		key != ""
		and key == first
		and keys_same
		and claims_before >= 1
		and mock.attempt_count(PLAYER_A) == 1
		and mock.started_count(PLAYER_A) == 1,
		"key=%s first=%s attempts=%d" % [key, first, mock.attempt_count(PLAYER_A)]
	)
	var started_again: Dictionary = await backend.start_daily_attempt(session.pending_daily_attempt_id())
	_check(
		"duplicate_start_does_not_consume_another",
		bool(started_again.get("already_started", false))
		and not bool(started_again.get("started", true))
		and mock.started_count(PLAYER_A) == 1
		and int(started_again.get("attempts_remaining", -1)) == 2,
		str(started_again)
	)


func _test_background(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.stall_on = "start"
	menu._choose_daily()
	await _until_stalled()
	menu.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var held: bool = bool(menu._daily_backgrounded) and bool(backend.life_request_active()) and mock.started_count(PLAYER_A) == 1
	mock.release_stall = true
	await _until_idle(menu)
	_check(
		"background_during_start_keeps_request",
		held and menu._sealed_game_enters == 1 and mock.started_count(PLAYER_A) == 1,
		"background=%s enters=%d" % [menu._daily_backgrounded, menu._sealed_game_enters]
	)


func _test_restart_unresolved(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "408"
	mock.fault_only = "start"
	mock.commit_on_fault = true
	await menu._choose_daily()
	var pending_id: String = str(session.pending_daily_attempt_id())
	var unresolved: bool = str(session.pending_daily_phase()) == "start" and pending_id != "" and int(menu._sealed_game_enters) == 0
	mock.fault = ""
	mock.commit_on_fault = false
	_arm(menu)
	menu._daily_lives = 3
	await menu._choose_daily()
	_check(
		"restart_resumes_unentered_start",
		unresolved
		and pending_id == session.pending_daily_attempt_id()
		and mock.started_count(PLAYER_A) == 1
		and menu._sealed_game_enters == 1
		and session.pending_daily_phase() == "entered",
		"id=%s started=%d enters=%d phase=%s" % [
			pending_id, mock.started_count(PLAYER_A), menu._sealed_game_enters, session.pending_daily_phase(),
		]
	)


func _test_save_fails_before_dispatch(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	StoreScript.fault = "temp"
	await menu._choose_daily()
	StoreScript.fault = ""
	_check(
		"save_failure_blocks_claim",
		mock.count_url("/claim_daily_attempt") == 0
		and mock.attempt_count(PLAYER_A) == 0
		and session.pending_claim_key == ""
		and menu._sealed_game_enters == 0
		and not menu._mode_busy,
		"claims=%d key=%s" % [mock.count_url("/claim_daily_attempt"), session.pending_claim_key]
	)
	_arm(menu)
	mock.fail_save_after_claim = true
	await menu._choose_daily()
	StoreScript.fault = ""
	_check(
		"save_failure_blocks_start",
		mock.count_url("/claim_daily_attempt") == 1
		and mock.count_url("/start_daily_attempt") == 0
		and mock.started_count(PLAYER_A) == 0
		and session.pending_daily_phase() == "claim"
		and session.pending_claim_key != "",
		"claims=%d starts=%d phase=%s" % [
			mock.count_url("/claim_daily_attempt"), mock.count_url("/start_daily_attempt"), session.pending_daily_phase(),
		]
	)


func _test_auth_and_mismatch(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "401"
	mock.fault_only = "claim"
	mock.fault_once = true
	await menu._choose_daily()
	var key := ""
	var same := true
	for row in mock.requests:
		if not str(row.get("url", "")).ends_with("/claim_daily_attempt"):
			continue
		var body_key := str(row.get("json", {}).get("p_idempotency_key", ""))
		if key == "":
			key = body_key
		elif body_key != key:
			same = false
	_check(
		"expired_token_retries_same_key",
		same and key != "" and mock.attempt_count(PLAYER_A) == 1 and menu._sealed_game_enters == 1,
		"key=%s attempts=%d" % [key, mock.attempt_count(PLAYER_A)]
	)
	_reset(menu, backend, session)
	session.pending_daily_start = {
		"phase": "start",
		"key": "kept-key",
		"attempt_id": "attempt-foreign",
		"challenge_id": "daily:2026-10-12:cv1:pv1",
		"challenge_date": "2026-10-12",
		"player_id": PLAYER_A,
		"course_seed": 5,
		"course_version": 1,
		"physics_version": 1,
	}
	session.pending_claim_key = "kept-key"
	session.pending_finalizes = [{"attempt_id": "attempt-keep", "score": 9, "name": "REEF"}]
	backend.auth.identity_mismatch = true
	_arm(menu)
	await menu._choose_daily()
	_check(
		"mismatch_does_not_use_other_session",
		mock.requests.is_empty()
		and session.player_id == PLAYER_A
		and str(session.pending_claim_key) == "kept-key"
		and session.pending_finalizes.size() == 1
		and menu._sealed_game_enters == 0,
		"requests=%d" % mock.requests.size()
	)


func _test_eastern_midnight(menu, backend, session) -> void:
	_reset(menu, backend, session)
	session.pending_daily_start = {
		"phase": "claim",
		"key": "yesterday-key",
		"attempt_id": "attempt-yesterday",
		"challenge_id": "daily:2026-10-12:cv%d:pv%d" % [RR.COURSE_VERSION, RR.PHYSICS_VERSION],
		"challenge_date": "2026-10-12",
		"player_id": PLAYER_A,
		"course_seed": 5,
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
	}
	session.pending_claim_key = "yesterday-key"
	session.pending_finalizes = [{"attempt_id": "attempt-yesterday", "score": 14, "name": "REEF"}]
	session.pending_finalize_attempt = "attempt-yesterday"
	mock.now_unix = DailyChallengeScript.eastern_midnight_unix(2026, 10, 13) + 120
	backend.note_server_unix(mock.now_unix)
	_arm(menu)
	await menu._choose_daily()
	var sent := ""
	for row in mock.requests:
		if str(row.get("url", "")).ends_with("/claim_daily_attempt"):
			sent = str(row.get("json", {}).get("p_idempotency_key", ""))
			break
	_check(
		"new_day_does_not_reuse_old_key",
		sent != ""
		and sent != "yesterday-key"
		and str(session.pending_finalizes[0].get("attempt_id", "")) == "attempt-yesterday"
		and session.pending_finalize_attempt == "attempt-yesterday"
		and mock.started_count(PLAYER_A) == 1,
		"sent=%s finalizes=%s" % [sent, str(session.pending_finalizes)]
	)


func _test_three_lives_and_no_replay(menu, backend, session) -> void:
	_reset(menu, backend, session)
	var entered := 0
	for _n in 3:
		_arm(menu)
		await menu._choose_daily()
		entered += menu._sealed_game_enters
		menu._sealed_game_enters = 0
	var fourth_claims := mock.count_url("/claim_daily_attempt")
	_arm(menu)
	menu._daily_lives = 0
	menu._daily_locked = true
	await menu._choose_daily()
	_check(
		"three_lives_then_locked",
		entered == 3
		and mock.started_count(PLAYER_A) == 3
		and mock.attempt_count(PLAYER_A) == 3
		and mock.count_url("/claim_daily_attempt") == fourth_claims
		and mock.count_url("/start_daily_attempt") == 3,
		"entered=%d started=%d claims=%d" % [entered, mock.started_count(PLAYER_A), mock.count_url("/claim_daily_attempt")]
	)
	var starts_before := mock.count_url("/start_daily_attempt")
	session.pending_daily_start["phase"] = "entered"
	await menu._dispatch_daily_start(backend, session.stored_daily_challenge(), 0)
	_check(
		"entered_attempt_is_not_replayed",
		mock.count_url("/start_daily_attempt") == starts_before
		and menu._sealed_game_enters == 0,
		"starts=%d enters=%d" % [mock.count_url("/start_daily_attempt"), menu._sealed_game_enters]
	)


func _test_unlimited_during_outage(menu, backend, session) -> void:
	_reset(menu, backend, session)
	_arm(menu)
	mock.stall_on = "start"
	menu._choose_daily()
	await _until_stalled()
	session.match_mode = ""
	menu._choose_unlimited()
	var blocked: bool = str(session.match_mode) != GameSession.MODE_UNLIMITED
	mock.release_stall = true
	await _until_idle(menu)
	_reset(menu, backend, session)
	_arm(menu)
	mock.fault = "offline"
	await menu._choose_daily()
	menu._choose_unlimited()
	_check(
		"unlimited_available_when_daily_cannot_start",
		blocked
		and session.match_mode == GameSession.MODE_UNLIMITED
		and menu._sealed_game_enters == 1
		and mock.started_count(PLAYER_A) == 0,
		"blocked=%s mode=%s enters=%d" % [blocked, session.match_mode, menu._sealed_game_enters]
	)


func _until_stalled() -> void:
	var guard := 0
	while not mock.stalled and guard < 400:
		await process_frame
		guard += 1


func _until_idle(menu) -> void:
	var guard := 0
	while guard < 120 and (menu._daily_outcome_pending or menu._mode_busy or mock.stalled):
		await process_frame
		guard += 1


class DayMock extends RefCounted:
	const StoreScript := preload("res://scripts/atomic_config_store.gd")
	var tree: SceneTree
	var now_unix := 0
	var requests: Array = []
	var attempts: Array = []
	var fault := ""
	var fault_only := ""
	var fault_once := false
	var commit_on_fault := false
	var stall_on := ""
	var release_stall := false
	var stalled := false
	var fail_save_after_claim := false

	func reset_rows() -> void:
		requests.clear()
		attempts.clear()

	func cancel() -> void:
		pass

	func auth_headers(access_token: String = "") -> PackedStringArray:
		var headers := PackedStringArray([
			"Content-Type: application/json",
			"apikey: test",
		])
		if access_token.strip_edges() != "":
			headers.append("Authorization: Bearer %s" % access_token)
		return headers

	func request_json(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return await _handle(method, url, headers, body)

	func request_json_independent(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return await _handle(method, url, headers, body)

	func count_url(suffix: String) -> int:
		var n := 0
		for row in requests:
			if str(row.get("url", "")).ends_with(suffix):
				n += 1
		return n

	func attempt_count(uid: String) -> int:
		return _rows(uid, str(_publish().get("challenge_id", ""))).size()

	func started_count(uid: String) -> int:
		var n := 0
		for row in _rows(uid, str(_publish().get("challenge_id", ""))):
			if bool(row.get("started", false)):
				n += 1
		return n

	func _handle(method: String, url: String, _headers: PackedStringArray, body: String) -> Dictionary:
		var parsed := {}
		if body.strip_edges() != "":
			var data: Variant = JSON.parse_string(body)
			if typeof(data) == TYPE_DICTIONARY:
				parsed = data
		requests.append({"method": method, "url": url, "json": parsed})
		var kind := ""
		if url.ends_with("/get_daily_challenge"):
			var published := _publish()
			return _ok([published])
		if url.ends_with("/claim_daily_attempt"):
			kind = "claim"
		elif url.ends_with("/start_daily_attempt"):
			kind = "start"
		var mode := fault
		var commit: bool = commit_on_fault
		if fault_only != "" and kind != fault_only:
			mode = ""
			commit = false
		if fault_once and (fault_only == "" or kind == fault_only):
			fault = ""
			fault_only = ""
			fault_once = false
			commit_on_fault = false
		if kind == "claim" and fail_save_after_claim:
			StoreScript.fault = "temp"
		if kind != "" and stall_on == kind:
			var prepared: Dictionary = {}
			if commit or mode == "":
				prepared = _mutate(kind, parsed)
			stalled = true
			while not release_stall:
				await tree.process_frame
			stalled = false
			release_stall = false
			stall_on = ""
			if mode == "" and not prepared.is_empty():
				return prepared
		if mode == "offline" or mode == "timeout":
			if commit and kind != "":
				_mutate(kind, parsed)
			var code := HTTPRequest.RESULT_CANT_CONNECT if mode == "offline" else HTTPRequest.RESULT_TIMEOUT
			return _transport(code)
		if mode == "408" or mode == "429" or mode == "500" or mode == "400":
			if commit and kind != "":
				_mutate(kind, parsed)
			return _err(int(mode), "forced_%s" % mode)
		if mode == "401":
			return {
				"ok": false,
				"status": 401,
				"data": {"code": "PGRST301", "message": "JWT expired"},
				"error": "JWT expired",
				"godot_request_error": 0,
				"godot_http_result": HTTPRequest.RESULT_SUCCESS,
			}
		if kind == "":
			return _ok([])
		var response := _mutate(kind, parsed)
		if kind == "claim" and fail_save_after_claim:
			StoreScript.fault = "temp"
		return response

	func _mutate(kind: String, parsed: Dictionary) -> Dictionary:
		var uid := str(root_player())
		if kind == "claim":
			if int(parsed.get("p_layout_version", 0)) != 5:
				return _ok([{
					"compatible": false,
					"claimed": false,
					"already_used": false,
					"reason": "client_incompatible",
					"challenge_id": str(_publish().get("challenge_id", "")),
				}])
			return _claim(uid, str(parsed.get("p_idempotency_key", "")))
		return _start(uid, str(parsed.get("p_attempt_id", "")))

	func root_player() -> String:
		return str(tree.root.get_node("GameSession").player_id)

	func _publish() -> Dictionary:
		var date := DailyChallengeScript.challenge_date_from_unix(now_unix)
		var row := DailyChallengeScript.make(date, true, now_unix)
		row["challenge_id"] = DailyChallengeScript.layout_challenge_id(date, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 5)
		row["dive_layout_version"] = 5
		row["as_of_unix"] = now_unix
		row["resets_unix"] = now_unix + 3600
		row["attempted"] = false
		row["recoverable"] = false
		return row

	func _claim(uid: String, key: String) -> Dictionary:
		var today := _publish()
		var cid := str(today.get("challenge_id", ""))
		var mine := _rows(uid, cid)
		var used := 0
		for row in mine:
			if bool(row.get("started", false)):
				used += 1
		var same := {}
		for row in mine:
			if str(row.get("idempotency_key", "")) == key:
				same = row
				break
		var owned := false
		var replay := false
		var finalized := false
		var attempt_id := ""
		if not same.is_empty():
			replay = true
			finalized = bool(same.get("finalized", false))
			owned = not bool(same.get("started", false)) and not finalized
			if owned:
				attempt_id = str(same.get("attempt_id", ""))
		elif used >= 3:
			owned = false
		else:
			var pending := {}
			for row in mine:
				if not bool(row.get("started", false)) and not bool(row.get("finalized", false)):
					pending = row
					break
			if not pending.is_empty():
				pending["idempotency_key"] = key
				owned = true
				attempt_id = str(pending.get("attempt_id", ""))
			else:
				attempt_id = "attempt-%d" % attempts.size()
				attempts.append({
					"attempt_id": attempt_id,
					"player_id": uid,
					"challenge_id": cid,
					"idempotency_key": key,
					"started": false,
					"finalized": false,
				})
				owned = true
		var row := today.duplicate(true)
		row["attempt_id"] = attempt_id if owned else null
		row["claimed"] = owned
		row["already_used"] = not owned
		row["idempotent_replay"] = replay
		row["finalized"] = finalized
		row["attempts_used"] = used
		row["attempts_remaining"] = maxi(0, 3 - used)
		return _ok([row])

	func _start(uid: String, attempt_id: String) -> Dictionary:
		var found := {}
		for row in attempts:
			if str(row.get("player_id", "")) == uid and str(row.get("attempt_id", "")) == attempt_id:
				found = row
				break
		if found.is_empty():
			return _err(400, "attempt not found")
		var mine := _rows(uid, str(found.get("challenge_id", "")))
		var used := 0
		for row in mine:
			if bool(row.get("started", false)):
				used += 1
		if bool(found.get("started", false)) or bool(found.get("finalized", false)):
			return _ok([{
				"attempt_id": attempt_id,
				"started": false,
				"already_started": true,
				"attempts_used": used,
				"attempts_remaining": maxi(0, 3 - used),
			}])
		found["started"] = true
		used += 1
		return _ok([{
			"attempt_id": attempt_id,
			"started": true,
			"already_started": false,
			"attempts_used": used,
			"attempts_remaining": maxi(0, 3 - used),
		}])

	func _rows(uid: String, cid: String) -> Array:
		var found: Array = []
		for row in attempts:
			if str(row.get("player_id", "")) == uid and str(row.get("challenge_id", "")) == cid:
				found.append(row)
		return found

	func _ok(data) -> Dictionary:
		return {
			"ok": true,
			"status": 200,
			"data": data,
			"error": "",
			"godot_request_error": 0,
			"godot_http_result": HTTPRequest.RESULT_SUCCESS,
		}

	func _err(status: int, message: String) -> Dictionary:
		return {
			"ok": false,
			"status": status,
			"data": {"message": message, "code": "P0001"},
			"error": message,
			"godot_request_error": 0,
			"godot_http_result": HTTPRequest.RESULT_SUCCESS,
		}

	func _transport(code: int) -> Dictionary:
		return {
			"ok": false,
			"status": 0,
			"data": null,
			"error": "transport",
			"godot_request_error": 0,
			"godot_http_result": code,
		}
