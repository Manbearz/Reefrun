extends SceneTree

# The hand-over between tap to jump and the Coral Caverns hold to rise, on the
# way into the cave and on the way out of it. The real ReefFish flies under the
# real CoralField, and the input goes through the same EventInput rules the game
# uses, so what is checked is what a player gets.
# Godot --headless --path . --script res://tools/test_coral_transition.gd

const TAG := "[coral_transition]"
const SKIN := "fish_blue"

var _failed := 0
var _field: CoralField
var _course: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_course = CoralCourse.build(4242, 2, 1)
	_field = CoralField.new()
	root.add_child(_field)
	_check_weight()
	_check_pure_steps()
	_check_gates()
	_check_entering()
	_check_exiting()
	_check_input_parity()
	_check_ghost_replay()
	_check_instruction()
	_check_whole_events()
	_field.queue_free()
	await _check_game()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])


# -- the weight -------------------------------------------------------------

func _check_weight() -> void:
	var mouth := CoralCourse.mouth_sec()
	var start := CoralCourse.blend_in_start()
	var out_start := CoralCourse.blend_out_start()
	var out_end := CoralCourse.blend_out_end()
	_check("blend_starts_when_the_entrance_ring_is_crossed", absf(start - (mouth - CoralCourse.BLEND_IN_SEC)) < 0.01 and absf(CoralCourse.travel(start) - CoralCourse.entrance_ring_x()) < 0.05 and start > 0.0, "start %.3f mouth %.3f" % [start, mouth])
	_check("blend_finishes_before_the_tunnel", absf(CoralCourse.blend_in_end() - mouth) < 0.01 and CoralCourse.blend_in_end() < CoralCourse.APPROACH_SEC - 0.2 and CoralCourse.control_weight(CoralCourse.blend_in_end()) == 1.0, "end %.3f mouth %.3f tunnel %.3f" % [CoralCourse.blend_in_end(), mouth, CoralCourse.APPROACH_SEC])
	_check("blend_is_normal_before_it_starts", CoralCourse.control_weight(0.0) == 0.0 and CoralCourse.control_weight(start - 0.001) == 0.0 and CoralCourse.control_weight(start) == 0.0)
	_check("blend_is_the_glide_before_the_tunnel", CoralCourse.control_weight(CoralCourse.APPROACH_SEC) == 1.0 and CoralCourse.control_weight(out_start) == 1.0)
	_check("exit_blend_starts_at_the_exit_ring", absf(CoralCourse.travel(out_start) - CoralCourse.exit_ring_x()) < 0.05 and out_start > CoralCourse.ramp_out_start() and CoralCourse.control_weight(CoralCourse.ramp_out_start()) == 1.0)
	_check("blend_is_the_glide_through_the_tunnel", CoralCourse.control_weight(CoralCourse.APPROACH_SEC + 10.0) == 1.0)
	_begin_field(out_start, "exit")
	_field._cross_y = _field._rings.exit_center_y()
	_field._note_rings(_field._cross_y)
	var exit_done := out_start + CoralCourse.EXIT_BLEND_SEC
	_field._time = exit_done
	_field._distance = CoralCourse.travel(exit_done)
	_check("blend_is_normal_after_the_exit_ring", _field._ring_out_fired and _field.control_weight() == 0.0 and CoralCourse.control_weight(out_start) == 1.0)
	# The glide stays through the exit funnel. The short hand-back starts at the ring.
	var funnel := CoralCourse.travel(CoralCourse.exit_speed_blend_start()) - CoralCourse.travel(CoralCourse.ramp_out_start())
	var cave_tail := CoralCourse.cave_end_x() - CoralCourse.travel(CoralCourse.ramp_out_start())
	_check("blend_out_covers_the_exit_funnel", absf(funnel - cave_tail) < 0.05 and funnel + 0.05 >= CoralCourse.FUNNEL_PX + CoralCourse.RUNOUT_PX and out_end < CoralCourse.ramp_out_start() + GameplayEvents.coral_tail_secs() + 0.001, "funnel %.2f end %.2f" % [funnel, out_end - out_start])
	# Smooth: monotone, and no step bigger than a smoothstep allows.
	var monotone := true
	var worst := 0.0
	var worst_kink := 0.0
	var previous := 0.0
	var previous_step := 0.0
	var t := 0.0
	var dt := 1.0 / 240.0
	var rising := true
	while t < out_end + 0.5:
		var w := CoralCourse.control_weight(t)
		var step := w - previous
		if t > out_start and rising:
			rising = false
			previous_step = 0.0
		if rising and step < -1.0e-9:
			monotone = false
		if not rising and step > 1.0e-9:
			monotone = false
		worst = maxf(worst, absf(step))
		worst_kink = maxf(worst_kink, absf(step - previous_step))
		previous_step = step
		previous = w
		t += dt
	# A smoothstep over one second climbs at most 1.5 per second.
	# The second difference of a smoothstep over one second is at most 6 dt^2.
	# A kink in the slope would be at least ten times that.
	_check("blend_is_monotone_and_smooth", monotone and worst < 1.55 * dt and worst_kink < 6.5 * dt * dt, "step %.5f kink %.6f" % [worst, worst_kink])


# -- the pure steps ---------------------------------------------------------

func _check_pure_steps() -> void:
	var same := true
	var normal := true
	var dt := 1.0 / 60.0
	for held in [false, true]:
		for vy in [-460.0, -200.0, 0.0, 30.0, 200.0, 442.0]:
			var a := CoralCourse.blend_step(400.0, vy, held, dt, 1.0)
			var b := CoralCourse.step(400.0, vy, held, dt)
			if a != b:
				same = false
		for vy in [-573.0, -300.0, 0.0, 300.0, 900.0, 1040.0]:
			var c := CoralCourse.blend_step(400.0, vy, held, dt, 0.0)
			var next := minf(vy + RR.GRAVITY * dt, RR.TERMINAL)
			if not is_equal_approx(c.y, next) or not is_equal_approx(c.x, 400.0 + next * dt):
				normal = false
	_check("handover_at_full_weight_is_the_glide", same)
	_check("handover_at_zero_weight_is_normal_flight", normal)
	var taps := true
	for vy in [-573.0, -300.0, 0.0, 400.0]:
		if CoralCourse.tap_velocity(vy, 0.0) != -RR.FLAP:
			taps = false
		if CoralCourse.tap_velocity(vy, 1.0) != vy:
			taps = false
		var half := CoralCourse.tap_velocity(vy, 0.5)
		if half > vy or half < -RR.FLAP - 0.001:
			taps = false
	_check("tap_shrinks_as_the_glide_takes_over", taps)
	# A tap and a held screen never add up to more than one push: at any weight
	# the tap closes (1 - w) of the way to a full flap and the thrust is w of the
	# glide's.
	var never_both := true
	for i in 21:
		var w := float(i) / 20.0
		var vy := 250.0
		var tapped := CoralCourse.tap_velocity(vy, w)
		var share := (vy - tapped) / (vy + RR.FLAP)
		if share > (1.0 - w) + 0.0001:
			never_both = false
		var thrust := CoralCourse.blend_step(400.0, vy, true, dt, w).y - CoralCourse.blend_step(400.0, vy, false, dt, w).y
		var full := CoralCourse.step(400.0, vy, true, dt).y - CoralCourse.step(400.0, vy, false, dt).y
		if absf(thrust) > absf(full) * w + 0.0001:
			never_both = false
	_check("tap_and_thrust_never_both_full", never_both)
	var continuous := true
	for i in 40:
		var w0 := float(i) / 40.0
		var w1 := float(i + 1) / 40.0
		for held in [false, true]:
			var a := CoralCourse.blend_step(400.0, -200.0, held, dt, w0)
			var b := CoralCourse.blend_step(400.0, -200.0, held, dt, w1)
			if absf(a.y - b.y) > 20.0 * dt * 60.0:
				continuous = false
	_check("handover_step_is_continuous_in_the_weight", continuous)
	var cage_ok := CoralCourse.cage_blend(60.0, -100.0, 1.0) == CoralCourse.cage(60.0, -100.0) and CoralCourse.cage_blend(900.0, 100.0, 1.0) == CoralCourse.cage(900.0, 100.0)
	var eased := CoralCourse.cage_blend(60.0, -100.0, 0.0) == Vector2(60.0, -100.0) and CoralCourse.cage_blend(RR.screen_bottom() - 1.0, 50.0, 0.0) == Vector2(RR.screen_bottom() - 1.0, 50.0)
	_check("cage_eases_in_and_matches_at_full_weight", cage_ok and eased)
	# A fish outside the cage is moved at most EXIT_GUARD_SPEED, never snapped.
	var guard := CoralCourse.exit_guard(RR.PLAY_TOP - 30.0, -50.0, dt)
	_check("exit_guard_eases_a_fish_back", guard.x > RR.PLAY_TOP - 30.0 and guard.x - (RR.PLAY_TOP - 30.0) <= CoralCourse.EXIT_GUARD_SPEED * dt + 0.0001 and guard.y == 0.0 and CoralCourse.exit_guard(400.0, -50.0, dt) == Vector2(400.0, -50.0))


# -- who gets the tap and who gets the press --------------------------------

func _check_gates() -> void:
	var down := _press("touch", true)
	var up := _press("mouse", false)
	var motion := InputEventMouseMotion.new()
	# Not in the event at all: taps always flap.
	var plain := not EventInput.tap_ignored(false, false, 0.0) and not EventInput.edge_used_by_glide(false, 1.0, down)
	# The event owns the controls. A tap flaps until the glide is fully in charge.
	var entering := not EventInput.tap_ignored(true, true, 0.0) and not EventInput.tap_ignored(true, true, 0.6) and EventInput.tap_ignored(true, true, 1.0)
	var presses_kept := not EventInput.edge_used_by_glide(true, 0.0, down) and not EventInput.edge_used_by_glide(true, 0.99, up) and EventInput.edge_used_by_glide(true, 1.0, down) and EventInput.edge_used_by_glide(true, 1.0, up) and not EventInput.edge_used_by_glide(true, 1.0, motion)
	# The dive and the shark still own the taps, whatever the cave says.
	var other := EventInput.tap_ignored(true, false, 0.0)
	_check("taps_flap_until_the_glide_is_in_charge", plain and entering and presses_kept and other)
	var coral_events := GameplayEvents.new()
	coral_events.debug_force_state(GameplayEvents.State.CORAL_EXIT)
	coral_events.phase_time = CoralCourse.blend_out_end() - CoralCourse.blend_out_start() + 0.05
	_begin_field(CoralCourse.blend_out_start(), "exit")
	_field._cross_y = _field._rings.exit_center_y()
	_field._note_rings(_field._cross_y)
	_field._time = CoralCourse.blend_out_start() + CoralCourse.EXIT_BLEND_SEC + 0.05
	var after_funnel := coral_events.coral_controls() and not EventInput.tap_ignored(coral_events.suppresses_flap(), coral_events.coral_controls(), _field.control_weight())
	_check("first_tap_after_the_funnel_flaps_at_once", after_funnel)


# -- a rig that flies a fish the way the game does --------------------------
#
# Each tick is what game.gd does: the field advances the cave and integrates the
# player with the held screen, then the player's own tick runs, which is normal
# swimming whenever the cave has handed the fish back. Presses and releases come
# between ticks, through the same EventInput rules, as touch or as mouse.

func _press(device: String, pressed: bool) -> InputEvent:
	if device == "mouse":
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = pressed
		return mouse
	var touch := InputEventScreenTouch.new()
	touch.pressed = pressed
	return touch


func _exit_y() -> float:
	if _field != null and _field._rings != null:
		return _field._rings.exit_center_y()
	return RR.screen_bottom() * 0.25


func _fish(y: float, vy: float, player := true):
	# Loaded here, not named, because the fish script needs the autoloads.
	var script = load("res://scenes/game/fish.gd")
	var fish = script.new()
	fish.setup(SKIN, player, Vector2(RR.PLAYER_X, y), "T")
	root.add_child(fish)
	fish.started = true
	fish.velocity.y = vy
	if not player:
		fish.control = script.CTRL_PLAYBACK
	return fish


var _begun: Dictionary = {}


func _begin_field(start: float, phase: String) -> void:
	# The cave is built once per course. A run only sets the clock again.
	if not is_same(_begun, _course) or _field._phase == "off":
		_field.begin(_course)
		_begun = _course
	_field._coin_taken.fill(0)
	_field._time = start
	_field._distance = CoralCourse.travel(start)
	_field._phase = phase
	_field._hit = false
	_field._ring_in_fired = false
	_field._ring_out_fired = false
	_field._exit_missed = false
	_field._exit_blend_at = -1.0
	_field._ring_hint_until = -1.0
	_field._exit_jump_played = false


# events: Array of [time, "down"|"up", device]. A scenario runs from start to
# end seconds on the cave clock at a rate, and returns every tick. down0 is a
# finger that is already on the screen when it starts.
func _fly(start: float, end: float, y0: float, vy0: float, events: Array, rate: int, device := "touch", phase := "intro", down0 := false) -> Dictionary:
	var dt := 1.0 / float(rate)
	_begin_field(start, phase)
	var fish = _fish(y0, vy0)
	var down := down0
	var cursor := 0
	var ticks: Array = []
	var taps: Array = []
	var hits := 0
	var flap_ticks := PackedInt32Array()
	var spans := PackedInt32Array()
	var open := -1
	var n := int(round((end - start) * float(rate)))
	for i in n:
		var now := start + float(i) * dt
		while cursor < events.size() and float(events[cursor][0]) <= now + 1.0e-9:
			var dev: String = events[cursor][2] if events[cursor].size() > 2 else device
			var pressed: bool = events[cursor][1] == "down"
			var event := _press(dev, pressed)
			down = EventInput.pointer_down(event, down)
			if pressed:
				var weight := _field.control_weight()
				if not EventInput.edge_used_by_glide(true, weight, event) and not EventInput.tap_ignored(true, true, weight):
					var before: float = fish.velocity.y
					fish.flap(false)
					# The game records a tap on the tick it is integrated on, which
					# counts from 1, and a hold on the tick it was held during.
					flap_ticks.append(i + 1)
					taps.append({"tick": i, "weight": weight, "before": before, "after": fish.velocity.y})
			cursor += 1
		if _field.tick(dt, fish, down) == "hit":
			hits += 1
		fish.tick(dt)
		var w_now := _field.control_weight()
		var noted := GhostRun.note_hold(spans, open, i + 1, down and w_now > 0.0)
		spans = noted["spans"]
		open = int(noted["open_tick"])
		ticks.append({"t": now + dt, "y": fish.position.y, "vy": fish.velocity.y, "w": w_now, "alive": fish.alive, "locked": fish.swim_lock, "down": down})
	if open >= 0:
		spans.append(open)
		spans.append(n + 1)
	var alive: bool = fish.alive
	var locked: bool = fish.swim_lock
	var glide: bool = fish.coral_glide
	fish.queue_free()
	return {"ticks": ticks, "taps": taps, "hits": hits, "alive": alive, "locked": locked, "glide": glide, "flap_ticks": flap_ticks, "spans": spans, "dt": dt, "y0": y0, "vy0": vy0, "start": start}


# The worst tick to tick change in speed outside the ticks with a tap, and
# whether a tick ever moved the fish further than its speed allows.
func _smoothness(run: Dictionary) -> Dictionary:
	var ticks: Array = run["ticks"]
	var dt: float = run["dt"]
	var tapped := {}
	for tap in run["taps"]:
		tapped[int(tap["tick"])] = true
	var worst_dv := 0.0
	var worst_dy := 0.0
	var prev_y: float = run["y0"]
	var prev_vy: float = run["vy0"]
	var band := 0
	for i in ticks.size():
		var tick: Dictionary = ticks[i]
		var y: float = tick["y"]
		var vy: float = tick["vy"]
		var edge := y < RR.PLAY_TOP + 40.0 or y > RR.PLAY_BOTTOM - 52.0
		if edge:
			band += 1
		elif not tapped.has(i):
			worst_dv = maxf(worst_dv, absf(vy - prev_vy) / dt)
		if not edge:
			worst_dy = maxf(worst_dy, absf(y - prev_y - vy * dt))
		prev_y = y
		prev_vy = vy
	return {"accel": worst_dv, "drift": worst_dy, "edge_ticks": band}


func _last(run: Dictionary) -> Dictionary:
	return run["ticks"][run["ticks"].size() - 1]


func _at(run: Dictionary, t: float) -> Dictionary:
	var best: Dictionary = run["ticks"][0]
	for tick in run["ticks"]:
		if absf(float(tick["t"]) - t) < absf(float(best["t"]) - t):
			best = tick
	return best


# -- entering ---------------------------------------------------------------

func _check_entering() -> void:
	var s := CoralCourse.blend_in_start()
	var mouth := CoralCourse.mouth_sec()
	# The most the speed may change in a second, anywhere: a held screen at full
	# weight against gravity, and the recovery on top of it.
	var limit := 4600.0
	var scenarios := {
		"holding_already": {"from": s - 0.3, "y": 420.0, "vy": -250.0, "events": [], "down0": true},
		"holding_while_falling": {"from": s - 0.3, "y": 250.0, "vy": 350.0, "events": [], "down0": true},
		"pressing_midway": {"from": s - 0.3, "y": 380.0, "vy": 0.0, "events": [[s + 0.5, "down"]]},
		"releasing": {"from": s, "y": 300.0, "vy": -573.0, "events": []},
		"rapid_taps": {"from": s - 0.3, "y": 420.0, "vy": -100.0, "events": _taps(s - 0.3, 0.13, 14)},
		"tap_then_hold": {"from": s - 0.3, "y": 400.0, "vy": -100.0, "events": [[s - 0.2, "down"], [s - 0.14, "up"], [s + 0.6, "down"]]},
	}
	for rate in [60, 120]:
		for key in scenarios:
			var sc: Dictionary = scenarios[key]
			var run := _fly(float(sc["from"]), mouth + 0.3, float(sc["y"]), float(sc["vy"]), sc["events"], rate, "touch", "intro", bool(sc.get("down0", false)))
			var smooth := _smoothness(run)
			var tap_ok := true
			var tap_detail := ""
			for tap in run["taps"]:
				var w: float = tap["weight"]
				var before: float = tap["before"]
				var after: float = tap["after"]
				var share := (before - after) / (before + RR.FLAP) if before + RR.FLAP > 1.0 else 0.0
				if after > before + 0.0001 or share > (1.0 - w) + 0.001 or after < -RR.FLAP - 0.001:
					tap_ok = false
					tap_detail += " tap@%d w=%.3f %.1f->%.1f" % [tap["tick"], w, before, after]
			var name := "enter_%s_%dhz" % [key, rate]
			_check(name + "_alive_and_clear", bool(run["alive"]) and int(run["hits"]) == 0)
			_check(name + "_speed_changes_smoothly", float(smooth["accel"]) < limit and float(smooth["drift"]) < 0.01, "accel %.0f drift %.4f" % [smooth["accel"], smooth["drift"]])
			_check(name + "_taps_never_stack_on_the_thrust", tap_ok, tap_detail)
	# A finger that is already down counts from the first moment of the hand over:
	# it rises sooner than the same fish with the screen untouched, and it needs
	# no release and press to do so.
	var held := _fly(s - 0.1, s + 0.7, 300.0, -300.0, [], 60, "touch", "intro", true)
	var free := _fly(s - 0.1, s + 0.7, 300.0, -300.0, [], 60)
	var hv := float(_at(held, s + 0.5)["vy"])
	var fv := float(_at(free, s + 0.5)["vy"])
	_check("enter_held_screen_counts_without_a_new_press", hv < fv - 120.0 and (held["taps"] as Array).is_empty(), "held %.0f free %.0f %s %s" % [hv, fv, _at(held, s + 0.5), _at(free, s + 0.5)])
	# A tap that comes in the hand over still lifts the fish at once.
	var tapped := _fly(s - 0.3, s + 0.5, 420.0, 200.0, [[s + 0.2, "down"], [s + 0.26, "up"]], 60)
	var tap: Dictionary = (tapped["taps"] as Array)[0]
	_check("enter_tap_responds_immediately", float(tap["after"]) < float(tap["before"]) - 150.0, "%.0f -> %.0f" % [tap["before"], tap["after"]])
	# From the mouth on the screen is a hold and a tap does nothing.
	var settled := CoralCourse.blend_in_end()
	var late := _fly(settled, settled + 0.4, 420.0, 0.0, [[settled + 0.1, "down"], [settled + 0.15, "up"]], 60)
	_check("enter_taps_are_the_glide_once_the_blend_ends", (late["taps"] as Array).is_empty() and settled < CoralCourse.APPROACH_SEC)
	# The hand over carries the speed in: the velocity is never reset.
	var carried := _fly(s, s + 0.2, 300.0, -400.0, [], 60)
	var first_vy := float(carried["ticks"][0]["vy"])
	var first_y := float(carried["ticks"][0]["y"])
	_check("enter_keeps_the_fish_momentum", absf(first_vy - (-400.0 + RR.GRAVITY / 60.0)) < 1.0 and absf(first_y - (300.0 + first_vy / 60.0)) < 0.01, "vy %.2f y %.2f" % [first_vy, first_y])
	# The fish is flown by the cave only from the first moment of the hand over.
	var early := _fly(s - 0.3, s + 0.2, 300.0, -400.0, [], 60)
	var started_lock := -1.0
	for tick in early["ticks"]:
		if bool(tick["locked"]):
			started_lock = float(tick["t"])
			break
	_check("enter_cave_takes_over_at_the_blend_start", started_lock > s - 0.001 and started_lock < s + 0.03, "locked at %.3f, blend at %.3f" % [started_lock, s])


func _taps(from: float, gap: float, count: int) -> Array:
	var events: Array = []
	for i in count:
		events.append([from + float(i) * gap, "down"])
		events.append([from + float(i) * gap + 0.05, "up"])
	return events


# -- exiting ----------------------------------------------------------------

func _check_exiting() -> void:
	var o := CoralCourse.blend_out_start()
	var e := CoralCourse.blend_out_end()
	var limit := 4600.0
	var scenarios := {
		"holding_through": {"y": _exit_y(), "vy": 0.0, "events": [[o - 0.4, "down"]]},
		"holding_while_rising": {"y": _exit_y(), "vy": -300.0, "events": [[o - 0.4, "down"], [o + 0.7, "up"]]},
		"releasing": {"y": _exit_y(), "vy": 0.0, "events": []},
		"rapid_taps": {"y": _exit_y(), "vy": 0.0, "events": _taps(o - 0.4, 0.15, 16)},
		"falling": {"y": _exit_y(), "vy": 300.0, "events": [[o + 0.3, "down"], [o + 0.6, "up"]]},
	}
	for rate in [60, 120]:
		for key in scenarios:
			var sc: Dictionary = scenarios[key]
			var run := _fly(o - 0.4, e + 0.8, float(sc["y"]), float(sc["vy"]), sc["events"], rate, "touch", "run")
			var smooth := _smoothness(run)
			var name := "exit_%s_%dhz" % [key, rate]
			_check(name + "_speed_changes_smoothly", float(smooth["accel"]) < limit and float(smooth["drift"]) < 0.01, "accel %.0f drift %.4f" % [smooth["accel"], smooth["drift"]])
			_check(name + "_normal_flight_is_back", not bool(run["locked"]) and not bool(run["glide"]))
	# A finger held down through the end of the funnel is not a jump. Once the
	# glide has let go the fish is under gravity alone, tick after tick.
	for rate in [60, 120]:
		var dt := 1.0 / float(rate)
		var run := _fly(o - 0.4, e + 0.8, 560.0, 0.0, [[o - 0.4, "down"]], rate, "touch", "run")
		var quiet := true
		var worst := 0.0
		var previous := float(run["vy0"])
		var after := false
		var checked := 0
		for tick in run["ticks"]:
			if float(tick["w"]) == 0.0 and float(tick["y"]) > RR.PLAY_TOP + 20.0 and float(tick["y"]) < RR.screen_bottom() - 20.0:
				if after:
					var expected := minf(previous + RR.GRAVITY * dt, RR.TERMINAL)
					worst = maxf(worst, absf(float(tick["vy"]) - expected))
					checked += 1
				after = true
			previous = float(tick["vy"])
		quiet = worst < 0.001 and checked > 3
		_check("exit_holding_screen_does_not_jump_%dhz" % rate, quiet, "worst %.4f over %d ticks alive %s last %s mid %s" % [worst, checked, run["alive"], _last(run), _at(run, e)])
	# The first normal tap after the funnel responds at once, from a fish that
	# was held through it.
	var after_run := _fly(o - 0.4, e + 0.8, _exit_y(), 0.0, [[o - 0.4, "down"], [e + 0.1, "up"], [e + 0.3, "down"], [e + 0.36, "up"]], 60, "touch", "run")
	var taps: Array = after_run["taps"]
	var immediate := taps.size() == 1 and absf(float(taps[0]["after"]) + RR.FLAP) < 0.001 and float(taps[0]["weight"]) == 0.0
	_check("exit_first_tap_flaps_at_once", immediate, str(taps))
	# And the tap that lands while the glide is leaving is a smaller push, never
	# a full one on top of the thrust.
	var mid := _fly(o - 0.4, e + 0.5, _exit_y(), 0.0, [[o + 0.2, "down"], [o + 0.26, "up"]], 60, "touch", "run")
	var mid_taps: Array = mid["taps"]
	var share_ok := mid_taps.size() == 1 and float(mid_taps[0]["after"]) < float(mid_taps[0]["before"]) and float(mid_taps[0]["after"]) >= float(mid_taps[0]["before"]) - (float(mid_taps[0]["before"]) + RR.FLAP) * (1.0 - float(mid_taps[0]["weight"])) - 0.001
	_check("exit_tap_in_the_funnel_stays_one_push", share_ok, str(mid_taps))
	# Speed in, speed out: the funnel hands back the velocity it has.
	var exit_run := _fly(o - 0.4, e + 0.2, _exit_y(), -150.0, [], 60, "touch", "run")
	var first: Dictionary = exit_run["ticks"][0]
	_check("exit_keeps_the_fish_momentum", absf(float(first["vy"]) + 150.0) < 40.0 and absf(float(first["y"]) - _exit_y()) < 5.0)


# -- touch and mouse --------------------------------------------------------

func _check_input_parity() -> void:
	var s := CoralCourse.blend_in_start()
	var o := CoralCourse.blend_out_start()
	var mouth := CoralCourse.mouth_sec()
	var enter_events: Array = [[s - 0.2, "down"], [s - 0.1, "up"], [s + 0.3, "down"], [s + 0.36, "up"], [s + 0.6, "down"]]
	var touch_in := _fly(s - 0.3, mouth + 0.4, 420.0, -100.0, enter_events, 60, "touch")
	var mouse_in := _fly(s - 0.3, mouth + 0.4, 420.0, -100.0, enter_events, 60, "mouse")
	var mixed_in := _fly(s - 0.3, mouth + 0.4, 420.0, -100.0, enter_events, 60, "touch")
	_check("enter_touch_and_mouse_fly_the_same", _same_flight(touch_in, mouse_in) and _same_flight(touch_in, mixed_in))
	var exit_events: Array = [[o - 0.4, "down"], [o + 0.5, "up"], [o + 1.2, "down"], [o + 1.26, "up"], [o + 2.0, "down"], [o + 2.05, "up"]]
	var touch_out := _fly(o - 0.4, o + 3.0, 450.0, 0.0, exit_events, 60, "touch", "run")
	var mouse_out := _fly(o - 0.4, o + 3.0, 450.0, 0.0, exit_events, 60, "mouse", "run")
	_check("exit_touch_and_mouse_fly_the_same", _same_flight(touch_out, mouse_out))
	var alternating: Array = []
	for event in enter_events:
		alternating.append([event[0], event[1], "touch" if alternating.size() % 2 == 0 else "mouse"])
	var swapped := _fly(s - 0.3, mouth + 0.4, 420.0, -100.0, alternating, 60)
	_check("enter_touch_then_mouse_fly_the_same", _same_flight(touch_in, swapped))


func _same_flight(a: Dictionary, b: Dictionary) -> bool:
	var ta: Array = a["ticks"]
	var tb: Array = b["ticks"]
	if ta.size() != tb.size():
		return false
	for i in ta.size():
		if float(ta[i]["y"]) != float(tb[i]["y"]) or float(ta[i]["vy"]) != float(tb[i]["vy"]):
			return false
	return (a["taps"] as Array).size() == (b["taps"] as Array).size()


# -- ghosts and frame rates -------------------------------------------------

func _check_ghost_replay() -> void:
	var s := CoralCourse.blend_in_start()
	var mouth := CoralCourse.mouth_sec()
	var events: Array = _taps(s - 0.3, 0.2, 3)
	events.append([s + 0.45, "down"])
	events.append([s + 0.9, "up"])
	events.append([s + 1.1, "down"])
	for rate in [60, 120]:
		var recorded := _fly(s - 0.3, mouth + 0.6, 420.0, -150.0, events, rate)
		var first := _replay(recorded, rate)
		var second := _replay(recorded, rate)
		_check("ghost_replay_is_repeatable_%dhz" % rate, _same_flight(first, second) and (first["ticks"] as Array).size() == (recorded["ticks"] as Array).size())
		# The replay is the same line, one tick late as it always has been.
		var worst := 0.0
		for i in (first["ticks"] as Array).size():
			worst = maxf(worst, absf(float(first["ticks"][i]["y"]) - float(recorded["ticks"][i]["y"])))
		_check("ghost_follows_the_player_through_the_handover_%dhz" % rate, worst < 26.0 and bool(first["alive"]), "worst %.2f px" % worst)
	# 60 and 120 Hz agree about where the fish is at the same moment.
	var a := _fly(s - 0.3, mouth + 0.6, 420.0, -150.0, events, 60)
	var b := _fly(s - 0.3, mouth + 0.6, 420.0, -150.0, events, 120)
	var worst_gap := 0.0
	var worst_w := 0.0
	for tick in a["ticks"]:
		var other := _at(b, float(tick["t"]))
		worst_gap = maxf(worst_gap, absf(float(tick["y"]) - float(other["y"])))
		worst_w = maxf(worst_w, absf(float(tick["w"]) - float(other["w"])))
	_check("handover_agrees_across_physics_rates", worst_gap < 24.0 and worst_w < 0.001, "gap %.2f px weight %.5f" % [worst_gap, worst_w])
	var o := CoralCourse.blend_out_start()
	var out_events: Array = [[o - 0.4, "down"], [o + 0.6, "up"], [o + 1.3, "down"], [o + 1.36, "up"]]
	var c := _fly(o - 0.4, o + 2.5, _exit_y(), 0.0, out_events, 60, "touch", "run")
	var d := _fly(o - 0.4, o + 2.5, _exit_y(), 0.0, out_events, 120, "touch", "run")
	var worst_out := 0.0
	for tick in c["ticks"]:
		worst_out = maxf(worst_out, absf(float(tick["y"]) - float(_at(d, float(tick["t"]))["y"])))
	_check("exit_agrees_across_physics_rates", worst_out < 24.0, "gap %.2f px" % worst_out)


# Plays a recording back the way the game does: the cave integrates the ghost
# with the hold spans, the recorded taps fire as flaps, and the ghost's own tick
# runs whenever the cave has handed it back.
func _replay(recorded: Dictionary, rate: int) -> Dictionary:
	var dt: float = recorded["dt"]
	var run := GhostRun.new()
	run.hold_spans = recorded["spans"]
	run.flap_ticks = recorded["flap_ticks"]
	_begin_field(float(recorded["start"]), "intro")
	var driver = _fish(float(recorded["y0"]), float(recorded["vy0"]))
	var ghost = _fish(float(recorded["y0"]), float(recorded["vy0"]), false)
	var next_flap := 0
	var ticks: Array = []
	var n: int = (recorded["ticks"] as Array).size()
	for i in n:
		# The cave integrates first with the match tick before this frame's
		# increment, i. Then the tick becomes i + 1 and the recorded taps for it
		# fire, and the ghost's own tick runs last, as in game.gd.
		_field.tick(dt, driver, false)
		_field.integrate(ghost, run.hold_at(i), dt, true)
		var match_tick := i + 1
		while next_flap < run.flap_ticks.size() and int(run.flap_ticks[next_flap]) < match_tick:
			next_flap += 1
		if next_flap < run.flap_ticks.size() and int(run.flap_ticks[next_flap]) == match_tick:
			ghost.flap(false)
			next_flap += 1
		ghost.tick(dt)
		ticks.append({"t": float(recorded["start"]) + float(i + 1) * dt, "y": ghost.position.y, "vy": ghost.velocity.y, "w": _field.control_weight()})
	var alive: bool = ghost.alive
	driver.queue_free()
	ghost.queue_free()
	return {"ticks": ticks, "taps": [], "alive": alive}


# -- the instruction --------------------------------------------------------

func _check_instruction() -> void:
	_begin_field(0.0, "intro")
	var hint: Label = _field._hint
	var start := CoralCourse.blend_in_start()
	_field._time = start - 0.05
	_field._distance = CoralCourse.travel(_field._time)
	_field._note_rings()
	_field._fade_banner()
	var hidden_before := hint.modulate.a == 0.0 and not _field._ring_in_fired
	_field._time = start
	_field._distance = CoralCourse.entrance_ring_x()
	_field._note_rings()
	_field._time = start + CoralField.HINT_FADE_IN + 0.05
	_field._fade_banner()
	var shows_text := hint.text.contains("HOLD TO RISE") and hint.text.contains("RELEASE TO DIVE")
	var shown_alpha := hint.modulate.a
	_field._time = start + CoralField.RING_HINT_SEC + 0.02
	_field._fade_banner()
	var gone_alpha := hint.modulate.a
	_check("instruction_text_and_timing", hidden_before and shows_text and shown_alpha > 0.99 and gone_alpha == 0.0, "before %s shown %.2f gone %.2f" % [hidden_before, shown_alpha, gone_alpha])
	_check("instruction_is_small_and_off_the_fish_lane", hint.get_theme_font_size("font_size") <= 20 and hint.position.y < 130.0 and hint.size.y <= 60.0, "font %d y %.1f size %s" % [hint.get_theme_font_size("font_size"), hint.position.y, hint.size])
	_check("instruction_is_gone_before_the_tunnel", start + CoralField.RING_HINT_SEC < CoralCourse.APPROACH_SEC - 0.2)
	_field._phase = "exit"
	_field._time = CoralCourse.blend_out_start()
	_field._distance = CoralCourse.exit_ring_x()
	_field._note_rings(_field._rings.exit_center_y())
	_field._time += CoralField.HINT_FADE_IN + 0.05
	_field._fade_banner()
	_check("exit_instruction_says_tap_to_swim", hint.text == CoralField.EXIT_HINT and hint.modulate.a > 0.99 and _field.rings_fired() == Vector2i(1, 1))
	_field._note_rings()
	_check("each_ring_fires_only_once", _field.rings_fired() == Vector2i(1, 1))
	_field.stop()


# -- the real game scene -----------------------------------------------------
#
# The game's own input, pause, gating, recording and physics step, with the
# Coral Caverns event forced on. Presses go in through _input like a device's.

func _check_game() -> void:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved_seed: int = session.course_seed
	var saved_practice: bool = session.practice_daily
	var game = _boot_game(session)
	if game == null or game._events == null or game._coral_field == null:
		_check("game_boots_with_events", false)
		return
	var dt := 1.0 / 60.0
	var s := CoralCourse.blend_in_start()
	var mouth := CoralCourse.mouth_sec()
	var o := CoralCourse.blend_out_start()
	var e := CoralCourse.blend_out_end()
	var fish = game.player
	var field = game._coral_field
	game._events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	fish.position.y = 400.0
	fish.velocity.y = 0.0
	_check("game_intro_keeps_normal_flight", field._phase == "intro" and not fish.swim_lock and not game._flap_suppressed() and game._coral_weight() == 0.0)
	# A tap at the start of the intro is a normal tap.
	game._input(_game_press("touch", true))
	game._input(_game_press("touch", false))
	_check("game_tap_before_the_handover_flaps", is_equal_approx(fish.velocity.y, -RR.FLAP), "vy %.1f" % fish.velocity.y)
	# Normal flight with taps up to the blend, the way a player keeps level.
	var since := 1.0
	while field._time < s - 0.12:
		since += dt
		if fish.velocity.y > 0.0 and fish.position.y > 640.0 and since > 0.2:
			game._input(_game_press("mouse", true))
			game._input(_game_press("mouse", false))
			since = 0.0
		game._physics_process(dt)
	_check("game_normal_flight_before_the_blend", not fish.swim_lock and fish.alive and game._coral_weight() == 0.0, "t %.3f w %.3f" % [field._time, game._coral_weight()])
	# Press with the finger already down, and keep it there through the mouth.
	game._input(_game_press("touch", true))
	var pressed_vy: float = fish.velocity.y
	var worst := 0.0
	var previous: float = fish.velocity.y
	var locked_at := -1.0
	var recorded := false
	while field._time < CoralCourse.blend_in_end() + 0.15:
		game._physics_process(dt)
		worst = maxf(worst, absf(fish.velocity.y - previous) / dt)
		previous = fish.velocity.y
		if locked_at < 0.0 and fish.swim_lock:
			locked_at = field._time
		if fish.position.y < 80.0 or fish.position.y > 780.0:
			break
	_check("game_finger_down_carries_into_the_glide", fish.alive and game._pointer_down and game._coral_held() and locked_at > s - 0.001 and locked_at < s + 0.05 and worst < 4600.0, "locked %.3f blend %.3f worst %.0f alive %s y %.0f" % [locked_at, s, worst, fish.alive, fish.position.y])
	_check("game_hold_is_recorded_from_the_blend", not game._hold_spans.is_empty() or game._hold_open >= 0)
	_check("game_glide_owns_the_tap_once_the_blend_ends", game._flap_suppressed() and fish.coral_weight >= 1.0 and fish.swim_lock and field._time < CoralCourse.APPROACH_SEC)
	_check("game_entrance_ring_fired_once", field.rings_fired() == Vector2i(1, 0), str(field.rings_fired()))
	# Release and press again inside the glide. Neither is a flap.
	var before: float = fish.velocity.y
	game._input(_game_press("mouse", false))
	game._input(_game_press("mouse", true))
	_check("game_press_in_the_glide_is_not_a_flap", is_equal_approx(fish.velocity.y, before) and game._pointer_down, "vy %.1f -> %.1f" % [before, fish.velocity.y])
	game._input(_game_press("mouse", false))
	_check("game_release_ends_the_hold", not game._pointer_down and not game._coral_held())
	# Pausing and resuming is not a hold.
	game._input(_game_press("touch", true))
	game._set_paused(true)
	game._set_paused(false)
	_check("game_pause_clears_the_hold", not game._pointer_down)
	game._input(_game_press("touch", false))
	# The way out: the cave is behind, the finger comes down and stays down.
	# The exit state starts when the tunnel ends, and the ring is later, so the
	# phase clock is set to the same moment as the cave clock.
	field._time = o - 0.3
	field._distance = CoralCourse.travel(field._time)
	field._ring_out_fired = false
	game._events.debug_force_state(GameplayEvents.State.CORAL_EXIT)
	game._synced_state = GameplayEvents.State.CORAL_ACTIVE
	game._sync_events()
	game._events.phase_time = field._time - CoralCourse.ramp_out_start()
	fish.position.y = field._rings.exit_center_y()
	fish.velocity.y = 0.0
	# This is about the controls, not the walls, so a wall hit is not counted.
	field._hit = true
	game._input(_game_press("touch", true))
	var exit_worst := 0.0
	previous = fish.velocity.y
	var taps_seen := 0
	var in_exit := false
	var lock_after := false
	while field._time < e + 0.12 and fish.alive:
		game._physics_process(dt)
		if game._events.state == GameplayEvents.State.CORAL_EXIT:
			in_exit = true
		# A held climb can reach the screen edge. The guard easing it back is
		# not a jump, so those ticks are left out of the speed check.
		var edge: bool = fish.position.y < RR.PLAY_TOP + 40.0 or fish.position.y > RR.PLAY_BOTTOM - 52.0
		if not edge:
			exit_worst = maxf(exit_worst, absf(fish.velocity.y - previous) / dt)
		# A flap is a jump of hundreds of px/s in one step. The glide and gravity
		# never move the speed by more than about 80.
		if fish.velocity.y - previous < -150.0:
			taps_seen += 1
		previous = fish.velocity.y
	lock_after = fish.swim_lock or fish.coral_glide
	_check("game_exit_holding_is_not_a_jump", in_exit and fish.alive and exit_worst < 4600.0 and taps_seen == 0 and not lock_after, "exit %s worst %.0f fast_up %d lock %s alive %s w %.3f t %.3f o %.3f e %.3f y %.1f hit %s dist %.1f" % [in_exit, exit_worst, taps_seen, lock_after, fish.alive, game._coral_weight(), field._time, o, e, fish.position.y, field._hit, field._distance])
	_check("game_exit_returns_the_tap", not game._flap_suppressed() and game._coral_weight() == 0.0)
	game._input(_game_press("touch", false))
	game._input(_game_press("touch", true))
	_check("game_first_tap_after_the_funnel_flaps_at_once", is_equal_approx(fish.velocity.y, -RR.FLAP), "vy %.1f" % fish.velocity.y)
	game._input(_game_press("touch", false))
	game.free()
	session.match_mode = saved_mode
	session.course_seed = saved_seed
	session.practice_daily = saved_practice


func _game_press(device: String, pressed: bool) -> InputEvent:
	var event := _press(device, pressed)
	if event is InputEventScreenTouch:
		(event as InputEventScreenTouch).position = Vector2(300.0, 480.0)
	else:
		(event as InputEventMouseButton).position = Vector2(300.0, 480.0)
	return event


func _boot_game(session):
	session.match_mode = "unlimited"
	session.course_seed = 4242
	session.practice_daily = false
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.course = Node2D.new()
	game.course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.course_draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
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
	var died := Callable(game, "_on_player_died")
	if game.player.died.is_connected(died):
		game.player.died.disconnect(died)
	return game


# -- a whole event, flown by a bot that taps then holds then taps -----------

func _check_whole_events() -> void:
	for level in 4:
		for seed in [11, 207, 3031]:
			var course := CoralCourse.build(seed, level, 1)
			var rates: Array = [60, 120] if level == 3 and seed == 11 else [60]
			for rate in rates:
				var result := _bot_event(course, rate)
				# The bot flew the whole event, taps on the way in and out included.
				var flew: bool = float(result["reached"]) > CoralCourse.blend_out_end() + 0.9
				_check("whole_event_level%d_seed%d_%dhz" % [level, seed, rate], bool(result["alive"]) and int(result["hits"]) == 0 and flew and int(result["taps"]) >= 4, str(result))


func _bot_event(course: Dictionary, rate: int) -> Dictionary:
	var dt := 1.0 / float(rate)
	_course = course
	var samples: Array = course["samples"]
	var first_y := float(samples[0].y)
	var last_y := float(samples[samples.size() - 1].y)
	_begin_field(0.0, "intro")
	var fish = _fish(first_y + 40.0, 0.0)
	var down := false
	var since_tap := 1.0
	var hits := 0
	var end := CoralCourse.blend_out_end() + 1.0
	var n := int(round(end * float(rate)))
	var worst_dv := 0.0
	var previous_vy := 0.0
	var taps := 0
	var last_w := 0.0
	for i in n:
		var weight := _field.control_weight()
		var distance := _field._distance
		var press := false
		var release := false
		var target := first_y if distance < float(course["mouth"]) + 200.0 else last_y
		var near_exit := distance > CoralCourse.exit_ring_x() - 420.0
		if near_exit:
			target = _field._rings.exit_center_y()
		if weight < 0.0001 or near_exit:
			since_tap += dt
			if fish.velocity.y > 0.0 and fish.position.y > target + 12.0 and since_tap > 0.17:
				press = true
				since_tap = 0.0
			if down and since_tap > 0.05:
				release = true
		else:
			var want := CoralCourse._should_hold(course, distance, fish.position.y, fish.velocity.y)
			if weight < 0.0001:
				want = false
			if want and not down:
				press = true
			elif not want and down:
				release = true
			# A press during the hand-back is also a tap. Do not tap into the
			# ceiling while the last of the glide is letting go.
			if press and weight < 1.0 and fish.position.y < RR.PLAY_TOP + 160.0:
				press = false
		if release:
			down = EventInput.pointer_down(_press("touch", false), down)
		if press:
			var event := _press("touch", true)
			down = EventInput.pointer_down(event, down)
			var w := _field.control_weight()
			if not EventInput.edge_used_by_glide(true, w, event) and not EventInput.tap_ignored(true, true, w):
				fish.flap(false)
				taps += 1
		if _field.tick(dt, fish, down) == "hit":
			hits += 1
		fish.tick(dt)
		last_w = _field.control_weight()
		if not fish.alive:
			break
	var alive: bool = fish.alive
	var y: float = fish.position.y
	fish.queue_free()
	var reached: float = _field._time
	return {"alive": alive, "hits": hits, "taps": taps, "y": snappedf(y, 0.1), "end_weight": last_w, "reached": reached}
