extends SceneTree

# Short Deep Dive entrance, exit, and timing check.
# Godot --headless --path . -s res://tools/test_dive_rings.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check("countdown_is_gone", GameplayEvents.new().intro_count() == 0 and is_equal_approx(DeepDiveConfig.intro_total(), DeepDiveConfig.TRANSITION_IN))
	var specs: Array[Dictionary] = DiveCourse.generate(1, CourseBuilder.dive_seed(4242, 1))
	var last_travel := 0.0
	if not specs.is_empty():
		last_travel = float(specs[specs.size() - 1].get("travel", 0.0))
	var limit := DeepDiveConfig.DEEP_DIVE_SPEED * DeepDiveConfig.DURATION
	_check("last_rock_lands_by_twenty_seconds", not specs.is_empty() and last_travel <= limit + 0.5, "travel %.1f limit %.1f" % [last_travel, limit])
	_check("rocks_still_use_the_same_spacing", specs.size() >= 2 and float(specs[1].get("travel", 0.0)) - float(specs[0].get("travel", 0.0)) > 400.0)

	var game = await _boot(4242)
	var dt := 1.0 / 60.0
	var guard := 0
	var saw_ring := false
	var ring_from_right := false
	var swam_during_approach := false
	var crossed := false
	var countdown_seen := false
	var dive_t := -1.0
	var first_rock_t := -1.0
	var exit_ring := false
	var exit_sideways := false
	var exit_from_below := false
	var exit_seen_t := -1.0
	var outro_t := -1.0
	var saw_out := false
	var left := false
	var rocks_after := false
	var sim_t := 0.0
	var approach_x := -1.0
	while guard < 60 * 40:
		guard += 1
		sim_t += dt
		_drive(game)
		game._physics_process(dt)
		await process_frame
		if game._events.intro_count() > 0:
			countdown_seen = true
		var state: int = game._events.state
		if state == GameplayEvents.State.DIVE_PENDING and game._dive_rings != null and game._dive_rings.visible:
			saw_ring = true
			if game._dive_rings.entrance_x() > RR.VIEW_W:
				ring_from_right = true
			if approach_x < 0.0:
				approach_x = game.player.position.x
			elif absf(game.player.position.x - RR.PLAYER_X) < 2.0 and not game._events.blocks_swim():
				swam_during_approach = true
		if state == GameplayEvents.State.DIVE_TRANSITION_IN:
			crossed = true
		if state == GameplayEvents.State.DEEP_DIVE:
			if dive_t < 0.0:
				dive_t = sim_t
			if first_rock_t < 0.0 and game._dive_field != null:
				for obs in game._dive_field._live:
					if obs != null and obs.active and absf(obs.position.y - DeepDiveConfig.FISH_Y) < 80.0:
						first_rock_t = sim_t - dive_t
						break
			if game._events.active_dive_time >= DeepDiveConfig.DURATION - 0.002 and game._dive_field != null:
				if game._dive_field._cursor < game._dive_field._specs.size():
					rocks_after = true
		if game._dive_rings != null and game._dive_rings._shown_out:
			exit_ring = true
			if exit_seen_t < 0.0:
				exit_seen_t = sim_t
				exit_from_below = game._dive_rings.exit_y() > DeepDiveConfig.FISH_Y + 80.0
			if game._dive_rings._out_art != null and absf(game._dive_rings._out_art.rotation - PI * 0.5) < 0.01:
				exit_sideways = true
		if state == GameplayEvents.State.DIVE_TRANSITION_OUT:
			saw_out = true
			if outro_t < 0.0:
				outro_t = sim_t
		if saw_out and state == GameplayEvents.State.NORMAL:
			left = true
			break
	var pipe := _nearest_new_pipe(game)
	var active := 0.0
	if dive_t >= 0.0:
		active = sim_t - dive_t
	_check("entrance_ring_approaches_from_the_right", saw_ring and ring_from_right)
	_check("swimming_continues_until_the_ring", swam_during_approach and crossed)
	_check("countdown_never_appears", not countdown_seen)
	_check("active_dive_covers_twenty_seconds", dive_t >= 0.0 and active >= 19.8, "active %.2f" % active)
	_check("first_rock_leaves_reaction_time", first_rock_t >= 0.9, "rock %.2f" % first_rock_t)
	_check("no_extra_rocks_after_the_last_one", not rocks_after)
	_check("exit_ring_is_turned_across_the_dive", exit_ring and exit_sideways)
	_check("exit_ring_rises_from_below", exit_from_below and exit_seen_t >= 0.0 and outro_t - exit_seen_t >= 0.35, "lead %.2f" % (outro_t - exit_seen_t if exit_seen_t >= 0.0 and outro_t >= 0.0 else -1.0))
	_check("exit_returns_to_swimming", saw_out and left)
	_check("return_pipe_starts_offscreen", left and pipe > RR.VIEW_W, "pipe %.1f" % pipe)
	game.queue_free()
	EventLab.disarm()
	await process_frame
	print("[dive_rings] failed=%d" % _failed)
	print("[dive_rings] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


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
	if game._events != null and game._events.state == GameplayEvents.State.DEEP_DIVE and game._dive_field != null:
		var center: float = game._dive_field.next_gap_center()
		if center > 0.0:
			game._motion.x = center
			game.player.position.x = center
	elif game.player.position.y > 520.0:
		game.player.velocity.y = -RR.FLAP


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
		print("[dive_rings] PASS %s" % name)
	else:
		_failed += 1
		print("[dive_rings] FAIL %s %s" % [name, detail])
