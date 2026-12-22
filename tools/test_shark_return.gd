extends SceneTree

# Shark Attack groups, recycling, and the pipe return after every event.
# Godot --headless --path . -s res://tools/test_shark_return.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	await _check_shark_return()
	await _check_other_returns()
	print("[shark_return] failed=%d" % _failed)
	print("[shark_return] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[shark_return] PASS %s" % name)
	else:
		_failed += 1
		print("[shark_return] FAIL %s %s" % [name, detail])


func _check_shark_return() -> void:
	var game = await _boot("shark", 2, 4242)
	var sfx = root.get_node("Sfx")
	var swoosh0: int = sfx.shark_swoosh_plays
	var rush0: int = sfx.shark_rush_plays
	var flashed := false
	var spawned_on_fish := false
	var first_pipe := -1.0
	var saw_cleanup := false
	var left_active := false
	var guard := 0
	var dt := 1.0 / 60.0
	while guard < 60 * 45:
		guard += 1
		_drive(game, dt)
		game._physics_process(dt)
		_drive(game, dt)
		await process_frame
		if game._shark_field != null and game._shark_field.visible_near_origin():
			flashed = true
		var state: int = game._events.state
		if state == GameplayEvents.State.SHARK_ACTIVE:
			left_active = true
		if state == GameplayEvents.State.SHARK_CLEANUP:
			saw_cleanup = true
			if game._shark_field != null:
				for shark in game._shark_field._sharks:
					if shark.visible and shark.position.x > -40.0:
						# A shark may still be leaving, but it must not be sitting on the fish.
						if absf(shark.position.x - RR.PLAYER_X) < 30.0 and absf(shark.position.y - game.player.position.y) < 20.0:
							flashed = true
		if left_active and state == GameplayEvents.State.NORMAL:
			first_pipe = _nearest_new_pipe(game)
			spawned_on_fish = _pipe_covers_player(game)
			break
	var attacks := 0
	if game._shark_field != null:
		attacks = int(game._shark_field._pattern.get("attacks", []).size())
	var swooshes: int = sfx.shark_swoosh_plays - swoosh0
	var rushes: int = sfx.shark_rush_plays - rush0
	_check("shark_event_reaches_cleanup_and_normal", saw_cleanup and left_active and game._events.state == GameplayEvents.State.NORMAL, "state %d" % game._events.state)
	_check("shark_return_pipe_starts_offscreen", first_pipe > RR.VIEW_W and not spawned_on_fish, "screen %.1f on_fish %s" % [first_pipe, spawned_on_fish])
	_check("shark_run_has_no_origin_flash", not flashed)
	_check("shark_run_has_no_movement_sounds", attacks > 0 and swooshes == 0 and rushes == 0, "attacks %d swoosh %d rush %d" % [attacks, swooshes, rushes])
	# A second attack on the same pooled field must stay quiet at the origin.
	game._events.debug_force_state(GameplayEvents.State.SHARK_INTRO)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	game._events.debug_force_state(GameplayEvents.State.SHARK_ACTIVE)
	game._synced_state = GameplayEvents.State.SHARK_INTRO
	game._sync_events()
	var second_flash := false
	var second_guard := 0
	while second_guard < 60 * 45 and game._events.state != GameplayEvents.State.NORMAL:
		second_guard += 1
		_drive(game, dt)
		game._physics_process(dt)
		_drive(game, dt)
		await process_frame
		if game._shark_field != null and game._shark_field.visible_near_origin():
			second_flash = true
		if game._events.state == GameplayEvents.State.SHARK_CLEANUP:
			saw_cleanup = true
	var second_pipe := _nearest_new_pipe(game)
	_check("recycled_shark_event_stays_clear", not second_flash and game._events.state == GameplayEvents.State.NORMAL and second_pipe > RR.VIEW_W and not _pipe_covers_player(game), "flash %s state %d pipe %.1f" % [second_flash, game._events.state, second_pipe])
	game.queue_free()
	EventLab.disarm()
	await process_frame


func _check_other_returns() -> void:
	for kind in ["harpoon", "dive", "coral"]:
		var game = await _boot(kind, 1, 77)
		var dt := 1.0 / 60.0
		var guard := 0
		var left := false
		var saw_exit := false
		var limit := 60 * 40
		while guard < limit:
			guard += 1
			_drive(game, dt)
			game._physics_process(dt)
			if kind == "coral" and not game._coral_build.is_empty():
				CoralCourse.step_build(game._coral_build, 20000)
			await process_frame
			var state: int = game._events.state
			if state != GameplayEvents.State.NORMAL:
				left = true
			if kind == "coral" and (state == GameplayEvents.State.CORAL_INTRO or state == GameplayEvents.State.CORAL_ACTIVE or state == GameplayEvents.State.CORAL_EXIT):
				saw_exit = true
			if left and state == GameplayEvents.State.NORMAL:
				break
		var pipe := _nearest_new_pipe(game)
		var covered := _pipe_covers_player(game)
		var coral_ok: bool = kind != "coral" or saw_exit
		_check("%s_return_pipe_starts_offscreen" % kind, left and coral_ok and game._events.state == GameplayEvents.State.NORMAL and pipe > RR.VIEW_W and not covered, "state %d pipe %.1f covered %s exit %s" % [game._events.state, pipe, covered, saw_exit])
		game.queue_free()
		EventLab.disarm()
		await process_frame


func _boot(kind: String, difficulty: int, seed: int):
	EventLab.engage(kind, difficulty, seed)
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
	game._events.lab_begin(kind)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	return game


func _drive(game, _dt: float) -> void:
	if game.player == null:
		return
	game.player.alive = true
	game.player.started = true
	game.finished = false
	game._death_tumble = false
	if game._coral_field != null:
		game._coral_field.advance_build()
	var hold_y := 430.0
	if game._shark_field != null and not game._shark_field._pattern.is_empty():
		_fly_shark(game, 1.0 / 60.0)
		return
	if game.player.velocity.y > 40.0 and game.player.position.y > hold_y:
		game.player.flap()
	if game.player.position.y > RR.PLAY_BOTTOM - 30.0:
		game.player.position.y = RR.PLAY_BOTTOM - 40.0
		game.player.velocity.y = 0.0
	if game.player.position.y < RR.PLAY_TOP + 20.0:
		game.player.position.y = RR.PLAY_TOP + 30.0


var _fly_vy := 0.0
var _fly_target := 400.0
var _fly_aim := -1.0
var _fly_clock := -1.0


func _fly_shark(game, dt: float) -> void:
	var field = game._shark_field
	var pattern: Dictionary = field._pattern
	var clock := float(field._clock)
	if clock < _fly_clock:
		_fly_vy = 0.0
		_fly_target = float(pattern.get("start_y", 400.0))
		_fly_aim = -1.0
	_fly_clock = clock
	var attacks: Array = pattern.get("attacks", [])
	var lanes: PackedFloat32Array = pattern.get("lanes", SharkPattern.lane_ys())
	if clock >= _fly_aim:
		if SharkPattern._threatened(clock, attacks):
			_fly_target = SharkPattern._aim(game.player.position.y, clock, attacks, lanes)
		_fly_aim = clock + 0.08
	if game.player.position.y > _fly_target + 5.0 or (game.player.position.y > _fly_target - 2.0 and _fly_vy > 40.0):
		_fly_vy = -RR.FLAP
	_fly_vy = minf(_fly_vy + RR.GRAVITY * dt, RR.TERMINAL)
	game.player.position.y += _fly_vy * dt
	game.player.velocity.y = _fly_vy
	game.player.swim_lock = true


func _nearest_new_pipe(game) -> float:
	var best := 100000.0
	for pair in game.pipes:
		var screen_x: float = pair.position.x - game.scroll
		if screen_x > RR.PLAYER_X - 40.0:
			best = minf(best, screen_x)
	if game.spawn_index < game.layout.size():
		var upcoming: float = float(game.layout[game.spawn_index]["x"]) + RR.PLAYER_X - game.scroll
		if upcoming > RR.PLAYER_X - 40.0:
			best = minf(best, upcoming)
	return best


func _pipe_covers_player(game) -> bool:
	for pair in game.pipes:
		var screen_x: float = pair.position.x - game.scroll
		if absf(screen_x - RR.PLAYER_X) < 70.0:
			return true
	return false
