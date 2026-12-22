extends SceneTree

const Missions := preload("res://scripts/daily_missions.gd")


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _check(_test_rotation_mix(), "rotation mix") and ok
	ok = _check(_test_rotation_no_duplicates(), "rotation uniqueness") and ok
	ok = _check(_test_rotation_recent(), "rotation recent") and ok
	ok = _check(_test_board_survives_run_start(), "board survives run") and ok
	ok = _check(await _test_lobby_modes(), "lobby modes") and ok
	ok = _check(await _test_retry_shows_board(), "retry board") and ok
	print("[challenge-menu] ok=%s" % ok)
	quit(0 if ok else 1)


func _check(passed: bool, label: String) -> bool:
	print("[challenge-menu] %s %s" % [label, "ok" if passed else "FAIL"])
	return passed


func _test_rotation_mix() -> bool:
	var old_hits := 0
	var new_hits := 0
	var seen_new := {}
	for day in range(1, 121):
		var month := 1 + int((day - 1) / 28)
		var dom := ((day - 1) % 28) + 1
		var key := "2027-%02d-%02d" % [month, dom]
		var picked: Dictionary = Missions.preview_rotation(key, [])
		for tier in ["easy", "medium", "hard"]:
			var mission_id := int(picked.get(tier, 0))
			if mission_id <= 0 or Missions.mission_by_id(mission_id).is_empty():
				return false
			if not bool(Missions.mission_by_id(mission_id).get("enabled", false)):
				return false
			if mission_id >= 91:
				new_hits += 1
				seen_new[mission_id] = true
			else:
				old_hits += 1
	# Both pools must appear, and new event missions must get a real share.
	if old_hits < 80 or new_hits < 40:
		push_error("[challenge-menu] mix old=%d new=%d" % [old_hits, new_hits])
		return false
	if seen_new.size() < 12:
		push_error("[challenge-menu] too few distinct new missions=%d" % seen_new.size())
		return false
	return true


func _test_rotation_no_duplicates() -> bool:
	for day in range(1, 60):
		var key := "2026-11-%02d" % (((day - 1) % 28) + 1)
		var recent: Array = []
		if day > 1:
			var prev: Dictionary = Missions.preview_rotation("2026-11-%02d" % (((day - 2) % 28) + 1), [])
			recent = [int(prev.easy), int(prev.medium), int(prev.hard)]
		var picked: Dictionary = Missions.preview_rotation(key, recent)
		var ids := [int(picked.easy), int(picked.medium), int(picked.hard)]
		var families := [str(picked.easy_family), str(picked.medium_family), str(picked.hard_family)]
		if ids[0] == ids[1] or ids[1] == ids[2] or ids[0] == ids[2]:
			return false
		if families[0] == families[1] or families[1] == families[2] or families[0] == families[2]:
			return false
		if families[0] == "" or families[1] == "" or families[2] == "":
			return false
	return true


func _test_rotation_recent() -> bool:
	var easy_ids: Array = []
	for mission in Missions.catalog():
		if str(mission.get("tier", "")) == "easy" and bool(mission.get("enabled", false)):
			easy_ids.append(int(mission.get("id", 0)))
	if easy_ids.size() < 10:
		return false
	var keep := int(easy_ids[easy_ids.size() - 1])
	var recent: Array = []
	for mission_id in easy_ids:
		if mission_id != keep:
			recent.append(mission_id)
	var picked: Dictionary = Missions.preview_rotation("2026-12-21", recent)
	if int(picked.get("easy", 0)) != keep:
		return false
	# A brand-new event challenge must be selectable when it is the only fresh easy.
	if keep < 91:
		for mission_id in easy_ids:
			if mission_id >= 91:
				keep = mission_id
				break
		recent = []
		for mission_id in easy_ids:
			if mission_id != keep:
				recent.append(mission_id)
		picked = Missions.preview_rotation("2026-12-22", recent)
		if int(picked.get("easy", 0)) != keep:
			return false
	return true


func _sample_board() -> Dictionary:
	return {
		"ok": true,
		"mission_date": "2026-12-21",
		"server_now": 1766300000,
		"resets_at": 1766386400,
		"mission_reward_coins": 5,
		"slots": [
			{
				"slot": "easy",
				"mission_id": 91,
				"description": "Dodge 4 sharks.",
				"reward": 5,
				"progress": 2,
				"goal": 4,
				"complete": false,
				"claimed": false,
			},
			{
				"slot": "medium",
				"mission_id": 16,
				"description": "Pass 50 pipes total.",
				"reward": 10,
				"progress": 20,
				"goal": 50,
				"complete": false,
				"claimed": false,
			},
			{
				"slot": "hard",
				"mission_id": 131,
				"description": "Complete all four events in one run.",
				"reward": 20,
				"progress": 0,
				"goal": 4,
				"complete": false,
				"claimed": false,
			},
		],
		"bonus": {
			"reward": 25,
			"progress": 0,
			"goal": 3,
			"unlocked": false,
			"complete": false,
			"claimed": false,
			"description": "COMPLETE ALL 3",
		},
	}


func _test_board_survives_run_start() -> bool:
	var board := _sample_board()
	var settled: Dictionary = Missions.settle_board({}, board)
	var again: Dictionary = Missions.settle_board(settled, board)
	if int(again.slots[0].progress) != 2 or int(again.slots[0].mission_id) != 91:
		return false
	if int(again.slots[1].progress) != 20 or int(again.slots[2].mission_id) != 131:
		return false
	var lower := board.duplicate(true)
	lower.slots[0].progress = 0
	var kept: Dictionary = Missions.settle_board(again, lower)
	return int(kept.slots[0].progress) == 2 and int(kept.slots[0].mission_id) == 91


func _boot_lobby(mode: String) -> Node:
	var session: Node = root.get_node("GameSession")
	session.practice_daily = false
	session.editor_daily_test_active = false
	session.editor_daily_test_lives = -1
	EventLab.disarm()
	DiveTestMode.disarm()
	session.match_mode = mode
	session.course_seed = 11
	session.mission_board = _sample_board()
	session.mission_board["fetched_ticks"] = Time.get_ticks_msec()
	if mode == session.MODE_DAILY:
		session.active_challenge = {
			"mode": session.MODE_DAILY,
			"challenge_id": "daily:2026-12-21:cv1:pv1:lv5",
			"challenge_date": "2026-12-21",
			"course_seed": 11,
			"attempt_id": "local-challenge-menu",
			"dive_layout_version": 5,
		}
	else:
		session.active_challenge = {
			"mode": session.MODE_UNLIMITED,
			"challenge_id": "",
			"course_seed": 11,
		}
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.world = load("res://scenes/game/world.gd").new()
	game.add_child(game.world)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game.hud = load("res://scenes/game/hud.gd").new()
	game.add_child(game.hud)
	game._setup_harpoons()
	game._prewarm_pipes()
	game._prime_opening_pipes()
	game.started = false
	game.finished = false
	game.paused = false
	game._begin_lobby()
	return game


func _test_lobby_modes() -> bool:
	for mode in ["unlimited", "daily"]:
		var game = _boot_lobby(mode)
		if not game._mission_allowed():
			push_error("[challenge-menu] %s mission board blocked" % mode)
			game.queue_free()
			await process_frame
			return false
		if not is_equal_approx(float(game._lobby_len), RR.UNLIMITED_LOBBY_SECS):
			push_error("[challenge-menu] %s lobby length=%s" % [mode, game._lobby_len])
			game.queue_free()
			await process_frame
			return false
		if game._mission_layer == null or not is_instance_valid(game._mission_layer):
			push_error("[challenge-menu] %s missing mission layer" % mode)
			game.queue_free()
			await process_frame
			return false
		if str(game._mission_layer.mode()) != "board":
			push_error("[challenge-menu] %s mode=%s" % [mode, game._mission_layer.mode()])
			game.queue_free()
			await process_frame
			return false
		# Progress and rewards from the active board must be visible.
		game._mission_layer.refresh_from_session()
		if not game._mission_layer.visible:
			push_error("[challenge-menu] %s board hidden" % mode)
			game.queue_free()
			await process_frame
			return false
		# Fold timing matches the original Unlimited board duration.
		game._mission_display_ready = true
		var guard := 0
		while not game._mission_folded and guard < 200:
			game._tick_lobby(1.0 / 20.0)
			guard += 1
		if not game._mission_folded or str(game._mission_layer.mode()) != "widget":
			push_error("[challenge-menu] %s fold failed folded=%s mode=%s t=%s" % [mode, game._mission_folded, game._mission_layer.mode(), game._lobby_t])
			game.queue_free()
			await process_frame
			return false
		if float(game._lobby_t) + 0.0001 < RR.UNLIMITED_BOARD_SECS:
			push_error("[challenge-menu] %s folded early t=%s" % [mode, game._lobby_t])
			game.queue_free()
			await process_frame
			return false
		# Starting the swim must not wipe the stored board progress.
		var before: Dictionary = root.get_node("GameSession").mission_board.duplicate(true)
		game._begin_run()
		var after: Dictionary = root.get_node("GameSession").mission_board
		if int(after.slots[0].progress) != int(before.slots[0].progress):
			push_error("[challenge-menu] %s progress wiped" % mode)
			game.queue_free()
			await process_frame
			return false
		game.queue_free()
		await process_frame
	# Practice must keep the short lobby and hide the board.
	var session: Node = root.get_node("GameSession")
	session.practice_daily = true
	session.match_mode = session.MODE_DAILY
	session.mission_board = _sample_board()
	var game_p = load("res://scenes/game/game.tscn").instantiate()
	game_p.debug_skip_ready = true
	game_p.set_process(false)
	game_p.set_physics_process(false)
	root.add_child(game_p)
	game_p.set_process(false)
	game_p.set_physics_process(false)
	game_p.world = load("res://scenes/game/world.gd").new()
	game_p.add_child(game_p.world)
	game_p.course = Node2D.new()
	game_p.add_child(game_p.course)
	game_p.course_draw = Node2D.new()
	game_p.add_child(game_p.course_draw)
	game_p.school = Node2D.new()
	game_p.add_child(game_p.school)
	game_p._build_layout()
	game_p._spawn_player()
	game_p.hud = load("res://scenes/game/hud.gd").new()
	game_p.add_child(game_p.hud)
	game_p._begin_lobby()
	var practice_ok: bool = (
		not game_p._mission_allowed()
		and is_equal_approx(float(game_p._lobby_len), RR.LOBBY_SECS)
		and (game_p._mission_layer == null or str(game_p._mission_layer.mode()) == "hidden")
	)
	game_p.queue_free()
	await process_frame
	session.practice_daily = false
	if not practice_ok:
		push_error("[challenge-menu] practice still showed the challenge board")
		return false
	return true


func _test_retry_shows_board() -> bool:
	var game = _boot_lobby("unlimited")
	game._mission_display_ready = true
	var guard := 0
	while not game._mission_folded and guard < 200:
		game._tick_lobby(1.0 / 20.0)
		guard += 1
	game._begin_run()
	if str(game._mission_layer.mode()) == "board":
		push_error("[challenge-menu] board stayed open after run start")
		game.queue_free()
		await process_frame
		return false
	# A consecutive Unlimited retry reopens the lobby board.
	game.finished = true
	game.started = false
	game._begin_lobby()
	var ok: bool = (
		game._mission_allowed()
		and not game._mission_folded
		and str(game._mission_layer.mode()) == "board"
		and is_equal_approx(float(game._lobby_len), RR.UNLIMITED_LOBBY_SECS)
	)
	if not ok:
		push_error("[challenge-menu] retry suppressed board mode=%s folded=%s" % [game._mission_layer.mode(), game._mission_folded])
	game.queue_free()
	await process_frame
	return ok
