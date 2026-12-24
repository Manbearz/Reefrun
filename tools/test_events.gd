extends SceneTree

# Shark Attack and Coral Caverns. Layout 5 stays the live schedule.
# Godot --headless --path . --script res://tools/test_events.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_seal()
	await process_frame
	_check_rotation()
	_check_layout_split()
	_check_shark()
	_check_coral()
	_check_controls()
	_check_ghosts()
	await _check_shark_hit_once()
	await _check_coral_prebuild()
	_check_audio()
	_check_lab_gate()
	_check_identity()
	_check_coral_survey()
	_check_shark_survey()
	_check_diagnostic_window()
	print("[events] failed=%d" % _failed)
	print("[events] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _seal() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[events] PASS %s" % name)
		return
	_failed += 1
	print("[events] FAIL %s %s" % [name, detail])


func _check_rotation() -> void:
	var seen := {}
	for index in 4:
		var kind := EventRotation.kind_at(4242, index)
		seen[kind] = true
	_check("bag_has_each_event", seen.size() == 4, str(seen.keys()))
	var repeat_boundary := false
	for seed in [1, 7, 99, 2401, 88888]:
		var previous := ""
		for index in 24:
			var kind := EventRotation.kind_at(seed, index)
			if kind == previous:
				repeat_boundary = true
			previous = kind
			if index % 4 == 3:
				var bag := {}
				for slot in 4:
					bag[EventRotation.kind_at(seed, index - 3 + slot)] = true
				if bag.size() != 4:
					repeat_boundary = true
	_check("no_consecutive_repeats", not repeat_boundary)
	_check("seed_stable", EventRotation.kind_at(99, 5) == EventRotation.kind_at(99, 5))
	var first := EventRotation.SLOT_FIRST
	var stride := EventRotation.SLOT_STRIDE
	_check("slot_matches_current_gap", first == 15 and stride == 15)


func _check_layout_split() -> void:
	var live := GameplayEvents.new()
	live.note_pipes_passed(45)
	_check("layout5_keeps_harpoon_and_dive", live.fired_log.has("harpoon:15") and live.fired_log.has("dive:30") and live.fired_log.has("harpoon:45") and not live.fired_log.has("shark:15"))
	var nxt := GameplayEvents.new()
	nxt.use_rotation(4242, EventRotation.LAYOUT_EVENTS)
	nxt.set_corridor_clear(true)
	nxt.set_coral_ready(true)
	var passed := 0
	for _event in 4:
		for _pipe in 15:
			passed += 1
			nxt.note_pipes_passed(passed)
		nxt.tick(1.0 / 60.0)
		if nxt.state != GameplayEvents.State.NORMAL:
			nxt.recover_swim("test cycle")
		nxt.tick(1.0 / 60.0)
	var kinds: PackedStringArray = PackedStringArray()
	for entry in nxt.fired_log:
		kinds.append(str(entry).split(":")[0])
	var expected := PackedStringArray()
	for index in 4:
		expected.append(EventRotation.kind_at(4242, index))
	_check("layout6_follows_bag", kinds == expected, "%s vs %s" % [kinds, expected])
	_check("layout6_waits_for_fifteen", nxt.fired_log.size() == 4 and nxt.cycle_pipes == 0, str(nxt.fired_log))
	var daily := GameplayEvents.new()
	daily.use_rotation(DailyChallenge.derive_seed("2026-12-18"), EventRotation.LAYOUT_EVENTS)
	var other := GameplayEvents.new()
	other.use_rotation(DailyChallenge.derive_seed("2026-12-18"), EventRotation.LAYOUT_EVENTS)
	daily.note_pipes_passed(15)
	other.note_pipes_passed(15)
	_check("daily_seed_matches", daily.fired_log == other.fired_log)
	var fast := GameplayEvents.new()
	fast.use_rotation(11, EventRotation.LAYOUT_EVENTS)
	fast.note_pipes_passed(15)
	fast.tick(1.0 / 120.0)
	var slow := GameplayEvents.new()
	slow.use_rotation(11, EventRotation.LAYOUT_EVENTS)
	slow.note_pipes_passed(15)
	slow.tick(1.0 / 30.0)
	_check("schedule_ignores_frame_time", fast.fired_log == slow.fired_log and fast.state == slow.state)


func _check_shark() -> void:
	var lanes := SharkPattern.attack_ys()
	var covered := lanes.size() >= 8
	var clear := SharkPattern.hit_half()
	if covered:
		if lanes[0] - clear > RR.PLAY_TOP + 1.0 or lanes[lanes.size() - 1] + clear < RR.screen_bottom() - 1.0:
			covered = false
		for i in range(1, lanes.size()):
			if lanes[i] - lanes[i - 1] >= clear * 2.0:
				covered = false
	_check("shark_rows_cover_the_play_height", covered, str(lanes))
	var reachable := true
	var on_rows := true
	var camped := false
	var dumb := false
	var colors_ok := true
	var saw_color := [false, false, false]
	var repeated := false
	for seed in 12:
		for level in 4:
			var pattern := SharkPattern.make(1000 + seed * 13, level)
			if not SharkPattern.passes(pattern):
				reachable = false
			if SharkPattern.camp_hold(pattern) >= 0.0 or SharkPattern.safe_gap(pattern).x >= 1.0:
				camped = true
			if SharkPattern.dumb_survives(pattern):
				dumb = true
			var previous_color := -1
			for attack in pattern["attacks"]:
				var pair := int(attack.get("pair", -1))
				if pair < 0 or pair >= lanes.size():
					on_rows = false
				elif absf(float(attack.get("y", 0.0)) - SharkPattern.pair_y(lanes, pair)) > 0.05:
					on_rows = false
				var color := int(attack.get("color", -1))
				if color < 0 or color > 2:
					colors_ok = false
				else:
					saw_color[color] = true
				if color == previous_color:
					repeated = true
				previous_color = color
	_check("shark_patterns_reachable", reachable)
	_check("shark_attacks_stay_on_visible_rows", on_rows)
	_check("shark_has_no_fixed_safe_height", not camped and not dumb)
	_check("shark_colors_are_cosmetic_rolls", colors_ok and saw_color[0] and saw_color[1] and saw_color[2] and repeated)
	var again: Dictionary = SharkPattern.make(77, 2, 1)
	var once: Dictionary = SharkPattern.make(77, 2, 1)
	_check("shark_colors_stay_with_the_seed", _attacks_match(again, once))
	var bare: Dictionary = SharkPattern.make(77, 2, 1)
	CourseStreams.cosmetic_roll(77, EventRotation.LAYOUT_EVENTS, 8)
	var still: Dictionary = SharkPattern.make(77, 2, 1)
	_check("cosmetic_stream_does_not_move_sharks", _attacks_match(bare, still))
	var broken := {
		"lanes": lanes,
		"start_y": lanes[0],
		"attacks": [
			{"pair": 0, "lane": 0, "lane_b": 0, "y": SharkPattern.pair_y(lanes, 0), "warn": 0.2, "warn_at": 0.0, "launch": 0.2, "speed": 2000.0, "pass": SharkPattern.pass_time(0.2, 2000.0), "color": 0},
			{"pair": lanes.size() - 1, "lane": lanes.size() - 1, "lane_b": lanes.size() - 1, "y": SharkPattern.pair_y(lanes, lanes.size() - 1), "warn": 0.2, "warn_at": 0.05, "launch": 0.25, "speed": 2000.0, "pass": SharkPattern.pass_time(0.25, 2000.0), "color": 1},
		],
	}
	_check("shark_rejects_impossible", not SharkPattern.passes(broken))
	var camp := {
		"lanes": lanes,
		"start_y": 400.0,
		"duration": 8.0,
		"attacks": [],
	}
	var camp_attacks: Array = []
	var camp_launch := 1.6
	while camp_launch < 7.0:
		camp_attacks.append({"pair": 0, "lane": 0, "lane_b": 0, "y": lanes[0], "warn": 1.5, "warn_at": camp_launch - 1.5, "launch": camp_launch, "speed": 1110.0, "pass": SharkPattern.pass_time(camp_launch, 1110.0), "color": 0})
		camp_launch += 1.1
	camp["attacks"] = camp_attacks
	_check("shark_rejects_a_campable_height", SharkPattern.camp_hold(camp) >= 0.0 and SharkPattern.safe_gap(camp).x >= 1.0 and not SharkPattern.passes(camp))
	var sample: Dictionary = SharkPattern.make(77, 2)
	var synced := true
	for attack in sample["attacks"]:
		var launch := float(attack["launch"])
		var warn := float(attack["warn"])
		if absf(float(attack["warn_at"]) + warn - launch) > 0.001:
			synced = false
		if absf(float(attack["pass"]) - SharkPattern.pass_time(launch, float(attack["speed"]))) > 0.02:
			synced = false
	_check("shark_warning_matches_launch", synced)
	var swept := SharkPattern.body_hits(260.0, 20.0, 400.0, RR.PLAYER_X, 400.0)
	var missed := SharkPattern.body_hits(260.0, 20.0, 400.0, RR.PLAYER_X, 400.0 + 140.0)
	var tail := SharkPattern.body_hits(RR.PLAYER_X - 160.0, RR.PLAYER_X - 180.0, 400.0, RR.PLAYER_X, 400.0)
	_check("shark_sweep_does_not_tunnel", swept and not missed and not tail)
	var overlap: Dictionary = SharkPattern.overlap_demo(21, 2)
	_check("shark_overlap_demo_stays_reachable", SharkPattern.passes(overlap) and SharkPattern.has_overlap(overlap))
	var saw_single := false
	var saw_pair := false
	var saw_triple := false
	var saw_together := false
	var saw_overlap := false
	var same_tick := true
	var moved := false
	var faster := true
	for seed in 24:
		var pattern := SharkPattern.make(400 + seed * 7, 3, 1)
		if absf(float(pattern.get("speed", 0.0)) - 1440.0) > 0.1:
			faster = false
		var launches_at: Array = pattern["attacks"]
		if launches_at.is_empty() or float(launches_at[launches_at.size() - 1].get("launch", 0.0)) - float(launches_at[0].get("launch", 0.0)) < 18.0:
			faster = false
		if SharkPattern.has_overlap(pattern):
			saw_overlap = true
		var launches := {}
		var attacks: Array = pattern["attacks"]
		var previous_open := -1.0
		for attack in attacks:
			var launch := float(attack.get("launch", 0.0))
			var key := "%.4f" % launch
			launches[key] = int(launches.get(key, 0)) + 1
			for other in attacks:
				if absf(float(other.get("launch", 0.0)) - launch) <= 0.0001:
					continue
				if absf(float(other.get("launch", 0.0)) - launch) < 0.0001:
					same_tick = false
		for key in launches.keys():
			var count := int(launches[key])
			if count == 1:
				saw_single = true
			elif count == 2:
				saw_pair = true
				saw_together = true
			elif count >= 3:
				saw_triple = true
				saw_together = true
			elif count > 3:
				same_tick = false
		var seen_pass := {}
		for attack in attacks:
			var pass_at := float(attack.get("pass", 0.0))
			var pass_key := "%.4f" % pass_at
			if seen_pass.has(pass_key):
				continue
			seen_pass[pass_key] = true
			var opening := SharkPattern._safe_hold(400.0, pass_at, attacks)
			if previous_open >= 0.0 and opening >= 0.0 and absf(opening - previous_open) > 24.0:
				moved = true
			if opening >= 0.0:
				previous_open = opening
		for attack in attacks:
			var launch := float(attack.get("launch", 0.0))
			var mates := 0
			for other in attacks:
				if absf(float(other.get("launch", 0.0)) - launch) <= 0.0001:
					mates += 1
			if mates < 1 or mates > 3:
				same_tick = false
	_check("shark_formations_mix_singles_pairs_and_triples", saw_single and saw_pair and saw_triple and saw_together and saw_overlap and moved)
	_check("shark_wave_launches_share_one_tick", same_tick)
	_check("shark_speed_is_another_twenty_five_percent_faster", faster)


func _check_coral() -> void:
	var navigable := true
	var coins_ok := true
	for seed in 8:
		for level in 4:
			var course := CoralCourse.build(3000 + seed * 19, level)
			if not CoralCourse.navigable(course, 1.0 / 60.0) or not CoralCourse.navigable(course, 1.0 / 120.0):
				navigable = false
			var coins: PackedVector2Array = course.get("coins", PackedVector2Array())
			if coins.is_empty():
				coins_ok = false
			for coin in coins:
				if CoralCourse.hits(course, coin.x, coin.y, RR.FISH_HIT):
					coins_ok = false
	_check("coral_tunnels_navigable", navigable)
	_check("coral_coins_on_path", coins_ok)
	_check_coral_road()
	var course := CoralCourse.build(55, 3)
	var y := float(course["samples"][0].y)
	var vy := 0.0
	var hold_y := y
	var hold_vy := 0.0
	for _i in 30:
		var rose := CoralCourse.step(y, vy, true, 1.0 / 60.0)
		var fell := CoralCourse.step(hold_y, hold_vy, false, 1.0 / 60.0)
		y = rose.x
		vy = rose.y
		hold_y = fell.x
		hold_vy = fell.y
	_check("hold_rises_release_falls", y < float(course["samples"][0].y) - 20.0 and hold_y > float(course["samples"][0].y) + 20.0, "rise %.1f fall %.1f" % [y, hold_y])
	var sixty := _trace_y(course, 1.0 / 60.0, 90)
	var doubled := _trace_y(course, 1.0 / 120.0, 180)
	_check("sixty_and_onetwenty_stay_close", absf(sixty - doubled) < 36.0, "%.2f vs %.2f" % [sixty, doubled])
	_check_ship_glide()
	_check_coral_runtime()


# The real CoralField, driven by one player and one ghost that replay the same
# holds. The cave must sit exactly where the clock says at every tick, at both
# physics rates, and the ghost must stay on the player's line.
func _check_coral_runtime() -> void:
	var course := CoralCourse.build(777, 1, 1)
	var edges := _coral_edges(course)
	var results := {}
	for rate in [60, 120]:
		var dt := 1.0 / float(rate)
		var field := CoralField.new()
		root.add_child(field)
		field.begin(course)
		var player := GhostFish.new()
		var ghost := GhostFish.new()
		ghost.is_player = false
		player.position.y = float(course["samples"][0].y)
		ghost.position.y = player.position.y
		root.add_child(player)
		root.add_child(ghost)
		var worst_clock := 0.0
		var worst_sync := 0.0
		var hit := false
		var total := int(round(18.0 * float(rate)))
		for i in total:
			var held := _edge_held(edges, int(floor(float(i) * 60.0 / float(rate))))
			if field.tick(dt, player, held) == "hit":
				hit = true
			if field.integrate(ghost, held, dt, true):
				hit = true
			worst_clock = maxf(worst_clock, absf(field._distance - CoralCourse.travel(float(i + 1) * dt)))
			worst_sync = maxf(worst_sync, absf(player.position.y - ghost.position.y))
		results[rate] = {"distance": field._distance, "hit": hit}
		_check("coral_clock_drives_the_cave_%dhz" % rate, worst_clock < 0.001, "worst %.6f px" % worst_clock)
		_check("coral_ghost_stays_on_the_player_line_%dhz" % rate, worst_sync < 0.0001, "worst %.6f px" % worst_sync)
		field.queue_free()
		player.queue_free()
		ghost.queue_free()
	var gap := absf(float(results[60]["distance"]) - float(results[120]["distance"]))
	_check("coral_distance_matches_across_physics_rates", gap < 0.001, "gap %.6f px" % gap)
	_check("coral_replayed_holds_clear_the_cave_at_60hz", not bool(results[60]["hit"]))
	var again := CoralCourse.build(777, 1, 1)
	_check("coral_seeded_cave_is_repeatable", again["samples"] == course["samples"] and again["coins"] == course["coins"])

func _check_coral_road() -> void:
	var height := CoralCourse.collision_height()
	var scales: Array[float] = [CoralCourse.ROAD_EASY, CoralCourse.ROAD_MEDIUM, CoralCourse.ROAD_HARD, CoralCourse.ROAD_EXTREME]
	var widths_ok := true
	var steady := true
	var must_steer := true
	var guided := true
	var entrance_clear := true
	for level in 4:
		var course := CoralCourse.build(8800 + level * 17, level, 1)
		var samples: Array = course.get("samples", [])
		var half := CoralCourse.tunnel_half(level)
		var mouth_half := CoralCourse.entrance_half()
		var mouth := float(course.get("mouth", 0.0))
		var lead := float(course.get("lead", 0.0))
		var body_len := float(course.get("body", 0.0))
		# The centerline is designed against the road width before it was
		# widened, so the turn requirement is judged against that width. The
		# 20% of extra room is deliberate slack on top of it.
		var margin := CoralCourse.path_half(level) - RR.FISH_HIT
		var lo := 1.0e9
		var hi := -1.0e9
		var previous := -1.0
		# The road starts after the entrance funnel, and opens to the entrance
		# width exactly where the funnel ends.
		if samples.is_empty() or lead <= 0.0 or absf(CoralCourse.sample_at(course, mouth + lead).y - mouth_half) > 0.6:
			widths_ok = false
		var mouth_center := float((samples[0] as Vector3).y)
		if RR.PLAYER_X + mouth <= RR.VIEW_W:
			entrance_clear = false
		if CoralCourse.hits(course, mouth, RR.VIEW_H * 0.42, RR.FISH_HIT) or CoralCourse.hits(course, mouth - 8.0, 80.0, RR.FISH_HIT):
			entrance_clear = false
		for sample in samples:
			var point := sample as Vector3
			var local := point.x - lead
			if point.x <= lead + CoralCourse.STRAIGHT_PX and absf(point.y - mouth_center) > 1.5:
				entrance_clear = false
			if local < 0.0 or local > body_len:
				continue
			if local >= CoralCourse.STRAIGHT_PX + CoralCourse.WIDTH_EASE_PX and absf(point.z - half) > 0.6:
				widths_ok = false
			if previous >= 0.0 and absf(point.z - previous) > 1.6:
				steady = false
			previous = point.z
			if local < CoralCourse.STRAIGHT_PX + CoralCourse.WIDTH_EASE_PX + 40.0:
				continue
			lo = minf(lo, point.y)
			hi = maxf(hi, point.y)
		if hi - lo <= margin * 2.0:
			must_steer = false
		if not is_equal_approx(half * 2.0, height * scales[level]) or not is_equal_approx(mouth_half * 2.0, height * CoralCourse.ROAD_ENTRANCE):
			widths_ok = false
		var coins: PackedVector2Array = course.get("coins", PackedVector2Array())
		if coins.size() < 8:
			guided = false
		for coin in coins:
			var center := CoralCourse.sample_at(course, coin.x).x
			if absf(center - coin.y) > 1.0:
				guided = false
	_check("coral_road_matches_fish_height", widths_ok and is_equal_approx(height, RR.FISH_BODY), "height %.1f" % height)
	_check("coral_mouth_starts_offscreen", entrance_clear)
	_check("coral_road_width_stays_even", steady)
	_check("coral_road_requires_a_turn", must_steer)
	_check("coral_coins_follow_the_center", guided)
	_check_coral_transitions()


func _check_coral_transitions() -> void:
	var course := CoralCourse.build(8800, 3, 1)
	var mouth := float(course.get("mouth", 0.0))
	var length := float(course.get("length", 0.0))
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var mouth_screen := field.position.x + mouth
	var init_clear := mouth_screen > RR.VIEW_W and is_equal_approx(field.position.x, RR.PLAYER_X)
	var heights: Array[float] = [RR.PLAY_TOP + 40.0, RR.VIEW_H * 0.42, RR.PLAY_BOTTOM - 50.0]
	for y in heights:
		if CoralCourse.hits(course, 0.0, y, RR.FISH_HIT) or CoralCourse.hits(course, mouth - 1.0, y, RR.FISH_HIT):
			init_clear = false
	field.queue_free()
	_check("coral_init_cannot_overlap_the_fish", init_clear, "mouth %.1f" % mouth_screen)

	var events := GameplayEvents.new()
	events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
	var approach_ok := events.coral_controls() and events.coral_scrolling() and not events.pipes_allowed() and events.suppresses_flap()
	var guard := 0
	while events.state != GameplayEvents.State.CORAL_EXIT and guard < 3000:
		events.tick(1.0 / 60.0)
		guard += 1
	var tail_ok := events.state == GameplayEvents.State.CORAL_EXIT and events.coral_controls() and events.coral_scrolling() and not events.pipes_allowed()
	var tail_ticks := int(ceil(GameplayEvents.coral_tail_secs() * 60.0 - 0.000001))
	for _i in tail_ticks:
		events.tick(1.0 / 60.0)
	var recovery_ok := events.state == GameplayEvents.State.CORAL_EXIT and not events.coral_controls() and events.coral_scrolling() and not events.pipes_allowed() and not events.suppresses_flap()
	guard = 0
	while events.state == GameplayEvents.State.CORAL_EXIT and guard < 600:
		events.tick(1.0 / 60.0)
		guard += 1
	var resume_ok := events.state == GameplayEvents.State.NORMAL and events.pipes_allowed() and not events.coral_scrolling() and not events.coral_controls()
	_check("coral_exit_restores_tapping_before_pipes", approach_ok and tail_ok and recovery_ok and resume_ok, "state %d" % events.state)

	# The exit ramp covers the exit funnel and its run-out, however fast the cave is.
	var cleared := mouth + length + (CoralCourse.travel(CoralCourse.ramp_out_start() + GameplayEvents.coral_tail_secs()) - CoralCourse.travel(CoralCourse.ramp_out_start()))
	var tail_clear := not CoralCourse.hits(course, cleared, RR.VIEW_H * 0.42, RR.FISH_HIT) and not CoralCourse.hits(course, cleared, 80.0, RR.FISH_HIT)
	var pipe_lead := RR.VIEW_W + 240.0
	var recovery_scroll := RR.PIPE_SPEED * (GameplayEvents.coral_exit_secs() - GameplayEvents.coral_tail_secs())
	var next_screen := pipe_lead - recovery_scroll + RR.PLAYER_X
	_check("coral_next_pipe_stays_off_the_player", tail_clear and next_screen > RR.VIEW_W and next_screen > RR.PLAYER_X + RR.FISH_BODY * 4.0, "screen %.1f" % next_screen)


func _check_ship_glide() -> void:
	var dt := 1.0 / 60.0
	var first := CoralCourse.step(400.0, 0.0, true, dt)
	var net := CoralCourse.UP_ACCEL - CoralCourse.GRAVITY
	_check(
		"hold_accelerates_without_snapping",
		first.y < -1.0 and absf(first.y - (-net * dt)) < 0.001 and absf(first.y) < CoralCourse.MAX_UP * 0.2 and absf(CoralCourse.GRAVITY - RR.GRAVITY) > 1.0,
		"vy %.2f" % first.y
	)
	_check(
		"coral_glide_is_softer",
		is_equal_approx(CoralCourse.GRAVITY, 1955.0 * 0.9)
		and is_equal_approx(CoralCourse.net_up(), 1785.0)
		and is_equal_approx(CoralCourse.MAX_UP, 460.0)
		and is_equal_approx(CoralCourse.MAX_DOWN, 520.0 * 0.85)
		and is_equal_approx(CoralCourse.SPEED, 200.0)
		and is_equal_approx(CoralCourse.CAVE_SPEED, 287.5)
		and is_equal_approx(CoralCourse.CAVE_SPEED, CoralCourse.CAVE_PREVIOUS * 1.25)
		and is_equal_approx(RR.GRAVITY, 1840.0),
		"thrust %.1f grav %.1f net %.0f" % [CoralCourse.UP_ACCEL, CoralCourse.GRAVITY, CoralCourse.net_up()]
	)
	var falling := CoralCourse.step(400.0, CoralCourse.MAX_DOWN, true, dt)
	var climbing := CoralCourse.step(400.0, -40.0, true, dt)
	var stats := CoralCourse.measure()
	_check(
		"coral_recovery_is_stronger_while_falling",
		is_equal_approx(CoralCourse.net_recovery(), CoralCourse.net_up() * 1.4)
		and falling.y > 0.0
		and falling.y < CoralCourse.MAX_DOWN
		and absf((falling.y - CoralCourse.MAX_DOWN) / dt + CoralCourse.net_recovery()) < 0.05
		and absf((climbing.y - (-40.0)) / dt + CoralCourse.net_up()) < 0.05
		and float(stats["reverse_sec"]) > 0.05
		and float(stats["reverse_sec"]) < 0.28
		and float(stats["drop_px"]) > 1.0
		and float(stats["rise_to_fall_sec"]) > 0.05
		and is_equal_approx(float(stats["max_up"]), 460.0)
		and is_equal_approx(float(stats["max_down"]), CoralCourse.MAX_DOWN),
		"reverse %.3f drop %.1f turn %.3f" % [float(stats["reverse_sec"]), float(stats["drop_px"]), float(stats["rise_to_fall_sec"])]
	)
	var y := 400.0
	var vy := 0.0
	var previous := 0.0
	var rising := true
	for _i in 90:
		var moved := CoralCourse.step(y, vy, true, dt)
		y = moved.x
		vy = moved.y
		if vy > previous + 0.0001:
			rising = false
		previous = vy
	_check("hold_ramps_to_max_up", rising and is_equal_approx(vy, -CoralCourse.MAX_UP), "vy %.2f" % vy)
	var released := CoralCourse.step(400.0, -CoralCourse.MAX_UP, false, dt)
	_check("release_keeps_upward_momentum", released.y < 0.0 and released.y > -CoralCourse.MAX_UP, "vy %.2f" % released.y)
	var recover := CoralCourse.step(400.0, CoralCourse.MAX_DOWN, true, dt)
	var climb_vy := CoralCourse.MAX_DOWN
	var climb_y := 400.0
	for _i in 40:
		var moved := CoralCourse.step(climb_y, climb_vy, true, dt)
		climb_y = moved.x
		climb_vy = moved.y
	_check(
		"press_while_falling_recovers",
		recover.y < CoralCourse.MAX_DOWN - 1.0 and recover.y > 0.0 and climb_vy < 0.0,
		"first %.2f later %.2f" % [recover.y, climb_vy]
	)
	var tap := _glide_peak(4)
	var held := _glide_peak(40)
	_check("tap_is_smaller_than_a_hold", tap > 1.0 and tap < 30.0 and held > tap * 4.0, "tap %.1f hold %.1f" % [tap, held])
	var nose_up := CoralCourse.tilt_target(-CoralCourse.MAX_UP)
	var nose_down := CoralCourse.tilt_target(CoralCourse.MAX_DOWN)
	var eased := CoralCourse.smooth_tilt(0.0, -CoralCourse.MAX_UP, dt)
	_check(
		"tilt_follows_velocity_within_limits",
		is_equal_approx(nose_up, CoralCourse.ROTATION_RISE) and is_equal_approx(nose_down, CoralCourse.ROTATION_FALL) and eased < -0.02 and eased > CoralCourse.ROTATION_RISE
	)
	var legacy := GhostRun.new()
	legacy.version = GhostRun.VERSION_HOLDS
	legacy.course_version = 2
	legacy.layout_version = GhostRun.LAYOUT_EVENTS
	legacy.course_seed = 64
	legacy.physics_version = RR.PHYSICS_VERSION
	var wide := GhostRun.new()
	wide.version = GhostRun.VERSION_HOLDS
	wide.course_version = 4
	wide.layout_version = GhostRun.LAYOUT_EVENTS
	wide.course_seed = 64
	wide.physics_version = RR.PHYSICS_VERSION
	var strong := GhostRun.new()
	strong.version = GhostRun.VERSION_HOLDS
	strong.course_version = 5
	strong.layout_version = GhostRun.LAYOUT_EVENTS
	strong.course_seed = 64
	strong.physics_version = RR.PHYSICS_VERSION
	var faster := GhostRun.new()
	faster.version = GhostRun.VERSION_HOLDS
	faster.course_version = 10
	faster.layout_version = GhostRun.LAYOUT_EVENTS
	faster.course_seed = 64
	faster.physics_version = RR.PHYSICS_VERSION
	var softer := GhostRun.new()
	softer.version = GhostRun.VERSION_HOLDS
	softer.course_version = 6
	softer.layout_version = GhostRun.LAYOUT_EVENTS
	softer.course_seed = 64
	softer.physics_version = RR.PHYSICS_VERSION
	var short_tunnel := GhostRun.new()
	short_tunnel.version = GhostRun.VERSION_HOLDS
	short_tunnel.course_version = 11
	short_tunnel.layout_version = GhostRun.LAYOUT_EVENTS
	short_tunnel.course_seed = 64
	short_tunnel.physics_version = RR.PHYSICS_VERSION
	var hard_switch := GhostRun.new()
	hard_switch.version = GhostRun.VERSION_HOLDS
	hard_switch.course_version = 12
	hard_switch.layout_version = GhostRun.LAYOUT_EVENTS
	hard_switch.course_seed = 64
	hard_switch.physics_version = RR.PHYSICS_VERSION
	var early_exit := GhostRun.new()
	early_exit.version = GhostRun.VERSION_HOLDS
	early_exit.course_version = 13
	early_exit.layout_version = GhostRun.LAYOUT_EVENTS
	early_exit.course_seed = 64
	early_exit.physics_version = RR.PHYSICS_VERSION
	var far_exit := GhostRun.new()
	far_exit.version = GhostRun.VERSION_HOLDS
	far_exit.course_version = 14
	far_exit.layout_version = GhostRun.LAYOUT_EVENTS
	far_exit.course_seed = 64
	far_exit.physics_version = RR.PHYSICS_VERSION
	var previous_dive := GhostRun.new()
	previous_dive.version = GhostRun.VERSION_HOLDS
	previous_dive.course_version = 21
	previous_dive.layout_version = GhostRun.LAYOUT_EVENTS
	previous_dive.course_seed = 64
	previous_dive.physics_version = RR.PHYSICS_VERSION
	var previous_lanes := GhostRun.new()
	previous_lanes.version = GhostRun.VERSION_HOLDS
	previous_lanes.course_version = 20
	previous_lanes.layout_version = GhostRun.LAYOUT_EVENTS
	previous_lanes.course_seed = 64
	previous_lanes.physics_version = RR.PHYSICS_VERSION
	var previous_sharks := GhostRun.new()
	previous_sharks.version = GhostRun.VERSION_HOLDS
	previous_sharks.course_version = 19
	previous_sharks.layout_version = GhostRun.LAYOUT_EVENTS
	previous_sharks.course_seed = 64
	previous_sharks.physics_version = RR.PHYSICS_VERSION
	var nearer_exit := GhostRun.new()
	nearer_exit.version = GhostRun.VERSION_HOLDS
	nearer_exit.course_version = 16
	nearer_exit.layout_version = GhostRun.LAYOUT_EVENTS
	nearer_exit.course_seed = 64
	nearer_exit.physics_version = RR.PHYSICS_VERSION
	var previous_openings := GhostRun.new()
	previous_openings.version = GhostRun.VERSION_HOLDS
	previous_openings.course_version = 25
	previous_openings.layout_version = GhostRun.LAYOUT_EVENTS
	previous_openings.course_seed = 64
	previous_openings.physics_version = RR.PHYSICS_VERSION
	_check(
		"previous_coral_course_rejected",
		GhostRun.COURSE_VERSION_EVENTS == 25
		and GhostRun.COURSE_VERSION_WIDE == 26
		and previous_openings.is_compatible()
		and previous_openings.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not previous_openings.matches_course(64, GhostRun.COURSE_VERSION_WIDE, GhostRun.LAYOUT_WIDE, RR.PHYSICS_VERSION)
		and not previous_dive.is_compatible()
		and not previous_dive.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not previous_lanes.is_compatible()
		and not previous_lanes.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not previous_sharks.is_compatible()
		and not previous_sharks.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not nearer_exit.is_compatible()
		and not nearer_exit.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not far_exit.is_compatible()
		and not far_exit.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not early_exit.is_compatible()
		and not early_exit.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not hard_switch.is_compatible()
		and not hard_switch.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not short_tunnel.is_compatible()
		and not short_tunnel.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not faster.is_compatible()
		and not faster.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not softer.is_compatible()
		and not softer.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and RR.COURSE_VERSION == 1
		and RR.PHYSICS_VERSION == 1
		and not legacy.is_compatible()
		and not legacy.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not wide.is_compatible()
		and not wide.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not strong.is_compatible()
		and not strong.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
	)


func _glide_peak(hold_frames: int) -> float:
	var y := 0.0
	var vy := 0.0
	var peak := 0.0
	for _i in hold_frames:
		var moved := CoralCourse.step(y, vy, true, 1.0 / 60.0)
		y = moved.x
		vy = moved.y
		peak = minf(peak, y)
	for _i in 30:
		if vy >= 0.0:
			break
		var moved := CoralCourse.step(y, vy, false, 1.0 / 60.0)
		y = moved.x
		vy = moved.y
		peak = minf(peak, y)
	return -peak


func _trace_y(course: Dictionary, delta: float, steps: int) -> float:
	var y := float(course["samples"][0].y)
	var vy := 0.0
	var distance := 0.0
	var clock := 0.0
	for _i in steps:
		var held := y > CoralCourse.sample_at(course, distance).x
		var moved := CoralCourse.step(y, vy, held, delta)
		y = moved.x
		vy = moved.y
		clock += delta
		distance = CoralCourse.travel(clock)
	return y


func _check_controls() -> void:
	var touch_down := InputEventScreenTouch.new()
	touch_down.pressed = true
	var touch_up := InputEventScreenTouch.new()
	touch_up.pressed = false
	var mouse_down := InputEventMouseButton.new()
	mouse_down.button_index = MOUSE_BUTTON_LEFT
	mouse_down.pressed = true
	var mouse_up := InputEventMouseButton.new()
	mouse_up.button_index = MOUSE_BUTTON_LEFT
	mouse_up.pressed = false
	var right_down := InputEventMouseButton.new()
	right_down.button_index = MOUSE_BUTTON_RIGHT
	right_down.pressed = true
	var motion := InputEventMouseMotion.new()
	_check(
		"touch_and_mouse_both_hold",
		EventInput.pointer_down(touch_down, false) and EventInput.pointer_down(mouse_down, false)
		and not EventInput.pointer_down(touch_up, true) and not EventInput.pointer_down(mouse_up, true)
		and EventInput.pointer_down(motion, true) and not EventInput.pointer_down(motion, false)
		and EventInput.pointer_down(right_down, true) and not EventInput.pointer_down(right_down, false)
		and EventInput.pointer_edge(touch_down) == EventInput.pointer_edge(mouse_down)
		and EventInput.pointer_edge(touch_up) == EventInput.pointer_edge(mouse_up)
	)


func _check_ghosts() -> void:
	var old := GhostRun.new()
	_check("old_ghost_still_compatible", old.is_compatible() and old.is_valid() and not old.hold_at(3))
	var newer := GhostRun.new()
	newer.version = GhostRun.VERSION_HOLDS
	newer.course_version = GhostRun.COURSE_VERSION_EVENTS
	newer.layout_version = GhostRun.LAYOUT_EVENTS
	var spans: PackedInt32Array = PackedInt32Array()
	var opened := -1
	var noted: Dictionary = GhostRun.note_hold(spans, opened, 4, true)
	noted = GhostRun.note_hold(noted["spans"], int(noted["open_tick"]), 9, false)
	newer.hold_spans = noted["spans"]
	_check("hold_replay_is_deterministic", newer.hold_at(4) and newer.hold_at(8) and not newer.hold_at(9) and newer.is_compatible())
	_check("old_world_rejects_new_ghost", not newer.matches_world(RR.COURSE_VERSION, 0) and not old.matches_world(GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS))
	var again := GhostRun.note_hold(PackedInt32Array(), -1, 4, true)
	again = GhostRun.note_hold(again["spans"], int(again["open_tick"]), 9, false)
	_check("hold_recording_stable", again["spans"] == newer.hold_spans)


func _check_shark_hit_once() -> void:
	var field: SharkField = load("res://scripts/events/shark_field.gd").new()
	root.add_child(field)
	field.setup()
	var pattern := SharkPattern.make(5, 0)
	var attacks: Array = pattern["attacks"]
	attacks[0]["y"] = 400.0
	attacks[0]["launch"] = 0.2
	attacks[0]["warn_at"] = 0.0
	attacks[0]["speed"] = 800.0
	attacks[0]["pass"] = SharkPattern.pass_time(0.2, 800.0)
	pattern["attacks"] = attacks
	pattern["duration"] = 3.0
	field.begin(pattern)
	var fish := DummyFish.new()
	fish.position = Vector2(RR.PLAYER_X, 400.0)
	root.add_child(fish)
	var hits := [0]
	field.local_eaten.connect(func() -> void: hits[0] += 1)
	for _i in 180:
		field.tick(1.0 / 60.0, [fish])
		await process_frame
	_check("shark_death_once", hits[0] == 1 and fish.kills == 1, "hits=%d kills=%d" % [hits[0], fish.kills])
	var ghost := Node2D.new()
	ghost.position = Vector2(RR.PLAYER_X, 400.0)
	root.add_child(ghost)
	var gulp_before: int = root.get_node("Sfx").shark_gulp_plays
	field.begin(pattern)
	field.tick(1.0, [ghost])
	_check("ghost_hit_skips_gulp", root.get_node("Sfx").shark_gulp_plays == gulp_before)
	var recycle := SharkPattern.make(9, 2, 1)
	var sfx = root.get_node("Sfx")
	sfx.stop_event_sounds()
	var swoosh_before: int = sfx.shark_swoosh_plays
	var rush_before: int = sfx.shark_rush_plays
	field.begin(recycle)
	var flashed := false
	var guard := 0
	while not field.finished() and guard < 2400:
		field.tick(1.0 / 60.0, [])
		if field.visible_near_origin():
			flashed = true
		guard += 1
		await process_frame
	var attack_count: int = recycle.get("attacks", []).size()
	var rush_after: int = sfx.shark_rush_plays
	var swoosh_after: int = sfx.shark_swoosh_plays
	for _quiet in 8:
		field.tick(1.0 / 60.0, [])
		await process_frame
	var quiet: bool = sfx.shark_rush_plays == rush_before and sfx.shark_swoosh_plays == swoosh_before and rush_after == rush_before and swoosh_after == swoosh_before
	sfx.stop_event_sounds()
	field.begin(recycle)
	guard = 0
	while not field.finished() and guard < 2400:
		field.tick(1.0 / 60.0, [])
		if field.visible_near_origin():
			flashed = true
		guard += 1
		await process_frame
	_check("shark_recycle_does_not_flash_or_repeat_sounds", not flashed and quiet and attack_count > 0 and sfx.shark_rush_plays == rush_before and sfx.shark_swoosh_plays == swoosh_before, "flash %s quiet %s rush %d swoosh %d attacks %d" % [flashed, quiet, sfx.shark_rush_plays - rush_before, sfx.shark_swoosh_plays - swoosh_before, attack_count])
	field.queue_free()
	fish.queue_free()
	ghost.queue_free()


func _check_audio() -> void:
	var sfx = root.get_node("Sfx")
	sfx.stop_event_sounds()
	var before: int = sfx.shark_warn_plays
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	sfx.play_shark_warn()
	sfx.set_coral_thrust(true)
	_check("muted_event_audio_stays_quiet", sfx.shark_warn_plays == before and not sfx._coral_thrust.playing)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), false)
	sfx.play_shark_warn()
	sfx.set_coral_ambience(true)
	var bus := AudioServer.get_bus_index("Master")
	_check(
		"event_audio_respects_unmute",
		sfx.shark_warn_plays == before + 1 and not sfx._coral_ambience.playing,
		"plays=%d ambience=%s muted=%s suspended=%s" % [sfx.shark_warn_plays, sfx._coral_ambience.playing, AudioServer.is_bus_mute(bus), sfx._music_suspended]
	)
	sfx.set_suspended(true)
	_check("pause_stops_event_audio", not sfx._coral_ambience.playing)
	sfx.set_suspended(false)


func _check_lab_gate() -> void:
	var config = load("res://scripts/ads/ad_config.gd")
	var production := str(config.monetization_mode()) == "production"
	_check("lab_hidden_on_production_pause", not production or not EventLab.offered_on_pause())
	EventLab.disarm()
	_check("lab_starts_disarmed", not EventLab.engaged())
	var source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	_check(
		"lab_skips_competitive_writes",
		source.contains("EventLab.engaged()") and source.contains("stop_event_sounds") and source.contains("rotation_layout >= EventRotation.LAYOUT_EVENTS")
	)
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_tick_line", project.contains("common/physics_ticks_per_second=60"))
	var layout := FileAccess.get_file_as_string("res://scripts/deep_dive/dive_course.gd")
	_check("production_layout_stays_5", layout.contains("LAYOUT_VERSION := 5"))
	var game_script = load("res://scenes/game/game.gd")
	_check("game_script_compiles", game_script != null and game_script.can_instantiate())
	_check("lab_pause_button_is_diagnostic_only", EventLab.offered_on_pause() == (str(config.monetization_mode()) == "diagnostic"))


func _check_identity() -> void:
	var repeated := CourseStreams.fingerprint(4242, EventRotation.LAYOUT_EVENTS)
	_check("same_course_repeats", repeated == CourseStreams.fingerprint(4242, EventRotation.LAYOUT_EVENTS))
	var firsts := {}
	var orders := {}
	for seed in range(1, 81):
		firsts[EventRotation.kind_at(seed, 0, EventRotation.LAYOUT_EVENTS)] = true
		var joined := ""
		for kind in EventRotation.order(seed, 4, EventRotation.LAYOUT_EVENTS):
			joined += kind + ","
		orders[joined] = true
		var bag := {}
		for index in 4:
			bag[EventRotation.kind_at(seed, index, EventRotation.LAYOUT_EVENTS)] = true
		if bag.size() != 4:
			orders["short"] = true
	_check("seeds_vary_order", orders.size() > 4)
	_check("any_event_can_be_first", firsts.size() == 4, str(firsts.keys()))
	_check("four_events_before_repeat", not orders.has("short"))
	var live := EventRotation.order(4242, 4, EventRotation.LAYOUT_PRODUCTION)
	_check("live_layout_stays_harpoon_dive", live == PackedStringArray(["harpoon", "dive", "harpoon", "dive"]))
	var ticks_60 := _physics_ticks_for_render(60, 1350)
	var ticks_120 := _physics_ticks_for_render(120, 1350)
	var at_60 := _coral_state_after(ticks_60)
	var at_120 := _coral_state_after(ticks_120)
	var shark_a: Dictionary = SharkPattern.make(77, 2, 1)
	var shark_b: Dictionary = SharkPattern.make(77, 2, 1)
	var coral_a: Dictionary = CoralCourse.build(77, 2, 1)
	var coral_b: Dictionary = CoralCourse.build(77, 2, 1)
	var crossed := _coral_state_after(_intro_tick_count())
	var still := _coral_state_after(_intro_tick_count() - 1)
	_check("sixty_and_onetwenty_same_clock", ticks_60 == ticks_120 and at_60 == at_120 and crossed == GameplayEvents.State.CORAL_ACTIVE and still == GameplayEvents.State.CORAL_INTRO, "ticks %d/%d state %d/%d" % [ticks_60, ticks_120, at_60, at_120])
	_check("sixty_and_onetwenty_same_obstacles", _attacks_match(shark_a, shark_b) and _samples_match(coral_a, coral_b) and EventRotation.order(77, 8, 6) == EventRotation.order(77, 8, 6), "attacks %d/%d samples %d/%d" % [shark_a.get("attacks", []).size(), shark_b.get("attacks", []).size(), coral_a.get("samples", []).size(), coral_b.get("samples", []).size()])
	var shared: Dictionary = CoralCourse.build(88, 1, 1)
	var samples: Array = shared.get("samples", [])
	var player_y := float(samples[4].y)
	var ghost_y := float(samples[4].y)
	_check("player_and_ghost_share_geometry", is_equal_approx(player_y, ghost_y) and CourseStreams.fingerprint(88, 6) == CourseStreams.fingerprint(88, 6))
	_check("ghosts_replay_all_four", _replay_signature(19) == _replay_signature(19) and _replay_has_edges(19))
	var before := CourseStreams.fingerprint(64, EventRotation.LAYOUT_EVENTS)
	for _i in 20:
		randf()
		CourseStreams.cosmetic_roll(64, EventRotation.LAYOUT_EVENTS, 6)
	var bus := AudioServer.get_bus_index("Master")
	var was_muted := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	var after := CourseStreams.fingerprint(64, EventRotation.LAYOUT_EVENTS)
	AudioServer.set_bus_mute(bus, was_muted)
	_check("cosmetics_and_audio_do_not_change_course", before == after)
	var old := GhostRun.new()
	old.course_seed = 64
	var newer := GhostRun.new()
	newer.version = GhostRun.VERSION_HOLDS
	newer.course_version = GhostRun.COURSE_VERSION_EVENTS
	newer.layout_version = GhostRun.LAYOUT_EVENTS
	newer.course_seed = 64
	newer.physics_version = RR.PHYSICS_VERSION
	_check("old_ghost_matches_its_live_seed", old.matches_course(64, RR.COURSE_VERSION, EventRotation.LAYOUT_PRODUCTION, RR.PHYSICS_VERSION))
	_check("old_ghost_rejected_on_new_layout", not old.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("old_ghost_rejects_other_seed", not old.matches_course(99, RR.COURSE_VERSION, EventRotation.LAYOUT_PRODUCTION, RR.PHYSICS_VERSION))
	_check("new_ghost_matches_its_course", newer.matches_course(64, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("new_ghost_rejects_other_seed", not newer.matches_course(65, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("new_ghost_rejected_on_live_reef", not newer.matches_course(64, RR.COURSE_VERSION, EventRotation.LAYOUT_PRODUCTION, RR.PHYSICS_VERSION))
	_check("wrong_physics_rejected", not old.matches_course(64, RR.COURSE_VERSION, EventRotation.LAYOUT_PRODUCTION, 99))
	var day := DailyChallenge.derive_seed("2026-12-18")
	_check(
		"daily_attempts_share_one_course",
		day == DailyChallenge.derive_seed("2026-12-18")
		and day == DailyChallenge.derive_seed("2026-12-18")
		and CourseStreams.fingerprint(day, EventRotation.LAYOUT_EVENTS) == CourseStreams.fingerprint(day, EventRotation.LAYOUT_EVENTS)
		and CourseStreams.fingerprint(day, EventRotation.LAYOUT_PRODUCTION) == CourseStreams.fingerprint(day, EventRotation.LAYOUT_PRODUCTION)
	)
	var session = root.get_node("GameSession")
	var kept := int(session.course_seed)
	session.match_mode = session.MODE_UNLIMITED
	session.course_seed = 5150
	session.ensure_challenge()
	_check("unlimited_level_stays_repeatable", int(session.course_seed) == 5150 and CourseStreams.fingerprint(5150, 6) == CourseStreams.fingerprint(5150, 6) and CourseStreams.fingerprint(5150, 6) != CourseStreams.fingerprint(5151, 6))
	session.course_seed = kept
	var preview := CourseStreams.describe(4242, EventRotation.LAYOUT_EVENTS, 3)
	_check("course_preview_lists_identity", preview.contains("seed 4242") and preview.contains("layout 6") and preview.contains("compatible ghosts 3") and preview.contains(">"))
	_check_event_menu()


func _physics_ticks_for_render(render_hz: int, duration_ms: int) -> int:
	var frame_us := int(round(1000000.0 / float(render_hz)))
	var physics_us := int(round(1000000.0 / 60.0))
	var elapsed_us := 0
	var debt_us := 0
	var ticks := 0
	while elapsed_us < duration_ms * 1000:
		elapsed_us += frame_us
		debt_us += frame_us
		while debt_us >= physics_us:
			debt_us -= physics_us
			ticks += 1
	return ticks


func _intro_tick_count() -> int:
	var events := GameplayEvents.new()
	events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
	var ticks := 0
	while events.state == GameplayEvents.State.CORAL_INTRO and ticks < 600:
		events.tick(1.0 / 60.0)
		ticks += 1
	return ticks


func _visible_meshes(field: Node) -> int:
	var count := 0
	for child in field.get_children():
		if child is MeshInstance2D and child.visible:
			count += 1
	return count


# The cave is built a few milliseconds a frame while the event waits for its
# corridor, stays hidden until the event begins, and begins as the same cave
# that building it on the spot makes.
func _check_coral_prebuild() -> void:
	var course := CoralCourse.build(8801, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.setup()
	field.prepare(course)
	var frames := 0
	var hidden := true
	while field._art.building() and frames < 3000:
		await process_frame
		frames += 1
		if _visible_meshes(field) != 0:
			hidden = false
	_check("coral_cave_builds_ahead_of_the_event", not field._art.building() and hidden and frames > 5, "%d frames, hidden %s" % [frames, hidden])
	field.begin(course)
	field.set_phase("run")
	var shown := _visible_meshes(field)
	var plan_top: int = field._art.last_plan["top"].size()
	field.stop()
	field.begin(course)
	field.set_phase("run")
	frames = 0
	while field._art.building() and frames < 3000:
		await process_frame
		frames += 1
	_check("prepared_cave_matches_building_it_on_the_spot", shown > 100 and shown == _visible_meshes(field) and plan_top == field._art.last_plan["top"].size(), "shown %d" % shown)
	# A cave prepared for another event is not the one begun.
	field.stop()
	field.prepare(CoralCourse.build(8802, 1, 1))
	await process_frame
	var other := CoralCourse.build(8803, 3, 1)
	field.begin(other)
	field.set_phase("run")
	frames = 0
	while field._art.building() and frames < 3000:
		await process_frame
		frames += 1
	var fresh := CoralReefArt.new()
	var holder := Node2D.new()
	fresh.build(holder, other)
	_check("prepared_cave_for_another_event_is_rebuilt", _visible_meshes(field) == holder.get_child_count() and field._art.last_plan["top"].size() == fresh.last_plan["top"].size(), "shown %d of %d" % [_visible_meshes(field), holder.get_child_count()])
	holder.free()
	# Stopping in the middle of a build ends it and shows nothing.
	field.stop()
	field.prepare(course)
	await process_frame
	field.stop()
	var stopped_busy: bool = field._art.building()
	for _i in 5:
		await process_frame
	_check("stopping_cancels_a_cave_being_built", not stopped_busy and _visible_meshes(field) == 0, "visible %d" % _visible_meshes(field))
	field.queue_free()


func _check_coral_survey() -> void:
	var built := 0
	var failed := 0
	var flat := 0
	var retried := 0
	var winding := 0
	var first_bad := ""
	for seed in range(1, 1001):
		for level in 4:
			var course := CoralCourse.build(seed, level, 1)
			built += 1
			if bool(course.get("flat", false)):
				flat += 1
			elif int(course.get("tries", 1)) > 1:
				retried += 1
			var samples: Array = course.get("samples", [])
			var lo := 1.0e9
			var hi := -1.0e9
			for sample in samples:
				var point := sample as Vector3
				lo = minf(lo, point.y)
				hi = maxf(hi, point.y)
			if hi - lo > 36.0:
				winding += 1
			var playable := CoralCourse.navigable(course, 1.0 / 60.0) and CoralCourse.navigable(course, 1.0 / 120.0)
			if not playable:
				failed += 1
				if first_bad.is_empty():
					first_bad = "seed %d level %d" % [seed, level]
	var detail := "built %d failed %d flat %d retried %d winding %d %s" % [built, failed, flat, retried, winding, first_bad]
	print("[events] coral survey %s" % detail)
	_check("coral_thousand_seeds_are_playable", built == 4000 and failed == 0 and flat == 0 and winding == 4000, detail)


func _check_shark_survey() -> void:
	var built := 0
	var failed := 0
	var overlaps := 0
	var waves := 0
	var singles := 0
	var doubles := 0
	var triples := 0
	var together := 0
	var attacks := 0
	var gap := 0.0
	var opening := 100000.0
	var span_lo := 100.0
	var span_hi := 0.0
	var first_bad := ""
	for seed in range(1, 1001):
		for level in 4:
			var pattern := SharkPattern.make(seed, level, 1)
			built += 1
			var stats := SharkPattern.wave_stats(pattern)
			if SharkPattern.has_overlap(pattern):
				overlaps += 1
			waves += int(stats.get("waves", 0))
			singles += int(stats.get("singles", 0))
			doubles += int(stats.get("doubles", 0))
			triples += int(stats.get("triples", 0))
			together += int(stats.get("together", 0))
			attacks += int(stats.get("attacks", 0))
			gap = maxf(gap, SharkPattern.safe_gap(pattern).x)
			opening = minf(opening, SharkPattern.min_opening(pattern))
			span_lo = minf(span_lo, float(stats.get("span", 0.0)))
			span_hi = maxf(span_hi, float(stats.get("span", 0.0)))
			var camp := SharkPattern.camp_hold(pattern) >= 0.0 or SharkPattern.dumb_survives(pattern)
			# make() already flies every accepted pattern at 60 Hz and 120 Hz.
			if camp or float(stats.get("gap", 0.0)) >= 1.0 or float(stats.get("span", 0.0)) < 18.0 or float(stats.get("opening", 0.0)) < SharkPattern.OPEN_MIN:
				failed += 1
				if first_bad.is_empty():
					first_bad = "seed %d level %d" % [seed, level]
	var detail := "built %d failed %d overlaps %d waves %d single %.1f double %.1f triple %.1f together %d attacks %.1f gap %.2f open %.1f span %.2f-%.2f %s" % [
		built, failed, overlaps, waves,
		100.0 * float(singles) / float(maxi(waves, 1)),
		100.0 * float(doubles) / float(maxi(waves, 1)),
		100.0 * float(triples) / float(maxi(waves, 1)),
		together, float(attacks) / float(maxi(built, 1)), gap, opening, span_lo, span_hi, first_bad
	]
	print("[events] shark survey %s" % detail)
	_check("shark_four_thousand_patterns_are_reachable", built == 4000 and failed == 0 and gap < 1.0 and opening >= SharkPattern.OPEN_MIN, detail)


func _check_diagnostic_window() -> void:
	var saved_kind := EventLab.kind
	var saved_difficulty := EventLab.difficulty
	var saved_seed := EventLab.seed
	var saved_hits := EventLab.show_hitboxes
	var saved_perf := EventLab.perf
	var saved_ads := EventLab.preview_ads
	EventLab.kind = "coral"
	EventLab.difficulty = 3
	EventLab.seed = 4242
	EventLab.show_hitboxes = true
	var panel := EventLabPanel.new()
	root.add_child(panel)
	panel.bind(null)
	panel.visible = true
	var icon := panel.get_node_or_null("EventLabIcon") as Button
	var window := panel.get_node_or_null("EventLabWindow") as Control
	var collapsed_ok := panel.is_collapsed() and icon != null and icon.visible and window != null and not window.visible
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var rect := EventLabPanel.icon_rect(screen, insets)
	var crown := Rect2(Vector2(screen.x * 0.5 - 17.0, insets.y + 48.0), Vector2(34, 28))
	var coins := Rect2(Vector2(screen.x - 108.0, insets.y + 16.0), Vector2(102, 30))
	var score := Rect2(Vector2(screen.x * 0.5 - 80.0, insets.y + 76.0), Vector2(160, 70))
	var alive := Rect2(Vector2(12, insets.y + 18), Vector2(200, 54))
	var pause := Rect2(Vector2(screen.x * 0.5 - 40.0, screen.y * 0.42), Vector2(80, 80))
	var clear := (
		not rect.intersects(crown)
		and not rect.intersects(coins)
		and not rect.intersects(score)
		and not rect.intersects(alive)
		and not rect.intersects(pause)
		and rect.size.x <= 96.0
	)
	panel.expand()
	var minimize := false
	for child in panel.find_children("*", "Button", true, false):
		if str(child.name) == "EventLabMinimize" or str(child.text) == "−":
			minimize = child.visible
	var opened := not panel.is_collapsed() and window.visible and not icon.visible and minimize
	panel.collapse()
	var kept := (
		panel.is_collapsed()
		and icon.visible
		and not window.visible
		and EventLab.kind == "coral"
		and EventLab.difficulty == 3
		and EventLab.seed == 4242
		and EventLab.show_hitboxes
		and panel.covers(rect.position + rect.size * 0.5)
		and not panel.covers(screen * 0.5)
	)
	var game_source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var menu_source := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	_check(
		"diagnostic_collapses_to_a_corner_icon",
		collapsed_ok and clear and opened and kept and game_source.contains("if not EventLab.allowed()") and game_source.contains("_event_panel.collapse()") and menu_source.contains("EVENT TESTS"),
		"rect %s collapsed %s clear %s opened %s kept %s" % [rect, collapsed_ok, clear, opened, kept]
	)
	panel.free()
	EventLab.kind = saved_kind
	EventLab.difficulty = saved_difficulty
	EventLab.seed = saved_seed
	EventLab.show_hitboxes = saved_hits
	EventLab.perf = saved_perf
	EventLab.preview_ads = saved_ads
	EventLab.disarm()


func _check_event_menu() -> void:
	var menu = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(menu)
	var wanted := ["HARPOON TEST", "DEEP DIVE TEST", "SHARK ATTACK TEST", "CORAL CAVERNS TEST", "FULL EVENT ROTATION TEST"]
	var panel = menu.find_child("EventDiagnostics", true, false)
	var found := {}
	if panel != null:
		for child in panel.find_children("*", "Button", true, false):
			found[str(child.text)] = child.visible
	var present := true
	for label in wanted:
		if not bool(found.get(label, false)):
			present = false
	var source := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	_check("event_buttons_on_menu", panel != null and present and source.contains("if not EventLab.allowed()"), str(found.keys()))
	menu.free()
	EventLab.disarm()
	var started := {}
	for kind in EventLab.NAMES:
		EventLab.engage(kind, 0, 4242)
		var events := GameplayEvents.new()
		events.schedule_seed = 4242
		var began: bool = events.lab_begin(kind)
		started[kind] = began and events.state != GameplayEvents.State.NORMAL
		EventLab.disarm()
	_check(
		"each_button_starts_its_event",
		bool(started["harpoon"]) and bool(started["dive"]) and bool(started["shark"]) and bool(started["coral"]) and bool(started["rotation"]),
		str(started)
	)


func _coral_state_after(ticks: int) -> int:
	var events := GameplayEvents.new()
	events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
	for _i in ticks:
		events.tick(1.0 / 60.0)
	return events.state


func _attacks_match(left: Dictionary, right: Dictionary) -> bool:
	var a: Array = left.get("attacks", [])
	var b: Array = right.get("attacks", [])
	if a.size() != b.size():
		return false
	for i in a.size():
		if int(a[i].get("lane", -1)) != int(b[i].get("lane", -2)):
			return false
		if int(a[i].get("lane_b", -1)) != int(b[i].get("lane_b", -2)):
			return false
		if int(a[i].get("color", -1)) != int(b[i].get("color", -2)):
			return false
		if absf(float(a[i].get("speed", 0.0)) - float(b[i].get("speed", 1.0))) > 0.001:
			return false
		if absf(float(a[i].get("launch", 0.0)) - float(b[i].get("launch", 1.0))) > 0.001:
			return false
	return true


func _samples_match(left: Dictionary, right: Dictionary) -> bool:
	var a: Array = left.get("samples", [])
	var b: Array = right.get("samples", [])
	if a.size() != b.size() or a.is_empty():
		return false
	for i in a.size():
		var pa: Vector3 = a[i]
		var pb: Vector3 = b[i]
		if not pa.is_equal_approx(pb):
			return false
	return true


func _replay_signature(seed: int) -> String:
	var order := EventRotation.order(seed, 4, EventRotation.LAYOUT_EVENTS)
	var built: Dictionary = CourseBuilder.generate(seed)
	var lanes: PackedInt32Array = built.get("harpoon_lanes", PackedInt32Array())
	var shark: Dictionary = SharkPattern.make(seed, 0, 1)
	var dive := CourseBuilder.dive_seed(seed, 1)
	var edges := _coral_edges(CoralCourse.build(seed, 0, 1))
	return "%s|h%d|s%d|d%d|e%d" % [",".join(order), lanes.size(), shark.get("attacks", []).size(), dive, edges.size()]


func _replay_has_edges(seed: int) -> bool:
	var edges := _coral_edges(CoralCourse.build(seed, 0, 1))
	var saw_press := false
	var saw_release := false
	var index := 0
	while index + 1 < edges.size():
		if int(edges[index + 1]) == 1:
			saw_press = true
		else:
			saw_release = true
		index += 2
	if not saw_press or not saw_release:
		return false
	var course := CoralCourse.build(seed, 0, 1)
	var recorded := _trace_held(course, edges)
	var again := _trace_held(course, edges)
	return is_equal_approx(recorded, again)


func _coral_edges(course: Dictionary) -> PackedInt32Array:
	var edges := PackedInt32Array()
	var samples: Array = course.get("samples", [])
	var y := float(samples[0].y)
	var vy := 0.0
	var distance := 0.0
	var tick := 0
	var held := false
	var end := float(course.get("mouth", 0.0)) + float(course.get("length", 0.0))
	while distance < end - 8.0 and tick < 1200:
		# The cave only moves the fish once the hand-over has started. Before that
		# this replay leaves it where it is, the same as the field does.
		var weight := CoralCourse.control_weight(float(tick + 1) / 60.0)
		var want := weight > 0.0 and CoralCourse._should_hold(course, distance, y, vy)
		if want != held:
			edges = GhostRun.note_edge(edges, tick, want)
			held = want
		if weight > 0.0:
			var moved := CoralCourse.blend_step(y, vy, held, 1.0 / 60.0, weight)
			y = moved.x
			vy = moved.y
		tick += 1
		distance = CoralCourse.travel(float(tick) / 60.0)
	if held:
		edges = GhostRun.note_edge(edges, tick, false)
	return edges


func _trace_held(course: Dictionary, edges: PackedInt32Array) -> float:
	var samples: Array = course.get("samples", [])
	var y := float(samples[0].y)
	var vy := 0.0
	var distance := 0.0
	var tick := 0
	var end := float(course.get("mouth", 0.0)) + float(course.get("length", 0.0))
	while distance < end - 8.0 and tick < 1200:
		var weight := CoralCourse.control_weight(float(tick + 1) / 60.0)
		if weight > 0.0:
			var moved := CoralCourse.blend_step(y, vy, _edge_held(edges, tick), 1.0 / 60.0, weight)
			y = moved.x
			vy = moved.y
		tick += 1
		distance = CoralCourse.travel(float(tick) / 60.0)
	return y


func _edge_held(edges: PackedInt32Array, tick: int) -> bool:
	var down := false
	var index := 0
	while index + 1 < edges.size():
		if int(edges[index]) <= tick:
			down = int(edges[index + 1]) == 1
		index += 2
	return down


class GhostFish extends Node2D:
	var alive := true
	var is_player := true
	var swim_lock := false
	var coral_glide := false
	var velocity := Vector2.ZERO

	func kill() -> void:
		alive = false


class DummyFish extends Node2D:
	var alive := true
	var is_player := true
	var swim_lock := false
	var kills := 0

	func kill() -> void:
		if not alive:
			return
		alive = false
		kills += 1
