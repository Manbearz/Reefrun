extends SceneTree

# Short Deep Dive coin and duration check. Not a full event survey.
# Godot --headless --path . -s res://tools/test_dive_coins.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check("daily_and_unlimited_share_events", GameplayEvents.applies_to("daily", false) and GameplayEvents.applies_to("unlimited", false))
	_check("dive_active_duration_is_twenty", is_equal_approx(DeepDiveConfig.DURATION, 20.0))
	_check("shark_and_coral_duration_unchanged", is_equal_approx(EventRotation.SHARK_ACTIVE, 20.0) and is_equal_approx(EventRotation.CORAL_DURATION, 20.0))
	var specs: Array[Dictionary] = DiveCourse.generate(1, CourseBuilder.dive_seed(4242, 1))
	var again: Array[Dictionary] = DiveCourse.generate(1, CourseBuilder.dive_seed(4242, 1))
	_check("obstacle_stream_unchanged_by_coins", _spec_key(specs) == _spec_key(again))
	var a := _plan(specs, 4242, 1)
	var b := _plan(specs, 4242, 1)
	var c := _plan(specs, 99, 1)
	_check("coin_stream_repeats", a == b and a.size() >= 15, "count %d" % a.size())
	_check("coin_stream_changes_with_seed", a != c)
	_check("coin_count_in_range", a.size() >= 15 and a.size() <= 20, "count %d" % a.size())
	_check("coins_stay_in_openings", _coins_clear(a, specs))

	var game = await _boot(4242)
	var dt := 1.0 / 60.0
	var guard := 0
	var dive_t := -1.0
	var dive_len := -1.0
	var saw_in := false
	var saw_out := false
	var moved_with_scroll := false
	var entered_low := false
	var collected := false
	var flash := false
	var prev_y := {}
	var prev_scroll := 0.0
	var sim_t := 0.0
	var left := false
	var plan_n := 0
	while guard < 60 * 36:
		guard += 1
		sim_t += dt
		_drive(game)
		game._physics_process(dt)
		await process_frame
		var state: int = game._events.state
		if state == GameplayEvents.State.DIVE_TRANSITION_IN:
			saw_in = true
		if state == GameplayEvents.State.DEEP_DIVE:
			if dive_t < 0.0:
				dive_t = sim_t
			if game._dive_coins != null:
				plan_n = maxi(plan_n, game._dive_coins.plan_count())
		if dive_t >= 0.0 and dive_len < 0.0 and state != GameplayEvents.State.DEEP_DIVE:
			dive_len = sim_t - dive_t
		if state == GameplayEvents.State.DIVE_TRANSITION_OUT:
			saw_out = true
		if dive_len >= 0.0 and state == GameplayEvents.State.NORMAL:
			left = true
		var coins: DiveCoins = game._dive_coins
		if coins == null:
			break
		var scroll := 0.0
		if game._dive_field != null:
			scroll = game._dive_field.course_scroll()
		for coin in coins._live:
			if coin == null or not coin.visible:
				continue
			if coin.position.y > RR.screen_bottom() - 8.0:
				entered_low = true
			var id := coin.get_instance_id()
			if prev_y.has(id) and scroll > prev_scroll + 1.0 and coin.position.y < float(prev_y[id]) - 0.5:
				moved_with_scroll = true
			if prev_y.has(id) and float(prev_y[id]) < -100.0 and coin.position.y > RR.VIEW_H:
				flash = true
			prev_y[id] = coin.position.y
			if coin.position.y < RR.PLAY_TOP - 80.0:
				pass
		prev_scroll = scroll
		if not collected and state == GameplayEvents.State.DEEP_DIVE and coins.live_count() > 0:
			var coin: Sprite2D = coins._live[0]
			if coin != null and coin.visible and absf(coin.position.y - DeepDiveConfig.FISH_Y) < 80.0:
				game.player.position.x = coin.position.x
				game._motion.x = coin.position.x
				game.player.position.y = DeepDiveConfig.FISH_Y
				var before: int = game._run_coins
				game._tick_dive_coins(true)
				collected = game._run_coins == before + 1 and not coin.visible
		if left and coins.live_count() == 0:
			break
		if left and guard > 60 * 32:
			break
	var pipe := _nearest_new_pipe(game)
	_check("dive_transitions_stay_outside_the_twenty_seconds", saw_in and saw_out and dive_len >= 19.8 and dive_len <= 20.2, "secs %.2f" % dive_len)
	_check("live_coin_count_in_range", plan_n >= 15 and plan_n <= 20, "plan %d" % plan_n)
	_check("coins_enter_from_below", entered_low)
	_check("coins_rise_with_the_dive", moved_with_scroll)
	_check("coin_spawn_does_not_flash", not flash)
	_check("collected_coin_pays_once", collected)
	_check("return_pipe_starts_offscreen", left and pipe > RR.VIEW_W, "pipe %.1f state %d" % [pipe, game._events.state])
	game.queue_free()
	EventLab.disarm()
	await process_frame
	print("[dive_coins] failed=%d" % _failed)
	print("[dive_coins] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _plan(specs: Array, seed: int, dive_number: int) -> Array:
	var coins := DiveCoins.new()
	root.add_child(coins)
	coins.setup()
	coins.begin(specs, seed, EventRotation.LAYOUT_EVENTS, dive_number)
	var plan: Array = coins._plan.duplicate()
	coins.queue_free()
	return plan


func _coins_clear(plan: Array, specs: Array) -> bool:
	for spot in plan:
		var travel := float(spot.y)
		var x := float(spot.x)
		for spec in specs:
			if absf(float(spec.get("travel", 0.0)) - travel) > DiveCoins.NEAR_TRAVEL:
				continue
			var gap_x := float(spec.get("gap_x", 0.0))
			var gap_w := float(spec.get("gap_w", 0.0))
			if x < gap_x or x > gap_x + gap_w:
				return false
	return true


func _spec_key(specs: Array) -> String:
	var bits: PackedStringArray = PackedStringArray()
	for spec in specs:
		bits.append("%d:%d:%d" % [int(spec.get("lane", 0)), int(float(spec.get("travel", 0.0))), int(float(spec.get("gap_x", 0.0)))])
	return ",".join(bits)


func _boot(seed: int):
	EventLab.engage("dive", 0, seed)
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
	var died := Callable(game, "_on_player_died")
	if game.player.died.is_connected(died):
		game.player.died.disconnect(died)
	game._events.lab_begin("dive")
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
	if game._dive_field == null:
		return
	var center: float = game._dive_field.next_gap_center()
	if center > 0.0:
		game._motion.x = center
		game.player.position.x = center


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
		print("[dive_coins] PASS %s" % name)
	else:
		_failed += 1
		print("[dive_coins] FAIL %s %s" % [name, detail])
