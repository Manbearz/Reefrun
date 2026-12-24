extends SceneTree

# Short Harpoon coin and duration check. Not a full event survey.
# Godot --headless --path . -s res://tools/test_harpoon_coins.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check("daily_and_unlimited_share_events", GameplayEvents.applies_to("daily", false) and GameplayEvents.applies_to("unlimited", false))
	_check("shark_and_coral_duration_unchanged", is_equal_approx(EventRotation.SHARK_ACTIVE, 20.0) and is_equal_approx(EventRotation.CORAL_DURATION, 20.0) and is_equal_approx(SharkPattern.ACTIVE_SECS, 20.0))
	var a := _plan(4242, 1)
	var b := _plan(4242, 1)
	var c := _plan(99, 1)
	_check("coin_stream_repeats", a == b and a.size() >= 15, "count %d" % a.size())
	_check("coin_stream_changes_with_seed", a != c)
	_check("coin_count_in_range", a.size() >= 15 and a.size() <= 20, "count %d" % a.size())

	var game = await _boot(4242)
	var coins: SharkCoins = game._shark_coins
	var dt := 1.0 / 60.0
	var guard := 0
	var active_t := -1.0
	var active_len := -1.0
	var shots := 0
	var last_beat := 0
	var entered := false
	var crossed := false
	var cross_id := 0
	var cross_t := -1.0
	var travel := -1.0
	var multi := false
	var heights := {}
	var unsafe := false
	var flash := false
	var prev_x := {}
	var collected := false
	var left := false
	var still_moving := false
	var left_edge := false
	var pipe := -1.0
	var sim_t := 0.0
	while guard < 60 * 36:
		guard += 1
		sim_t += dt
		_drive(game)
		# The parked fish sits in the safe lane, and every harpoon coin is
		# collectible from that lane center. Leave collection off until one
		# coin has crossed the screen, then pay that coin once.
		if game.player != null:
			game.player.is_player = crossed
		if not collected and crossed and coins != null and coins.live_count() > 0:
			var grab: Sprite2D = coins._live[0]
			if grab != null and grab.visible:
				grab.position = game.player.position
		var coins_before: int = game._run_coins
		game._physics_process(dt)
		await process_frame
		if not collected and crossed and game._run_coins == coins_before + 1:
			collected = true
		var state: int = game._events.state
		if state == GameplayEvents.State.HARPOON_WARNING or state == GameplayEvents.State.HARPOON_ACTIVE:
			if active_t < 0.0:
				active_t = sim_t
		if active_t >= 0.0 and active_len < 0.0 and (state == GameplayEvents.State.HARPOON_CLEANUP or state == GameplayEvents.State.NORMAL):
			active_len = sim_t - active_t
			left = true
			pipe = _nearest_new_pipe(game)
		if game._harpoon_beat == 3 and last_beat != 3:
			shots += 1
		last_beat = game._harpoon_beat
		if coins == null:
			break
		if coins.live_count() >= 2:
			multi = true
		var seen := {}
		for coin in coins._live:
			if coin == null or not coin.visible:
				continue
			seen[coin.get_instance_id()] = true
			heights[int(round(coin.position.y))] = true
			var was := float(prev_x.get(coin.get_instance_id(), coin.position.x))
			if was < -100.0 and coin.position.x > RR.VIEW_W:
				flash = true
			if coin.position.x > RR.VIEW_W:
				entered = true
			if cross_id == 0 and was > RR.VIEW_W and coin.position.x <= RR.VIEW_W:
				cross_id = coin.get_instance_id()
				cross_t = sim_t
			if cross_id == coin.get_instance_id() and coin.position.x <= 0.0 and not crossed:
				travel = sim_t - cross_t
				crossed = travel > 2.7 and travel < 3.4
			if left and coin.position.x < was - 0.5:
				still_moving = true
			if coin.position.x < 0.0:
				left_edge = true
			prev_x[coin.get_instance_id()] = coin.position.x
			if (game._harpoon_beat == 2 or game._harpoon_beat == 3) and absf(coin.position.x - RR.PLAYER_X) <= 20.0:
				if RR.harpoon_lane_of(coin.position.y) != game._safe_lane:
					unsafe = true
		if cross_id != 0 and not crossed and not seen.has(cross_id):
			cross_id = 0
		if left and coins.live_count() == 0 and left_edge:
			break
	_check("harpoon_active_lasts_about_twenty_seconds", active_len >= 19.8 and active_len <= 23.5, "secs %.2f" % active_len)
	_check("harpoon_keeps_firing_past_three_shots", shots > RR.HARPOON_SHOTS, "shots %d" % shots)
	_check("live_coin_count_in_range", coins != null and coins.spawned >= 15 and coins.spawned <= 20, "spawned %d" % (coins.spawned if coins else -1))
	_check("coins_enter_from_the_right", entered)
	_check("coins_cross_in_about_three_seconds", crossed, "travel %.2f" % travel)
	_check("coins_use_varied_heights", heights.size() >= 3, "heights %d" % heights.size())
	_check("coins_can_share_the_screen", multi)
	_check("coins_stay_in_the_safe_lane", not unsafe)
	_check("coin_spawn_does_not_flash", not flash)
	_check("collected_coin_pays_once", collected)
	_check("leftover_coins_scroll_off", left and still_moving and left_edge and coins.live_count() == 0)
	_check("return_pipe_starts_offscreen", left and pipe > RR.VIEW_W, "pipe %.1f" % pipe)
	game.queue_free()
	EventLab.disarm()
	await process_frame
	print("[harpoon_coins] failed=%d" % _failed)
	print("[harpoon_coins] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _plan(seed: int, event_index: int) -> Array:
	var coins := SharkCoins.new()
	root.add_child(coins)
	coins.setup()
	var built: Dictionary = CourseBuilder.generate(seed)
	var lanes: PackedInt32Array = built.get("harpoon_lanes", PackedInt32Array())
	coins.begin_harpoon(seed, EventRotation.LAYOUT_EVENTS, event_index, lanes, 0)
	var plan: Array = []
	var guard := 0
	while coins._spawning and guard < 60 * 22:
		guard += 1
		var clock := float(guard) / 60.0
		if clock >= EventRotation.HARPOON_ACTIVE:
			coins.stop_spawning()
		var before := coins.spawned
		coins.tick_harpoon(1.0 / 60.0, null, clock)
		if coins.spawned > before and not coins._live.is_empty():
			var coin: Sprite2D = coins._live[coins._live.size() - 1]
			plan.append({"t": coins._clock, "y": coin.position.y})
	coins.queue_free()
	return plan


func _boot(seed: int):
	EventLab.engage("harpoon", 0, seed)
	var session := root.get_node("GameSession")
	session.match_mode = "unlimited"
	session.course_seed = seed
	session.practice_daily = false
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game._setup_harpoons()
	game._setup_deep_dive()
	game._prewarm_pipes()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.alive = true
	game.player.started = true
	game.player.is_player = true
	var died := Callable(game, "_on_player_died")
	if game.player.died.is_connected(died):
		game.player.died.disconnect(died)
	game._events.lab_begin("harpoon")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	return game


func _drive(game) -> void:
	if game.player == null:
		return
	game.player.alive = true
	game.player.started = true
	game.finished = false
	game._death_tumble = false
	if game._harpoon_beat == 2 or game._harpoon_beat == 3:
		game.player.position.y = RR.harpoon_lane_center(game._safe_lane)
		game.player.velocity.y = 0.0


func _nearest_new_pipe(game) -> float:
	var best := 100000.0
	for pair in game.pipes:
		if pair == null or pair.scored:
			continue
		var screen_x: float = pair.position.x - game.scroll
		if screen_x < best:
			best = screen_x
	return best


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[harpoon_coins] PASS %s" % name)
	else:
		_failed += 1
		print("[harpoon_coins] FAIL %s %s" % [name, detail])
