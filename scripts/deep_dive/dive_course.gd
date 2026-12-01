class_name DiveCourse
extends RefCounted

# Dive obstacles are rebuilt from the course seed. Pipe courses stay on
# RR.COURSE_VERSION, so a ghost still matches the swim it was recorded
# with. Replay calls this same generator, so the dive the ghost was
# recorded against is the dive it is shown.
const LAYOUT_VERSION := 4

# Lane steps. Weights apply only to distances the current lane can reach.
const BAND_NAMES: PackedStringArray = ["0", "1", "2", "3", "4"]
const STEP_WEIGHTS: Array[float] = [0.05, 0.15, 0.25, 0.30, 0.25]

static var reject_counts: Dictionary = {}
static var roll_counts: Dictionary = {}
static var accept_counts: Dictionary = {}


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
	var end_travel := speed * duration + RR.VIEW_H
	var specs: Array[Dictionary] = []
	var order := _opening_order(kinds, rng)
	var cursor := 0
	var last := ""
	var streak := 0
	var prev_center := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
	var prev_travel := 0.0
	reject_counts = {}
	roll_counts = {}
	accept_counts = {}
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
		var need := _travel_needed(dist, speed)
		if travel - prev_travel < need:
			travel = prev_travel + need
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
		}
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
		prev_travel = travel
		travel += spacing * rng.randf_range(0.94, 1.12)
	return specs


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
