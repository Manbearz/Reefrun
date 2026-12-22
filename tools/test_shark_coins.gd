extends SceneTree

# Short Shark Attack coin check. Not a full event survey.
# Godot --headless --path . -s res://tools/test_shark_coins.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check("daily_and_unlimited_share_events", GameplayEvents.applies_to("daily", false) and GameplayEvents.applies_to("unlimited", false))
	var pattern := SharkPattern.make(4242, 1, 1)
	var before := _attack_key(pattern)
	var a := _spawn_plan(4242, 1)
	var b := _spawn_plan(4242, 1)
	var c := _spawn_plan(99, 1)
	_check("coin_stream_repeats", a == b and a.size() >= 4, "count %d" % a.size())
	_check("coin_stream_changes_with_seed", a != c)
	_check("shark_pattern_unchanged", before == _attack_key(SharkPattern.make(4242, 1, 1)))
	var gap_ok := true
	for i in range(1, a.size()):
		var gap: float = float(a[i]["t"]) - float(a[i - 1]["t"])
		if gap < 0.79 or gap > 1.51:
			gap_ok = false
	_check("spawn_gaps_stay_in_range", gap_ok and a.size() > 0)

	var game = await _boot(4242)
	var coins: SharkCoins = game._shark_coins
	var dt := 1.0 / 60.0
	var guard := 0
	var saw_active := false
	var entered_right := false
	var crossed := false
	var multi := false
	var heights := {}
	var flash := false
	var collected := false
	var vanished := false
	var coins0: int = game._run_coins
	var left_event := false
	var still_moving := false
	var left_edge := false
	var prev_x := {}
	var cross_id := 0
	var cross_t := -1.0
	var travel := -1.0
	var sim_t := 0.0
	var unsafe := false
	var collect_id := 0
	game.player.is_player = true
	while guard < 60 * 40:
		guard += 1
		sim_t += dt
		_drive(game, dt)
		if crossed and not collected:
			for coin in coins._live:
				if coin != null and coin.visible and absf(coin.position.x - game.player.position.x) < 36.0:
					# Collect without moving the fish off the shark dodge path.
					coin.position = game.player.position
					collect_id = coin.get_instance_id()
					coins0 = game._run_coins
					break
		game._physics_process(dt)
		await process_frame
		if game._events.state == GameplayEvents.State.SHARK_ACTIVE:
			saw_active = true
		if game._events.state == GameplayEvents.State.NORMAL and saw_active:
			left_event = true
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
			if coin.position.y < RR.PLAY_TOP or coin.position.y > RR.screen_bottom():
				flash = true
			var was := float(prev_x.get(coin.get_instance_id(), coin.position.x))
			if was < -100.0 and coin.position.x > RR.VIEW_W:
				flash = true
			if coin.position.x > RR.VIEW_W:
				entered_right = true
			if not crossed and cross_id == 0 and was > RR.VIEW_W and coin.position.x <= RR.VIEW_W:
				cross_id = coin.get_instance_id()
				cross_t = sim_t
			if cross_id == coin.get_instance_id() and coin.position.x <= 0.0 and not crossed:
				travel = sim_t - cross_t
				crossed = travel > 2.7 and travel < 3.4
			if left_event and coin.position.x < was - 0.5:
				still_moving = true
			if coin.position.x < 0.0:
				left_edge = true
			prev_x[coin.get_instance_id()] = coin.position.x
			if game._shark_field != null and absf(coin.position.x - RR.PLAYER_X) <= 24.0:
				var gaps: Array = SharkPattern.openings_at(float(game._shark_field._clock), game._shark_field._pattern.get("attacks", []))
				if not gaps.is_empty() and not _in_gap(coin.position.y, gaps):
					unsafe = true
		if cross_id != 0 and not crossed and not seen.has(cross_id):
			cross_id = 0
			cross_t = -1.0
		if collect_id != 0 and not collected and game._run_coins == coins0 + 1 and not seen.has(collect_id):
			collected = true
			vanished = true
		if left_event and coins.live_count() == 0 and left_edge:
			break
		if left_event and guard > 60 * 36:
			break
	_check("coins_enter_from_the_right", saw_active and entered_right)
	_check("coins_cross_in_about_three_seconds", crossed, "travel %.2f" % travel)
	_check("coins_use_varied_heights", heights.size() >= 3, "heights %d" % heights.size())
	_check("coins_can_share_the_screen", multi)
	_check("coin_spawn_does_not_flash", not flash)
	_check("coins_stay_out_of_shark_lanes", not unsafe)
	_check("collected_coin_pays_once", collected and vanished, "coins %d" % (game._run_coins - coins0))
	_check("leftover_coins_scroll_off", left_event and still_moving and left_edge and coins.live_count() == 0)
	_check("shark_attacks_still_present", game._shark_field != null and int(pattern.get("attacks", []).size()) > 0)
	game.queue_free()
	EventLab.disarm()
	await process_frame
	print("[shark_coins] failed=%d" % _failed)
	print("[shark_coins] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _spawn_plan(seed: int, event_index: int) -> Array:
	var coins := SharkCoins.new()
	root.add_child(coins)
	coins.setup()
	var pattern := SharkPattern.make(seed, 1, event_index)
	coins.begin(pattern, seed, EventRotation.LAYOUT_EVENTS, event_index)
	var plan: Array = []
	var guard := 0
	while coins._spawning and guard < 60 * 30:
		guard += 1
		var before := coins.spawned
		coins.tick(1.0 / 60.0, null, float(guard) / 60.0, [])
		if coins.spawned > before and not coins._live.is_empty():
			var coin: Sprite2D = coins._live[coins._live.size() - 1]
			plan.append({"t": coins._clock, "y": coin.position.y, "x": coin.position.x})
	coins.queue_free()
	return plan


func _in_gap(y: float, gaps: Array) -> bool:
	for gap in gaps:
		if y >= float(gap.x) - 1.0 and y <= float(gap.y) + 1.0:
			return true
	return false


func _attack_key(pattern: Dictionary) -> String:
	var bits: PackedStringArray = PackedStringArray()
	for attack in pattern.get("attacks", []):
		bits.append("%d:%d" % [int(attack.get("lane", 0)), int(float(attack.get("launch", 0.0)) * 100.0)])
	return ",".join(bits)


func _boot(seed: int):
	EventLab.engage("shark", 1, seed)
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
	game._events.lab_begin("shark")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	return game


func _drive(game, dt: float) -> void:
	if game.player == null:
		return
	game.player.alive = true
	game.player.started = true
	game.finished = false
	game._death_tumble = false
	if game._shark_field == null or game._shark_field._pattern.is_empty():
		return
	var field = game._shark_field
	var pattern: Dictionary = field._pattern
	var clock := float(field._clock)
	var attacks: Array = pattern.get("attacks", [])
	var lanes: PackedFloat32Array = pattern.get("lanes", SharkPattern.attack_ys())
	var target := float(pattern.get("start_y", 400.0))
	if SharkPattern._threatened(clock, attacks):
		target = SharkPattern._aim(game.player.position.y, clock, attacks, lanes)
	var vy := float(game.player.velocity.y)
	if game.player.position.y > target + 5.0:
		vy = -RR.FLAP
	vy = minf(vy + RR.GRAVITY * dt, RR.TERMINAL)
	game.player.position.y += vy * dt
	game.player.velocity.y = vy
	game.player.swim_lock = true


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[shark_coins] PASS %s" % name)
	else:
		_failed += 1
		print("[shark_coins] FAIL %s %s" % [name, detail])
