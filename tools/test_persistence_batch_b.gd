extends SceneTree

# Coin, death-result, and rewarded-coin durability.
# Isolated app data and a sealed network. No live Supabase call.

const StoreScript := preload("res://scripts/atomic_config_store.gd")
const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const PROFILE := "user://reefrun.cfg"
const PLAYER := "11111111-1111-4111-8111-111111111111"
const ATTEMPT := "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
const DAY := "2026-10-12"

var _failed := 0


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := root.get_node("GameSession")
	var backend := root.get_node("Backend")
	for _i in 6:
		await process_frame
	_prepare(session)
	_check("interval_stays_2_5s", session.SWIM_SAVE_MSEC == 2500 and session.swim_save_msec == 2500)
	_check("coins_batch_between_saves", await _coins_between_saves(session))
	_check("periodic_swim_flush", await _periodic_flush(session))
	_check("clean_profile_does_not_write", await _clean_skips_write(session))
	_check("failed_flush_then_retry", await _failed_then_retry(session))
	_check("termination_window", _termination_window(session))
	_check("pause_and_background_flush", _pause_and_background(session))
	_check("cosmetics_survive_reload", _cosmetics(session))
	var death: Dictionary = await _death_before_tumble(session, backend)
	_check("death_before_tumble", bool(death.get("ok", false)), str(death.get("detail", "")))
	_check("death_duplicate_and_retry", _death_duplicates(session))
	_check("death_offline_and_midnight", await _death_offline_midnight(session, backend))
	_check("mission_credit_once", _mission_once(session))
	_check("reward_saved_then_reload", _reward_saved(session))
	_check("reward_duplicate_callback", _reward_duplicate(session))
	_check("reward_failed_then_retry", _reward_retry(session))
	_check("reward_hold_keeps_base", _reward_hold(session))
	StoreScript.fault = ""
	print("[persist-b] failed=%d death_flush_usec=%d" % [_failed, int(death.get("usec", 0))])
	quit(1 if _failed else 0)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_failed += 1
		push_error("[persist-b] %s %s" % [name, detail])
	print("[persist-b] %s=%s %s" % [name, "ok" if ok else "FAIL", detail])


func _prepare(session) -> void:
	session._profile_hold = false
	session.player_id = PLAYER
	session.player_name = "REEF"
	session.coins = 40
	session.best_score = 10
	session.owned_fish = PackedInt32Array([0, 2, 5])
	session.owned_hats = PackedInt32Array([1, 4])
	session.hat_index = 1
	session.fish_index = 2
	session.practice_daily = false
	session.match_mode = session.MODE_UNLIMITED
	session.active_challenge = {}
	session.pending_finalizes = []
	session.pending_finalize_attempt = ""
	session._result_signature = ""
	session._result_upload_started = false
	session._pinned_challenge_date = ""
	session._pinned_challenge_id = ""
	session._pinned_player_id = ""
	session._reward_grants = {}
	session._save_dirty = true
	session._save()
	session.set_swim_save_hold(false)


func _coins_between_saves(session) -> bool:
	var before_writes := int(session.save_writes)
	var before := _disk_coins()
	session.set_swim_save_hold(true)
	for _i in 5:
		session.add_coins(1)
	var during := int(session.save_writes) - before_writes
	var memory := int(session.coins)
	session.flush_pending_save()
	session.set_swim_save_hold(false)
	return during == 0 and memory == before + 5 and _disk_coins() == before + 5 and int(session.save_writes) == before_writes + 1


func _periodic_flush(session) -> bool:
	session.coins = _disk_coins()
	session.set_swim_save_hold(true)
	session.add_coins(2)
	session.add_coins(2)
	var dirty_before: bool = session._save_dirty
	var writes := int(session.save_writes)
	session._swim_flush_msec = Time.get_ticks_msec() - session.SWIM_SAVE_MSEC - 1
	for _i in 4:
		await process_frame
		if int(session.save_writes) > writes:
			break
	var flushed := int(session.save_writes) > writes and _disk_coins() == int(session.coins)
	session.set_swim_save_hold(false)
	return dirty_before and flushed and session.swim_save_msec == 2500


func _clean_skips_write(session) -> bool:
	session.set_swim_save_hold(false)
	session.flush_pending_save()
	var writes := int(session.save_writes)
	session.set_swim_save_hold(true)
	session._swim_flush_msec = Time.get_ticks_msec() - session.SWIM_SAVE_MSEC - 1
	for _i in 3:
		await process_frame
	var quiet: bool = int(session.save_writes) == writes and not session._save_dirty
	session.set_swim_save_hold(false)
	return quiet


func _failed_then_retry(session) -> bool:
	session.set_swim_save_hold(true)
	var disk_before := _disk_coins()
	session.add_coins(4)
	var memory := int(session.coins)
	StoreScript.fault = "busy"
	session._swim_flush_msec = Time.get_ticks_msec() - session.SWIM_SAVE_MSEC - 1
	for _i in 3:
		await process_frame
	var held: bool = session._save_dirty and _disk_coins() == disk_before and int(session.coins) == memory
	StoreScript.fault = ""
	session._swim_flush_msec = Time.get_ticks_msec() - session.SWIM_SAVE_MSEC - 1
	for _i in 4:
		await process_frame
		if not session._save_dirty:
			break
	var recovered: bool = not session._save_dirty and _disk_coins() == memory
	session.set_swim_save_hold(false)
	return held and recovered


func _termination_window(session) -> bool:
	session.set_swim_save_hold(true)
	var disk_before := _disk_coins()
	session.add_coins(6)
	var unsaved := _disk_coins() == disk_before and int(session.coins) == disk_before + 6
	session.flush_pending_save()
	var saved := _disk_coins() == disk_before + 6
	session.coins = 0
	session._load()
	var reloaded: bool = int(session.coins) == disk_before + 6 and session.player_id == PLAYER
	session.set_swim_save_hold(false)
	return unsaved and saved and reloaded


func _pause_and_background(session) -> bool:
	session.set_swim_save_hold(true)
	session.add_coins(1)
	session._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var paused: bool = _disk_coins() == int(session.coins) and not session._save_dirty
	session.add_coins(1)
	session._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var background: bool = _disk_coins() == int(session.coins) and not session._save_dirty
	session.set_swim_save_hold(false)
	return paused and background


func _cosmetics(session) -> bool:
	session.owned_fish = PackedInt32Array([0, 2, 5, 9])
	session.owned_hats = PackedInt32Array([1, 4, 8])
	session.hat_index = 4
	session._save_dirty = true
	session._save()
	var coins := int(session.coins)
	session.owned_fish = PackedInt32Array()
	session.owned_hats = PackedInt32Array()
	session.coins = 0
	session._load()
	return (
		int(session.coins) == coins
		and session.owns_fish(9)
		and session.owns_hat(8)
		and int(session.hat_index) == 4
		and session.player_id == PLAYER
	)


func _death_before_tumble(session, backend) -> Dictionary:
	_arm_daily(session, ATTEMPT, DAY)
	session.coins = 50
	session.best_score = 10
	session._save()
	var game: Node = load("res://scenes/game/game.tscn").instantiate()
	root.add_child(game)
	var player: Node = null
	for _i in 40:
		await process_frame
		player = game.get("player")
		if player != null:
			break
	if player == null:
		return {"ok": false, "detail": "no_player", "usec": 0}
	game.score = 28
	session.add_coins(3)
	var writes := int(session.save_writes)
	player.kill()
	var next_day := DailyChallengeScript.eastern_midnight_unix(2026, 10, 13) + 60
	backend.note_server_unix(next_day)
	session.active_challenge["challenge_date"] = "2026-10-13"
	for _i in 4:
		await process_frame
		if int(session.save_writes) > writes:
			break
	var row := _finalize_row(ATTEMPT)
	var tumble := bool(game.get("_death_tumble"))
	var ghost_waiting := bool(game.get("_ghost_write_pending"))
	var usec := int(game.get("_death_flush_usec"))
	game._on_player_died()
	var still_one := _count_attempt(ATTEMPT) == 1 and int(session.best_score) == 28
	var ok: bool = (
		tumble
		and not ghost_waiting
		and usec > 0
		and int(session.save_writes) > writes
		and int(row.get("score", -1)) == 28
		and str(row.get("challenge_date", "")) == DAY
		and str(row.get("player_id", "")) == PLAYER
		and _disk_coins() == 53
		and still_one
		and not session._save_dirty
	)
	game.queue_free()
	for _i in 3:
		await process_frame
	return {"ok": ok, "detail": "usec=%d tumble=%s date=%s" % [usec, tumble, str(row.get("challenge_date", ""))], "usec": usec}


func _death_duplicates(session) -> bool:
	var attempt := "cccccccc-cccc-4ccc-8ccc-ccccccccccc3"
	_arm_daily(session, attempt, DAY)
	session.best_score = 4
	session.coins = _disk_coins()
	StoreScript.fault = "busy"
	session.pin_result_identity()
	session.record_run(19, 3, 2, false)
	var failed: bool = session._save_dirty and _finalize_row(attempt).is_empty()
	StoreScript.fault = ""
	session.record_run(19, 3, 2, false)
	session.record_run(19, 3, 2, false)
	var row := _finalize_row(attempt)
	var once: bool = int(row.get("score", -1)) == 19 and _count_attempt(attempt) == 1 and int(session.best_score) == 19 and not session._save_dirty
	session.record_run(19, 3, 2, true)
	var retry := _count_attempt(attempt) == 1 and str(_finalize_row(attempt).get("challenge_date", "")) == DAY
	return failed and once and retry


func _death_offline_midnight(session, backend) -> bool:
	var attempt := "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"
	_arm_daily(session, attempt, DAY)
	session.pin_result_identity()
	session.active_challenge["challenge_date"] = "2026-10-13"
	backend.note_server_unix(DailyChallengeScript.eastern_midnight_unix(2026, 10, 13) + 90)
	session.record_run(21, 2, 1, false)
	var row := _finalize_row(attempt)
	var offline := str(row.get("challenge_date", "")) == DAY and str(row.get("player_id", "")) == PLAYER and int(row.get("score", -1)) == 21
	session.record_run(21, 2, 1, true)
	await process_frame
	var kept: bool = _count_attempt(attempt) == 1 and session.has_pending_finalize()
	return offline and kept


func _mission_once(session) -> bool:
	session.match_mode = session.MODE_UNLIMITED
	session.practice_daily = false
	session.active_challenge = {}
	session.pending_mission_runs = []
	var run := "batch-b-run-01"
	session.remember_mission_run(run, 10, 20, 1, {}, false)
	session.remember_mission_run(run, 10, 20, 1, {}, false)
	return session.pending_mission_runs.size() == 1 and str(session.pending_mission_runs[0].get("id", "")) == run


func _reward_saved(session) -> bool:
	session._profile_hold = false
	session._reward_grants = {}
	session.match_mode = session.MODE_UNLIMITED
	session.games_played = 7
	var base := 80
	session.coins = base
	session._save()
	var saved: bool = session.grant_reward_coins(9, session.reward_grant_key())
	var disk := _disk_coins()
	session.coins = 0
	session._load()
	return saved and disk == base + 9 and int(session.coins) == base + 9


func _reward_duplicate(session) -> bool:
	session._profile_hold = false
	session._reward_grants = {}
	session.games_played = 8
	var base := int(session.coins)
	var key: String = session.reward_grant_key()
	var first: bool = session.grant_reward_coins(5, key)
	var writes := int(session.save_writes)
	var second: bool = session.grant_reward_coins(5, key)
	return first and second and int(session.coins) == base + 5 and _disk_coins() == base + 5 and int(session.save_writes) == writes


func _reward_retry(session) -> bool:
	session._profile_hold = false
	session._reward_grants = {}
	session.games_played = 9
	var base := int(session.coins)
	var key := "reward-retry-key"
	StoreScript.fault = "busy"
	var failed: bool = session.grant_reward_coins(6, key)
	var pending: bool = not failed and session._save_dirty and int(session.coins) == base + 6 and _disk_coins() == base
	StoreScript.fault = ""
	var saved: bool = session.grant_reward_coins(6, key)
	StoreScript.fault = ""
	return pending and saved and int(session.coins) == base + 6 and _disk_coins() == base + 6


func _reward_hold(session) -> bool:
	var base := int(session.coins)
	session._save()
	session._profile_hold = true
	var granted: bool = session.grant_reward_coins(11, "reward-hold-key")
	var held := not granted and int(session.coins) == base and _disk_coins() == base
	session._profile_hold = false
	return held


func _arm_daily(session, attempt: String, day: String) -> void:
	session.practice_daily = false
	session.match_mode = session.MODE_DAILY
	session.active_challenge = {
		"attempt_id": attempt,
		"challenge_id": "daily:%s" % day,
		"challenge_date": day,
		"course_seed": 827361,
		"server_confirmed": true,
	}
	session.course_seed = 827361
	session.player_id = PLAYER
	session._result_signature = ""
	session._result_upload_started = false
	session._pinned_challenge_date = ""
	session._pinned_challenge_id = ""
	session._pinned_player_id = ""
	session.pending_finalizes = []
	session.pending_finalize_attempt = ""


func _disk_coins() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) != OK:
		return -1
	return int(cfg.get_value("player", "coins", -1))


func _finalize_row(attempt: String) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) != OK:
		return {}
	var parsed: Variant = JSON.parse_string(str(cfg.get_value("pending", "finalizes", "[]")))
	if typeof(parsed) != TYPE_ARRAY:
		return {}
	for row in parsed:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("attempt_id", "")) == attempt:
			return row
	return {}


func _count_attempt(attempt: String) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) != OK:
		return -1
	var parsed: Variant = JSON.parse_string(str(cfg.get_value("pending", "finalizes", "[]")))
	if typeof(parsed) != TYPE_ARRAY:
		return 0
	var count := 0
	for row in parsed:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("attempt_id", "")) == attempt:
			count += 1
	return count
