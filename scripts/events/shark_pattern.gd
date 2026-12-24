class_name SharkPattern
extends RefCounted

# Shark rows cover the playable height. Adjacent rows overlap, and every
# generated event threatens every fixed height at least once. Colors come
# from the cosmetic stream, so they never change lanes, times, or speeds.
# A pattern is kept only when a fish using the real flap, gravity, and
# terminal speed can reach the next opening after seeing the warning.

# Center starts past the right edge by more than the drawn half-width, so the
# whole shark enters from offscreen.
const SPAWN_X := 668.0
# Drawn height is shared by every color. The source sharks face right and are
# flipped when drawn, so the hit box stays centered on the sprite.
const DRAW_H := 128.0
const BODY_HALF_W := 108.0
const BODY_HALF_H := 60.0
const WARN_H := 92.0
const PASS_SLACK := 0.18
# A tap sets climb to FLAP, so a fish holding one height still rises about this
# far and drops a little. A safe hold has to keep that whole swing clear.
const HOVER_UP := 100.0
const HOVER_DOWN := 12.0
const POOL := 80
const COLORS := 3
# Previous speeds were 756 + level * 132. These are another 25% faster.
const SPEED_BASE := 945.0
const SPEED_STEP := 165.0
const ACTIVE_SECS := 20.0
const PREV_SPEED_BASE := 756.0
const PREV_SPEED_STEP := 132.0
# Drawn shark is about 223px wide. The nose is the left edge after the flip.
const DRAWN_HALF_W := 116.0
# The drawn shark is about 222px wide, and the wake sits behind the tail.
const DESPAWN_X := -180.0
# Time after the warning appears before the fairness flight starts moving.
const REACT_SECS := 0.22
# A fish needs its own height plus a little room to pass between sharks.
const OPEN_MIN := 128.0
const ROW_STEP := 84.0


static func lane_ys() -> PackedFloat32Array:
	var ys := PackedFloat32Array()
	for lane in RR.HARPOON_LANES:
		for slot in RR.HARPOON_PER_LANE:
			ys.append(RR.harpoon_lane_y(lane, slot))
	return ys


static func attack_ys() -> PackedFloat32Array:
	var top := RR.PLAY_TOP + 66.0
	var bottom := RR.screen_bottom() - 66.0
	var span := maxf(bottom - top, 1.0)
	var steps := maxi(int(ceil(span / ROW_STEP)), 4)
	var ys := PackedFloat32Array()
	for i in steps + 1:
		ys.append(top + span * float(i) / float(steps))
	return ys


static func pair_count() -> int:
	return attack_ys().size()


static func pair_y(lanes: PackedFloat32Array, pair: int) -> float:
	var rows := lanes if lanes.size() >= 2 else attack_ys()
	var index := clampi(pair, 0, maxi(rows.size() - 1, 0))
	return rows[index]


static func hit_half() -> float:
	return BODY_HALF_H + RR.FISH_HIT


static func difficulty_for_index(index: int) -> int:
	return clampi(index - 1, 0, 3)


static func make(seed: int, difficulty: int, event_index: int = 1) -> Dictionary:
	var level := clampi(difficulty, 0, 3)
	var lanes := attack_ys()
	var stream := CourseStreams.mix(seed, EventRotation.LAYOUT_EVENTS, "%s:shark:%d" % [CourseStreams.OBSTACLE, maxi(event_index, 1)])
	for attempt in 10:
		var built := _build(stream + attempt * 17, level, lanes, 1.0 + float(attempt) * 0.06, false)
		if passes(built):
			_paint(built, seed, event_index)
			return built
	var fallback := _fallback(lanes, level)
	_paint(fallback, seed, event_index)
	return fallback


static func overlap_demo(seed: int, difficulty: int) -> Dictionary:
	var level := clampi(difficulty, 0, 3)
	var lanes := attack_ys()
	var stream := CourseStreams.mix(seed, EventRotation.LAYOUT_EVENTS, "%s:shark-overlap:%d" % [CourseStreams.OBSTACLE, level])
	for attempt in 16:
		var built := _build(stream + attempt * 13, level, lanes, 1.0, true)
		if passes(built) and has_overlap(built):
			_paint(built, seed, 1)
			return built
	return make(seed, level, 1)


static func has_overlap(pattern: Dictionary) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	for i in attacks.size():
		for j in range(i + 1, attacks.size()):
			if absf(float(attacks[i].get("launch", 0.0)) - float(attacks[j].get("launch", 0.0))) <= 0.0001:
				continue
			if _windows_overlap(attacks[i], attacks[j]):
				return true
	return false


static func passes(pattern: Dictionary) -> bool:
	if not passes_without_flight(pattern):
		return false
	return flyable(pattern, 1.0 / 60.0) and flyable(pattern, 1.0 / 120.0)


# Everything passes() asks apart from the two flights. SharkBuild has already
# flown both a slice at a time, and flying them again in one frame stalls it.
static func passes_without_flight(pattern: Dictionary) -> bool:
	if not _structure_ok(pattern):
		return false
	if safe_gap(pattern).x >= 1.0:
		return false
	return not dumb_survives(pattern)


static func build_candidate(seed: int, level: int, lanes: PackedFloat32Array, gap_scale: float, overlap: bool) -> Dictionary:
	var rows := lanes if lanes.size() >= 4 else attack_ys()
	return _build(seed, level, rows, gap_scale, overlap)


static func candidate_begin(seed: int, level: int, lanes: PackedFloat32Array, gap_scale: float, overlap: bool) -> Dictionary:
	var rows := lanes if lanes.size() >= 4 else attack_ys()
	return build_begin(seed, level, rows, gap_scale, overlap)


static func paint(pattern: Dictionary, seed: int, event_index: int) -> void:
	_paint(pattern, seed, event_index)


static func fly_begin(pattern: Dictionary, dt: float) -> Dictionary:
	return {
		"pattern": pattern,
		"dt": dt,
		"y": float(pattern.get("start_y", 400.0)),
		"vy": 0.0,
		"t": 0.0,
		"target": float(pattern.get("start_y", 400.0)),
		"aim_at": -1.0,
	}


static func fly_step(state: Dictionary, budget_usec: int) -> int:
	var pattern: Dictionary = state.get("pattern", {})
	var attacks: Array = pattern.get("attacks", [])
	var dt := float(state.get("dt", 1.0 / 60.0))
	if attacks.is_empty() or dt <= 0.0:
		return -1
	var duration := float(pattern.get("duration", 0.0))
	var y := float(state.get("y", 400.0))
	var vy := float(state.get("vy", 0.0))
	var t := float(state.get("t", 0.0))
	var target := float(state.get("target", y))
	var aim_at := float(state.get("aim_at", -1.0))
	var packed := _pack_attacks(attacks)
	var started := Time.get_ticks_usec()
	while t <= duration + dt:
		if t + 0.00001 >= aim_at:
			if _can_react(t, attacks):
				target = _aim(y, t, attacks, PackedFloat32Array(), target)
			aim_at = _next_edge(t, attacks)
		if y > target + 5.0 or (y > target - 2.0 and vy > 40.0):
			vy = -RR.FLAP
		vy = minf(vy + RR.GRAVITY * dt, RR.TERMINAL)
		y += vy * dt
		if y < RR.PLAY_TOP or y > RR.screen_bottom():
			return -1
		if _hits_packed(packed, t, dt, y):
			return -1
		t += dt
		if Time.get_ticks_usec() - started >= budget_usec:
			state["y"] = y
			state["vy"] = vy
			state["t"] = t
			state["target"] = target
			state["aim_at"] = aim_at
			return 0
	return 1


static func flyable(pattern: Dictionary, dt: float) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	if attacks.is_empty() or dt <= 0.0:
		return false
	var y := float(pattern.get("start_y", 400.0))
	var vy := 0.0
	var t := 0.0
	var duration := float(pattern.get("duration", 0.0))
	var target := y
	var aim_at := -1.0
	var packed := _pack_attacks(attacks)
	while t <= duration + dt:
		if t + 0.00001 >= aim_at:
			if _can_react(t, attacks):
				target = _aim(y, t, attacks, PackedFloat32Array(), target)
			aim_at = _next_edge(t, attacks)
		# Hold the safe opening. Climbing past it can drift back into the shark.
		if y > target + 5.0 or (y > target - 2.0 and vy > 40.0):
			vy = -RR.FLAP
		vy = minf(vy + RR.GRAVITY * dt, RR.TERMINAL)
		y += vy * dt
		if y < RR.PLAY_TOP or y > RR.screen_bottom():
			return false
		if _hits_packed(packed, t, dt, y):
			return false
		t += dt
	return true


static func pass_time(launch: float, speed: float) -> float:
	# The nose reaches the fish before the sprite center does.
	var lead := BODY_HALF_W + RR.FISH_HIT
	return launch + maxf(SPAWN_X - RR.PLAYER_X - lead, 1.0) / maxf(speed, 1.0)


static func clear_time(launch: float, speed: float) -> float:
	var tail := BODY_HALF_W + RR.FISH_HIT
	return launch + (SPAWN_X - RR.PLAYER_X + tail) / maxf(speed, 1.0)


static func body_hits(prev_x: float, x: float, shark_y: float, fish_x: float, fish_y: float) -> bool:
	var min_x := minf(prev_x, x) - BODY_HALF_W
	var max_x := maxf(prev_x, x) + BODY_HALF_W
	if fish_x < min_x - RR.FISH_HIT or fish_x > max_x + RR.FISH_HIT:
		return false
	return absf(fish_y - shark_y) <= BODY_HALF_H + RR.FISH_HIT


static func safe_gap(pattern: Dictionary) -> Vector2:
	var attacks: Array = pattern.get("attacks", [])
	var clear := hit_half()
	var bands: Array[Vector2] = []
	for attack in attacks:
		var y := float(attack.get("y", 0.0))
		bands.append(Vector2(y - clear, y + clear))
	bands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var cursor := RR.PLAY_TOP
	var best := 0.0
	var best_at := cursor
	var bottom := RR.screen_bottom()
	for band in bands:
		if band.x > cursor + 0.5:
			var gap := band.x - cursor
			if gap > best:
				best = gap
				best_at = cursor
		cursor = maxf(cursor, band.y)
	if bottom - cursor > best:
		best = bottom - cursor
		best_at = cursor
	return Vector2(best, best_at)


static func camp_hold(pattern: Dictionary) -> float:
	# A fixed height survives only when a hover around it never meets a shark.
	var attacks: Array = pattern.get("attacks", [])
	var y := RR.PLAY_TOP + 4.0
	var bottom := RR.screen_bottom() - 4.0
	while y <= bottom:
		if _hold_clear(y, attacks):
			return y
		y += 4.0
	return -1.0


static func dumb_survives(pattern: Dictionary) -> bool:
	for period in [12, 18, 24]:
		if _dumb_flight(pattern, period, 1.0 / 60.0):
			return true
	return false


static func wave_stats(pattern: Dictionary) -> Dictionary:
	var attacks: Array = pattern.get("attacks", [])
	var groups := {}
	for attack in attacks:
		var key := "%.4f" % float(attack.get("launch", 0.0))
		groups[key] = int(groups.get(key, 0)) + 1
	var singles := 0
	var doubles := 0
	var triples := 0
	var together := 0
	for key in groups.keys():
		var count := int(groups[key])
		if count <= 1:
			singles += 1
		elif count == 2:
			doubles += 1
			together += 1
		else:
			triples += 1
			together += 1
	var waves := singles + doubles + triples
	var span := 0.0
	if not attacks.is_empty():
		span = float(attacks[attacks.size() - 1].get("launch", 0.0)) - float(attacks[0].get("launch", 0.0))
	return {
		"waves": waves,
		"singles": singles,
		"doubles": doubles,
		"triples": triples,
		"together": together,
		"attacks": attacks.size(),
		"span": span,
		"duration": float(pattern.get("duration", 0.0)),
		"gap": safe_gap(pattern).x,
		"opening": min_opening(pattern),
	}


static func min_opening(pattern: Dictionary) -> float:
	var attacks: Array = pattern.get("attacks", [])
	var best := 100000.0
	var seen := {}
	for attack in attacks:
		var key := "%.4f" % float(attack.get("pass", 0.0))
		if seen.has(key):
			continue
		seen[key] = true
		var widest := _widest_opening(float(attack.get("pass", 0.0)), attacks)
		if widest > 0.0:
			best = minf(best, widest)
	if best > 99999.0:
		return 0.0
	return best


static func openings_at(t: float, attacks: Array) -> Array[Vector2]:
	var clear := hit_half()
	var bands: Array[Vector2] = []
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if t + 0.001 < pass_time(launch, speed) - 0.04:
			continue
		if t > clear_time(launch, speed) + 0.02:
			continue
		var y := float(attack.get("y", 0.0))
		bands.append(Vector2(y - clear, y + clear))
	bands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var gaps: Array[Vector2] = []
	var cursor := RR.PLAY_TOP
	var bottom := RR.screen_bottom()
	for band in bands:
		if band.x - cursor >= OPEN_MIN:
			gaps.append(Vector2(cursor, band.x))
		cursor = maxf(cursor, band.y)
	if bottom - cursor >= OPEN_MIN:
		gaps.append(Vector2(cursor, bottom))
	return gaps


static func warn_lead(level: int, speed: float) -> float:
	# Keep the previous warning-to-impact window after the faster crossing.
	var previous := PREV_SPEED_BASE + float(level) * PREV_SPEED_STEP
	var reach := SPAWN_X - RR.PLAYER_X
	var lost := reach / maxf(previous, 1.0) - reach / maxf(speed, 1.0)
	return 1.68 - float(level) * 0.1 + maxf(lost, 0.0)


static func _structure_ok(pattern: Dictionary) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	if attacks.is_empty():
		return false
	var lanes: PackedFloat32Array = pattern.get("lanes", attack_ys())
	if lanes.size() < 4:
		return false
	var launches := {}
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var warn := float(attack.get("warn", 0.0))
		var speed := float(attack.get("speed", 1.0))
		var pair := int(attack.get("pair", -1))
		if warn < 0.7 or speed < 80.0:
			return false
		if pair < 0 or pair >= lanes.size():
			return false
		if absf(float(attack.get("y", 0.0)) - pair_y(lanes, pair)) > 0.05:
			return false
		if absf(launch - warn - float(attack.get("warn_at", launch - warn))) > 0.001:
			return false
		var pass_at := pass_time(launch, speed)
		if absf(pass_at - float(attack.get("pass", pass_at))) > 0.02:
			return false
		var color := int(attack.get("color", 0))
		if color < 0 or color >= COLORS:
			return false
		var key := "%.4f" % launch
		launches[key] = int(launches.get(key, 0)) + 1
		if int(launches[key]) > 3:
			return false
	return true


static func _build(seed: int, level: int, lanes: PackedFloat32Array, gap_scale: float, force_overlap: bool) -> Dictionary:
	var job := build_begin(seed, level, lanes, gap_scale, force_overlap)
	while not build_step(job, 1 << 30):
		pass
	return job["pattern"]


# The same pattern, laid out a few waves at a time. Building it in one call
# takes longer than a frame.
static func build_begin(seed: int, level: int, lanes: PackedFloat32Array, gap_scale: float, force_overlap: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed if seed != 0 else 1
	var speed := SPEED_BASE + float(level) * SPEED_STEP
	var warn := warn_lead(level, speed)
	var gap := (1.28 - float(level) * 0.1) * gap_scale / 1.5
	if force_overlap:
		gap *= 0.72
	var attacks: Array = []
	var launch := warn
	var start_y := (RR.PLAY_TOP + RR.screen_bottom()) * 0.5
	return {
		"rng": rng,
		"level": level,
		"lanes": lanes,
		"force_overlap": force_overlap,
		"speed": speed,
		"warn": warn,
		"gap": gap,
		"attacks": attacks,
		"launch": launch,
		"first_launch": launch,
		"start_y": start_y,
		"previous_open": start_y,
		"uncovered": _all_rows(lanes.size()),
		"overlapped": false,
	}


# Works for about budget_usec. Returns true once job["pattern"] is ready. A step
# always finishes one wave, so it can run a little over.
static func build_step(job: Dictionary, budget_usec: int) -> bool:
	if job.has("pattern"):
		return true
	var rng: RandomNumberGenerator = job["rng"]
	var level: int = job["level"]
	var lanes: PackedFloat32Array = job["lanes"]
	var force_overlap: bool = job["force_overlap"]
	var speed: float = job["speed"]
	var warn: float = job["warn"]
	var gap: float = job["gap"]
	var attacks: Array = job["attacks"]
	var launch: float = job["launch"]
	var first_launch: float = job["first_launch"]
	var start_y: float = job["start_y"]
	var previous_open: float = job["previous_open"]
	var uncovered: Array[int] = job["uncovered"]
	var overlapped: bool = job["overlapped"]
	var started := Time.get_ticks_usec()
	while launch <= first_launch + ACTIVE_SECS + 0.001 and attacks.size() < POOL - 4:
		if Time.get_ticks_usec() - started >= budget_usec:
			job["launch"] = launch
			job["previous_open"] = previous_open
			job["overlapped"] = overlapped
			return false
		var progress := clampf((launch - first_launch) / ACTIVE_SECS, 0.0, 1.0)
		var pace := lerpf(1.12, 0.72, progress)
		var separated := maxf(gap * pace, clear_time(0.0, speed) + 0.42)
		var overlap_roll := rng.randf()
		var want_overlap := not attacks.is_empty() and not overlapped and overlap_roll < (0.7 if force_overlap else 0.22)
		var size := _wave_size(rng, force_overlap)
		var rows: Array = []
		var step := separated
		overlapped = false
		if want_overlap:
			var short := clear_time(0.0, speed) * 0.58
			var trial := launch - separated + short
			if trial > float(attacks[attacks.size() - 1].get("launch", 0.0)) + 0.12:
				rows = _pick_wave(rng, lanes, attacks, size, trial, warn, speed, start_y, previous_open, uncovered, true)
				if not rows.is_empty():
					launch = trial
					step = separated
					overlapped = true
		if rows.is_empty():
			rows = _pick_wave(rng, lanes, attacks, size, launch, warn, speed, start_y, previous_open, uncovered)
		if rows.is_empty() and size > 1:
			rows = _pick_wave(rng, lanes, attacks, size - 1, launch, warn, speed, start_y, previous_open, uncovered)
		if rows.is_empty():
			rows = _pick_wave(rng, lanes, attacks, 1, launch, warn, speed, start_y, previous_open, uncovered)
		if rows.is_empty():
			launch += gap * 0.5
			continue
		for row in rows:
			attacks.append(_attack(lanes, int(row), warn, launch, speed, pass_time(launch, speed)))
			uncovered.erase(int(row))
		previous_open = _safe_hold(previous_open, pass_time(launch, speed), attacks)
		if previous_open < 0.0:
			previous_open = start_y
		# Leave the previous sharks time to clear, unless this wave kept the same opening.
		launch += step
	_cover_rows(attacks, lanes, uncovered, warn, speed)
	if attacks.is_empty():
		attacks.append(_attack(lanes, mini(1, lanes.size() - 1), warn, warn, speed, pass_time(warn, speed)))
	attacks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("launch", 0.0)) < float(b.get("launch", 0.0)))
	var last_clear := 0.0
	for attack in attacks:
		last_clear = maxf(last_clear, clear_time(float(attack["launch"]), speed))
	job["pattern"] = {
		"lanes": lanes,
		"attacks": attacks,
		"start_y": start_y,
		"duration": last_clear + 0.35,
		"active": ACTIVE_SECS,
		"difficulty": level,
		"speed": speed,
		"warn": warn,
	}
	return true


static func _attack(lanes: PackedFloat32Array, pair: int, warn: float, launch: float, speed: float, pass_at: float) -> Dictionary:
	return {
		"pair": pair,
		"lane": pair,
		"lane_b": pair,
		"y": pair_y(lanes, pair),
		"warn": warn,
		"warn_at": launch - warn,
		"launch": launch,
		"speed": speed,
		"pass": pass_at,
		"color": 0,
	}


static func _wave_size(rng: RandomNumberGenerator, force_overlap: bool) -> int:
	var roll := rng.randf()
	var triple := 0.25
	var pair := 0.70
	if force_overlap:
		triple = 0.34
		pair = 0.78
	if roll < triple:
		return 3
	if roll < pair:
		return 2
	return 1


static func _all_rows(count: int) -> Array[int]:
	var rows: Array[int] = []
	for i in count:
		rows.append(i)
	return rows


static func _pick_wave(rng: RandomNumberGenerator, lanes: PackedFloat32Array, attacks: Array, size: int, launch: float, warn: float, speed: float, start_y: float, previous_open: float, uncovered: Array[int], keep_hold: bool = false) -> Array:
	var order := _all_rows(lanes.size())
	for i in range(order.size() - 1, 0, -1):
		var swap := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[swap]
		order[swap] = tmp
	var pressure := rng.randf() < 0.62
	var best: Array = []
	var fallback: Array = []
	for _try in 10:
		var chosen := _choose_rows(rng, order, size, lanes, pressure, previous_open, uncovered)
		if chosen.size() < size:
			_shuffle(rng, order)
			continue
		if _same_rows(chosen, attacks, launch):
			_shuffle(rng, order)
			continue
		var trial_attacks: Array = attacks.duplicate()
		for row in chosen:
			trial_attacks.append(_attack(lanes, int(row), warn, launch, speed, pass_time(launch, speed)))
		if _wave_has_opening(trial_attacks, launch, speed) and _reach_wave(trial_attacks, launch, speed, previous_open if not attacks.is_empty() else start_y, attacks.is_empty()):
			var kept := _safe_hold(previous_open, pass_time(launch, speed), trial_attacks)
			if keep_hold and not _hold_open(previous_open, pass_time(launch, speed), trial_attacks):
				_shuffle(rng, order)
				continue
			if kept >= 0.0 and absf(kept - previous_open) <= 8.0 and not pressure:
				return chosen
			if pressure and _covers_y(chosen, lanes, previous_open):
				return chosen
			if fallback.is_empty():
				fallback = chosen
			if best.is_empty():
				best = chosen
		_shuffle(rng, order)
	if not fallback.is_empty():
		return fallback
	return best


static func _choose_rows(rng: RandomNumberGenerator, order: Array[int], size: int, lanes: PackedFloat32Array, pressure: bool, previous_open: float, uncovered: Array[int]) -> Array:
	var chosen: Array = []
	var step := _row_step(lanes)
	var need := 4
	if step > 1.0:
		need = maxi(4, int(ceil((hit_half() * 2.0 + OPEN_MIN) / step)))
	var prefer: Array[int] = []
	if not uncovered.is_empty() and rng.randf() < 0.7:
		prefer = uncovered.duplicate()
	for row in prefer:
		if chosen.size() >= size:
			break
		if _row_fits(row, chosen, need):
			chosen.append(row)
	for row in order:
		if chosen.size() >= size:
			break
		if chosen.has(row):
			continue
		if not _row_fits(row, chosen, need):
			continue
		chosen.append(row)
	if chosen.size() < size:
		return []
	if pressure and not _covers_y(chosen, lanes, previous_open):
		var press := _row_near(lanes, previous_open)
		if press >= 0 and not chosen.has(press) and _row_fits(press, chosen, need):
			chosen[chosen.size() - 1] = press
	chosen.sort()
	return chosen


static func _row_fits(row: int, chosen: Array, need: int) -> bool:
	for taken in chosen:
		if absi(row - int(taken)) < need:
			return false
	return true


static func _row_step(lanes: PackedFloat32Array) -> float:
	if lanes.size() < 2:
		return ROW_STEP
	return absf(lanes[1] - lanes[0])


static func _row_near(lanes: PackedFloat32Array, y: float) -> int:
	var best := -1
	var best_d := 100000.0
	for i in lanes.size():
		var dist := absf(lanes[i] - y)
		if dist < best_d:
			best_d = dist
			best = i
	return best


static func _covers_y(rows: Array, lanes: PackedFloat32Array, y: float) -> bool:
	for row in rows:
		if absf(pair_y(lanes, int(row)) - y) <= hit_half():
			return true
	return false


static func _same_rows(rows: Array, attacks: Array, launch: float) -> bool:
	if attacks.is_empty():
		return false
	var previous: Array = []
	var last := float(attacks[attacks.size() - 1].get("launch", -1.0))
	for attack in attacks:
		if absf(float(attack.get("launch", 0.0)) - last) <= 0.0001:
			previous.append(int(attack.get("pair", -1)))
	if previous.size() != rows.size():
		return false
	var left := previous.duplicate()
	left.sort()
	var right := rows.duplicate()
	right.sort()
	for i in left.size():
		if int(left[i]) != int(right[i]):
			return false
	return launch >= last


static func _shuffle(rng: RandomNumberGenerator, order: Array[int]) -> void:
	for i in range(order.size() - 1, 0, -1):
		var swap := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[swap]
		order[swap] = tmp


static func _wave_has_opening(attacks: Array, launch: float, speed: float) -> bool:
	var pass_at := pass_time(launch, speed)
	return _widest_opening(pass_at, attacks) >= OPEN_MIN and _safe_hold(400.0, pass_at, attacks) >= 0.0


static func _widest_opening(t: float, attacks: Array) -> float:
	var widest := 0.0
	for gap in openings_at(t, attacks):
		widest = maxf(widest, gap.y - gap.x)
	return widest


static func _opening_center(t: float, attacks: Array, from_y: float) -> float:
	var best := from_y
	var best_d := 100000.0
	for gap in openings_at(t, attacks):
		var mid := (gap.x + gap.y) * 0.5
		var dist := absf(mid - from_y)
		if dist < best_d:
			best_d = dist
			best = mid
	return best


static func _reach_wave(attacks: Array, launch: float, speed: float, from_y: float, first: bool) -> bool:
	var pass_at := pass_time(launch, speed)
	var goal := _safe_hold(from_y, pass_at, attacks)
	if goal < 0.0:
		return false
	if not first and _overlaps_previous(attacks, launch):
		return absf(goal - from_y) <= 8.0
	var window := pass_at - REACT_SECS if first else maxf(_move_window(attacks, launch), 0.28)
	return absf(goal - from_y) <= 340.0 * window + 8.0


static func _overlaps_previous(attacks: Array, launch: float) -> bool:
	var previous_clear := 0.0
	var found := false
	for attack in attacks:
		var at := float(attack.get("launch", 0.0))
		if at + 0.0001 < launch:
			previous_clear = maxf(previous_clear, clear_time(at, float(attack.get("speed", 1.0))))
			found = true
	return found and launch < previous_clear


static func _move_window(attacks: Array, launch: float) -> float:
	# The fish can leave the previous opening only after those sharks have cleared.
	var cleared := 0.0
	var speed := 1.0
	for attack in attacks:
		var at := float(attack.get("launch", 0.0))
		if at + 0.0001 < launch:
			cleared = maxf(cleared, clear_time(at, float(attack.get("speed", 1.0))))
			speed = float(attack.get("speed", speed))
	if cleared <= 0.0:
		return launch
	return pass_time(launch, speed) - cleared


static func warn_lead_window(attacks: Array, launch: float) -> float:
	var previous := 0.0
	for attack in attacks:
		var at := float(attack.get("launch", 0.0))
		if at + 0.0001 < launch:
			previous = maxf(previous, pass_time(at, float(attack.get("speed", 1.0))))
	if previous <= 0.0:
		return launch
	return pass_time(launch, float(attacks[attacks.size() - 1].get("speed", 1.0))) - previous


static func _cover_rows(attacks: Array, lanes: PackedFloat32Array, uncovered: Array[int], warn: float, speed: float) -> void:
	if uncovered.is_empty() or attacks.is_empty():
		return
	# Rewrite late waves so every row is threatened inside the active window.
	var cursor := attacks.size() - 1
	for row in uncovered:
		while cursor >= 0:
			var launch := float(attacks[cursor].get("launch", 0.0))
			var wave: Array[int] = []
			var index := cursor
			while index >= 0 and absf(float(attacks[index].get("launch", 0.0)) - launch) <= 0.0001:
				wave.append(index)
				index -= 1
			cursor = index
			if wave.size() != 1:
				continue
			var slot := wave[0]
			var previous: Dictionary = attacks[slot]
			attacks[slot] = _attack(lanes, row, warn, launch, speed, pass_time(launch, speed))
			if not _wave_has_opening(attacks, launch, speed):
				attacks[slot] = previous
				continue
			break


static func _route_open(pattern: Dictionary) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	if attacks.is_empty():
		return false
	var hold := float(pattern.get("start_y", 400.0))
	var previous := 0.0
	var seen := {}
	var times: Array[float] = []
	for attack in attacks:
		var pass_at := float(attack.get("pass", 0.0))
		var key := "%.4f" % pass_at
		if seen.has(key):
			continue
		seen[key] = true
		times.append(pass_at)
	times.sort()
	for pass_at in times:
		var goal := _safe_hold(hold, pass_at, attacks)
		if goal < 0.0:
			return false
		var window := pass_at - previous
		if previous <= 0.0:
			window = pass_at
		# 340 px/s is below a sustained climb, so a route that clears this can
		# still be flown with ordinary taps.
		if absf(goal - hold) > 340.0 * maxf(window, 0.0) + 8.0:
			return false
		hold = goal
		previous = pass_at
	return true


static func _safe_hold(from_y: float, t: float, attacks: Array) -> float:
	var bands := _hazard_bands(t, attacks)
	var best := -1.0
	var best_d := 100000.0
	var hold := RR.PLAY_TOP + HOVER_UP + 10.0
	while hold < RR.screen_bottom() - HOVER_DOWN - 28.0:
		if not _hold_hits(hold, bands):
			var dist := absf(hold - from_y)
			if dist < best_d:
				best_d = dist
				best = hold
		hold += 8.0
	return best


static func passes_partial(pattern: Dictionary) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	if attacks.is_empty():
		return false
	var lanes: PackedFloat32Array = pattern.get("lanes", attack_ys())
	for attack in attacks:
		var pair := int(attack.get("pair", -1))
		if pair < 0 or pair >= lanes.size():
			return false
		if absf(float(attack.get("y", 0.0)) - pair_y(lanes, pair)) > 0.05:
			return false
	return flyable(pattern, 1.0 / 60.0)


static func _imminent(t: float, attack: Dictionary) -> bool:
	var launch := float(attack.get("launch", 0.0))
	var speed := float(attack.get("speed", 1.0))
	if t + 0.001 < float(attack.get("warn_at", launch)) + REACT_SECS:
		return false
	if t > clear_time(launch, speed) + 0.02:
		return false
	return pass_time(launch, speed) - t <= 1.7 or t + 0.001 >= launch


static func _next_edge(t: float, attacks: Array) -> float:
	var next := t + 0.25
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		var edges := [
			float(attack.get("warn_at", launch)) + REACT_SECS,
			pass_time(launch, speed) - 1.7,
			launch - 0.02,
			clear_time(launch, speed) + 0.02,
			clear_time(launch, speed) + 0.05,
		]
		for edge in edges:
			var at := float(edge)
			if at > t + 0.00001 and at < next:
				next = at
	return next


static func _can_react(t: float, attacks: Array) -> bool:
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if t + 0.001 < float(attack.get("warn_at", launch)) + REACT_SECS:
			continue
		if t > clear_time(launch, speed) + 0.05:
			continue
		return true
	return false


static func _threatened(t: float, attacks: Array) -> bool:
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if t + 0.85 < float(attack.get("warn_at", launch)):
			continue
		if t > clear_time(launch, speed) + 0.05:
			continue
		return true
	return false


static func _aim(y: float, t: float, attacks: Array, _lanes: PackedFloat32Array = PackedFloat32Array(), held: float = -1.0) -> float:
	var crossing := _crossing_bands(t, attacks)
	var upcoming := _focus_bands(t, attacks)
	if not crossing.is_empty():
		# Stay clear of sharks that are already crossing. Move early only when
		# the next opening is safe against those sharks too.
		var both := crossing.duplicate()
		both.append_array(upcoming)
		var early := _nearest_hold(y, held, both)
		if early >= 0.0:
			return early
		var stay := _nearest_hold(y, held, crossing)
		if stay >= 0.0:
			return stay
	var picked := _nearest_hold(y, held, upcoming)
	if picked >= 0.0:
		return picked
	# Hover room can disappear while several warnings overlap. The fish can
	# still pass through a collision opening until a steadier hold returns.
	var best := held if held >= 0.0 else y
	var best_d := 100000.0
	var found := false
	for gap in _warned_openings(t, attacks):
		if gap.y - gap.x < OPEN_MIN:
			continue
		var mid := (gap.x + gap.y) * 0.5
		var dist := absf(mid - y)
		if dist < best_d:
			best_d = dist
			best = mid
			found = true
	if found:
		return best
	return held if held >= 0.0 else y


static func _nearest_hold(y: float, held: float, bands: Array) -> float:
	if bands.is_empty():
		return held if held >= 0.0 else y
	if held >= 0.0 and not _hold_hits(held, bands):
		return held
	var best := -1.0
	var best_d := 100000.0
	var hold := RR.PLAY_TOP + HOVER_UP + 10.0
	while hold < RR.screen_bottom() - HOVER_DOWN - 28.0:
		if not _hold_hits(hold, bands):
			var dist := absf(hold - y)
			if dist < best_d:
				best_d = dist
				best = hold
		hold += 8.0
	return best


static func _focus_bands(t: float, attacks: Array) -> Array:
	# Dodge the wave that arrives next. A later warning does not pull the fish
	# through sharks that have not finished crossing.
	var soonest := 100000.0
	for attack in attacks:
		if not _imminent(t, attack):
			continue
		soonest = minf(soonest, pass_time(float(attack.get("launch", 0.0)), float(attack.get("speed", 1.0))))
	var bands: Array = []
	var clear := hit_half()
	for attack in attacks:
		if not _imminent(t, attack):
			continue
		var pass_at := pass_time(float(attack.get("launch", 0.0)), float(attack.get("speed", 1.0)))
		if pass_at > soonest + 0.05:
			continue
		var shark_y := float(attack.get("y", 0.0))
		bands.append(Vector2(shark_y - clear - HOVER_DOWN, shark_y + clear + HOVER_UP))
	return bands


static func _crossing_bands(t: float, attacks: Array) -> Array:
	var bands: Array = []
	var clear := hit_half()
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if t + 0.02 < launch:
			continue
		if t > clear_time(launch, speed) + 0.02:
			continue
		var shark_y := float(attack.get("y", 0.0))
		bands.append(Vector2(shark_y - clear - HOVER_DOWN, shark_y + clear + HOVER_UP))
	return bands


static func _warned_bands(t: float, attacks: Array) -> Array:
	var bands: Array = []
	var clear := hit_half()
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if not _imminent(t, attack):
			continue
		var shark_y := float(attack.get("y", 0.0))
		bands.append(Vector2(shark_y - clear - HOVER_DOWN, shark_y + clear + HOVER_UP))
	return bands


static func _inside_gap(y: float, gaps: Array[Vector2]) -> bool:
	for gap in gaps:
		if y >= gap.x + 8.0 and y <= gap.y - 8.0:
			return true
	return false


static func _warned_openings(t: float, attacks: Array) -> Array[Vector2]:
	var clear := hit_half()
	var bands: Array[Vector2] = []
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if not _imminent(t, attack):
			continue
		var shark_y := float(attack.get("y", 0.0))
		bands.append(Vector2(shark_y - clear, shark_y + clear))
	bands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var gaps: Array[Vector2] = []
	var cursor := RR.PLAY_TOP
	var bottom := RR.screen_bottom()
	for band in bands:
		if band.x - cursor >= OPEN_MIN:
			gaps.append(Vector2(cursor, band.x))
		cursor = maxf(cursor, band.y)
	if bottom - cursor >= OPEN_MIN:
		gaps.append(Vector2(cursor, bottom))
	return gaps


static func _hazard_bands(t: float, attacks: Array) -> Array:
	var bands: Array = []
	var clear := BODY_HALF_H + RR.FISH_HIT
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if t + 1.05 < float(attack.get("warn_at", launch)):
			continue
		if t > clear_time(launch, speed):
			continue
		var shark_y := float(attack.get("y", 0.0))
		bands.append(Vector2(shark_y - clear - HOVER_DOWN, shark_y + clear + HOVER_UP))
	return bands


static func _hold_open(hold_y: float, t: float, attacks: Array) -> bool:
	return hold_y >= 0.0 and not _hold_hits(hold_y, _hazard_bands(t, attacks))


static func _hold_hits(hold_y: float, bands: Array) -> bool:
	var swing_top := hold_y - HOVER_UP
	var swing_bot := hold_y + HOVER_DOWN
	if swing_top < RR.PLAY_TOP + 6.0 or swing_bot > RR.screen_bottom() - 20.0:
		return true
	for band in bands:
		var span: Vector2 = band
		if hold_y >= span.x and hold_y <= span.y:
			return true
	return false


static func _pack_attacks(attacks: Array) -> Array:
	var launches := PackedFloat32Array()
	var speeds := PackedFloat32Array()
	var ys := PackedFloat32Array()
	for attack in attacks:
		launches.append(float(attack.get("launch", 0.0)))
		speeds.append(float(attack.get("speed", 1.0)))
		ys.append(float(attack.get("y", 0.0)))
	return [launches, speeds, ys]


static func _hits_packed(packed: Array, t: float, dt: float, y: float) -> bool:
	var launches: PackedFloat32Array = packed[0]
	var speeds: PackedFloat32Array = packed[1]
	var ys: PackedFloat32Array = packed[2]
	var clear_y := BODY_HALF_H + RR.FISH_HIT
	for i in launches.size():
		var launch := launches[i]
		if t + 0.0001 < launch or t - launch > 2.4:
			continue
		var speed := speeds[i]
		var x := SPAWN_X - (t - launch) * speed
		var prev := SPAWN_X if t - dt < launch else x + speed * dt
		var min_x := minf(prev, x) - BODY_HALF_W
		var max_x := maxf(prev, x) + BODY_HALF_W
		if RR.PLAYER_X < min_x - RR.FISH_HIT or RR.PLAYER_X > max_x + RR.FISH_HIT:
			continue
		if absf(y - ys[i]) <= clear_y:
			return true
	return false


static func _hits_any(attacks: Array, t: float, dt: float, y: float) -> bool:
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		if t + 0.0001 < launch or t - launch > 2.4:
			continue
		var speed := float(attack.get("speed", 1.0))
		var x := SPAWN_X - (t - launch) * speed
		var prev := x + speed * dt
		if t - dt < launch:
			prev = SPAWN_X
		if body_hits(prev, x, float(attack.get("y", 0.0)), RR.PLAYER_X, y):
			return true
	return false


static func _hold_clear(hold_y: float, attacks: Array) -> bool:
	var swing_top := hold_y - HOVER_UP
	var swing_bot := hold_y + HOVER_DOWN
	for attack in attacks:
		var shark_y := float(attack.get("y", 0.0))
		var clear := hit_half()
		if swing_bot >= shark_y - clear and swing_top <= shark_y + clear:
			return false
	return true


static func _dumb_flight(pattern: Dictionary, period: int, dt: float) -> bool:
	var attacks: Array = pattern.get("attacks", [])
	var y := float(pattern.get("start_y", 400.0))
	var vy := 0.0
	var t := 0.0
	var tick := 0
	var duration := float(pattern.get("duration", 0.0))
	while t <= duration + dt:
		if tick % period == 0:
			vy = -RR.FLAP
		vy = minf(vy + RR.GRAVITY * dt, RR.TERMINAL)
		y += vy * dt
		if y < RR.PLAY_TOP or y > RR.screen_bottom():
			return false
		if _hits_any(attacks, t, dt, y):
			return false
		t += dt
		tick += 1
	return true


static func _windows_overlap(left: Dictionary, right: Dictionary) -> bool:
	var a0 := pass_time(float(left.get("launch", 0.0)), float(left.get("speed", 1.0)))
	var a1 := clear_time(float(left.get("launch", 0.0)), float(left.get("speed", 1.0)))
	var b0 := pass_time(float(right.get("launch", 0.0)), float(right.get("speed", 1.0)))
	var b1 := clear_time(float(right.get("launch", 0.0)), float(right.get("speed", 1.0)))
	return a0 <= b1 + PASS_SLACK and b0 <= a1 + PASS_SLACK


static func _paint(pattern: Dictionary, seed: int, event_index: int) -> void:
	var rng := CourseStreams.rng(seed, EventRotation.LAYOUT_EVENTS, "%s:shark-color:%d" % [CourseStreams.COSMETIC, maxi(event_index, 1)])
	var attacks: Array = pattern.get("attacks", [])
	for attack in attacks:
		attack["color"] = rng.randi_range(0, COLORS - 1)
	pattern["attacks"] = attacks


static func paint_color(pattern: Dictionary, color: int) -> void:
	if color < 0:
		return
	var attacks: Array = pattern.get("attacks", [])
	for attack in attacks:
		attack["color"] = clampi(color, 0, COLORS - 1)
	pattern["attacks"] = attacks


static func _fallback(lanes: PackedFloat32Array, level: int) -> Dictionary:
	# A single-shark sweep that still visits every row across the same 20 seconds.
	var attacks: Array = []
	var speed := SPEED_BASE + float(level) * SPEED_STEP
	var warn := warn_lead(level, speed)
	var launch := warn
	var index := 0
	var order: Array[int] = [0, 4, 8, 2, 6, 10, 1, 5, 9, 3, 7]
	while launch <= warn + ACTIVE_SECS:
		var row := order[index % order.size()] % maxi(lanes.size(), 1)
		attacks.append(_attack(lanes, row, warn, launch, speed, pass_time(launch, speed)))
		launch += 1.15
		index += 1
	for row in lanes.size():
		var seen := false
		for attack in attacks:
			if int(attack.get("pair", -1)) == row:
				seen = true
				break
		if not seen:
			attacks.append(_attack(lanes, row, warn, launch, speed, pass_time(launch, speed)))
			launch += 1.15
	var last: Dictionary = attacks[attacks.size() - 1]
	return {
		"lanes": lanes,
		"attacks": attacks,
		"start_y": (RR.PLAY_TOP + RR.screen_bottom()) * 0.5,
		"duration": clear_time(float(last["launch"]), speed) + 0.35,
		"active": ACTIVE_SECS,
		"difficulty": level,
		"speed": speed,
		"warn": warn,
	}
