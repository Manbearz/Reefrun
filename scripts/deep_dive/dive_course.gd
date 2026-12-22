class_name DiveCourse
extends RefCounted

const Reach := preload("res://scripts/deep_dive/dive_reach.gd")

# Dive obstacles are rebuilt from the course seed. Pipe courses stay on
# RR.COURSE_VERSION, so a ghost still matches the swim it was recorded
# with. Replay calls this same generator, so the dive the ghost was
# recorded against is the dive it is shown.
# Layout 5 spaces each crossing from the scaled opaque masks and from
# DiveReach, which steps one lane per tap. The daily pipe seed is unchanged.
const LAYOUT_VERSION := 5

# Lane steps. Weights apply only to distances the current lane can reach.
const BAND_NAMES: PackedStringArray = ["0", "1", "2", "3", "4"]
const STEP_WEIGHTS: Array[float] = [0.05, 0.15, 0.25, 0.30, 0.25]

static var reject_counts: Dictionary = {}
static var roll_counts: Dictionary = {}
static var accept_counts: Dictionary = {}
static var spacing_bumps := 0
static var fit_changes := 0
static var variant_changes := 0
static var lane_changes := 0
# Tests can turn this off to measure the older spacing. Gameplay leaves it on.
static var space_crossings := true
# Editor fixtures fail this many opening checks, then behave normally.
static var test_fail_clears := 0
static var _forced_clear := false
static var _gauge: DiveObstacle
static var _art_cache: Dictionary = {}
static var _warm_queue: Array[Dictionary] = []
static var _warm_ready := false
static var _warm_started := false
static var _warm_wait := 0.0
# One column profile per physics step. A resume frame must not spend the
# missed time building the catalog, and a 120 Hz render frame must not build
# a second profile before the next 60 Hz step.
const PROFILE_WARM_STEP := 1.0 / 60.0
static var _prepared_key := ""
static var _prepared: Array[Dictionary] = []
const PROFILE_CACHE_CAP := 800


static func generate(dive_number: int, seed: int) -> Array[Dictionary]:
	var profile := DeepDiveConfig.profile(dive_number)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed if seed != 0 else 1
	var kinds: PackedStringArray = profile["kinds"]
	var min_gap: float = profile["min_gap"]
	var spacing: float = profile["spacing"]
	var speed: float = profile["scroll"]
	var duration: float = profile["duration"]
	var travel: float = profile["first_travel"]
	# The last rock is the one the fish is passing, or has just passed, at the
	# end of the active dive. Nothing is generated past that mark.
	var end_travel := speed * duration
	var specs: Array[Dictionary] = []
	var order := _opening_order(kinds, rng)
	var cursor := 0
	var last := ""
	var streak := 0
	var prev_center := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
	var prev_travel := 0.0
	var prev_lane := DeepDiveConfig.CENTER_LANE
	var prev_spec: Dictionary = {}
	var has_prev := false
	reject_counts = {}
	roll_counts = {}
	accept_counts = {}
	spacing_bumps = 0
	fit_changes = 0
	variant_changes = 0
	lane_changes = 0
	_ensure_gauge()
	while travel < end_travel:
		var kind := order[cursor] if cursor < order.size() else _pick(kinds, rng, last, streak)
		cursor += 1
		var side := rng.randi_range(0, 2)
		if kind == "wreck":
			side = rng.randi_range(0, 1)
		var variant := rng.randi_range(0, 7)
		var template := template_for(kind, variant)
		var drifting := template == "mine" or template.begins_with("mine_") or template == "plank_mine"
		var placed := _place_opening(rng, prev_center, dive_number)
		var lane := int(placed["lane"])
		var center := DeepDiveConfig.lane_center(lane)
		var band := str(placed["band"])
		var window := DeepDiveConfig.lane_window(lane)
		var gap_x := window.x
		var gap_w := window.y
		var dist := absf(center - prev_center)
		var spec := {
			"kind": kind,
			"template": template,
			"travel": travel,
			"gap_x": gap_x,
			"gap_w": gap_w,
			"lane": lane,
			"span": 1,
			"variant": variant,
			"drift": rng.randf_range(12.0, 28.0) if drifting else 0.0,
			"side": side,
			"band": band,
			"center": center,
			"fit": 1.0,
		}
		spec = _fit_opening(spec, prev_lane)
		lane = int(spec["lane"])
		center = float(spec["center"])
		gap_x = float(spec["gap_x"])
		gap_w = float(spec["gap_w"])
		band = str(spec["band"])
		template = str(spec["template"])
		dist = absf(center - prev_center)
		var path := _path_x(prev_center, center)
		var leave := Vector2(1.0, -1.0)
		if has_prev:
			var prev_art: Dictionary = _art(prev_spec)
			leave = DiveObstacle.profile_span(prev_art["profile"], path.x, path.y, float(prev_art["gap_x"]), float(prev_art["gap_w"]))
		var approach_art: Dictionary = _art(spec)
		var approach: Vector2 = DiveObstacle.profile_span(approach_art["profile"], path.x, path.y, float(approach_art["gap_x"]), float(approach_art["gap_w"]))
		var lanes := absi(lane - prev_lane)
		var floor_at := prev_travel + _travel_needed(dist, speed)
		var measured: float = Reach.required_travel(prev_travel, leave, approach, lanes, has_prev)
		var need_at := maxf(floor_at, measured)
		if space_crossings and need_at > travel + 0.5:
			spacing_bumps += 1
			travel = need_at
			spec["travel"] = travel
		if not passage_ok(spec, min_gap) or not DeepDiveConfig.passage_fits_center(center, gap_x, gap_w):
			_bump(reject_counts, "passage")
			travel += spacing
			continue
		if kind == last:
			streak += 1
		else:
			last = kind
			streak = 1
		specs.append(spec)
		prev_center = center
		prev_lane = lane
		prev_travel = travel
		prev_spec = spec.duplicate()
		has_prev = true
		travel += spacing * rng.randf_range(0.94, 1.12)
	return specs


# Slack is the spare time after the body reaches the next lane, before the
# next wall's opaque pixels reach the fish. Same-lane pairs are not crossings.
static func audit_specs(specs: Array[Dictionary]) -> Dictionary:
	var prev_travel := 0.0
	var prev_lane := DeepDiveConfig.CENTER_LANE
	var prev_center := DeepDiveConfig.lane_center(prev_lane)
	var prev_spec: Dictionary = {}
	var has_prev := false
	var min_slack := 999.0
	var worst := "none"
	var required := 0.0
	var available := 0.0
	var crossings := 0
	var visible_lead := 999.0
	var min_honest := 999.0
	for spec in specs:
		var lane := int(spec["lane"])
		var center := float(spec["center"])
		var lanes := absi(lane - prev_lane)
		var path := _path_x(prev_center, center)
		var leave := Vector2(1.0, -1.0)
		if has_prev:
			var prev_art: Dictionary = _art(prev_spec)
			leave = DiveObstacle.profile_span(prev_art["profile"], path.x, path.y, float(prev_art["gap_x"]), float(prev_art["gap_w"]))
		var here: Dictionary = _art(spec)
		var approach: Vector2 = DiveObstacle.profile_span(here["profile"], path.x, path.y, float(here["gap_x"]), float(here["gap_w"]))
		if lanes > 0:
			crossings += 1
			var slack: float = Reach.crossing_margin(prev_travel, float(spec["travel"]), leave, approach, lanes, has_prev)
			var lead := _visible_lead(prev_travel, float(spec["travel"]), leave, approach.x)
			if lead < visible_lead:
				visible_lead = lead
			if slack < min_honest:
				min_honest = slack
			if slack < min_slack:
				min_slack = slack
				required = Reach.body_seconds(lanes)
				available = required + slack
				worst = "%s L%d -> %s L%d (%d) margin %.3f lead %.3f" % [
					str(prev_spec.get("template", "start")), prev_lane,
					str(spec.get("template", "")), lane, lanes, slack, lead,
				]
		prev_travel = float(spec["travel"])
		prev_lane = lane
		prev_center = center
		prev_spec = spec
		has_prev = true
	return {
		"formations": specs.size(),
		"crossings": crossings,
		"min_slack": min_slack,
		"required": required,
		"available": available,
		"worst": worst,
		"visible_lead": visible_lead,
		"min_honest": min_honest,
	}


static func passage_ok(spec: Dictionary, min_gap: float) -> bool:
	var gap_w := float(spec.get("gap_w", 0.0))
	var gap_x := float(spec.get("gap_x", 0.0))
	if gap_w + 0.01 < min_gap:
		return false
	if gap_x < 20.0:
		return false
	if gap_x + gap_w > RR.VIEW_W - 20.0:
		return false
	var kind := str(spec.get("kind", ""))
	if kind != "net" and kind != "pillar" and kind != "mine" and kind != "jelly" and kind != "wreck":
		return false
	return true


static func _opening_order(kinds: PackedStringArray, rng: RandomNumberGenerator) -> PackedStringArray:
	var bag := kinds.duplicate()
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := bag[i]
		bag[i] = bag[j]
		bag[j] = swap
	return bag


static func template_for(kind: String, variant: int) -> String:
	match kind:
		"pillar":
			return "rock_net" if posmod(variant, 4) == 3 else "rock"
		"wreck":
			return "plank_mine" if posmod(variant, 2) == 1 else "plank"
		"mine", "jelly":
			var roll := posmod(variant, 5)
			if roll == 0:
				return "mine"
			if roll == 1:
				return "mine_net"
			return "mine_rock"
		_:
			return "rock_net" if posmod(variant, 5) == 4 else "net"


static func center_range(_dive_number: int) -> Vector2:
	return Vector2(DeepDiveConfig.lane_center(1), DeepDiveConfig.lane_center(DeepDiveConfig.LANE_COUNT))


static func transition_weights(_dive_number: int) -> PackedFloat32Array:
	var weights := PackedFloat32Array()
	for value in STEP_WEIGHTS:
		weights.append(value)
	return weights


static func _travel_needed(distance: float, scroll: float) -> float:
	# Reaction, the slide at the current speed, a beat between taps, and a
	# settle before the wall arrives. The slide speed itself stays put.
	var lanes := distance / DeepDiveConfig.LANE_GAP
	var seconds := 0.30 + distance / DeepDiveConfig.dive_slide_speed() + 0.12
	seconds += 0.06 * maxf(lanes - 1.0, 0.0)
	return scroll * seconds


static func _ensure_gauge() -> void:
	if _gauge != null and is_instance_valid(_gauge):
		return
	_gauge = DiveObstacle.new()
	_gauge.name = "DiveCourseGauge"


static func _path_x(from_x: float, to_x: float) -> Vector2:
	var radius: float = Reach.hit_radius()
	return Vector2(minf(from_x, to_x) - radius, maxf(from_x, to_x) + radius)


static func _art_key(spec: Dictionary) -> String:
	return "%s|%s|%d|%d|%d|%.3f" % [
		str(spec.get("kind", "")),
		str(spec.get("template", "")),
		int(spec.get("lane", 0)),
		int(spec.get("variant", 0)),
		int(spec.get("side", 0)),
		float(spec.get("fit", 1.0)),
	]


static func profiles_ready() -> bool:
	return _warm_ready


# Builds the next course once the shared catalog is warm, so the dive entry
# frame does not construct column profiles. A cold catalog keeps warming
# instead of generating here.
static func prepare_dive(dive_number: int, seed: int) -> bool:
	if not _warm_ready:
		return false
	var key := "%d:%d" % [dive_number, seed]
	if _prepared_key == key and not _prepared.is_empty():
		return true
	_prepared = generate(dive_number, seed)
	_prepared_key = key
	return true


static func take_prepared(dive_number: int, seed: int) -> Array[Dictionary]:
	var key := "%d:%d" % [dive_number, seed]
	if _prepared_key != key or _prepared.is_empty():
		return []
	var specs := _prepared.duplicate(true)
	_prepared = []
	_prepared_key = ""
	return specs


static func profile_cache_count() -> int:
	return _art_cache.size()


static func warm_remaining() -> int:
	return _warm_queue.size()


# Gameplay and the menu call this every render frame. The catalog still
# finishes before the first dive on a slow device, without a loading pause.
static func service_profile_warm(delta: float) -> bool:
	if _warm_ready:
		_warm_wait = 0.0
		return true
	var step := clampf(delta, 0.0, PROFILE_WARM_STEP)
	_warm_wait += step
	if _warm_wait + 0.0000001 < PROFILE_WARM_STEP:
		return false
	_warm_wait = 0.0
	return warm_one_profile()


static func warm_one_profile() -> bool:
	if _warm_ready:
		return true
	_ensure_warm_queue()
	while not _warm_queue.is_empty() and _art_cache.has(_art_key(_warm_queue[0])):
		_warm_queue.pop_front()
	if _warm_queue.is_empty():
		_warm_ready = true
		return true
	var spec: Dictionary = _warm_queue[0]
	var data := _art(spec)
	if not bool(data.get("complete", false)):
		var tries := int(spec.get("_tries", 0)) + 1
		if tries < 3:
			spec["_tries"] = tries
			_warm_queue[0] = spec
			return false
	_warm_queue.pop_front()
	_warm_ready = _warm_queue.is_empty()
	return _warm_ready


# Several catalog entries may fit in one frame. The budget keeps a single
# frame from absorbing the whole cold build.
static func warm_budget_msec(budget: float) -> int:
	var start := Time.get_ticks_usec()
	var limit := maxf(budget, 0.0) * 1000.0
	var built := 0
	while not _warm_ready and Time.get_ticks_usec() - start < limit:
		var before := _warm_queue.size()
		warm_one_profile()
		if _warm_queue.size() < before:
			built += 1
		elif not _warm_ready:
			break
	return built


static func _ensure_warm_queue() -> void:
	if _warm_started:
		return
	_warm_started = true
	var kinds: PackedStringArray = PackedStringArray(["net", "pillar", "mine", "jelly", "wreck"])
	for kind in kinds:
		var sides := 2 if kind == "wreck" else 3
		for variant in 8:
			for lane in DeepDiveConfig.LANE_COUNT:
				for side in sides:
					var window := DeepDiveConfig.lane_window(lane + 1)
					_warm_queue.append({
						"kind": kind,
						"template": template_for(kind, variant),
						"lane": lane + 1,
						"span": 1,
						"variant": variant,
						"side": side,
						"gap_x": window.x,
						"gap_w": window.y,
						"travel": 0.0,
						"center": DeepDiveConfig.lane_center(lane + 1),
						"drift": 0.0,
						"fit": 1.0,
						"band": "0",
					})


static func _art(spec: Dictionary) -> Dictionary:
	var key := _art_key(spec)
	if _art_cache.has(key):
		return _art_cache[key]
	_ensure_gauge()
	_gauge.present(spec)
	var profile: Dictionary = _gauge.column_profile()
	var data := {
		"profile": profile,
		"clear": _opening_clear(_gauge),
		"gap_x": _gauge.gap_x,
		"gap_w": _gauge.gap_w,
		"band_top": _gauge.band_center - _gauge.band_half,
		"complete": bool(profile.get("complete", false)),
	}
	if _forced_clear:
		_forced_clear = false
		return data
	if not bool(data["complete"]):
		return data
	if _art_cache.size() >= PROFILE_CACHE_CAP:
		return data
	_art_cache[key] = data
	return data


# Seconds the next opening is readable before the previous trailing edge clears.
# Positive means the 300 ms reaction can overlap that blocked water.
static func _visible_lead(prev_travel: float, next_travel: float, leave: Vector2, approach_top: float) -> float:
	var radius := Reach.hit_radius()
	var leave_bot := -radius
	if leave.x <= leave.y:
		leave_bot = leave.y
	var clear_scroll := prev_travel + leave_bot + radius
	var seen_scroll := Reach.identify_scroll(next_travel, approach_top)
	return (clear_scroll - seen_scroll) / DeepDiveConfig.DEEP_DIVE_SPEED


static func _fit_opening(spec: Dictionary, prev_lane: int) -> Dictionary:
	var original := spec.duplicate()
	if bool(_art(spec)["clear"]):
		return spec
	var lane := int(spec["lane"])
	var variant := int(spec["variant"])
	var fit := 1.0
	for attempt in 7:
		spec = _retarget(original, lane, prev_lane, variant, fit)
		if bool(_art(spec)["clear"]):
			if not is_equal_approx(fit, 1.0):
				fit_changes += 1
			elif variant != int(original["variant"]):
				variant_changes += 1
			elif lane != int(original["lane"]):
				lane_changes += 1
			return spec
		if attempt == 0:
			fit = 0.82
		elif attempt == 1:
			fit = 0.68
		elif attempt < 5:
			fit = 1.0
			variant = posmod(int(original["variant"]) + (attempt - 1), 8)
		elif attempt == 5:
			fit = 1.0
			variant = int(original["variant"])
			if lane == prev_lane:
				break
			lane += -1 if lane > prev_lane else 1
			lane = clampi(lane, 1, DeepDiveConfig.LANE_COUNT)
	return original


static func _retarget(spec: Dictionary, lane: int, prev_lane: int, variant: int, fit: float) -> Dictionary:
	var window := DeepDiveConfig.lane_window(lane)
	var next := spec.duplicate()
	next["lane"] = lane
	next["variant"] = variant
	next["fit"] = fit
	next["template"] = template_for(str(spec["kind"]), variant)
	next["gap_x"] = window.x
	next["gap_w"] = window.y
	next["center"] = DeepDiveConfig.lane_center(lane)
	next["band"] = str(clampi(absi(lane - prev_lane), 0, 4))
	return next


static func _opening_clear(obs: DiveObstacle) -> bool:
	if OS.has_feature("editor") and not OS.has_feature("template") and test_fail_clears > 0:
		test_fail_clears -= 1
		_forced_clear = true
		return false
	var radius: float = Reach.hit_radius()
	var center := DeepDiveConfig.lane_center(obs.safe_lane())
	var origin := obs.position.y
	var y := obs.band_center - obs.band_half
	var bot := obs.band_center + obs.band_half
	while y <= bot + 0.01:
		if obs.overlaps_art(center, origin + y, radius):
			return false
		y += 28.0
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		if lane == obs.safe_lane():
			continue
		if not obs.overlaps_art(DeepDiveConfig.lane_center(lane), origin + obs.band_center, radius):
			return false
	return true


static func _place_opening(rng: RandomNumberGenerator, prev: float, _dive_number: int) -> Dictionary:
	var prev_lane := DeepDiveConfig.lane_at(prev)
	var choices: Array[int] = []
	var total := 0.0
	for dist in STEP_WEIGHTS.size():
		if not _distance_fits(prev_lane, dist):
			continue
		choices.append(dist)
		total += STEP_WEIGHTS[dist]
	var mark := rng.randf() * maxf(total, 0.001)
	var chosen := choices[0]
	for dist in choices:
		mark -= STEP_WEIGHTS[dist]
		if mark <= 0.0:
			chosen = dist
			break
	_bump(roll_counts, BAND_NAMES[chosen])
	var lane := prev_lane
	if chosen > 0:
		var dirs: Array[int] = []
		if prev_lane - chosen >= 1:
			dirs.append(-1)
		if prev_lane + chosen <= DeepDiveConfig.LANE_COUNT:
			dirs.append(1)
		var dir := dirs[0]
		if dirs.size() > 1:
			dir = dirs[rng.randi_range(0, dirs.size() - 1)]
		lane = prev_lane + dir * chosen
	_bump(accept_counts, BAND_NAMES[chosen])
	return {"center": DeepDiveConfig.lane_center(lane), "band": BAND_NAMES[chosen], "lane": lane}


static func _distance_fits(lane: int, dist: int) -> bool:
	if dist == 0:
		return true
	return lane - dist >= 1 or lane + dist <= DeepDiveConfig.LANE_COUNT


static func _bump(counts: Dictionary, key: String) -> void:
	counts[key] = int(counts.get(key, 0)) + 1


static func _pick(kinds: PackedStringArray, rng: RandomNumberGenerator, last: String, streak: int) -> String:
	if kinds.is_empty():
		return "net"
	if kinds.size() == 1 or streak < 2:
		return kinds[rng.randi_range(0, kinds.size() - 1)]
	var choices: PackedStringArray = PackedStringArray()
	for kind in kinds:
		if kind != last:
			choices.append(kind)
	if choices.is_empty():
		return kinds[0]
	return choices[rng.randi_range(0, choices.size() - 1)]
