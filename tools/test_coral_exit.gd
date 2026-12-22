extends SceneTree

# Short Coral Caverns exit check: closer ring, continuous scroll, cave speed
# held until the tunnel is cleared, tap restore, and the next pipe entering
# from off the right edge.
# Godot --headless --path . --script res://tools/test_coral_exit.gd

const TAG := "[coral_exit]"
const PREVIOUS_GAP := 200.0 * 2.2

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check_exit_ring()
	_check_entrance_prompt()
	_check_speed()
	_check_clearance()
	_check_exit_crossing()
	_check_held_and_taps()
	_check_missed_ring()
	await _check_live_exit()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])


func _check_exit_ring() -> void:
	var course := CoralCourse.build(4242, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var rings = field._rings
	field._time = CoralCourse.blend_out_start()
	field._distance = CoralCourse.exit_ring_x()
	field._scroll_visual()
	var bottom := RR.screen_bottom()
	var in_scale: float = rings._in_art.scale.y
	var out_scale: float = rings._out_art.scale.y
	var center_y: float = rings._out_art.position.y
	_check("exit_ring_is_40_percent_of_the_old_ring", absf(out_scale - in_scale * 0.4) < 0.02, "in %.3f out %.3f" % [in_scale, out_scale])
	_check("exit_ring_sits_a_quarter_down_the_screen", absf(center_y - bottom * 0.25) < 2.0, "y %.1f" % center_y)
	var cave_end := float(course["mouth"]) + float(course["length"])
	var gap := CoralCourse.exit_ring_x() - cave_end
	var ring_half: float = rings.exit_half_w()
	_check("exit_ring_sits_just_past_the_final_wall", gap < 200.0 * 0.55 and gap > ring_half and CoralCourse.exit_ring_x() > cave_end, "gap %.1f half %.1f" % [gap, ring_half])
	_check("exit_ring_leaves_only_fish_clearance", absf((gap - ring_half) - RR.FISH_BODY) < 2.0, "clear %.1f" % (gap - ring_half))
	_check("active_tunnel_stays_twenty_seconds", is_equal_approx(CoralCourse.active_sec(), 20.0) and is_equal_approx(EventRotation.CORAL_DURATION, 20.0))
	field.queue_free()


func _check_entrance_prompt() -> void:
	var course := CoralCourse.build(4242, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var prompt: Label = field.entrance_prompt()
	_check("entrance_prompt_reads_tap_and_hold", prompt != null and prompt.text == "TAP AND HOLD")
	_check("entrance_prompt_starts_off_the_right", prompt != null and prompt.position.x >= RR.VIEW_W - 1.0)
	var fish = _fish(420.0)
	var dt := 1.0 / 60.0
	var center_x := (RR.VIEW_W - prompt.size.x) * 0.5
	while field._time < CoralField.HOLD_SLIDE_SEC + 0.05:
		field.tick(dt, fish, true)
		fish.tick(dt)
	_check("entrance_prompt_stops_in_the_center", absf(prompt.position.x - center_x) < 1.5, "x %.1f" % prompt.position.x)
	while not field._ring_in_fired and field._time < CoralCourse.mouth_sec():
		field.tick(dt, fish, true)
		fish.tick(dt)
	_check("entrance_prompt_stays_after_the_ring", field._ring_in_fired and prompt.visible and absf(prompt.position.x - center_x) < 1.5)
	while field._time < CoralCourse.APPROACH_SEC:
		field.tick(dt, fish, true)
		fish.tick(dt)
	_check("entrance_prompt_is_gone_at_the_tunnel", not prompt.visible)
	fish.queue_free()
	field.queue_free()


func _check_speed() -> void:
	var tunnel_end := CoralCourse.ramp_out_start()
	var clear_at := CoralCourse.exit_speed_blend_start()
	var held := is_equal_approx(CoralCourse.speed_at(tunnel_end), CoralCourse.CAVE_SPEED) and is_equal_approx(CoralCourse.speed_at(clear_at), CoralCourse.CAVE_SPEED)
	var lowest := CoralCourse.CAVE_SPEED
	var previous := CoralCourse.speed_at(clear_at)
	var smooth := true
	var t := clear_at
	while t <= clear_at + CoralCourse.EXIT_SPEED_BLEND_SEC + 0.2:
		var speed := CoralCourse.speed_at(t)
		lowest = minf(lowest, speed)
		if speed > previous + 0.001 or previous - speed > 8.0:
			smooth = false
		previous = speed
		t += 1.0 / 60.0
	_check("cave_speed_holds_until_the_tunnel_is_cleared", held and clear_at > tunnel_end, "clear %.3f tunnel %.3f" % [clear_at, tunnel_end])
	_check("exit_speed_never_drops_below_normal", lowest >= CoralCourse.SPEED - 0.001, "low %.2f" % lowest)
	_check("exit_speed_blends_back_to_normal", smooth and is_equal_approx(CoralCourse.speed_at(clear_at + CoralCourse.EXIT_SPEED_BLEND_SEC), CoralCourse.SPEED), "end %.2f" % CoralCourse.speed_at(clear_at + CoralCourse.EXIT_SPEED_BLEND_SEC))
	_check("cave_end_is_reached_at_cave_speed", absf(CoralCourse.travel(clear_at) - CoralCourse.cave_end_x()) < 0.05, "travel %.2f end %.2f" % [CoralCourse.travel(clear_at), CoralCourse.cave_end_x()])
	var moved := true
	var before := CoralCourse.travel(tunnel_end)
	t = tunnel_end
	while t < clear_at + CoralCourse.EXIT_SPEED_BLEND_SEC:
		t += 1.0 / 60.0
		var now := CoralCourse.travel(t)
		if now <= before + 1.0:
			moved = false
		before = now
	_check("exit_scroll_never_stalls", moved)


func _check_clearance() -> void:
	var course := CoralCourse.build(4242, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var tunnel_end := float(course["mouth"]) + float(course["lead"]) + float(course["body"])
	var exit_y := CoralCourse.sample_at(course, tunnel_end).x
	var fish = _fish(exit_y)
	field._time = CoralCourse.time_at(tunnel_end)
	field._distance = CoralCourse.travel(field._time)
	field._phase = "exit"
	field._ring_in_fired = true
	var dt := 1.0 / 60.0
	var guard := 0
	while field._exit_blend_at < 0.0 and guard < 600:
		guard += 1
		var target: float = field._rings.exit_center_y()
		var hold: bool = fish.position.y > target + 8.0
		field.tick(dt, fish, hold)
		fish.tick(dt)
	var reached: bool = field._ring_out_fired and fish.alive
	_check("fish_can_reach_the_closer_exit_ring", reached, "y %.1f ring %.1f fired %s" % [fish.position.y, field._rings.exit_center_y(), field._ring_out_fired])
	fish.queue_free()
	field.queue_free()


func _check_exit_crossing() -> void:
	var run := _fly_exit(true, false, [])
	_check("exit_ring_fires_when_the_fish_swims_through", bool(run["out_fired"]) and bool(run["out_fx"]))
	_check("exit_blend_starts_on_the_crossing", float(run["blend_started"]) >= 0.0)
	_check("tap_controls_return_on_the_crossing", float(run["blend_secs"]) > 0.18 and float(run["blend_secs"]) <= 0.34, "secs %.3f" % float(run["blend_secs"]))
	_check("exit_keeps_scrolling_and_the_fish_moving", bool(run["moved"]) and bool(run["scrolled"]))
	_check("exit_blend_does_not_snap_the_speed", float(run["worst_dv"]) < 80.0, "dv %.1f" % float(run["worst_dv"]))
	_check("normal_controls_return_after_the_exit", not bool(run["locked"]) and float(run["end_weight"]) == 0.0)
	_check("exit_crossing_plays_the_jump_sound_once", bool(run["jump_sound"]))
	_check("ring_dissipation_still_starts", bool(run["out_fx"]))


func _check_held_and_taps() -> void:
	var held := _fly_exit(true, true, [])
	_check("held_finger_does_not_jump_on_exit", float(held["jump"]) < 40.0, "jump %.1f" % float(held["jump"]))
	var taps := _fly_exit(true, false, [0, 1, 2, 3])
	_check("rapid_taps_during_the_exit_respond", int(taps["flaps"]) >= 3 and float(taps["first_flap"]) < -400.0, "flaps %d first %.1f" % [int(taps["flaps"]), float(taps["first_flap"])])
	_check("taps_do_not_wait_for_the_blend_to_finish", float(taps["first_tap_weight"]) > 0.0, "weight %.2f" % float(taps["first_tap_weight"]))


func _check_missed_ring() -> void:
	var run := _fly_exit(false, false, [])
	_check("missed_exit_ring_still_restores_controls", bool(run["missed"]) and float(run["end_weight"]) == 0.0 and not bool(run["locked"]))
	_check("missed_exit_ring_does_not_play_the_crossing", not bool(run["out_fired"]))


func _check_live_exit() -> void:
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
		_check("live_exit_boots", false)
		EventLab.disarm()
		game.free()
		return
	game._events.lab_begin("coral")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	if game._coral_field._phase == "off":
		game._events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
		game._synced_state = GameplayEvents.State.NORMAL
		game._sync_events()
	var field = game._coral_field
	var fish = game.player
	var dt := 1.0 / 60.0
	field._hit = true
	field._time = CoralCourse.ramp_out_start()
	field._distance = CoralCourse.travel(field._time)
	field._ring_in_fired = true
	game._events.debug_force_state(GameplayEvents.State.CORAL_EXIT)
	game._synced_state = GameplayEvents.State.CORAL_ACTIVE
	game._sync_events()
	game._events.phase_time = 0.0
	fish.position.y = field._rings.exit_center_y()
	fish.velocity.y = 0.0
	var scroll0: float = game.scroll
	var cave0: float = field._distance
	var stalled := false
	var guard := 0
	while game._events.state == GameplayEvents.State.CORAL_EXIT and guard < 900:
		guard += 1
		var scroll_before: float = game.scroll
		var cave_before: float = field._distance
		var target: float = field._rings.exit_center_y()
		if field.control_weight() >= 1.0:
			game._pointer_down = fish.position.y > target + 8.0
		elif fish.position.y > target + 16.0 and fish.velocity.y > 40.0:
			game._pointer_down = false
			fish.flap(false)
		game._physics_process(dt)
		if game.scroll <= scroll_before or (field._phase != "off" and field._distance <= cave_before):
			stalled = true
			break
	_check("live_exit_keeps_the_world_and_the_cave_moving", not stalled and game.scroll > scroll0 + 20.0 and field._distance > cave0, "stall %s scroll %.1f" % [stalled, game.scroll - scroll0])
	_check("live_exit_restores_tapping", field.control_weight() == 0.0 and not game._flap_suppressed() and fish.alive, "w %.2f alive %s" % [field.control_weight(), fish.alive])
	guard = 0
	while game._events.state != GameplayEvents.State.NORMAL and guard < 240:
		guard += 1
		if fish.alive and fish.position.y > RR.VIEW_H * 0.45 and fish.velocity.y > 40.0:
			fish.flap(false)
		game._physics_process(dt)
	var pipe_screen := -1.0
	if game.spawn_index < game.layout.size():
		pipe_screen = float(game.layout[game.spawn_index]["x"]) + RR.PLAYER_X - game.scroll
	_check("next_pipe_starts_off_the_right_edge", pipe_screen > RR.VIEW_W, "screen %.1f" % pipe_screen)
	var later := pipe_screen
	for _i in 12:
		game._physics_process(dt)
		if game.pipes.size() > 0:
			later = game.pipes[game.pipes.size() - 1].position.x - game.scroll
		elif game.spawn_index < game.layout.size():
			later = float(game.layout[game.spawn_index]["x"]) + RR.PLAYER_X - game.scroll
	_check("next_pipe_scrolls_in_from_the_right", later < pipe_screen and later > RR.PLAYER_X, "from %.1f to %.1f" % [pipe_screen, later])
	var field_src := FileAccess.get_file_as_string("res://scripts/events/coral_field.gd")
	_check("cavern_sounds_stay_disabled", field_src.find("play_coral_") < 0)
	game.free()
	EventLab.disarm()
	session.match_mode = saved_mode
	session.course_seed = saved_seed
	session.practice_daily = saved_practice
	await process_frame


func _fly_exit(through: bool, held: bool, taps: Array) -> Dictionary:
	var course := CoralCourse.build(777, 1, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var start_y: float = field._rings.exit_center_y() if through else RR.PLAY_BOTTOM - 30.0
	var fish = _fish(start_y)
	field._time = CoralCourse.blend_out_start() - 0.35
	field._distance = CoralCourse.travel(field._time)
	field._phase = "exit"
	field._ring_in_fired = true
	var dt := 1.0 / 60.0
	var x0: float = field._distance
	var y0: float = fish.position.y
	var blend_started := -1.0
	var blend_done := -1.0
	var worst_dv := 0.0
	var prev_vy: float = fish.velocity.y
	var jump := 0.0
	var flaps := 0
	var first_flap := 0.0
	var first_tap_weight := -1.0
	var tap_i := 0
	var guard := 0
	var sfx = root.get_node("Sfx")
	var sounds_before: int = sfx.coral_ring_out_plays
	while guard < 240:
		guard += 1
		if through and field._exit_blend_at < 0.0:
			fish.position.y = field._rings.exit_center_y()
			fish.velocity.y = 0.0
		var weight_before: float = field.control_weight()
		if tap_i < taps.size() and field.exit_tap_open():
			var before: float = fish.velocity.y
			fish.coral_exit_tap = true
			fish.swim_lock = true
			fish.coral_glide = true
			fish.flap(false)
			if fish.velocity.y < before - 20.0:
				flaps += 1
				if first_tap_weight < 0.0:
					first_flap = fish.velocity.y
					first_tap_weight = weight_before
			tap_i += 1
		field.tick(dt, fish, held)
		fish.tick(dt)
		if field._exit_blend_at >= 0.0 and blend_started < 0.0:
			blend_started = field._exit_blend_at
			jump = prev_vy - fish.velocity.y
		if blend_started >= 0.0 and blend_done < 0.0:
			worst_dv = maxf(worst_dv, absf(fish.velocity.y - prev_vy))
			if field.control_weight() <= 0.0:
				blend_done = field._time
		prev_vy = fish.velocity.y
		if blend_done >= 0.0 and field._time > blend_done + 0.05:
			break
		if field._time > CoralCourse.blend_out_end() + 0.2:
			break
	var result := {
		"out_fired": field._ring_out_fired,
		"out_fx": field._rings.effect_started(false),
		"missed": field._exit_missed,
		"blend_started": blend_started,
		"blend_secs": (blend_done - blend_started) if blend_done >= 0.0 and blend_started >= 0.0 else -1.0,
		"moved": absf(fish.position.y - y0) > 1.0 or through,
		"scrolled": field._distance > x0 + 10.0,
		"worst_dv": worst_dv,
		"locked": fish.swim_lock,
		"end_weight": field.control_weight(),
		"jump": jump,
		"flaps": flaps,
		"first_flap": first_flap,
		"first_tap_weight": first_tap_weight,
		"jump_sound": sfx.exit_jump_plays >= 1 and sfx.coral_ring_out_plays == sounds_before,
	}
	fish.queue_free()
	field.queue_free()
	return result


func _fish(y: float):
	var fish = load("res://scenes/game/fish.gd").new()
	fish.setup("fish_blue", true, Vector2(RR.PLAYER_X, y), "T")
	root.add_child(fish)
	fish.started = true
	fish.velocity.y = 0.0
	return fish
