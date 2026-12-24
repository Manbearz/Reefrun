extends "res://tools/test_daily_events.gd"

# Diagnostic layout 7 Daily uses the real Daily swim and writes nothing permanent.
# Godot --headless --path . --script res://tools/test_diagnostic_daily.gd

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	await process_frame
	Engine.max_physics_steps_per_frame = 1
	var session := root.get_node("GameSession")
	var backend := root.get_node("Backend")
	var saved := {
		"mode": str(session.match_mode),
		"seed": int(session.course_seed),
		"practice": bool(session.practice_daily),
		"diagnostic": bool(session.diagnostic_daily),
		"coins": int(session.coins),
		"attempts": int(session.daily_attempt_used),
		"best": int(session.best_score),
		"daily_best": int(session.best_score_daily),
		"missions": session.pending_mission_runs.duplicate(true),
		"ghosts": session.pending_ghost_uploads.duplicate(true),
		"challenge": session.active_challenge.duplicate(true),
	}
	EventLab.disarm()
	_check("diagnostic_daily_allowed_in_editor", session.diagnostic_daily_allowed())
	_check("production_layout_stays_5", DailyChallenge.current_layout_version() == 5 and FileAccess.get_file_as_string("res://scripts/deep_dive/dive_course.gd").contains("LAYOUT_VERSION := 5"))
	var live := DailyChallenge.from_server([{
		"challenge_id": DailyChallenge.layout_challenge_id("2026-12-23", RR.COURSE_VERSION, RR.PHYSICS_VERSION, 5),
		"challenge_date": "2026-12-23",
		"course_seed": DailyChallenge.derive_seed("2026-12-23"),
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
	}])
	_check("ranked_daily_still_claims_layout5", DailyChallenge.claim_layout_version(live) == 5)
	_check("started", session.begin_diagnostic_daily())
	var challenge: Dictionary = session.current_challenge()
	_check("uses_daily_mode", session.match_mode == session.MODE_DAILY and session.diagnostic_daily_active() and not session.practice_daily)
	_check("local_layout7_id", str(challenge.get("challenge_id", "")).ends_with(":lv7") and int(challenge.get("dive_layout_version", 0)) == 7 and not bool(challenge.get("server_confirmed", true)), str(challenge))
	_check("cannot_submit_or_upload", not DailyChallenge.may_submit(challenge))
	var wallet := int(session.coins)
	var attempts := int(session.daily_attempt_used)
	var best := int(session.best_score_daily)
	var missions: int = session.pending_mission_runs.size()
	var game = await _boot()
	_check("events_stay_on_daily_path", game._events != null and int(game._events.rotation_layout) == DailyChallenge.WIDE_LAYOUT_VERSION and int(game._daily_events_layout()) == 7, "layout=%s daily=%s" % [game._events.rotation_layout if game._events else "none", game._daily_events_layout()])
	game._run_coins = 2
	game._grant_event_coin()
	_check("wallet_ignores_diagnostic_coins", int(session.coins) == wallet and int(game._run_coins) == 3, "wallet=%s run=%s" % [session.coins, game._run_coins])
	var seen := ""
	var guard := 0
	game.set_physics_process(true)
	while guard < 60 * 70 and seen == "":
		guard += 1
		if game.player == null or not game.player.alive:
			break
		_drive(game)
		await physics_frame
		if game._events != null:
			seen = _kind_for_state(int(game._events.state))
	_check("first_daily_event_starts", seen != "" and game.player != null and game.player.alive, "event=%s alive=%s ticks=%d score=%s" % [seen, game.player.alive if game.player else false, guard, game.score])
	game._save_ghost_run()
	_check("ghost_upload_blocked", not backend.may_upload_ghost(_ghost_probe(challenge)))
	if game.player != null and game.player.alive:
		game.player.kill()
	var until := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < until and int(game._run_coins) != 0:
		await process_frame
	_check("death_awards_no_coins", int(session.coins) == wallet, "wallet=%s run=%s" % [session.coins, game._run_coins])
	_check("attempts_and_scores_stay", int(session.daily_attempt_used) == attempts and int(session.best_score_daily) == best and session.pending_mission_runs.size() == missions, "attempts=%s best=%s missions=%s" % [session.daily_attempt_used, session.best_score_daily, session.pending_mission_runs.size()])
	game.queue_free()
	await process_frame
	session.end_diagnostic_daily()
	_check("diagnostic_clears", not session.diagnostic_daily and session.match_mode != session.MODE_DAILY)
	session.match_mode = str(saved["mode"])
	session.course_seed = int(saved["seed"])
	session.practice_daily = bool(saved["practice"])
	session.diagnostic_daily = bool(saved["diagnostic"])
	session.coins = int(saved["coins"])
	session.daily_attempt_used = int(saved["attempts"])
	session.best_score = int(saved["best"])
	session.best_score_daily = int(saved["daily_best"])
	session.pending_mission_runs = saved["missions"]
	session.pending_ghost_uploads = saved["ghosts"]
	session.active_challenge = saved["challenge"]
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_unchanged", project.contains("common/physics_ticks_per_second=60") and project.contains("common/physics_interpolation=true"))
	print("[diagnostic-daily] failed=%d" % _failed)
	print("[diagnostic-daily] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _ghost_probe(challenge: Dictionary):
	var run = load("res://scripts/ghost_run.gd").new()
	run.challenge_id = str(challenge.get("challenge_id", ""))
	run.course_seed = int(challenge.get("course_seed", 0))
	return run


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[diagnostic-daily] PASS %s" % name)
		return
	_failed += 1
	print("[diagnostic-daily] FAIL %s %s" % [name, detail])
