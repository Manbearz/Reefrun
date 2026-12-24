class_name CourseBuilder
extends RefCounted

# How many unspawned pipes to keep ahead of the player, and how many to append.
# The seed formula is part of the competitive continuation. Pipes already generated
# stay put; only the next chunk uses this seed.
const CHUNK_PIPES := 40
const LOOKAHEAD := 16
# Published Daily layout 5 keeps the original opening band so a live course
# does not change under an already published challenge id.
const PLACEMENT_LEGACY := 0
# Unlimited and layout 7 use openings across the shared visible water.
# Layout 5 and layout 6 keep the original openings so build 33 and build 34
# play the same pipes under those Daily identities.
const PLACEMENT_WIDE := 1
const WIDE_EDGE := 4.0
const WIDE_CLEAR := 4.0
const REACH_MARGIN := 28.0
# pipe_sand.png is 207px wide. The hit column is PIPE_HIT_WIDTH of the scaled sprite.
const PIPE_TEX_W := 207.0
# ground.png is 178px tall and the reef draws it at 0.78, bled 18px past the bottom.
const GROUND_TEX_H := 178.0
const GROUND_SCALE := 0.78


static func shared_ground_top() -> float:
	return RR.VIEW_H - GROUND_TEX_H * GROUND_SCALE + RR.GROUND_BLEED


static func wide_center_limits(gap: float) -> Vector2:
	var half := gap * 0.5
	return Vector2(RR.PLAY_TOP + WIDE_EDGE + half, shared_ground_top() - WIDE_EDGE - half)


static func generate(seed: int, pipe_count: int = RR.PIPE_COUNT, start_index: int = 0, placement: int = PLACEMENT_LEGACY, previous_gap_y: float = -1.0, previous_gap_h: float = -1.0) -> Dictionary:
	var course_rng := RandomNumberGenerator.new()
	course_rng.seed = seed
	var layout: Array[Dictionary] = []
	var x := RR.PIPE_SPEED * RR.FIRST_PIPE
	var prev_y := previous_gap_y
	var prev_h := previous_gap_h
	var window := reach_seconds()
	var rise := max_rise(window) - REACH_MARGIN
	var drop := max_drop(window) - REACH_MARGIN
	for i in pipe_count:
		var n := start_index + i
		var gap := RR.GAP - minf(float(n / 18), 18.0)
		var slot := course_rng.randi_range(0, 4)
		var half := gap * 0.5
		var gap_y := 0.0
		if placement == PLACEMENT_WIDE:
			var limits := wide_center_limits(gap)
			gap_y = lerpf(limits.x, limits.y, float(slot) / 4.0)
			gap_y = reachable_gap(gap_y, gap, prev_y, prev_h, rise, drop, limits)
		else:
			var pad := RR.FISH_HIT + 8.0
			var top := RR.PLAY_TOP + half + pad
			var bottom := RR.PLAY_BOTTOM - half - pad
			gap_y = lerpf(top, bottom, float(slot) / 4.0)
		layout.append({
			"x": x,
			"gap_y": gap_y,
			"gap_h": gap,
			"style": RR.PIPE_IDS[course_rng.randi() % RR.PIPE_IDS.size()],
		})
		prev_y = gap_y
		prev_h = gap
		x += RR.PIPE_SPEED * RR.PIPE_INTERVAL
	var lanes := _harpoon_lanes(course_rng, maxi(1, pipe_count / RR.HARPOON_EVERY) + 2)
	return {
		"layout": layout,
		"harpoon_lanes": lanes,
	}


# Keep a wide opening inside the band the fish can still enter from the
# previous opening. The slot draw stays one RNG step, so harpoon lanes and
# pipe styles match the legacy stream for the same seed.
static func reachable_gap(want: float, gap_h: float, prev_y: float, prev_h: float, rise: float, drop: float, limits: Vector2) -> float:
	if prev_y < 0.0 or prev_h <= 0.0:
		return clampf(want, limits.x, limits.y)
	var prev_safe_bottom := prev_y + prev_h * 0.5 - RR.FISH_HIT - WIDE_CLEAR
	var prev_safe_top := prev_y - prev_h * 0.5 + RR.FISH_HIT + WIDE_CLEAR
	var next_safe_bottom := want + gap_h * 0.5 - RR.FISH_HIT - WIDE_CLEAR
	var next_safe_top := want - gap_h * 0.5 + RR.FISH_HIT + WIDE_CLEAR
	if prev_safe_bottom - next_safe_bottom > rise:
		want += (prev_safe_bottom - next_safe_bottom) - rise
	next_safe_top = want - gap_h * 0.5 + RR.FISH_HIT + WIDE_CLEAR
	if next_safe_top - prev_safe_top > drop:
		want -= (next_safe_top - prev_safe_top) - drop
	return clampf(want, limits.x, limits.y)


# Time between leaving one pipe and entering the next, after both hit columns
# and the fish radius. A transition has to fit in this window, not the full
# 1.5 second pipe interval.
static func reach_seconds() -> float:
	var half_hit := PIPE_TEX_W * RR.PIPE_SCALE * RR.PIPE_HIT_WIDTH * 0.5
	var blocked := 2.0 * (half_hit + RR.FISH_HIT) / RR.PIPE_SPEED
	return maxf(0.4, RR.PIPE_INTERVAL - blocked)


static func max_rise(seconds: float) -> float:
	var y := 0.0
	var v := 0.0
	var ticks := int(round(seconds * 60.0))
	for _t in ticks:
		v = -RR.FLAP
		v = minf(v + RR.GRAVITY / 60.0, RR.TERMINAL)
		y += v / 60.0
	return -y


static func max_drop(seconds: float) -> float:
	var y := 0.0
	var v := 0.0
	var ticks := int(round(seconds * 60.0))
	for _t in ticks:
		v = minf(v + RR.GRAVITY / 60.0, RR.TERMINAL)
		y += v / 60.0
	return y


static func validate_determinism(seed: int, pipe_count: int = 100) -> bool:
	var a := generate(seed, pipe_count)
	var b := generate(seed, pipe_count)
	var la: Array = a["layout"]
	var lb: Array = b["layout"]
	if la.size() != lb.size():
		push_error("Course size mismatch seed=%d %d vs %d" % [seed, la.size(), lb.size()])
		return false
	for i in la.size():
		if not specs_equal(la[i], lb[i]):
			push_error("Course mismatch seed=%d i=%d a=%s b=%s" % [seed, i, str(la[i]), str(lb[i])])
			return false
	var ha: PackedInt32Array = a["harpoon_lanes"]
	var hb: PackedInt32Array = b["harpoon_lanes"]
	if ha != hb:
		push_error("Harpoon sequence mismatch seed=%d" % seed)
		return false
	if OS.has_feature("editor") or OS.is_debug_build():
		print("[course] seed %d: %d pipes + %d harpoon lanes identical" % [seed, la.size(), ha.size()])
	return true


# Each shot leaves one of the four lanes safe. A volley of HARPOON_SHOTS
# uses distinct safe lanes, and the next shot never repeats the previous one.
static func _harpoon_lanes(course_rng: RandomNumberGenerator, volleys: int) -> PackedInt32Array:
	var lanes := PackedInt32Array()
	var prev := -1
	var count := RR.HARPOON_LANES
	for _volley in volleys:
		var used := PackedInt32Array()
		for _shot in RR.HARPOON_SHOTS:
			var lane := course_rng.randi_range(0, count - 1)
			var spins := 0
			while (lane == prev or used.has(lane)) and spins < count:
				lane = (lane + 1 + course_rng.randi_range(0, count - 2)) % count
				spins += 1
			if lane == prev or used.has(lane):
				for candidate in count:
					if candidate != prev and not used.has(candidate):
						lane = candidate
						break
			used.append(lane)
			lanes.append(lane)
			prev = lane
	return lanes


static func extension_seed(course_seed: int, layout_size: int) -> int:
	return course_seed + layout_size * 13 + 3


static func continuation(course_seed: int, layout_size: int, placement: int = PLACEMENT_LEGACY, previous_gap_y: float = -1.0, previous_gap_h: float = -1.0) -> Dictionary:
	return generate(extension_seed(course_seed, layout_size), CHUNK_PIPES, layout_size, placement, previous_gap_y, previous_gap_h)


# Rebased copies. The caller appends them so a typed layout array is not copied.
static func placed_specs(layout: Array, extra: Array) -> Array:
	var placed: Array = []
	if extra.is_empty():
		return placed
	var spacing := RR.PIPE_SPEED * RR.PIPE_INTERVAL
	var base := spacing
	if not layout.is_empty():
		base = float(layout[layout.size() - 1]["x"]) + spacing
	var origin := float(extra[0]["x"])
	for spec in extra:
		var copy: Dictionary = (spec as Dictionary).duplicate()
		copy["x"] = base + float(copy["x"]) - origin
		placed.append(copy)
	return placed


# One event list for a seed: pipes, coins, the shared harpoon schedule, and
# each Deep Dive's environment and obstacles. Times are distance / speed, so
# the render frame rate does not appear in them. A dive still waits for a
# clear corridor; that wait uses the same rule in both modes.
static func course_events(seed: int, pipe_count: int = RR.PIPE_COUNT, placement: int = PLACEMENT_LEGACY) -> Array:
	var built := generate(seed, pipe_count, 0, placement)
	var layout: Array = built["layout"]
	var lanes: PackedInt32Array = built["harpoon_lanes"]
	var events: Array = []
	var lane_i := 0
	var harpoon_n := 0
	var dive_n := 0
	for i in layout.size():
		var spec: Dictionary = layout[i]
		var course_t := float(spec["x"]) / RR.PIPE_SPEED
		events.append({
			"id": "pipe:%d" % i,
			"t": course_t,
			"x": float(spec["x"]),
			"gap_y": float(spec["gap_y"]),
			"gap_h": float(spec["gap_h"]),
			"style": str(spec["style"]),
		})
		if (i + 1) % RR.COIN_EVERY == 0 and i + 1 < layout.size():
			var nxt: Dictionary = layout[i + 1]
			events.append({
				"id": "coin:%d" % i,
				"t": course_t,
				"x": (float(spec["x"]) + float(nxt["x"])) * 0.5,
				"y": (float(spec["gap_y"]) + float(nxt["gap_y"])) * 0.5,
			})
		var passed := i + 1
		if passed == DeepDiveConfig.harpoon_pipe(harpoon_n):
			for shot in RR.HARPOON_SHOTS:
				if lane_i >= lanes.size():
					break
				var shot_t := course_t + RR.HARPOON_WARN + float(shot) * _harpoon_cycle()
				events.append({
					"id": "harpoon:%d" % lane_i,
					"t": shot_t,
					"lane": int(lanes[lane_i]),
					"pipe": passed,
				})
				lane_i += 1
			harpoon_n += 1
		if passed == DeepDiveConfig.dive_pipe(dive_n):
			dive_n += 1
			_append_dive(events, seed, dive_n, course_t, passed)
	return events


# Same formula the swim uses when a dive begins. Dive 1, 2, 3 stay fixed
# for a course seed, and a new daily seed moves every dive.
static func dive_seed(course_seed: int, dive_number: int) -> int:
	var base := course_seed if course_seed != 0 else 1
	return base + maxi(dive_number, 1) * 997


static func _append_dive(events: Array, course_seed: int, dive_number: int, course_t: float, pipe: int) -> void:
	var profile := DeepDiveConfig.profile(dive_number)
	var kinds: PackedStringArray = profile["kinds"]
	var names := ""
	for kind in kinds:
		if names != "":
			names += ","
		names += str(kind)
	events.append({
		"id": "dive:%d" % dive_number,
		"t": course_t,
		"pipe": pipe,
		"kinds": names,
		"duration": float(profile["duration"]),
	})
	var specs: Array[Dictionary] = DiveCourse.generate(dive_number, dive_seed(course_seed, dive_number))
	var scroll: float = profile["scroll"]
	for n in specs.size():
		var spec: Dictionary = specs[n]
		events.append({
			"id": "dive:%d:obs:%d" % [dive_number, n],
			"t": course_t + float(spec["travel"]) / scroll,
			"kind": str(spec["kind"]),
			"travel": float(spec["travel"]),
			"lane": int(spec["lane"]),
			"span": int(spec["span"]),
			"gap_x": float(spec["gap_x"]),
			"gap_w": float(spec["gap_w"]),
			"variant": int(spec["variant"]),
			"side": int(spec["side"]),
			"drift": float(spec["drift"]),
		})
	events.append({
		"id": "dive:%d:exit" % dive_number,
		"t": course_t + DeepDiveConfig.intro_total() + float(profile["duration"]),
		"pipe": pipe,
	})


static func _harpoon_cycle() -> float:
	# Animation starts on frame 1 and runs to the last frame, then holds,
	# then the next warning begins.
	return 9.0 * RR.HARPOON_FRAME + RR.HARPOON_HOLD + RR.HARPOON_WARN


# Pipe ids in the order a fixed step would spawn them. Positions stay on the
# seeded layout; only the step changes.
static func spawn_ids(seed: int, step: float, seconds: float = 20.0) -> PackedStringArray:
	var layout: Array = generate(seed, RR.PIPE_COUNT)["layout"]
	var ids := PackedStringArray()
	var scroll := 0.0
	var t := 0.0
	var index := 0
	var lead := RR.VIEW_W + 80.0
	while t < seconds and index < layout.size():
		scroll += RR.PIPE_SPEED * step
		t += step
		while index < layout.size() and float(layout[index]["x"]) <= scroll + lead:
			ids.append("pipe:%d" % index)
			index += 1
	return ids


# Obstacle ids a dive would spawn while scrolling at a fixed step. The course
# itself comes from dive_seed; the step only decides when each one crosses
# the spawn line.
static func dive_spawn_ids(course_seed: int, dive_number: int, step: float, seconds: float = 8.0) -> PackedStringArray:
	var specs: Array[Dictionary] = DiveCourse.generate(dive_number, dive_seed(course_seed, dive_number))
	var ids := PackedStringArray()
	var scroll := 0.0
	var cursor := 0
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var limit := RR.screen_bottom() + 180.0
	# A fixed step count. Adding `step` until `t < seconds` takes one extra
	# 60fps frame, because 480 * (1/60) lands just under 8.
	var steps := int(round(seconds / step))
	for _i in steps:
		if cursor >= specs.size():
			break
		scroll += speed * step
		while cursor < specs.size():
			var spec: Dictionary = specs[cursor]
			var screen_y := DeepDiveConfig.FISH_Y + float(spec["travel"]) - scroll
			if screen_y > limit:
				break
			ids.append("%s:%d:%d" % [str(spec["kind"]), int(spec["lane"]), cursor])
			cursor += 1
	return ids


static func warning_fire_time(step: float) -> float:
	var warn := RR.HARPOON_WARN
	var t := 0.0
	var guard := 0
	while warn > 0.0001 and guard < 10000:
		var dt := minf(step, warn)
		warn -= dt
		t += dt
		guard += 1
	return t


static func specs_equal(a: Dictionary, b: Dictionary) -> bool:
	return (
		is_equal_approx(float(a.get("x", 0.0)), float(b.get("x", 0.0)))
		and is_equal_approx(float(a.get("gap_y", 0.0)), float(b.get("gap_y", 0.0)))
		and is_equal_approx(float(a.get("gap_h", 0.0)), float(b.get("gap_h", 0.0)))
		and str(a.get("style", "")) == str(b.get("style", ""))
	)
