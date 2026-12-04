extends SceneTree

# Fault injection for profile and session durability.
# Uses this process's user:// only. Run it with an isolated APPDATA
# and REEFRUN_SEAL_NETWORK=1 so it cannot touch a real player or Supabase.

const StoreScript := preload("res://scripts/atomic_config_store.gd")
const PROFILE := "user://reefrun.cfg"
const SESSION := "user://supabase_session.cfg"
const PLAYER := "11111111-1111-4111-8111-111111111111"
const SECRET := "refresh-secret-do-not-print"
const ROTATED := "rotated-refresh-secret"

var _failed := 0
var _boot_profile: PackedByteArray
var _boot_session: PackedByteArray


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	_boot_profile = _plant_garbage(PROFILE)
	_boot_session = _plant_garbage(SESSION)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := root.get_node("GameSession")
	var backend := root.get_node("Backend")
	for _i in 8:
		if not backend._busy:
			break
		await process_frame
	_check("boot_leaves_corrupt_profile", _same(PROFILE, _boot_profile) and session._profile_hold and session.save_writes == 0)
	_check("boot_leaves_corrupt_session", _same(SESSION, _boot_session) and backend.anonymous_signup_attempts == 0)
	_check("swim_interval_unchanged", _source_has("res://autoload/game_session.gd", "const SWIM_SAVE_MSEC := 2500"))

	_check("unversioned_profile_loads", _unversioned(session))
	_check("update_keeps_cosmetics", _migration(session))
	_check("corrupt_primary_uses_backup", _corrupt_primary(session))
	_check("missing_primary_uses_backup", _missing_primary(session))
	_check("interrupted_temp_ignored", _torn_temp(session))
	_check("failed_replace_keeps_primary", _failed_replace(session))
	_check("failed_backup_keeps_both", _failed_backup(session))
	_check("disk_failure_keeps_dirty", _disk_failure(session))
	_check("dirty_retries_after_failure", _dirty_retry(session))
	_check("newer_primary_beats_old_backup", _newer_primary(session))
	_check("all_copies_corrupt_are_preserved", _all_corrupt(session))
	_check("hold_blocks_purchase_and_warns_once", _hold_notice(session))
	_check("future_schema_is_not_overwritten", _future_schema(session))
	_check("backup_scratch_is_not_a_profile", _backup_scratch(session))
	_check("three_failed_commits_then_retry", _three_failures(session))
	_check("missing_primary_picks_newest", _newest_candidate(session))
	_check("equal_generation_prefers_backup", _equal_generation(session))
	_check("parked_primary_loses_to_newer_temp", _parked_with_temp(session))
	_check("future_backup_blocks_valid_primary", _future_backup(session))
	_check("overlap_is_rejected", _overlap(session))

	_check("corrupt_session_uses_backup", _session_backup(backend))
	_check("missing_session_keeps_established_id", _missing_session(session, backend))
	_check("rejected_refresh_keeps_account", await _rejected_refresh(session, backend))
	_check("temporary_outage_keeps_credentials", await _temporary_failure(session, backend))
	_check("failure_kinds", _failure_kinds(backend))
	_check("new_install_does_not_invent_progress", _new_install(session, backend))
	_check("signup_blocked_for_established_id", _signup_blocked(session, backend))
	_check("lives_and_pending_survive", _lives_and_pending(session, backend))
	_check("unlimited_offline", _unlimited(session, backend))
	var timing := _measure(session)
	_check("save_measure", bool(timing.get("ok", false)), str(timing.get("line", "")))

	StoreScript.fault = ""
	print("[save-recovery] failed=%d %s" % [_failed, str(timing.get("line", ""))])
	quit(1 if _failed else 0)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_failed += 1
		push_error("[save-recovery] %s %s" % [name, detail])
	print("[save-recovery] %s=%s" % [name, "ok" if ok else "FAIL"])


func _unversioned(session) -> bool:
	_wipe_profile_files()
	var cfg := _legacy(12, PLAYER)
	cfg.save(PROFILE)
	session._load()
	return (
		not session._profile_hold
		and int(session.coins) == 12
		and session.player_id == PLAYER
		and int(session.fish_index) == 2
		and int(session.hat_index) == 1
		and session.owns_fish(2)
		and session.owns_hat(1)
		and session.player_name == "REEF"
		and int(session.best_score) == 40
		and int(session.daily_attempt_used) == 2
		and session.pending_finalize_attempt == "attempt-keep"
	)


func _migration(session) -> bool:
	if not _unversioned(session):
		return false
	var before := int(session.coins)
	session._save()
	session._load()
	session._save()
	session._load()
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) != OK:
		return false
	return (
		int(session.coins) == before
		and session.owns_fish(2)
		and session.owns_hat(1)
		and int(session.hat_index) == 1
		and int(session.fish_index) == 2
		and session.player_id == PLAYER
		and int(session.best_score) == 40
		and int(session.daily_attempt_used) == 2
		and session.pending_finalize_attempt == "attempt-keep"
		and str(session.pending_mission_runs[0].get("id", "")) == "run-keep"
		and int(cfg.get_value("meta", "schema", 0)) == 1
		and str(cfg.get_value("player", "note", "")) == "keep-me"
		and int(cfg.get_value("player", "coins", -1)) == before
	)


func _corrupt_primary(session) -> bool:
	_migration(session)
	var bak := FileAccess.get_file_as_bytes(PROFILE)
	_write_bytes(PROFILE + ".bak", bak)
	_write_bytes(PROFILE, "not a profile".to_utf8_buffer())
	session._load()
	return int(session.coins) == 12 and session.player_id == PLAYER and session._profile_source == "backup"


func _missing_primary(session) -> bool:
	_corrupt_primary(session)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	session._load()
	return int(session.coins) == 12 and not session._profile_hold and session._profile_source == "backup"


func _torn_temp(session) -> bool:
	_unversioned(session)
	session._save()
	_write_bytes(PROFILE + ".tmp", PackedByteArray([1, 2, 3, 4]))
	session._load()
	return int(session.coins) == 12 and session._profile_source == "primary"


func _failed_replace(session) -> bool:
	_unversioned(session)
	session._save()
	var before := FileAccess.get_file_as_bytes(PROFILE)
	session.coins = 19
	StoreScript.fault = "replace"
	session._save()
	StoreScript.fault = ""
	var primary_same := _same(PROFILE, before)
	var dirty := bool(session._save_dirty)
	session._load()
	var recovered: bool = int(session.coins) == 19 and session._profile_source == "temp"
	session._save_dirty = false
	return primary_same and dirty and recovered


func _failed_backup(session) -> bool:
	_unversioned(session)
	session._save()
	var primary := FileAccess.get_file_as_bytes(PROFILE)
	var backup := FileAccess.get_file_as_bytes(PROFILE + ".bak")
	session.coins = 33
	StoreScript.fault = "backup"
	session._save()
	StoreScript.fault = ""
	var kept := _same(PROFILE, primary) and _same(PROFILE + ".bak", backup) and bool(session._save_dirty)
	session.coins = 12
	session._save_dirty = false
	return kept


func _disk_failure(session) -> bool:
	_unversioned(session)
	session._save()
	var primary := FileAccess.get_file_as_bytes(PROFILE)
	session.coins = 44
	StoreScript.fault = "temp"
	session._save()
	StoreScript.fault = ""
	return _same(PROFILE, primary) and bool(session._save_dirty) and int(session.coins) == 44


func _dirty_retry(session) -> bool:
	if not _disk_failure(session):
		return false
	session._save()
	var cfg := ConfigFile.new()
	return (
		not session._save_dirty
		and cfg.load(PROFILE) == OK
		and int(cfg.get_value("player", "coins", -1)) == 44
	)


func _newer_primary(session) -> bool:
	_wipe_profile_files()
	var older := _legacy(4, PLAYER)
	older.set_value("meta", "schema", 1)
	older.set_value("meta", "generation", 1)
	older.save(PROFILE + ".bak")
	var newer := _legacy(10, PLAYER)
	newer.set_value("meta", "schema", 1)
	newer.set_value("meta", "generation", 3)
	newer.save(PROFILE)
	session._load()
	return int(session.coins) == 10 and session._profile_source == "primary"


func _all_corrupt(session) -> bool:
	_wipe_profile_files()
	var primary := _plant_garbage(PROFILE)
	var backup := _plant_garbage(PROFILE + ".bak")
	var temp := _plant_garbage(PROFILE + ".tmp")
	session._load()
	session._save()
	return (
		session._profile_hold
		and session._profile_hold_reason == "unrecoverable"
		and _same(PROFILE, primary)
		and _same(PROFILE + ".bak", backup)
		and _same(PROFILE + ".tmp", temp)
	)


func _future_schema(session) -> bool:
	_wipe_profile_files()
	var cfg := _legacy(40, PLAYER)
	cfg.set_value("meta", "schema", 99)
	cfg.set_value("meta", "generation", 2)
	cfg.save(PROFILE)
	var before := FileAccess.get_file_as_bytes(PROFILE)
	session.coins = 3
	session._load()
	var held: bool = session._profile_hold and session._profile_hold_reason == "unsupported_version" and int(session.coins) == 3
	session._profile_hold = false
	session._save()
	session._profile_hold = true
	return held and _same(PROFILE, before)


func _overlap(session) -> bool:
	_unversioned(session)
	session._save()
	var store = session._profile_files()
	StoreScript.fault = "reenter"
	session.coins = 12
	session._save()
	StoreScript.fault = ""
	return store.last_nested_error == ERR_BUSY and not session._save_dirty


func _session_backup(backend) -> bool:
	_wipe_session_files()
	var cfg := _session_cfg(PLAYER, SECRET)
	cfg.save(SESSION + ".bak")
	_write_bytes(SESSION, "torn-session".to_utf8_buffer())
	var auth = backend.auth
	var restored: bool = auth.load_session()
	return restored and auth.user_id == PLAYER and auth.refresh_token == SECRET and auth.session_source == "backup"


func _missing_session(session, backend) -> bool:
	if not _lives_and_pending(session, backend):
		return false
	_wipe_session_files()
	backend.auth.user_id = ""
	backend.auth.access_token = ""
	backend.auth.refresh_token = ""
	backend.auth.refresh_rejected = false
	backend.auth.session_unrecoverable = false
	backend.auth.identity_held = false
	var attempts := int(session.daily_attempt_used)
	var pending: String = str(session.pending_finalize_attempt)
	var ident: String = str(session.player_id)
	var restored: bool = backend.auth.load_session()
	return (
		not restored
		and not backend._may_sign_up_anonymous()
		and session.player_id == ident
		and int(session.daily_attempt_used) == attempts
		and session.pending_finalize_attempt == pending
		and backend.anonymous_signup_attempts == 0
	)


func _rejected_refresh(session, backend) -> bool:
	if not _session_backup(backend):
		return false
	_lives_and_pending(session, backend)
	var attempts := int(session.daily_attempt_used)
	var pending := str(session.pending_finalize_attempt)
	var ident := str(session.player_id)
	var before := int(backend.anonymous_signup_attempts)
	backend.auth.refresh_rejected = false
	backend._client = _FakeNet.new("reject")
	var refreshed: bool = await backend._refresh_session()
	return (
		not refreshed
		and backend.auth.refresh_rejected
		and backend.auth.refresh_token == SECRET
		and not backend._may_sign_up_anonymous()
		and int(backend.anonymous_signup_attempts) == before
		and session.player_id == ident
		and int(session.daily_attempt_used) == attempts
		and session.pending_finalize_attempt == pending
	)


func _temporary_failure(session, backend) -> bool:
	backend.auth.refresh_rejected = false
	backend.auth.access_token = "aaa.bbb.ccc"
	backend.auth.expires_at = 1
	backend.auth.refresh_token = SECRET
	backend.auth.user_id = PLAYER
	var attempts := int(session.daily_attempt_used)
	backend._client = _FakeNet.new("timeout")
	var first: bool = await backend._refresh_session()
	backend._client = _FakeNet.new("outage")
	var second: bool = await backend._refresh_session()
	return (
		not first
		and not second
		and not backend.auth.refresh_rejected
		and backend.auth.refresh_token == SECRET
		and not backend._may_sign_up_anonymous()
		and int(session.daily_attempt_used) == attempts
	)


func _failure_kinds(backend) -> bool:
	var timeout := int(HTTPRequest.RESULT_TIMEOUT)
	return (
		backend._refresh_failure_kind({"status": 0, "godot_http_result": timeout}) == "temporary"
		and backend._refresh_failure_kind({"status": 503, "godot_http_result": int(HTTPRequest.RESULT_SUCCESS)}) == "temporary"
		and backend._refresh_failure_kind({"status": 400, "data": {"error": "invalid_grant"}}) == "rejected"
		and backend._refresh_failure_kind({"status": 401, "data": {"code": "invalid_grant"}}) == "rejected"
	)


func _new_install(session, backend) -> bool:
	_wipe_profile_files()
	_wipe_session_files()
	session.player_id = ""
	session.coins = 999
	session._load()
	var quiet: bool = not FileAccess.file_exists(PROFILE) and not session._profile_hold and int(session.coins) == 999
	backend.auth.user_id = ""
	backend.auth.access_token = ""
	backend.auth.refresh_token = ""
	backend.auth.refresh_rejected = false
	backend.auth.session_unrecoverable = false
	backend.auth.identity_held = false
	var open := bool(backend._may_sign_up_anonymous())
	var before := int(backend.anonymous_signup_attempts)
	return quiet and open and int(backend.anonymous_signup_attempts) == before


func _signup_blocked(session, backend) -> bool:
	_wipe_profile_files()
	var cfg := _legacy(5, PLAYER)
	cfg.save(PROFILE)
	session._load()
	_wipe_session_files()
	backend.auth.user_id = ""
	backend.auth.access_token = ""
	backend.auth.refresh_token = ""
	backend.auth.refresh_rejected = false
	backend.auth.session_unrecoverable = false
	backend.auth.identity_held = false
	var before := int(backend.anonymous_signup_attempts)
	var allowed: bool = backend._may_sign_up_anonymous()
	return (
		not allowed
		and session.has_established_supabase_id()
		and session.player_id == PLAYER
		and int(session.coins) == 5
		and int(backend.anonymous_signup_attempts) == before
	)


func _lives_and_pending(session, backend) -> bool:
	_wipe_profile_files()
	var cfg := _legacy(8, PLAYER)
	cfg.save(PROFILE)
	session._load()
	backend.auth.user_id = PLAYER
	var replaced: bool = session.adopt_supabase_id("22222222-2222-4222-8222-222222222222")
	return (
		not replaced
		and session.player_id == PLAYER
		and int(session.daily_attempt_used) == 2
		and session.daily_attempt_challenge == "challenge-keep"
		and session.pending_finalize_attempt == "attempt-keep"
		and int(session.pending_finalize_score) == 15
		and str(session.pending_mission_runs[0].get("id", "")) == "run-keep"
	)


func _unlimited(session, backend) -> bool:
	if not _signup_blocked(session, backend):
		return false
	var ident: String = str(session.player_id)
	var coins := int(session.coins)
	var attempts := int(session.daily_attempt_used)
	session.start_match(session.MODE_UNLIMITED)
	return (
		session.match_mode == session.MODE_UNLIMITED
		and int(session.course_seed) != 0
		and session.player_id == ident
		and int(session.coins) == coins
		and int(session.daily_attempt_used) == attempts
		and not backend.has_session()
	)


func _measure(session) -> Dictionary:
	_unversioned(session)
	session._save()
	var samples: Array[int] = []
	for _i in 30:
		session.coins += 0
		var t0 := Time.get_ticks_usec()
		session._save()
		samples.append(Time.get_ticks_usec() - t0)
	samples.sort()
	var median: int = samples[samples.size() / 2]
	var line := "min=%d median=%d max=%d usec n=%d" % [samples[0], median, samples[samples.size() - 1], samples.size()]
	print("[save-recovery] timing %s" % line)
	return {"ok": samples[samples.size() - 1] < 100000, "line": line}


func _hold_notice(session) -> bool:
	var coins := int(session.coins)
	var bought: bool = session.buy_fish(1)
	var hat: bool = session.buy_hat(1)
	var first: String = session.claim_profile_hold_notice()
	var second: String = session.claim_profile_hold_notice()
	session._profile_hold_notice_shown = false
	session._profile_hold = false
	var quiet: String = session.claim_profile_hold_notice()
	session._profile_hold = true
	return (
		not bought
		and not hat
		and int(session.coins) == coins
		and first == "SAVE NOT READ"
		and second == ""
		and quiet == ""
	)


func _versioned(coins: int, generation: int, schema: int = 1) -> ConfigFile:
	var cfg := _legacy(coins, PLAYER)
	cfg.set_value("meta", "schema", schema)
	cfg.set_value("meta", "generation", generation)
	return cfg


func _backup_scratch(session) -> bool:
	_unversioned(session)
	session._save()
	_write_bytes(PROFILE + ".bak.tmp", PackedByteArray([9, 9, 9]))
	session._load()
	var loaded: bool = int(session.coins) == 12 and session._profile_source == "primary"
	session._save()
	var bak := ConfigFile.new()
	return (
		loaded
		and bak.load(PROFILE + ".bak") == OK
		and int(bak.get_value("player", "coins", -1)) == 12
		and not FileAccess.file_exists(PROFILE + ".bak.tmp")
	)


func _three_failures(session) -> bool:
	_unversioned(session)
	session._save()
	var primary := FileAccess.get_file_as_bytes(PROFILE)
	var backup := FileAccess.get_file_as_bytes(PROFILE + ".bak")
	session.coins = 50
	for _i in 3:
		StoreScript.fault = "temp"
		session._save()
		StoreScript.fault = ""
	var kept: bool = _same(PROFILE, primary) and _same(PROFILE + ".bak", backup) and bool(session._save_dirty)
	session._save()
	var cfg := ConfigFile.new()
	return kept and cfg.load(PROFILE) == OK and int(cfg.get_value("player", "coins", -1)) == 50 and not session._save_dirty


func _newest_candidate(session) -> bool:
	_wipe_profile_files()
	_versioned(5, 2).save(PROFILE + ".bak")
	_versioned(9, 4).save(PROFILE + ".holding")
	_versioned(7, 3).save(PROFILE + ".tmp")
	session._load()
	return int(session.coins) == 9 and session._profile_source == "holding" and not session._profile_hold


func _equal_generation(session) -> bool:
	_wipe_profile_files()
	_versioned(5, 4).save(PROFILE + ".bak")
	_versioned(9, 4).save(PROFILE + ".holding")
	_versioned(7, 4).save(PROFILE + ".tmp")
	session._load()
	return int(session.coins) == 5 and session._profile_source == "backup"


func _parked_with_temp(session) -> bool:
	_wipe_profile_files()
	_versioned(4, 1).save(PROFILE + ".holding")
	_versioned(11, 2).save(PROFILE + ".tmp")
	session._load()
	return int(session.coins) == 11 and session._profile_source == "temp"


func _future_backup(session) -> bool:
	_wipe_profile_files()
	_versioned(8, 1).save(PROFILE)
	_versioned(8, 1, 99).save(PROFILE + ".bak")
	var primary := FileAccess.get_file_as_bytes(PROFILE)
	var backup := FileAccess.get_file_as_bytes(PROFILE + ".bak")
	session.coins = 1
	session._load()
	var held: bool = session._profile_hold and session._profile_hold_reason == "unsupported_version" and int(session.coins) == 1
	session._profile_hold = false
	session._save()
	session._profile_hold = true
	return held and _same(PROFILE, primary) and _same(PROFILE + ".bak", backup)


func _legacy(coins: int, player_id: String) -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "fish", 2)
	cfg.set_value("player", "owned_fish", PackedInt32Array([2]))
	cfg.set_value("player", "name", "REEF")
	cfg.set_value("player", "player_id", player_id)
	cfg.set_value("player", "coins", coins)
	cfg.set_value("player", "hat", 1)
	cfg.set_value("player", "owned_hats", PackedInt32Array([1]))
	cfg.set_value("player", "note", "keep-me")
	cfg.set_value("stats", "best_score", 40)
	cfg.set_value("stats", "best_rank", 3)
	cfg.set_value("stats", "games", 4)
	cfg.set_value("pending", "attempt_id", "attempt-keep")
	cfg.set_value("pending", "score", 15)
	cfg.set_value("pending", "name", "REEF")
	cfg.set_value("pending", "finalizes", "[{\"attempt_id\":\"attempt-keep\",\"score\":15,\"name\":\"REEF\"}]")
	cfg.set_value("pending", "daily_challenge", "challenge-keep")
	cfg.set_value("pending", "daily_used", 2)
	cfg.set_value("pending", "daily_resets", 1_900_000_000)
	cfg.set_value("missions", "pending", "[{\"id\":\"run-keep\",\"pipes\":3,\"seconds\":9,\"coins\":1}]")
	cfg.set_value("missions", "applied", 0)
	return cfg


func _session_cfg(player_id: String, refresh: String) -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.set_value("session", "access_token", "aaa.bbb.ccc")
	cfg.set_value("session", "refresh_token", refresh)
	cfg.set_value("session", "user_id", player_id)
	cfg.set_value("session", "expires_at", 1)
	return cfg


func _plant_garbage(path: String) -> PackedByteArray:
	var bytes := "<<<torn>>>".to_utf8_buffer()
	_write_bytes(path, bytes)
	_write_bytes(path + ".bak", bytes)
	_write_bytes(path + ".tmp", bytes)
	return bytes


func _wipe_profile_files() -> void:
	for suffix in ["", ".bak", ".tmp", ".holding", ".damaged"]:
		var path: String = PROFILE + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _wipe_session_files() -> void:
	for suffix in ["", ".bak", ".tmp", ".holding", ".damaged"]:
		var path: String = SESSION + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	var handle := FileAccess.open(path, FileAccess.WRITE)
	if handle == null:
		return
	handle.store_buffer(bytes)
	handle.flush()
	handle.close()


func _same(path: String, bytes: PackedByteArray) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return FileAccess.get_file_as_bytes(path) == bytes


func _source_has(path: String, text: String) -> bool:
	return FileAccess.get_file_as_string(path).find(text) >= 0


class _FakeNet:
	var mode := ""

	func _init(next: String) -> void:
		mode = next

	func cancel() -> void:
		pass

	func is_ready() -> bool:
		return true

	func auth_headers(_access_token: String = "") -> PackedStringArray:
		return PackedStringArray()

	func request_json(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return await request_json_independent(method, url, headers, body)

	func request_json_independent(_method: String, _url: String, _headers: PackedStringArray, _body: String = "") -> Dictionary:
		await Engine.get_main_loop().process_frame
		if mode == "reject":
			return {
				"ok": false,
				"status": 400,
				"data": {"error": "invalid_grant", "error_description": "refresh rejected"},
				"error": "http_400",
				"godot_http_result": int(HTTPRequest.RESULT_SUCCESS),
			}
		if mode == "outage":
			return {
				"ok": false,
				"status": 503,
				"data": {"message": "unavailable"},
				"error": "http_503",
				"godot_http_result": int(HTTPRequest.RESULT_SUCCESS),
			}
		return {
			"ok": false,
			"status": 0,
			"data": null,
			"error": "timeout",
			"godot_http_result": int(HTTPRequest.RESULT_TIMEOUT),
		}
