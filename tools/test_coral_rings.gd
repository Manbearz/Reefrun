extends SceneTree

# Water rings at the Coral Caverns entrance and exit. They are drawn on the
# cave, fire once when their center reaches the fish, and never touch the fish.
# The diagnostic pass boots the real game with the Coral Caverns lab engaged.
# Godot --headless --path . --script res://tools/test_coral_rings.gd

const TAG := "[coral_rings]"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check_placement()
	await _check_field()
	await _check_diagnostic()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])


func _check_placement() -> void:
	var course := CoralCourse.build(4242, 2, 1)
	var mouth := float(course["mouth"])
	_check("entrance_ring_arrives_with_the_cave_mouth", CoralCourse.entrance_ring_x() < mouth and mouth - CoralCourse.entrance_ring_x() < 280.0 and absf(CoralCourse.blend_in_end() - CoralCourse.mouth_sec()) < 0.01, "ring %.1f mouth %.1f" % [CoralCourse.entrance_ring_x(), mouth])
	var entrance_gap := mouth - CoralCourse.entrance_ring_x()
	var cave_end := mouth + float(course["length"])
	var exit_gap := CoralCourse.exit_ring_x() - cave_end
	_check("exit_ring_is_closer_to_the_cave_exit", absf(exit_gap - CoralCourse.exit_ring_gap()) < 0.05 and exit_gap > RR.FISH_BODY and CoralCourse.exit_ring_x() > cave_end and exit_gap < entrance_gap, "ring %.1f cave %.1f gap %.1f" % [CoralCourse.exit_ring_x(), cave_end, exit_gap])
	_check("exit_blend_finishes_in_open_water", CoralCourse.exit_ring_x() + CoralCourse.FUNNEL_PX > cave_end and CoralCourse.control_weight(CoralCourse.ramp_out_start()) == 1.0 and CoralCourse.control_weight(CoralCourse.blend_out_start()) == 1.0)
	_check("entrance_ring_is_ahead_of_the_mouth", CoralCourse.entrance_ring_x() < mouth and CoralCourse.entrance_ring_x() > 80.0)
	_check("entrance_ring_is_before_the_tunnel", CoralCourse.entrance_ring_x() < CoralCourse.APPROACH_PX - CoralCourse.RING_HALF_W)
	_check("blend_ends_before_the_tunnel", CoralCourse.blend_in_end() < CoralCourse.APPROACH_SEC)
	_check("tunnel_stays_on_full_glide", CoralCourse.control_weight(CoralCourse.APPROACH_SEC) == 1.0 and CoralCourse.control_weight(CoralCourse.ramp_out_start()) == 1.0)
	# Height is not part of the crossing. The same distance fires at the top and the bottom.
	_check("crossing_ignores_height", CoralCourse.control_weight(CoralCourse.blend_in_start()) == 0.0)


func _check_field() -> void:
	var course := CoralCourse.build(777, 1, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var rings = field._rings
	_check("rings_are_built_with_the_cave", rings != null and rings.visible and rings._in_art != null and rings._in_art.texture != null)
	var start_screen: float = field.position.x + rings.entrance_right(0.0)
	_check("entrance_ring_starts_off_the_right_edge", start_screen > RR.VIEW_W, "right %.1f" % start_screen)
	field._time = CoralCourse.blend_in_start()
	field._distance = CoralCourse.travel(field._time)
	field._scroll_visual()
	var bottom := RR.screen_bottom()
	_check("entrance_ring_spans_the_screen", rings.entrance_top() <= 1.0 and rings.entrance_bottom() >= bottom - 1.0, "top %.1f bot %.1f screen %.1f" % [rings.entrance_top(), rings.entrance_bottom(), bottom])
	_check("entrance_ring_center_meets_the_fish", absf(field.position.x + rings.entrance_center_x(field._time) - RR.PLAYER_X) < 3.0, "screen %.1f" % (field.position.x + rings.entrance_center_x(field._time)))
	_check("ring_center_stays_open", rings.center_is_open())
	_check("exit_ring_uses_the_same_artwork", rings._out_art.texture == rings._in_art.texture and rings._out_art.modulate.g > rings._out_art.modulate.r)
	field._time = 0.0
	field._distance = 0.0
	field._scroll_visual()
	var fish = load("res://scenes/game/fish.gd").new()
	fish.setup("fish_blue", true, Vector2(RR.PLAYER_X, 420.0), "T")
	root.add_child(fish)
	fish.started = true
	var sfx = root.get_node("Sfx")
	var before_in: int = sfx.coral_ring_in_plays
	var before_out: int = sfx.coral_ring_out_plays
	var dt := 1.0 / 60.0
	var fired_at := -1.0
	var fired_y := -1.0
	var high_alive := true
	# Pass the entrance high on the screen. The ring must not kill, and must fire once.
	while field._time < CoralCourse.blend_in_start() + 0.2:
		if fish.velocity.y > 20.0 and fish.position.y > 400.0:
			fish.flap(false)
		var y_before: float = fish.position.y
		field.tick(dt, fish, false)
		fish.tick(dt)
		if field._ring_in_fired and fired_at < 0.0:
			fired_at = field._time
			fired_y = y_before
		if not fish.alive:
			high_alive = false
			break
	_check("entrance_ring_fires_when_its_center_arrives", fired_at >= CoralCourse.blend_in_start() - 0.001 and fired_at < CoralCourse.blend_in_start() + 0.04, "fired %.3f start %.3f" % [fired_at, CoralCourse.blend_in_start()])
	_check("entrance_ring_does_not_kill_a_high_fish", high_alive and fish.alive)
	_check("entrance_crossing_effect_starts_at_the_fish", rings.effect_started(true) and absf(rings.crossing_y() - fired_y) < 1.0, "fx %.1f fish %.1f" % [rings.crossing_y(), fired_y])
	_check("entrance_swoosh_plays_once", sfx.coral_ring_in_plays == before_in, "plays %d" % (sfx.coral_ring_in_plays - before_in))
	var again: int = sfx.coral_ring_in_plays
	field._note_rings()
	_check("entrance_ring_does_not_fire_twice", sfx.coral_ring_in_plays == again and field.rings_fired().x == 1)
	# Jump to the exit ring, through its opening.
	fish.position.y = rings.exit_center_y()
	fish.velocity.y = 0.0
	field._time = CoralCourse.blend_out_start() - 0.05
	field._distance = CoralCourse.travel(field._time)
	field._phase = "run"
	var low_alive := true
	var out_at := -1.0
	var out_y := -1.0
	while field._time < CoralCourse.blend_out_start() + 0.2:
		var y_before: float = fish.position.y
		field.tick(dt, fish, false)
		if field._ring_out_fired and out_at < 0.0:
			out_at = field._time
			out_y = y_before
		if not fish.alive:
			low_alive = false
			break
	_check("exit_ring_fires_when_the_fish_is_inside", out_at > 0.0 and out_at <= CoralCourse.blend_out_start() + 0.04 and rings.exit_contains(out_y), "fired %.3f start %.3f" % [out_at, CoralCourse.blend_out_start()])
	_check("exit_ring_does_not_kill_a_low_fish", low_alive)
	_check("exit_crossing_effect_starts_at_the_fish", rings.effect_started(false) and absf(rings.crossing_y() - out_y) < 1.0, "fx %.1f fish %.1f" % [rings.crossing_y(), out_y])
	_check("exit_swoosh_plays_once", sfx.coral_ring_out_plays == before_out)
	# Same crossing at 120 Hz lands on the same cave time, within one tick.
	field.stop()
	field.begin(course)
	var crossed := -1.0
	var dt2 := 1.0 / 120.0
	while field._time < CoralCourse.blend_in_start() + 0.2:
		field.tick(dt2, fish, false)
		if field._ring_in_fired:
			crossed = field._time
			break
	_check("ring_crossing_matches_at_120hz", crossed >= CoralCourse.blend_in_start() - 0.001 and crossed < CoralCourse.blend_in_start() + 0.02, "crossed %.4f" % crossed)
	# Muted effects stay quiet, and the ring still fires.
	var bus := AudioServer.get_bus_index("Master")
	var was := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	var muted_before: int = sfx.coral_ring_in_plays
	field.stop()
	field.begin(course)
	field._time = CoralCourse.blend_in_start()
	field._distance = CoralCourse.entrance_ring_x()
	field._note_rings()
	_check("muted_ring_sound_stays_quiet", sfx.coral_ring_in_plays == muted_before and field._ring_in_fired)
	AudioServer.set_bus_mute(bus, was)
	field.queue_free()
	fish.queue_free()
	await process_frame


func _check_diagnostic() -> void:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved_seed: int = session.course_seed
	var saved_practice: bool = session.practice_daily
	EventLab.engage("coral", 1, 4242)
	session.match_mode = "unlimited"
	session.course_seed = 4242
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
	session.practice_daily = true
	game._setup_harpoons()
	game._prewarm_pipes()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.alive = true
	game.player.started = true
	if game._events == null or game._coral_field == null:
		_check("diagnostic_boots_coral", false)
		EventLab.disarm()
		game.free()
		return
	game._events.lab_begin("coral")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	# The lab may still be waiting for a clear corridor. Force the intro the
	# same way the event does once the corridor is clear.
	if game._coral_field._phase == "off":
		game._events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
		game._synced_state = GameplayEvents.State.NORMAL
		game._sync_events()
	_check("diagnostic_coral_is_engaged", EventLab.engaged() and EventLab.kind == "coral" and game._coral_field._phase != "off", "phase %s" % game._coral_field._phase)
	var field = game._coral_field
	var fish = game.player
	var dt := 1.0 / 60.0
	fish.position.y = 420.0
	fish.velocity.y = 0.0
	var in_seen := false
	var weight_before := true
	var guard := 0
	while field._time < CoralCourse.blend_in_end() + 0.05 and guard < 800:
		guard += 1
		if fish.velocity.y > 40.0 and fish.position.y > 430.0:
			fish.flap(false)
		game._physics_process(dt)
		if field._time < CoralCourse.blend_in_start() - 0.02 and game._coral_weight() > 0.0:
			weight_before = false
		if field._ring_in_fired:
			in_seen = true
	_check("diagnostic_entrance_ring_starts_the_handover", in_seen and weight_before and game._coral_weight() >= 1.0 and fish.alive, "in %s before %s w %.2f alive %s t %.2f" % [in_seen, weight_before, game._coral_weight(), fish.alive, field._time])
	_check("diagnostic_entrance_crossing_effect", field._rings.effect_started(true) and field._rings._in_art.texture != null)
	# Hold through the tunnel is the cave's own flight. Jump the clock to just
	# before the exit ring and let the game cross it.
	field._hit = true
	field._time = CoralCourse.blend_out_start() - 0.08
	field._distance = CoralCourse.travel(field._time)
	# The exit state began when the tunnel ended. The ring is later, in open water.
	game._events.debug_force_state(GameplayEvents.State.CORAL_EXIT)
	game._synced_state = GameplayEvents.State.CORAL_ACTIVE
	game._sync_events()
	game._events.phase_time = field._time - CoralCourse.ramp_out_start()
	fish.position.y = field._rings.exit_center_y()
	fish.velocity.y = 0.0
	game._input(_press(true))
	var out_seen := false
	guard = 0
	while field._time < CoralCourse.blend_out_end() + 0.08 and fish.alive and guard < 800:
		guard += 1
		game._physics_process(dt)
		if field._ring_out_fired:
			out_seen = true
	game._input(_press(false))
	_check("diagnostic_exit_ring_returns_the_tap", out_seen and game._coral_weight() == 0.0 and not game._flap_suppressed() and fish.alive, "out %s w %.2f alive %s hint %s" % [out_seen, game._coral_weight(), fish.alive, field._hint.text])
	_check("diagnostic_exit_crossing_effect", field._rings.effect_started(false))
	_check("diagnostic_exit_hint_is_tap_to_swim", field._hint.text == CoralField.EXIT_HINT)
	game._input(_press(true))
	_check("diagnostic_tap_after_the_exit_ring_flaps", is_equal_approx(fish.velocity.y, -RR.FLAP), "vy %.1f" % fish.velocity.y)
	game._input(_press(false))
	game.free()
	EventLab.disarm()
	session.match_mode = saved_mode
	session.course_seed = saved_seed
	session.practice_daily = saved_practice
	await process_frame


func _press(pressed: bool) -> InputEvent:
	var touch := InputEventScreenTouch.new()
	touch.pressed = pressed
	touch.position = Vector2(300.0, 480.0)
	return touch
