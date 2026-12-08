extends SceneTree

const Reach := preload("res://scripts/deep_dive/dive_reach.gd")

const DIVES: Array[int] = [1, 4, 10, 16, 20]
const SEEDS := 8
const FAMILIES: PackedStringArray = ["net", "pillar", "mine", "wreck"]

var _react_sec := Reach.REACTION_SEC
var _gap_sec := Reach.TAP_GAP_SEC
var _gap_pattern: Array = []
var _late_tick := false
var _gap_cursor := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	var cold := _time_generate()
	ok = _versions() and ok
	ok = _timing_model() and ok
	var played := _play_courses()
	ok = bool(played["ok"]) and ok
	var matrix := _matrix()
	ok = bool(matrix["ok"]) and ok
	ok = _render_clocks() and ok
	var timed := _time_generate()
	print("[dive-reach] formations=%d crossings=%d played=%d deaths=%d matrix=%d matrix_deaths=%d" % [
		int(played["formations"]), int(played["crossings"]), int(played["played"]), int(played["deaths"]),
		int(matrix["pairs"]), int(matrix["deaths"]),
	])
	print("[dive-reach] min_slack=%.3fs required=%.3fs available=%.3fs" % [
		float(played["min_slack"]), float(played["required"]), float(played["available"]),
	])
	print("[dive-reach] worst %s" % str(played["worst"]))
	print("[dive-reach] generate cold=%.1fms warm=%.2fms spacing_bumps=%d fit=%d variant=%d lane=%d" % [
		float(cold["first"]), float(timed["warm"]),
		DiveCourse.spacing_bumps, DiveCourse.fit_changes, DiveCourse.variant_changes, DiveCourse.lane_changes,
	])
	print("[dive-reach] move 1=%.3fs 2=%.3fs 3=%.3fs 4=%.3fs" % [
		Reach.move_seconds(1), Reach.move_seconds(2), Reach.move_seconds(3), Reach.move_seconds(4),
	])
	print("[dive-reach] visible_lead=%.3fs honest_slack=%.3fs" % [float(played["visible_lead"]), float(played["min_honest"])])
	_report_timing()
	ok = _progression() and ok
	ok = _fallbacks() and ok
	ok = _conservative() and ok
	print("[dive-reach] %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _versions() -> bool:
	if RR.COURSE_VERSION != 1 or RR.PHYSICS_VERSION != 1 or DiveCourse.LAYOUT_VERSION != 5:
		push_error("[dive-reach] version course=%d physics=%d layout=%d" % [RR.COURSE_VERSION, RR.PHYSICS_VERSION, DiveCourse.LAYOUT_VERSION])
		return false
	if not is_equal_approx(DeepDiveConfig.DEEP_DIVE_SPEED, 786.0):
		push_error("[dive-reach] scroll speed changed")
		return false
	return true


func _timing_model() -> bool:
	var four: float = Reach.move_seconds(4)
	var body: float = Reach.body_seconds(4)
	if four < 0.75 or body < 0.60:
		push_error("[dive-reach] 4-lane move %.3f is faster than four separated taps" % four)
		return false
	if four < 4.0 * Reach.TAP_GAP_SEC:
		push_error("[dive-reach] 4-lane move fits in one burst")
		return false
	var motion := DiveMotion.new()
	motion.configure(RR.VIEW_W)
	motion.reset(RR.VIEW_W * 0.5)
	motion.nudge(-1.0)
	motion.nudge(-1.0)
	motion.nudge(-1.0)
	motion.nudge(-1.0)
	if motion.lane != 1:
		push_error("[dive-reach] same-tick taps did not queue")
		return false
	# The queued taps share one slide. A human gap is longer than that slide.
	motion.tick(1.0)
	if not is_equal_approx(motion.x, DeepDiveConfig.lane_center(1)):
		push_error("[dive-reach] same-tick slide did not finish")
		return false
	if four <= DeepDiveConfig.LANE_SLIDE * 4.0:
		push_error("[dive-reach] human 4-lane time is not above four raw slides")
		return false
	return true


func _play_courses() -> Dictionary:
	var result := {
		"ok": true,
		"formations": 0,
		"crossings": 0,
		"played": 0,
		"deaths": 0,
		"min_slack": 999.0,
		"required": 0.0,
		"available": 0.0,
		"worst": "none",
		"visible_lead": 999.0,
		"min_honest": 999.0,
	}
	for dive in DIVES:
		for seed in range(1, SEEDS + 1):
			var specs := DiveCourse.generate(dive, seed)
			var again := DiveCourse.generate(dive, seed)
			if specs.size() != again.size():
				push_error("[dive-reach] dive %d seed %d is not deterministic" % [dive, seed])
				result["ok"] = false
				return result
			var audit: Dictionary = DiveCourse.audit_specs(specs)
			result["formations"] = int(result["formations"]) + int(audit["formations"])
			result["crossings"] = int(result["crossings"]) + int(audit["crossings"])
			if float(audit["visible_lead"]) < float(result["visible_lead"]):
				result["visible_lead"] = float(audit["visible_lead"])
			if float(audit["min_honest"]) < float(result["min_honest"]):
				result["min_honest"] = float(audit["min_honest"])
			if float(audit["min_slack"]) < float(result["min_slack"]):
				result["min_slack"] = float(audit["min_slack"])
				result["required"] = float(audit["required"])
				result["available"] = float(audit["available"])
				result["worst"] = "dive %d seed %d %s" % [dive, seed, audit["worst"]]
			if float(audit["min_slack"]) < Reach.MARGIN_SEC - 0.015:
				push_error("[dive-reach] margin %.3f %s" % [float(audit["min_slack"]), audit["worst"]])
				result["ok"] = false
			result["played"] = int(result["played"]) + 1
			var play := _pilot(dive, seed)
			if bool(play["dead"]):
				result["deaths"] = int(result["deaths"]) + 1
				result["ok"] = false
				push_error("[dive-reach] died dive %d seed %d %s" % [dive, seed, play["note"]])
				return result
			elif float(play["tap_gap"]) + 0.001 < Reach.TAP_GAP_SEC and int(play["taps"]) > 1:
				result["ok"] = false
				push_error("[dive-reach] taps %.3fs apart" % float(play["tap_gap"]))
	return result


func _matrix() -> Dictionary:
	var deaths := 0
	var pairs := 0
	var ok := true
	var templates := [
		["net", 0],
		["pillar", 1],
		["mine", 2],
		["wreck", 1],
	]
	for from_lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		for to_lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
			for item in templates:
				pairs += 1
				var kind := str(item[0])
				var variant := int(item[1])
				if not _pair(from_lane, to_lane, kind, kind, variant, variant + 1):
					deaths += 1
					ok = false
					push_error("[dive-reach] pair %s %d -> %d" % [kind, from_lane, to_lane])
	# Mixed scales and a reversal chain use the same pilot.
	if not _pair(5, 1, "mine", "net", 0, 0):
		deaths += 1
		ok = false
		push_error("[dive-reach] mixed mine to max net")
	if not _chain([5, 1, 5, 1], ["net", "pillar", "net", "wreck"]):
		deaths += 1
		ok = false
		push_error("[dive-reach] reversal chain")
	return {"ok": ok, "pairs": pairs, "deaths": deaths}


func _pair(from_lane: int, to_lane: int, kind_a: String, kind_b: String, variant_a: int, variant_b: int) -> bool:
	var a := _manual(kind_a, from_lane, variant_a, 0.0)
	var b := _manual(kind_b, to_lane, variant_b, 0.0)
	var obs_a := _obstacle()
	var obs_b := _obstacle()
	obs_a.present(a)
	obs_b.present(b)
	var from_x := DeepDiveConfig.lane_center(from_lane)
	var to_x := DeepDiveConfig.lane_center(to_lane)
	var path := Vector2(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
	var leave: Vector2 = obs_a.blocking_span(path.x, path.y)
	var approach: Vector2 = obs_b.blocking_span(path.x, path.y)
	var lanes := absi(to_lane - from_lane)
	var travel: float = Reach.required_travel(0.0, leave, approach, lanes, true)
	b["travel"] = travel
	var survived := _scroll_pair(obs_a, obs_b, from_lane, to_lane, travel)
	obs_a.free()
	obs_b.free()
	return survived


func _chain(lanes: Array, kinds: Array) -> bool:
	var travel := 0.0
	var prev_lane := int(lanes[0])
	var nodes: Array[DiveObstacle] = []
	var specs: Array[Dictionary] = []
	for i in lanes.size():
		var spec := _manual(str(kinds[i]), int(lanes[i]), i, travel)
		var obs := _obstacle()
		obs.present(spec)
		if i > 0:
			var from_x := DeepDiveConfig.lane_center(prev_lane)
			var to_x := DeepDiveConfig.lane_center(int(lanes[i]))
			var path := Vector2(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
			var leave: Vector2 = nodes[i - 1].blocking_span(path.x, path.y)
			var approach: Vector2 = obs.blocking_span(path.x, path.y)
			travel = Reach.required_travel(float(specs[i - 1]["travel"]), leave, approach, absi(int(lanes[i]) - prev_lane), true)
			spec["travel"] = travel
		specs.append(spec)
		nodes.append(obs)
		prev_lane = int(lanes[i])
	var survived := _scroll_chain(nodes, specs)
	for obs in nodes:
		obs.free()
	return survived


func _scroll_pair(obs_a: DiveObstacle, obs_b: DiveObstacle, from_lane: int, to_lane: int, travel: float) -> bool:
	var motion := _parked(from_lane)
	return _run_scroll(motion, [obs_a, obs_b], [0.0, travel], to_lane, travel + 520.0)


func _scroll_chain(nodes: Array[DiveObstacle], specs: Array[Dictionary]) -> bool:
	var motion := _parked(int(specs[0]["lane"]))
	var travels: Array[float] = []
	var last := 0.0
	for spec in specs:
		last = float(spec["travel"])
		travels.append(last)
	return _run_scroll(motion, nodes, travels, int(specs[specs.size() - 1]["lane"]), last + 400.0)


func _run_scroll(motion: DiveMotion, nodes: Array, travels: Array, final_lane: int, limit: float) -> bool:
	var fish_y := DeepDiveConfig.FISH_Y
	var scroll := 0.0
	var t := 0.0
	var next_tap := 0.0
	var seen := {}
	var entered := {}
	var dt := Reach.PHYSICS_DT
	var guard := 0
	while scroll < limit and guard < 8000:
		guard += 1
		for i in nodes.size():
			var obs := nodes[i] as DiveObstacle
			obs.travel = float(travels[i])
			obs.place(fish_y + obs.travel - scroll)
		if _steer(nodes, motion, fish_y, t, seen, entered, next_tap):
			next_tap = t + _take_gap()
		var prev_x := motion.x
		motion.tick(dt)
		var step := DeepDiveConfig.DEEP_DIVE_SPEED * dt
		for i in nodes.size():
			var obs := nodes[i] as DiveObstacle
			if obs.clips_body(motion.x, fish_y, prev_x, step):
				return false
		scroll += step
		t += dt
	return motion.lane == final_lane and absf(motion.x - DeepDiveConfig.lane_center(final_lane)) <= 1.5


func _render_clocks() -> bool:
	var steady := _clocked(1.0 / 60.0, 1.0 / 60.0)
	var fast := _clocked(1.0 / 120.0, 1.0 / 60.0)
	var uneven := _clocked_pattern([1.0 / 120.0, 1.0 / 40.0, 1.0 / 90.0, 1.0 / 120.0, 1.0 / 50.0], 1.0 / 60.0)
	if steady.is_empty() or steady.size() != fast.size() or steady.size() != uneven.size():
		push_error("[dive-reach] clock samples %d %d %d" % [steady.size(), fast.size(), uneven.size()])
		return false
	for i in steady.size():
		if absf(float(steady[i]) - float(fast[i])) > 0.05 or absf(float(steady[i]) - float(uneven[i])) > 0.05:
			push_error("[dive-reach] render clock diverged at %d" % i)
			return false
	return true


func _clocked(render_dt: float, physics_dt: float) -> PackedFloat32Array:
	return _clocked_pattern([render_dt], physics_dt)


func _clocked_pattern(renders: Array, physics_dt: float) -> PackedFloat32Array:
	var from_lane := 5
	var to_lane := 1
	var a := _manual("net", from_lane, 0, 0.0)
	var b := _manual("net", to_lane, 3, 0.0)
	var obs_a := _obstacle()
	var obs_b := _obstacle()
	obs_a.present(a)
	obs_b.present(b)
	var from_x := DeepDiveConfig.lane_center(from_lane)
	var to_x := DeepDiveConfig.lane_center(to_lane)
	var path := Vector2(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
	var travel: float = Reach.required_travel(0.0, obs_a.blocking_span(path.x, path.y), obs_b.blocking_span(path.x, path.y), 4, true)
	var motion := _parked(from_lane)
	var samples := PackedFloat32Array()
	var accum := 0.0
	var t := 0.0
	var scroll := 0.0
	var next_tap := 0.0
	var seen := {}
	var entered := {}
	var fish_y := DeepDiveConfig.FISH_Y
	var cursor := 0
	var frames := 0
	while scroll < travel + 200.0 and frames < 20000:
		frames += 1
		accum += float(renders[cursor % renders.size()])
		cursor += 1
		var steps := 0
		while accum + 0.0000001 >= physics_dt and steps < 4:
			accum -= physics_dt
			steps += 1
			obs_a.travel = 0.0
			obs_b.travel = travel
			obs_a.place(fish_y - scroll)
			obs_b.place(fish_y + travel - scroll)
			if _steer([obs_a, obs_b], motion, fish_y, t, seen, entered, next_tap):
				next_tap = t + Reach.TAP_GAP_SEC
			var prev_x := motion.x
			motion.tick(physics_dt)
			var step := DeepDiveConfig.DEEP_DIVE_SPEED * physics_dt
			if obs_a.clips_body(motion.x, fish_y, prev_x, step) or obs_b.clips_body(motion.x, fish_y, prev_x, step):
				obs_a.free()
				obs_b.free()
				return PackedFloat32Array()
			scroll += step
			t += physics_dt
			if samples.size() < 24 and int(t / physics_dt) % 5 == 0:
				samples.append(motion.x)
	obs_a.free()
	obs_b.free()
	return samples


func _pilot(dive: int, seed: int) -> Dictionary:
	var field: DiveField = load("res://scenes/deep_dive/dive_field.tscn").instantiate()
	root.add_child(field)
	field.start(dive, seed)
	var motion := DiveMotion.new()
	motion.configure(RR.VIEW_W)
	var plan := _crossing_plan(field._specs)
	var goal := 0
	var t := 0.0
	var next_tap := 0.0
	var taps := 0
	var last_tap := -1.0
	var tap_gap := 999.0
	var note := "clear"
	var dead := false
	var dt := Reach.PHYSICS_DT
	var fish_y := DeepDiveConfig.FISH_Y
	while t < DeepDiveConfig.DURATION + 0.6:
		while goal < plan.size() and motion.lane == int(plan[goal]["lane"]) and absf(motion.x - DeepDiveConfig.lane_center(motion.lane)) <= 1.5:
			goal += 1
		if goal < plan.size() and motion.lane != int(plan[goal]["lane"]) and t + 0.0001 >= float(plan[goal]["first_tap"]) and t + 0.0001 >= next_tap and _step_clear(field._live, motion, int(plan[goal]["lane"]), fish_y):
			motion.nudge(-1.0 if int(plan[goal]["lane"]) < motion.lane else 1.0)
			if last_tap >= 0.0:
				tap_gap = minf(tap_gap, t - last_tap)
			last_tap = t
			taps += 1
			next_tap = t + _take_gap()
		motion.tick(dt)
		field.tick(dt, fish_y, motion.x)
		if field.take_hit():
			dead = true
			var asset := ""
			var safe := -1
			if field._hit_obs != null:
				asset = field._hit_obs.hit_asset
				safe = field._hit_obs.safe_lane()
			var aim := motion.lane
			if goal < plan.size():
				aim = int(plan[goal]["lane"])
			note = "t=%.2f x=%.0f lane %d dest %d taps %d aim %d %s safe %d" % [t, motion.x, DeepDiveConfig.lane_at(motion.x), motion.lane, taps, aim, asset, safe]
			break
		t += dt
		if field._cursor >= field._specs.size() and field.live_count() == 0 and absf(motion.x - motion.destination()) <= 1.0:
			break
	if not dead and field._cursor < field._specs.size():
		dead = true
		note = "spawn stalled %d/%d" % [field._cursor, field._specs.size()]
	field.free()
	return {"dead": dead, "note": note, "taps": taps, "tap_gap": tap_gap}


func _travels(specs: Array) -> Array:
	var rows: Array = []
	for spec in specs:
		rows.append(float(spec["travel"]))
	return rows


# Tap times for the timing model. The clock starts when the next opening's
# leading collision is IDENTIFY_PX onto the reference screen, and the first
# tap waits until that reaction and the previous trailing edge have both passed.
func _crossing_plan(specs: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var prev_travel := 0.0
	var prev_lane := DeepDiveConfig.CENTER_LANE
	var prev_center := DeepDiveConfig.lane_center(prev_lane)
	var prev_spec: Dictionary = {}
	var has_prev := false
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var radius := Reach.hit_radius()
	for spec in specs:
		var lane := int(spec["lane"])
		var center := float(spec["center"])
		var lanes := absi(lane - prev_lane)
		var first_tap := 0.0
		if lanes > 0:
			var path := DiveCourse._path_x(prev_center, center)
			var leave := Vector2(1.0, -1.0)
			if has_prev:
				var prev_art: Dictionary = DiveCourse._art(prev_spec)
				leave = DiveObstacle.profile_span(prev_art["profile"], path.x, path.y, float(prev_art["gap_x"]), float(prev_art["gap_w"]))
			var here: Dictionary = DiveCourse._art(spec)
			var approach: Vector2 = DiveObstacle.profile_span(here["profile"], path.x, path.y, float(here["gap_x"]), float(here["gap_w"]))
			var approach_top := 0.0
			if approach.x <= approach.y:
				approach_top = approach.x
			var identify := Reach.identify_scroll(float(spec["travel"]), approach_top)
			var clear := 0.0
			if has_prev:
				var leave_bot := -radius
				if leave.x <= leave.y:
					leave_bot = leave.y
				clear = prev_travel + leave_bot + radius
			first_tap = maxf(identify / speed + _react_sec, clear / speed)
			if _late_tick:
				first_tap += Reach.PHYSICS_DT
		rows.append({"lane": lane, "first_tap": first_tap})
		prev_travel = float(spec["travel"])
		prev_lane = lane
		prev_center = center
		prev_spec = spec
		has_prev = true
	return rows


# One tap toward the opening the body still has to enter. The reaction clock
# for that opening starts the first time its leading collision is identifiable
# and is not restarted when a later opening becomes visible. The fish finishes
# the lane it is crossing before the next opening can pull it back out.
func _steer(nodes: Array, motion: DiveMotion, fish_y: float, t: float, seen: Dictionary, entered: Dictionary, next_tap: float) -> bool:
	var target := _aim_lane(nodes, motion, fish_y, t, seen, entered)
	if motion.lane == int(target["lane"]):
		return false
	if t + 0.0001 < float(target["ready"]) or t + 0.0001 < next_tap:
		return false
	if not _step_clear(nodes, motion, int(target["lane"]), fish_y):
		return false
	motion.nudge(-1.0 if int(target["lane"]) < motion.lane else 1.0)
	return true


func _aim_lane(nodes: Array, motion: DiveMotion, fish_y: float, t: float, seen: Dictionary, entered: Dictionary) -> Dictionary:
	var ahead := _ahead(nodes, fish_y)
	var from_lane := DeepDiveConfig.lane_at(motion.x)
	for obs in ahead:
		var id := _obs_key(obs)
		if not seen.has(id) and _opening_readable(obs, from_lane):
			seen[id] = t
		from_lane = obs.safe_lane()
	var pending: Array[DiveObstacle] = []
	for obs in ahead:
		if not entered.has(_obs_key(obs)):
			pending.append(obs)
	if pending.is_empty():
		return {"lane": motion.lane, "ready": t + 999.0}
	var gate := pending[0]
	# Entering the opening retires it. Leaving afterward must not steer back
	# into that lane while its sprite is still on screen.
	# The opening has reached the body once its opaque top passes the fish.
	# The layout band is taller than that art and would keep the fish parked
	# in the lane until a later wall arrives.
	# A slide passes other lane centers, so the body only retires the lane
	# it actually stopped in.
	var parked := absf(motion.x - motion.destination()) <= 1.5 and motion.lane == gate.safe_lane()
	if _crown_reached(gate, fish_y) and parked and _in_lane(motion, gate.safe_lane()):
		entered[_obs_key(gate)] = true
		if pending.size() == 1:
			return {"lane": gate.safe_lane(), "ready": t + 999.0}
		gate = pending[1]
	if not seen.has(_obs_key(gate)):
		return {"lane": motion.lane, "ready": t + 999.0}
	return {"lane": gate.safe_lane(), "ready": _ready_at(gate, t, seen)}


# Pooled obstacles keep their node id across formations. Travel is unique
# for one generated course, so it identifies the opening rather than the node.
func _obs_key(obs: DiveObstacle) -> int:
	return int(round(obs.travel))


func _crown_reached(obs: DiveObstacle, fish_y: float) -> bool:
	return obs.position.y + obs.crown_local() <= fish_y + Reach.hit_radius()


func _ahead(nodes: Array, fish_y: float) -> Array[DiveObstacle]:
	var ahead: Array[DiveObstacle] = []
	for item in nodes:
		var obs := item as DiveObstacle
		if obs == null or not obs.active:
			continue
		if obs.position.y + obs.band_center + obs.band_half < fish_y:
			continue
		ahead.append(obs)
	# The obstacle whose opaque top reaches the fish first is the one the
	# body has to clear, even when a shorter anchor sits higher on screen.
	ahead.sort_custom(func(a: DiveObstacle, b: DiveObstacle) -> bool:
		var ay := a.position.y + a.crown_local()
		var by := b.position.y + b.crown_local()
		if is_equal_approx(ay, by):
			return a.position.y < b.position.y
		return ay < by
	)
	return ahead


func _in_lane(motion: DiveMotion, lane: int) -> bool:
	return absf(motion.x - DeepDiveConfig.lane_center(lane)) <= 18.0


func _ready_at(obs: DiveObstacle, t: float, seen: Dictionary) -> float:
	var born := float(seen.get(_obs_key(obs), t))
	var ready := born + _react_sec
	if _late_tick:
		ready += Reach.PHYSICS_DT
	return ready


# The opening is identifiable once its leading collision on the path from the
# previous lane is IDENTIFY_PX onto the reference screen. A bare gap uses the
# sprite crown, which is the first opaque pixel of that opening.
func _opening_readable(obs: DiveObstacle, from_lane: int) -> bool:
	var from_x := DeepDiveConfig.lane_center(from_lane)
	var to_x := DeepDiveConfig.lane_center(obs.safe_lane())
	var span := obs.blocking_span(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
	var top := obs.crown_local()
	if span.x <= span.y:
		top = span.x
	return obs.position.y + top <= Reach.SAFETY_BOTTOM - Reach.IDENTIFY_PX


func _take_gap() -> float:
	if _gap_pattern.is_empty():
		return _gap_sec
	var gap := float(_gap_pattern[_gap_cursor % _gap_pattern.size()])
	_gap_cursor += 1
	return gap


func _use_timing(reaction: float, gap: float, late: bool, pattern: Array) -> void:
	_react_sec = reaction
	_gap_sec = gap
	_late_tick = late
	_gap_pattern = pattern
	_gap_cursor = 0


func _opening_target(nodes: Array, upcoming: int, body_x: float, fish_y: float) -> int:
	var best: DiveObstacle = null
	var best_y := 100000.0
	for item in nodes:
		var obs := item as DiveObstacle
		if obs == null or not obs.active:
			continue
		if not obs.clips_body(body_x, fish_y):
			continue
		if obs.position.y < best_y:
			best_y = obs.position.y
			best = obs
	if best != null:
		return best.safe_lane()
	return upcoming if upcoming != -999 else -999


func _step_clear(nodes: Array, motion: DiveMotion, target: int, fish_y: float) -> bool:
	if motion.lane == target:
		return true
	var dir := -1.0 if target < motion.lane else 1.0
	var probe := clampf(motion.x + dir * DeepDiveConfig.LANE_GAP * 0.55, motion.min_x, motion.max_x)
	for item in nodes:
		var obs := item as DiveObstacle
		if obs == null or not obs.active:
			continue
		if obs.clips_body(motion.x, fish_y) or obs.clips_body(probe, fish_y):
			return false
	return true


func _time_generate() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	DiveCourse.generate(16, 3)
	var first := (Time.get_ticks_usec() - t0) / 1000.0
	var t1 := Time.get_ticks_usec()
	for i in 12:
		DiveCourse.generate(16, 1 + (i % 4))
	var warm := (Time.get_ticks_usec() - t1) / 1000.0 / 12.0
	return {"first": first, "warm": warm}


func _parked(lane: int) -> DiveMotion:
	var motion := DiveMotion.new()
	motion.configure(RR.VIEW_W)
	motion.reset(RR.VIEW_W * 0.5)
	var guard := 0
	while motion.lane != lane and guard < 8:
		guard += 1
		motion.nudge(-1.0 if lane < motion.lane else 1.0)
		motion.tick(1.0)
	return motion


func _obstacle() -> DiveObstacle:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	return obs


func _manual(kind: String, lane: int, variant: int, travel: float) -> Dictionary:
	var window := DeepDiveConfig.lane_window(lane)
	return {
		"kind": kind,
		"template": DiveCourse.template_for(kind, variant),
		"lane": lane,
		"span": 1,
		"variant": variant,
		"side": 0,
		"gap_x": window.x,
		"gap_w": window.y,
		"travel": travel,
		"center": DeepDiveConfig.lane_center(lane),
		"drift": 0.0,
		"fit": 1.0,
		"band": "0",
	}


func _report_timing() -> void:
	var profiles := [
		[0.30, 0.15, false, []],
		[0.22, 0.12, false, []],
		[0.35, 0.15, false, []],
		[0.35, 0.12, false, []],
		[0.30, 0.18, false, []],
		[0.30, 0.15, false, [0.10, 0.20, 0.15, 0.22]],
		[0.30, 0.15, true, []],
	]
	for row in profiles:
		_use_timing(float(row[0]), float(row[1]), bool(row[2]), row[3])
		var label := "react %.0fms gap %.0fms" % [_react_sec * 1000.0, _gap_sec * 1000.0]
		if _late_tick:
			label += " +1tick"
		if not _gap_pattern.is_empty():
			label = "react %.0fms uneven taps" % (_react_sec * 1000.0)
		var geo := _geometric_margin()
		var played := _sample_play()
		print("[dive-reach] timing %s move4=%.3fs geo_slack=%.3fs played=%d deaths=%d worst %s" % [
			label, Reach.move_seconds(4, _react_sec, _gap_sec), float(geo["slack"]),
			int(played["played"]), int(played["deaths"]), str(geo["worst"]),
		])
	_use_timing(Reach.REACTION_SEC, Reach.TAP_GAP_SEC, false, [])


func _geometric_margin() -> Dictionary:
	var min_slack := 999.0
	var worst := "none"
	for dive in [1, 8, 16]:
		for seed in [1, 5]:
			var specs := DiveCourse.generate(dive, seed)
			var prev_travel := 0.0
			var prev_lane := DeepDiveConfig.CENTER_LANE
			var prev_center := DeepDiveConfig.lane_center(prev_lane)
			var prev_spec: Dictionary = {}
			var has_prev := false
			for spec in specs:
				var lane := int(spec["lane"])
				var lanes := absi(lane - prev_lane)
				var path := Vector2(
					minf(prev_center, float(spec["center"])) - Reach.hit_radius(),
					maxf(prev_center, float(spec["center"])) + Reach.hit_radius(),
				)
				var leave := Vector2(1.0, -1.0)
				if has_prev:
					var prev_art: Dictionary = DiveCourse._art(prev_spec)
					leave = DiveObstacle.profile_span(prev_art["profile"], path.x, path.y, float(prev_art["gap_x"]), float(prev_art["gap_w"]))
				var here: Dictionary = DiveCourse._art(spec)
				var approach: Vector2 = DiveObstacle.profile_span(here["profile"], path.x, path.y, float(here["gap_x"]), float(here["gap_w"]))
				if lanes > 0:
					var slack: float = Reach.crossing_margin(prev_travel, float(spec["travel"]), leave, approach, lanes, has_prev, _react_sec, _gap_sec)
					if slack < min_slack:
						min_slack = slack
						worst = "dive %d seed %d L%d->L%d" % [dive, seed, prev_lane, lane]
				prev_travel = float(spec["travel"])
				prev_lane = lane
				prev_center = float(spec["center"])
				prev_spec = spec
				has_prev = true
	return {"slack": min_slack, "worst": worst}


func _sample_play() -> Dictionary:
	var deaths := 0
	var played := 0
	for dive in DIVES:
		for seed in range(1, SEEDS + 1):
			played += 1
			if bool(_pilot(dive, seed)["dead"]):
				deaths += 1
	if not _pair(5, 1, "net", "net", 0, 3):
		deaths += 1
	if not _pair(1, 5, "mine", "pillar", 0, 1):
		deaths += 1
	played += 2
	if not _chain([5, 1, 5, 1], ["net", "pillar", "net", "wreck"]):
		deaths += 1
	played += 1
	return {"played": played, "deaths": deaths}


func _progression() -> bool:
	var ok := true
	if not is_equal_approx(DeepDiveConfig.DURATION, 20.0):
		push_error("[dive-reach] dive duration changed")
		return false
	DiveCourse.space_crossings = false
	var before := _formation_rows()
	DiveCourse.space_crossings = true
	var after := _formation_rows()
	var again := _formation_rows()
	var total := 0
	var least := 999
	var most := 0
	var extreme := 0
	var crossings := 0
	for i in after.size():
		var a: Dictionary = after[i]
		var b: Dictionary = again[i]
		var old: Dictionary = before[i]
		print("[dive-reach] progress dive %d seed %d before=%d after=%d last_before=%.0f last_after=%.0f mean_gap_before=%.0f mean_gap_after=%.0f" % [
			int(a["dive"]), int(a["seed"]), int(old["count"]), int(a["count"]),
			float(old["last"]), float(a["last"]), float(old["mean"]), float(a["mean"]),
		])
		if int(a["count"]) != int(b["count"]) or not is_equal_approx(float(a["last"]), float(b["last"])):
			push_error("[dive-reach] spacing is not deterministic")
			ok = false
		if int(a["count"]) < 3:
			push_error("[dive-reach] dive %d collapsed to %d formations" % [int(a["dive"]), int(a["count"])])
			ok = false
		total += int(a["count"])
		least = mini(least, int(a["count"]))
		most = maxi(most, int(a["count"]))
		extreme += int(a["extreme"])
		crossings += int(a["crossings"])
	print("[dive-reach] formations avg=%.1f min=%d max=%d extreme_crossings=%d/%d" % [
		float(total) / maxi(after.size(), 1), least, most, extreme, crossings,
	])
	if least < 6:
		push_error("[dive-reach] dive emptied to %d formations" % least)
		ok = false
	return ok


func _formation_rows() -> Array:
	var rows: Array = []
	for dive in [1, 8, 16]:
		for seed in [1, 4, 7, CourseBuilder.dive_seed(1, dive)]:
			var specs := DiveCourse.generate(dive, seed)
			var last := 0.0
			var gaps := 0.0
			var prev := 0.0
			var prev_lane := DeepDiveConfig.CENTER_LANE
			var extreme := 0
			var crossings := 0
			for i in specs.size():
				last = float(specs[i]["travel"])
				var lane := int(specs[i]["lane"])
				var jumped := absi(lane - prev_lane)
				if i > 0 and jumped > 0:
					crossings += 1
					if jumped >= 4:
						extreme += 1
				prev_lane = lane
				if i > 0:
					gaps += last - prev
				prev = last
			var mean := gaps / maxi(specs.size() - 1, 1)
			rows.append({
				"dive": dive,
				"seed": seed,
				"count": specs.size(),
				"last": last,
				"mean": mean,
				"extreme": extreme,
				"crossings": crossings,
			})
	return rows


func _fallbacks() -> bool:
	DiveCourse.space_crossings = true
	var fit_row := _fallback_case(2)
	var variant_row := _fallback_case(4)
	var lane_row := _fallback_case(7)
	DiveCourse.test_fail_clears = 0
	DiveCourse._art_cache.clear()
	var clean := DiveCourse.generate(2, 3)
	var ok := bool(fit_row["ok"]) and bool(variant_row["ok"]) and bool(lane_row["ok"])
	if int(fit_row["fit"]) != 1 or int(variant_row["variant"]) != 1 or int(lane_row["lane"]) != 1:
		push_error("[dive-reach] fallback paths fit=%d variant=%d lane=%d" % [int(fit_row["fit"]), int(variant_row["variant"]), int(lane_row["lane"])])
		ok = false
	if int(lane_row["moved"]) != 1:
		push_error("[dive-reach] closer lane moved %d" % int(lane_row["moved"]))
		ok = false
	if DiveCourse.fit_changes != 0 or DiveCourse.variant_changes != 0 or DiveCourse.lane_changes != 0:
		push_error("[dive-reach] clean generate used a fallback")
		ok = false
	print("[dive-reach] fallback fit=%d variant=%d lane=%d step=%d bounded=%s" % [
		int(fit_row["fit"]), int(variant_row["variant"]), int(lane_row["lane"]), int(lane_row["moved"]), "yes" if ok else "no",
	])
	return ok


func _fallback_case(fails: int) -> Dictionary:
	var first := _force_opening(fails)
	var second := _force_opening(fails)
	var ok := int(first["lane"]) == int(second["lane"]) and int(first["variant"]) == int(second["variant"]) and is_equal_approx(float(first["fit"]), float(second["fit"]))
	var fit := float(first["fit"])
	if fit < 0.55 or fit > 1.0:
		ok = false
	if not ok:
		push_error("[dive-reach] fallback %d fails is not deterministic" % fails)
	return {
		"ok": ok,
		"fit": int(first["fit_n"]),
		"variant": int(first["variant_n"]),
		"lane": int(first["lane_n"]),
		"moved": absi(int(first["lane"]) - 5),
	}


func _force_opening(fails: int) -> Dictionary:
	DiveCourse._art_cache.clear()
	DiveCourse.test_fail_clears = fails
	DiveCourse.fit_changes = 0
	DiveCourse.variant_changes = 0
	DiveCourse.lane_changes = 0
	var spec := _manual("net", 5, 0, 0.0)
	var opened: Dictionary = DiveCourse._fit_opening(spec, 1)
	DiveCourse.test_fail_clears = 0
	opened["fit_n"] = DiveCourse.fit_changes
	opened["variant_n"] = DiveCourse.variant_changes
	opened["lane_n"] = DiveCourse.lane_changes
	return opened


func _conservative() -> bool:
	var ok := true
	var obs := _obstacle()
	var cases := [
		["net", 1, 0],
		["net", 5, 4],
		["pillar", 2, 3],
		["mine", 4, 1],
		["wreck", 3, 1],
		["jelly", 5, 6],
	]
	for item in cases:
		var spec := _manual(str(item[0]), int(item[1]), int(item[2]), 0.0)
		obs.present(spec)
		var center := DeepDiveConfig.lane_center(int(item[1]))
		var other := DeepDiveConfig.lane_center(1 if int(item[1]) == 5 else 5)
		var path := Vector2(minf(center, other) - Reach.hit_radius(), maxf(center, other) + Reach.hit_radius())
		var exact: Vector2 = obs.exact_column_span(path.x, path.y)
		var bound: Vector2 = obs.blocking_span(path.x, path.y)
		if exact.x <= exact.y and (bound.x > exact.x + 0.75 or bound.y < exact.y - 0.75):
			push_error("[dive-reach] column bound underestimates %s exact %.1f..%.1f bound %.1f..%.1f" % [item[0], exact.x, exact.y, bound.x, bound.y])
			ok = false
		if not bool(obs.column_profile().get("complete", false)):
			push_error("[dive-reach] incomplete profile cached path for %s" % item[0])
			ok = false
	obs.free()
	print("[dive-reach] conservative %s" % ("ok" if ok else "FAILED"))
	return ok
