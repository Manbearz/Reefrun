extends "res://tools/test_event_cycle.gd"

# Coins stay classified through event cleanup, rank coins stay out of mission
# totals, and uploads are only held during an active swim.
# Godot --headless --path . --script res://tools/test_mission_tracking.gd


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var session := root.get_node("GameSession")
	var backend := root.get_node("Backend")
	var practice := bool(session.practice_daily)
	var mode := str(session.match_mode)
	session.practice_daily = false
	session.match_mode = session.MODE_UNLIMITED
	session.course_seed = 424242
	var game = await _boot()
	if game._events == null:
		_check("event_timeline_booted", false)
		quit(1)
		return
	game._mission_track = true
	# Practice keeps the granted coins out of the wallet and the save file.
	session.practice_daily = true

	game._events.state = GameplayEvents.State.SHARK_CLEANUP
	game._grant_event_coin()
	_check("shark_cleanup_coin_counted", game._mission_shark_coins == 1, str(game._mission_shark_coins))
	game._events.state = GameplayEvents.State.NORMAL
	game._harpoon_event = false
	if game._shark_coins == null:
		game._shark_coins = SharkCoins.new()
		game.add_child(game._shark_coins)
	game._shark_coins._harpoon = true
	game._grant_event_coin()
	_check("lingering_harpoon_coin_counted", game._mission_harpoon_coins == 1, str(game._mission_harpoon_coins))
	# The coin field is still in harpoon mode here. Later events keep their own coins.
	game._events.state = GameplayEvents.State.CORAL_ACTIVE
	game._grant_event_coin()
	_check("coral_coin_after_harpoon_counted_as_coral", game._mission_coral_coins == 1 and game._mission_harpoon_coins == 1)
	game._events.state = GameplayEvents.State.DEEP_DIVE
	game._grant_event_coin()
	_check("dive_coin_after_harpoon_counted_as_dive", game._mission_dive_coins == 1 and game._mission_harpoon_coins == 1)
	game._events.state = GameplayEvents.State.NORMAL

	game._run_coins = 11
	game._standing_bonus_coins = 10
	_check("rank_bonus_not_in_mission_coins", game._mission_coins() == 1)
	_check("six_pipe_first_place_run_accepted", DailyMissions.accept_run(6, 10, game._mission_coins()))

	game.started = false
	game.finished = false
	_check("lobby_can_upload", game.mission_sync_safe())
	game.started = true
	_check("swim_holds_upload", not game.mission_sync_safe())
	game.finished = true
	_check("result_card_can_upload", game.mission_sync_safe())
	_check("game_scene_still_marked_gameplay", backend.gameplay_blocks_mission_sync("res://scenes/game/game.tscn"))

	session.practice_daily = practice
	session.match_mode = mode
	game.queue_free()
	await process_frame
	print("[mission-tracking] failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)
