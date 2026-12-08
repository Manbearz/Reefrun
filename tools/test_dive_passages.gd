extends SceneTree

# One safe passage per formation, across the dives that start by pipe 1000.
const PIPE_LIMIT := 1000
const SEED_COUNT := 20

const EXCLUDED := [
	"spears.png", "arch.png", "rock_a.png", "rock_g.png", "rock_h.png",
	"mine_d.png", "mine_chain_a.png", "mine_chain_b.png",
	"jelly_purple.png", "jelly_blue.png", "jelly_orange.png", "jelly_small.png",
	"seaweed_a.png", "seaweed_b.png", "seaweed_c.png", "seaweed_d.png", "seaweed_e.png",
	"coral_a.png", "coral_b.png", "coral_c.png", "coral_d.png",
	"bubbles_a.png", "bubbles_c.png",
]

const APPROVED := {
	"rock_b.png": true, "rock_c.png": true, "rock_d.png": true, "rock_e.png": true, "rock_f.png": true,
	"net_a.png": true, "net_b.png": true, "net_c.png": true, "net_d.png": true,
	"planks.png": true,
	"mine_a.png": true, "mine_b.png": true, "mine_c.png": true,
}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := _audit()
	print("[dive-passages] %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _audit() -> bool:
	if RR.COURSE_VERSION != 1 or DiveCourse.LAYOUT_VERSION != 5:
		push_error("[dive-passages] course version changed")
		return false
	if CourseBuilder.dive_seed(1, 1) != 998:
		push_error("[dive-passages] dive seed formula changed")
		return false
	if not _widths_shrink():
		return false
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var presented := 0
	var dives := 0
	var pipe := 0
	var templates := {}
	var min_center := 9999.0
	var max_center := -1.0
	var bins: Array[int] = []
	bins.resize(10)
	var rolls := {}
	var accepts := {}
	var rejects := {}
	var far_left_to_right := 0
	var far_right_to_left := 0
	var unreachable := 0
	var same_run := 0
	var best_same_run := 0
	var best_pattern := 1
	while true:
		var next_pipe := DeepDiveConfig.dive_pipe(dives)
		if next_pipe > PIPE_LIMIT:
			break
		if next_pipe <= pipe:
			push_error("[dive-passages] dive pipes did not advance")
			return false
		pipe = next_pipe
		var dive_number := dives + 1
		dives += 1
		for seed in range(1, SEED_COUNT + 1):
			var first := DiveCourse.generate(dive_number, seed)
			var again := DiveCourse.generate(dive_number, seed)
			if not _same(first, again):
				push_error("[dive-passages] dive %d seed %d is not deterministic" % [dive_number, seed])
				return false
			if first.is_empty():
				push_error("[dive-passages] dive %d seed %d was empty" % [dive_number, seed])
				return false
			_add_counts(rolls, DiveCourse.roll_counts)
			_add_counts(accepts, DiveCourse.accept_counts)
			_add_counts(rejects, DiveCourse.reject_counts)
			var bounds := DiveCourse.center_range(dive_number)
			var span := maxf(bounds.y - bounds.x, 1.0)
			var prev_center := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
			var prev_travel := 0.0
			var last_dir := 0
			var buckets: Array[int] = []
			var speed := DeepDiveConfig.DEEP_DIVE_SPEED
			for spec in first:
				var template := str(spec.get("template", ""))
				templates[template] = true
				var lane := int(spec["lane"])
				var span_n := int(spec["span"])
				var gap_w := float(spec["gap_w"])
				var gap_x := float(spec["gap_x"])
				var travel := float(spec["travel"])
				var center := gap_x + gap_w * 0.5
				if span_n != 1:
					push_error("[dive-passages] dive %d span %d" % [dive_number, span_n])
					return false
				if lane > DeepDiveConfig.LANE_COUNT or (lane >= 1 and not DeepDiveConfig.passage_fits(lane, gap_x, gap_w)):
					push_error("[dive-passages] dive %d lane %d does not fit the fish" % [dive_number, lane])
					return false
				var window := DeepDiveConfig.lane_window(lane)
				if absf(gap_w - window.y) > 0.6 or absf(gap_x - window.x) > 0.6:
					push_error("[dive-passages] dive %d gap %.1f,%.1f is not lane %d" % [dive_number, gap_x, gap_w, lane])
					return false
				if absf(center - DeepDiveConfig.lane_center(lane)) > 0.6 or not DeepDiveConfig.passage_fits_center(center, gap_x, gap_w):
					push_error("[dive-passages] dive %d center %.1f is not lane %d" % [dive_number, center, lane])
					return false
				var move := center - prev_center
				var dt := (travel - prev_travel) / speed
				var need := absf(move) / DeepDiveConfig.dive_slide_speed() + 0.30
				if dt + 0.05 < need:
					unreachable += 1
				var from_left := prev_center <= bounds.x + span * 0.20
				var from_right := prev_center >= bounds.y - span * 0.20
				var to_left := center <= bounds.x + span * 0.20
				var to_right := center >= bounds.y - span * 0.20
				if from_left and to_right:
					far_left_to_right += 1
				if from_right and to_left:
					far_right_to_left += 1
				var dir := 0 if absf(move) < span * 0.08 else signi(int(round(move)))
				if dir != 0 and dir == last_dir:
					same_run += 1
					best_same_run = maxi(best_same_run, same_run)
				else:
					same_run = 1 if dir != 0 else 0
				if dir != 0:
					last_dir = dir
				min_center = minf(min_center, center)
				max_center = maxf(max_center, center)
				bins[clampi(int(center / RR.VIEW_W * 10.0), 0, 9)] += 1
				buckets.append(int(round(center / 20.0)))
				prev_center = center
				prev_travel = travel
				obs.present(spec)
				presented += 1
				if not _one_passage(obs, spec, dive_number, seed):
					return false
			best_pattern = maxi(best_pattern, _longest_pattern(buckets))
	if dives < 20 or pipe < PIPE_LIMIT - DeepDiveConfig.DIVE_PIPE_STRIDE or SEED_COUNT < 20:
		push_error("[dive-passages] only reached pipe %d across %d dives" % [pipe, dives])
		return false
	for need in ["rock", "net", "plank", "mine", "rock_net", "plank_mine", "mine_rock", "mine_net"]:
		if not templates.has(need):
			push_error("[dive-passages] missing template %s" % need)
			return false
	obs.free()
	_report(presented, min_center, max_center, bins, rolls, accepts, rejects, far_left_to_right, far_right_to_left, unreachable, best_same_run, best_pattern)
	var sample := DiveCourse.generate(10, 4)
	var bits: PackedStringArray = []
	var from_x := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
	for spec in sample:
		var at := float(spec["center"])
		bits.append("%.0f %s %+.0f" % [at, spec["band"], at - from_x])
		from_x = at
	print("[dive-passages] sample dive 10 seed 4: %s" % " | ".join(bits))
	var accepted_total := 0
	for key in accepts.keys():
		accepted_total += int(accepts[key])
	var zero_share := float(accepts.get("0", 0)) / maxf(float(accepted_total), 1.0)
	var long_share := float(int(accepts.get("3", 0)) + int(accepts.get("4", 0))) / maxf(float(accepted_total), 1.0)
	var fallbacks := int(rejects.get("fallback", 0))
	if presented < 1000 or far_left_to_right < 1 or far_right_to_left < 1:
		push_error("[dive-passages] variety openings=%d LtoR=%d RtoL=%d" % [presented, far_left_to_right, far_right_to_left])
		return false
	if unreachable > 0 or fallbacks > 0 or zero_share > 0.20 or long_share < 0.02:
		push_error("[dive-passages] fairness unreachable=%d fallback=%d stay=%.2f long=%.2f" % [unreachable, fallbacks, zero_share, long_share])
		return false
	if best_pattern > 12 or best_same_run < 2:
		push_error("[dive-passages] pattern=%d same-direction=%d" % [best_pattern, best_same_run])
		return false
	if min_center > 90.0 or max_center < RR.VIEW_W - 90.0:
		push_error("[dive-passages] range %.1f..%.1f" % [min_center, max_center])
		return false
	return true


func _widths_shrink() -> bool:
	var bands := [1, 4, 7, 10, 13, 16, 20]
	var previous := 9999.0
	for dive in bands:
		var width := DeepDiveConfig.opening_width(dive)
		if width > previous + 0.01:
			push_error("[dive-passages] dive %d opening grew" % dive)
			return false
		previous = width
	var diameter := DeepDiveConfig.fish_diameter()
	var expect := {1: 3.0, 4: 2.6, 7: 2.3, 10: 2.0, 13: 1.8, 16: 1.6}
	for dive in expect.keys():
		if absf(DeepDiveConfig.opening_width(int(dive)) - diameter * float(expect[dive])) > 0.01:
			push_error("[dive-passages] dive %d opening size" % int(dive))
			return false
	return diameter > 30.0 and diameter < 50.0


func _one_passage(obs: DiveObstacle, spec: Dictionary, dive_number: int, seed: int) -> bool:
	var fish_y := DeepDiveConfig.FISH_Y
	obs.place(fish_y - obs.band_center)
	var center := obs.gap_x + obs.gap_w * 0.5
	var radius := DeepDiveConfig.fish_half_y()
	var hit_radius := radius - DiveObstacle.FORGIVE
	if obs.overlaps_art(center, fish_y, hit_radius):
		push_error("[dive-passages] dive %d seed %d opening is not swimmable" % [dive_number, seed])
		return false
	var safe_lane := int(spec.get("lane", 0))
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		var at := DeepDiveConfig.lane_center(lane)
		var blocked := obs.overlaps_art(at, fish_y, hit_radius)
		if lane == safe_lane and blocked:
			push_error("[dive-passages] dive %d seed %d safe lane %d is solid" % [dive_number, seed, lane])
			return false
		if lane != safe_lane and not blocked:
			push_error("[dive-passages] dive %d seed %d lane %d can be bypassed" % [dive_number, seed, lane])
			return false
	var inner_left := obs.gap_x + radius + 1.0
	var inner_right := obs.gap_x + obs.gap_w - radius - 1.0
	if inner_left < inner_right and (obs.overlaps_art(inner_left, fish_y, radius) or obs.overlaps_art(inner_right, fish_y, radius)):
		push_error("[dive-passages] dive %d seed %d art crosses the opening" % [dive_number, seed])
		return false
	var solid := obs.solid_world()
	if solid.x < 0.0 or not obs.clips_body(solid.x, solid.y):
		push_error("[dive-passages] dive %d seed %d solid art does not hit" % [dive_number, seed])
		return false
	var right_x := obs.gap_x + obs.gap_w + (RR.VIEW_W - obs.gap_x - obs.gap_w) * 0.5
	if obs.gap_x > 36.0 and not obs.visual_covers(obs.gap_x * 0.5):
		push_error("[dive-passages] dive %d seed %d left side has no art" % [dive_number, seed])
		return false
	if RR.VIEW_W - (obs.gap_x + obs.gap_w) > 36.0 and not obs.visual_covers(right_x):
		push_error("[dive-passages] dive %d seed %d right side has no art" % [dive_number, seed])
		return false
	for spr in obs._sprites:
		if not spr.visible or spr.texture == null:
			continue
		var file := spr.texture.resource_path.get_file()
		if file in EXCLUDED or not APPROVED.has(file):
			push_error("[dive-passages] unapproved %s" % file)
			return false
		if not is_equal_approx(spr.scale.x, spr.scale.y) or spr.scale.x <= 0.0:
			push_error("[dive-passages] stretched %s" % file)
			return false
		if spr.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
			push_error("[dive-passages] filtered %s" % file)
			return false
		if file == "planks.png" and spr.flip_h:
			push_error("[dive-passages] mirrored planks")
			return false
		if file.begins_with("mine_") and (spr.flip_h or absf(spr.rotation) > 0.001):
			push_error("[dive-passages] posed mine")
			return false
		var half := _half(spr)
		var left := spr.position.x - half
		var right := spr.position.x + half
		if file != "planks.png" and (left < -2.0 or right > RR.VIEW_W + 2.0):
			push_error("[dive-passages] %s leaves the view" % file)
			return false
		if file != "planks.png" and right > obs.gap_x and left < obs.gap_x + obs.gap_w:
			var into := minf(right, obs.gap_x + obs.gap_w) - maxf(left, obs.gap_x)
			if into > 4.0:
				push_error("[dive-passages] %s crosses the opening by %.1f" % [file, into])
				return false
	var wood := obs.opaque_span()
	if wood.y > wood.x and (wood.x < -4.0 or wood.y > RR.VIEW_W + 4.0):
		push_error("[dive-passages] dive %d seed %d art leaves the view %.1f..%.1f" % [dive_number, seed, wood.x, wood.y])
		return false
	if obs.art_gap_intrusion() > 3.0:
		push_error("[dive-passages] dive %d seed %d art enters the opening" % [dive_number, seed])
		return false
	return true


func _half(spr: Sprite2D) -> float:
	var hx := float(spr.texture.get_width()) * spr.scale.x * 0.5
	var hy := float(spr.texture.get_height()) * spr.scale.y * 0.5
	return hx * absf(cos(spr.rotation)) + hy * absf(sin(spr.rotation))


func _report(presented: int, min_center: float, max_center: float, bins: Array[int], rolls: Dictionary, accepts: Dictionary, rejects: Dictionary, left_to_right: int, right_to_left: int, unreachable: int, same_run: int, pattern: int) -> void:
	var accepted_total := 0
	for key in accepts.keys():
		accepted_total += int(accepts[key])
	var roll_total := 0
	for key in rolls.keys():
		roll_total += int(rolls[key])
	var reject_total := 0
	for key in rejects.keys():
		reject_total += int(rejects[key])
	print("[dive-passages] openings=%d center %.1f..%.1f" % [presented, min_center, max_center])
	print("[dive-passages] position bins (54px): %s" % [bins])
	print("[dive-passages] rolls=%s" % rolls)
	print("[dive-passages] accepted=%s" % accepts)
	var shares := {}
	for name in DiveCourse.BAND_NAMES:
		shares[name] = snapped(float(accepts.get(name, 0)) / maxf(float(accepted_total), 1.0), 0.001)
	print("[dive-passages] accepted probabilities=%s" % shares)
	print("[dive-passages] rejected=%s total=%d of %d rolls" % [rejects, reject_total, roll_total])
	print("[dive-passages] far L->R=%d R->L=%d unreachable=%d same-direction run=%d longest pattern=%d" % [left_to_right, right_to_left, unreachable, same_run, pattern])


func _add_counts(into: Dictionary, source: Dictionary) -> void:
	for key in source.keys():
		into[key] = int(into.get(key, 0)) + int(source[key])


func _longest_pattern(buckets: Array[int]) -> int:
	var best := 1
	var count := buckets.size()
	for period in range(1, 8):
		var matched := 0
		for i in range(period, count):
			if buckets[i] == buckets[i - period]:
				matched += 1
				best = maxi(best, matched + period)
			else:
				matched = 0
	return best


func _same(a: Array[Dictionary], b: Array[Dictionary]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		for key in ["kind", "template", "lane", "span", "side", "variant", "gap_x", "gap_w", "travel", "center", "band"]:
			if str(a[i][key]) != str(b[i][key]):
				return false
	return true
