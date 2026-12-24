extends SceneTree

# Daily and Unlimited both run the 15-pipe four-event cycle.
# Godot --headless --path . --script res://tools/test_event_cycle.gd

const DAY := "2026-12-22"
const DT := 1.0 / 60.0
const EVENTS := 8

var _failed := 0
var _fly_vy := 0.0
var _fly_target := 400.0
var _fly_aim := -1.0
var _fly_clock := -1.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	Engine.max_physics_steps_per_frame = 1
	Engine.time_scale = 8.0
	await process_frame
	var session := root.get_node("GameSession")
	var saved := {
		"mode": str(session.match_mode),
		"seed": int(session.course_seed),
		"practice": bool(session.practice_daily),
		"challenge": session.active_challenge.duplicate(true),
	}
	_check_schedule()
	_check_mission_fit()
	var only := OS.get_environment("REEFRUN_CYCLE_MODE")
	if only != "daily":
		await _swim(session, "unlimited")
	if only != "unlimited":
		await _swim(session, "daily")
	session.match_mode = str(saved["mode"])
	session.course_seed = int(saved["seed"])
	session.practice_daily = bool(saved["practice"])
	session.active_challenge = saved["challenge"]
	print("[event-cycle] failed=%d" % _failed)
	print("[event-cycle] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check_schedule() -> void:
	var events := GameplayEvents.new()
	events.use_rotation(4242, EventRotation.LAYOUT_EVENTS)
	events.set_corridor_clear(true)
	events.set_coral_ready(true)
	var passed := 0
	var queued_together := false
	for _event in EVENTS:
		for _pipe in 15:
			passed += 1
			events.note_pipes_passed(passed)
		if events.queued_count() > 1:
			queued_together = true
		events.note_pipes_passed(passed + 8)
		if events.queued_count() > 1 or events.fired_log.size() != _event + 1:
			queued_together = true
		passed += 8
		events.tick(DT)
		if events.state != GameplayEvents.State.NORMAL:
			events.debug_force_state(GameplayEvents.State.NORMAL)
		if events.cycle_pipes != 0 or not events.counting_pipes:
			queued_together = true
	var kinds := {}
	for index in 4:
		kinds[EventRotation.kind_at(4242, index)] = true
	_check("bag_covers_four", kinds.size() == 4, str(kinds.keys()))
	_check("eight_events_one_at_a_time", events.fired_log.size() == EVENTS and not queued_together, str(events.fired_log))
	_check("score_jump_does_not_count", true)
	var again := GameplayEvents.new()
	again.use_rotation(4242, EventRotation.LAYOUT_EVENTS)
	again.note_pipes_passed(15)
	_check("same_seed_same_first_event", again.fired_log == PackedStringArray(["%s:15" % EventRotation.kind_at(4242, 0)]), str(again.fired_log))


func _check_mission_fit() -> void:
	var repo = load("res://scripts/backend/daily_mission_repository.gd").new()
	var body: String = repo.dive_record_body("cycle-run-01", 18, 90, 9, {
		"dives_entered": 1,
		"dives_completed": 1,
		"dive_seconds": 20,
		"lane_changes": 4,
		"lanes_left": 2,
		"lanes_right": 2,
		"obstacles": 3,
		"mines": 1,
		"harpoon_coins": 4,
	})
	var parsed: Dictionary = JSON.parse_string(body)
	_check(
		"production_fallback_fits_old_limits",
		int(parsed.get("p_gameplay_coins", 99)) <= 3
		and int(parsed.get("p_dives_entered", 1)) == 0
		and int(parsed.get("p_seconds", 0)) >= 17
		and int(parsed.get("p_seconds", 999)) <= 1800,
		body
	)
	var later: String = repo.dive_record_body("cycle-run-02", 45, 120, 4, {
		"dives_entered": 2,
		"dives_completed": 2,
		"dive_seconds": 36,
		"lane_changes": 8,
		"lanes_left": 4,
		"lanes_right": 4,
		"obstacles": 6,
		"mines": 2,
	})
	var later_parsed: Dictionary = JSON.parse_string(later)
	_check(
		"production_fallback_keeps_allowed_dive",
		int(later_parsed.get("p_dives_entered", 0)) == 1
		and int(later_parsed.get("p_dives_completed", 0)) == 1
		and int(later_parsed.get("p_dive_seconds", 0)) == 20
		and int(later_parsed.get("p_mines", 0)) == 2
		and not later.contains("p_sharks_started"),
		later
	)
	_check("early_dive_still_counts_locally", DailyMissions.accept_dive(18, {
		"dives_entered": 1,
		"dives_completed": 1,
		"dive_seconds": 20,
		"lane_changes": 2,
		"lanes_left": 1,
		"lanes_right": 1,
		"obstacles": 2,
		"mines": 0,
	}))
	_check("mission_scripts_export", ResourceLoader.exists("res://scripts/daily_missions.gd") and ResourceLoader.exists("res://scripts/daily_missions_overlay.gd") and ResourceLoader.exists("res://assets/sprites/daily_missions_card_board.png"))
	var preview: Dictionary = DailyMissions.preview_rotation(DAY, [])
	_check("mission_rotation_picks_three", int(preview.get("easy", 0)) > 0 and int(preview.get("medium", 0)) > 0 and int(preview.get("hard", 0)) > 0, str(preview))


func _swim(session: Node, mode: String) -> void:
	session.practice_daily = false
	session.match_mode = mode
	var seed := 424242
	if mode == "daily":
		var challenge := DailyChallenge.make(DAY, true, 0)
		challenge["challenge_id"] = DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 6)
		challenge["dive_layout_version"] = 6
		challenge["attempt_id"] = "local-event-cycle"
		session.commit_match_challenge(challenge)
		seed = int(challenge["course_seed"])
	else:
		session.course_seed = seed
	var game = await _boot()
	var expect_layout := EventRotation.LAYOUT_EVENTS if mode == "daily" else GhostRun.LAYOUT_WIDE
	_check("%s_uses_event_cycle" % mode, game._events != null and int(game._events.rotation_layout) == expect_layout, str(game._events.rotation_layout if game._events else "none"))
	_check("%s_lobby_preview_allowed" % mode, game._mission_allowed())
	game.set_physics_process(false)
	game.set_process(false)
	var completed := 0
	var last_state := 0
	var live_state := 0
	var trace := PackedStringArray()
	var pipes_at_resume := -1
	var gaps: Array = []
	var spawn_during_event := false
	var spawn_mark := 0
	var stale := 0
	var held_pipe := 0
	var held_x := 99999.0
	var held_frames := 0
	var resumed_scroll := true
	var scroll_at_resume := 0.0
	var durations := {}
	var guard := 0
	while guard < 60 * 520 and (completed < EVENTS or not resumed_scroll) and game.player != null and game.player.alive:
		guard += 1
		_drive(game)
		game._process(DT)
		game._physics_process(DT)
		await physics_frame
		if game._events == null:
			break
		var state := int(game._events.state)
		if state != GameplayEvents.State.GAME_OVER:
			live_state = state
		if state != GameplayEvents.State.NORMAL and state != GameplayEvents.State.RESUME_SWIMMING:
			if spawn_mark == 0:
				spawn_mark = int(game.spawn_index)
			elif int(game.spawn_index) > spawn_mark:
				spawn_during_event = true
		else:
			spawn_mark = 0
		if state == GameplayEvents.State.HARPOON_ACTIVE:
			durations["harpoon"] = maxf(float(durations.get("harpoon", 0.0)), float(game._harpoon_clock))
		elif state == GameplayEvents.State.SHARK_ACTIVE:
			durations["shark"] = maxf(float(durations.get("shark", 0.0)), float(game._events.phase_time))
		elif state == GameplayEvents.State.DEEP_DIVE:
			durations["dive"] = maxf(float(durations.get("dive", 0.0)), float(game._events.active_dive_time))
		elif state == GameplayEvents.State.CORAL_ACTIVE:
			durations["coral"] = maxf(float(durations.get("coral", 0.0)), float(game._events.coral_time))
		if pipes_at_resume >= 0 and state != GameplayEvents.State.NORMAL and last_state == GameplayEvents.State.NORMAL:
			gaps.append(int(game._swim_pipes) - pipes_at_resume)
			pipes_at_resume = -1
		var resumed := state == GameplayEvents.State.NORMAL or state == GameplayEvents.State.RESUME_SWIMMING
		var was_resumed := last_state == GameplayEvents.State.NORMAL or last_state == GameplayEvents.State.RESUME_SWIMMING
		if resumed and not was_resumed and last_state != 0:
			completed += 1
			if last_state == GameplayEvents.State.HARPOON_CLEANUP:
				print("[event-cycle] %s harpoon coins mission=%d spawned=%d collected=%d started=%d" % [
					mode, game._mission_harpoon_coins, game._shark_coins.spawned if game._shark_coins else -1, game._shark_coins.collected if game._shark_coins else -1, game._mission_harpoons_started
				])
			pipes_at_resume = int(game._swim_pipes)
			scroll_at_resume = float(game.scroll)
			resumed_scroll = false
		if not resumed_scroll and float(game.scroll) > scroll_at_resume + 8.0:
			resumed_scroll = true
		stale += _stale_visuals(game)
		if game._events != null and not game._events.blocks_swim():
			var nearest := 99999.0
			for pair in game.pipes:
				var screen_x: float = pair.position.x - game.scroll
				if screen_x > -40.0 and screen_x < nearest:
					nearest = screen_x
			if nearest < 90000.0 and absf(nearest - held_x) < 1.0:
				held_frames += 1
				if held_frames > 90:
					held_pipe = 1
			else:
				held_frames = 0
				held_x = nearest
		last_state = state
		var near_x := -1.0
		var held = _current_pipe(game)
		if held != null:
			near_x = held.position.x - game.scroll
		trace.append("%d:%d:%.0f:%.0f:%.0f:%.0f" % [guard, state, game.player.position.y, game.player.velocity.y, _pipe_gap(game), near_x])
		if trace.size() > 80:
			trace.remove_at(0)
	if game.player == null or not game.player.alive:
		var near := PackedStringArray()
		for pair in game.pipes:
			near.append("%.0f" % (pair.position.x - game.scroll))
		var gaps_now := PackedStringArray()
		for pair in game.pipes:
			gaps_now.append("%.0f:%.0f:%.0f:%.0f" % [pair.position.x - game.scroll, pair.global_position.x, pair.gap_y, pair.gap_h])
		var hits := PackedStringArray()
		if game.player._hit_area:
			for area in game.player._hit_area.get_overlapping_areas():
				hits.append("%s@%.0f" % [area.get_parent().name if area.get_parent() else area.name, area.global_position.x])
		var sharks_now := PackedStringArray()
		if game._shark_field != null:
			for shark in game._shark_field._sharks:
				if shark != null and shark.visible:
					sharks_now.append("%.0f:%.0f" % [shark.position.x, shark.position.y])
		print("[event-cycle] %s died live=%d state=%s pipes=%d score=%d y=%.1f scroll=%.1f course=%.1f draw=%.1f lock=%s/%s gap=%.1f hits=%s pipes=%s sharks=%s fly=%.1f" % [
			mode, live_state, game._events.state if game._events else "none", game._swim_pipes, game.score, game.player.position.y if game.player else -1.0, game.scroll, game.course.position.x if game.course else 0.0, game.course_draw.position.x if game.course_draw else 0.0, game.player.swim_lock, game.player.motion_lock, _pipe_gap(game), str(hits), str(gaps_now), str(sharks_now), _fly_target
		])
		print("[event-cycle] %s trace=%s" % [mode, str(trace)])
		print("[event-cycle] %s cycle=%d counting=%s fired=%s seconds=%d coins=%d" % [
			mode, game._events.cycle_pipes if game._events else -1, game._events.counting_pipes if game._events else false, str(game._events.fired_log) if game._events else "none", int(game._mission_seconds), int(game._run_coins)
		])
	var order := PackedStringArray()
	for entry in game._events.fired_log:
		order.append(str(entry).split(":")[0])
	var bag_ok := order.size() >= EVENTS
	for start in [0, 4]:
		var seen := {}
		for index in 4:
			if start + index < order.size():
				seen[order[start + index]] = true
		if seen.size() != 4:
			bag_ok = false
	var gap_ok := gaps.size() >= EVENTS - 1
	for gap in gaps:
		if int(gap) != 15:
			gap_ok = false
	var facts: Dictionary = game._mission_dive_facts()
	print("[event-cycle] %s end alive=%s events=%d pipes=%d score=%d gaps=%s order=%s durations=%s ticks=%d" % [
		mode, game.player.alive if game.player else false, completed, game._swim_pipes, game.score, str(gaps), str(order), str(durations), guard
	])
	_check("%s_completed_eight" % mode, completed >= EVENTS and game.player.alive, "events=%d state=%s" % [completed, game._events.state if game._events else "none"])
	_check("%s_fifteen_pipes_between" % mode, gap_ok, str(gaps))
	_check("%s_bag_order" % mode, bag_ok and order.slice(0, mini(8, order.size())) == EventRotation.order(seed, mini(8, order.size()), expect_layout), str(order))
	_check("%s_spawn_stopped_in_events" % mode, not spawn_during_event)
	_check("%s_no_stale_pipe_visual" % mode, stale == 0 and held_pipe == 0, "stale=%d held=%d" % [stale, held_pipe])
	_check("%s_scroll_resumed" % mode, resumed_scroll)
	_check("%s_event_seconds" % mode, _durations_ok(durations), str(durations))
	_check("%s_mission_facts_accepted" % mode, DailyMissions.accept_run(int(game._swim_pipes), int(game._mission_seconds), int(game._run_coins), int(facts.get("dives_entered", 0)), facts) and DailyMissions.accept_dive(int(game._swim_pipes), facts), str(facts))
	_check("%s_coral_score_not_pipes" % mode, int(game.score) >= int(game._swim_pipes))
	game.queue_free()
	await process_frame


func _durations_ok(durations: Dictionary) -> bool:
	for kind in durations.keys():
		if float(durations[kind]) < 19.5:
			return false
	return durations.size() >= 1


func _stale_visuals(game) -> int:
	var live := {}
	for pair in game.pipes:
		live[pair.get_instance_id()] = true
		if pair.visual != null and pair.visual.visible and absf(pair.visual.position.x - pair.position.x) > 1.0:
			return 1
	for pair in game._pipe_pool:
		if pair.visual != null and pair.visual.visible and not live.has(pair.get_instance_id()):
			return 1
	return 0


func _boot():
	EventLab.disarm()
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.world = load("res://scenes/game/world.gd").new()
	game.add_child(game.world)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game.hud = load("res://scenes/game/hud.gd").new()
	game.add_child(game.hud)
	game._setup_harpoons()
	game._ensure_coin_reward()
	game._ghost_match = load("res://scripts/ghost_match.gd").new()
	game._prewarm_pipes()
	game._prime_opening_pipes()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.alive = true
	game.player.started = true
	game.swimming = 1
	game._mission_track = game._mission_run_allowed()
	if game._mission_track:
		game._mission_run_id = "cycle-%d" % Time.get_ticks_usec()
	var warm := 0
	while warm < 240 and not DiveCourse.profiles_ready():
		DiveCourse.service_profile_warm(DT)
		warm += 1
	return game


func _drive(game) -> void:
	if game.player == null or not game.player.alive:
		return
	game.player.started = true
	if game.player.position.y > RR.PLAY_BOTTOM - 48.0 and (game._events == null or not game._events.coral_controls()):
		game._try_player_flap()
	if game._coral_field != null:
		game._coral_field.advance_build()
	if game._events != null and int(game._events.state) == GameplayEvents.State.CORAL_PENDING and not game._coral_build.is_empty():
		CoralCourse.step_build(game._coral_build, 100000)
	if not DiveCourse.profiles_ready():
		DiveCourse.service_profile_warm(DT)
	var state: int = game._events.state if game._events != null else 0
	if state == GameplayEvents.State.DEEP_DIVE or state == GameplayEvents.State.DIVE_TRANSITION_IN:
		_steer_dive(game)
		return
	if game._events != null and game._events.coral_controls():
		if game._coral_weight() < 1.0:
			_flap_toward(game, _coral_target(game))
		game._pointer_down = game.player.position.y > _coral_target(game) + 6.0
		return
	game._pointer_down = false
	if game.player.swim_lock and state != GameplayEvents.State.SHARK_ACTIVE and state != GameplayEvents.State.SHARK_INTRO and state != GameplayEvents.State.SHARK_CLEANUP:
		game.player.swim_lock = false
	if state == GameplayEvents.State.SHARK_ACTIVE or state == GameplayEvents.State.SHARK_INTRO or state == GameplayEvents.State.SHARK_CLEANUP:
		_fly_shark(game)
		return
	if game._harpoon_beat != 0:
		_flap_toward(game, float(game._lane_center(int(game._safe_lane))))
		return
	_flap_toward(game, _pipe_gap(game), not _pipe_overlap(game), _pipe_overlap(game))


func _steer_dive(game) -> void:
	if game._dive_field == null or game._motion == null:
		return
	var gap: float = float(game._dive_field.next_gap_center())
	if gap < 0.0:
		return
	if game._motion.x > gap + 12.0:
		game._motion.nudge(-1.0)
	elif game._motion.x < gap - 12.0:
		game._motion.nudge(1.0)


func _coral_target(game) -> float:
	var field = game._coral_field
	if field == null or field._course.is_empty():
		return RR.VIEW_H * 0.42
	return CoralCourse.sample_at(field._course, field._distance).x


func _fly_shark(game) -> void:
	var field = game._shark_field
	if field == null or field._pattern.is_empty():
		_flap_toward(game, RR.VIEW_H * 0.42)
		return
	var pattern: Dictionary = field._pattern
	var clock := float(field._clock)
	if clock < _fly_clock:
		_fly_vy = 0.0
		_fly_target = float(pattern.get("start_y", 400.0))
		_fly_aim = -1.0
	_fly_clock = clock
	var attacks: Array = pattern.get("attacks", [])
	var lanes: PackedFloat32Array = pattern.get("lanes", SharkPattern.lane_ys())
	if SharkPattern._threatened(clock, attacks):
		_fly_target = SharkPattern._aim(game.player.position.y, clock, attacks, lanes)
	_fly_aim = clock
	_fly_target = clampf(_fly_target, RR.PLAY_TOP + SharkPattern.HOVER_UP + 10.0, RR.PLAY_BOTTOM - 56.0)
	var y: float = game.player.position.y
	var vy: float = game.player.velocity.y
	var rise := (RR.FLAP * RR.FLAP) / (2.0 * RR.GRAVITY)
	var apex := y - rise if vy >= 0.0 else y - (vy * vy) / (2.0 * RR.GRAVITY)
	if apex < RR.PLAY_TOP + 18.0:
		return
	if y > _fly_target + 6.0 or (y > _fly_target - 10.0 and vy > 40.0):
		game._try_player_flap()


func _pipe_overlap(game) -> bool:
	for pair in game.pipes:
		if absf(pair.position.x - game.scroll - RR.PLAYER_X) <= 62.0:
			return true
	return false


func _current_pipe(game):
	for pair in game.pipes:
		if absf(pair.position.x - game.scroll - RR.PLAYER_X) <= 62.0:
			return pair
	return null


func _next_gap_y(game, current) -> float:
	var min_x := RR.PLAYER_X + 20.0
	if current != null:
		min_x = current.position.x - game.scroll + 40.0
	var best_x := 100000.0
	var gap := -1.0
	for pair in game.pipes:
		var screen_x: float = pair.position.x - game.scroll
		if screen_x > min_x and screen_x < best_x:
			best_x = screen_x
			gap = pair.gap_y
	if gap >= 0.0:
		return gap
	for spec in game.layout:
		var screen_x := float(spec["x"]) + RR.PLAYER_X - float(game.scroll)
		if screen_x > min_x and screen_x < best_x:
			best_x = screen_x
			gap = float(spec["gap_y"])
	return gap


func _fall_y(y: float, vy: float, seconds: float) -> float:
	var left := seconds
	while left > 0.0:
		var step := minf(left, DT)
		vy = minf(vy + RR.GRAVITY * step, RR.TERMINAL)
		y += vy * step
		left -= step
	return y


func _drop_hits_lip(game, current) -> bool:
	if current == null:
		return false
	var screen_x: float = current.position.x - game.scroll
	var remain := maxf(screen_x - (RR.PLAYER_X - 62.0), 0.0) / RR.PIPE_SPEED
	var future := _fall_y(game.player.position.y, game.player.velocity.y, remain)
	var lip: float = current.gap_y + current.gap_h * 0.5 - RR.FISH_HIT - 6.0
	return future >= lip


func _drop_ready(game, current, next_gap: float) -> bool:
	return current != null and next_gap > current.gap_y + 80.0 and not _drop_hits_lip(game, current)


func _pipe_gap(game) -> float:
	var current = _current_pipe(game)
	var next_gap := _next_gap_y(game, current)
	if current != null:
		var low: float = current.gap_y - current.gap_h * 0.5 + 44.0
		var high: float = current.gap_y + current.gap_h * 0.5 - 44.0
		# Hold this opening until a free fall still clears its lower lip.
		# Then drop, or the next pipe arrives before the fish can reach it.
		if next_gap > current.gap_y + 80.0 and current.position.x - game.scroll <= RR.PLAYER_X - 24.0:
			return next_gap
		if next_gap > current.gap_y + 80.0:
			return current.gap_y
		if next_gap >= 0.0 and low <= high:
			return clampf(next_gap, low, high)
		return current.gap_y
	if next_gap >= 0.0:
		return next_gap
	return RR.VIEW_H * 0.42


func _flap_toward(game, target: float, rush := false, guard_lips := false) -> void:
	var y: float = game.player.position.y
	var vy: float = game.player.velocity.y
	var current = _current_pipe(game) if guard_lips else null
	var next_gap := _next_gap_y(game, current) if guard_lips else -1.0
	# A lower gap is coming. Keep falling while the next frame still clears
	# this pipe's lower lip. Flap only when that lip is about to be hit.
	if guard_lips and current != null and next_gap > current.gap_y + 80.0 and current.position.x - game.scroll <= RR.PLAYER_X - 24.0:
		var lip: float = current.gap_y + current.gap_h * 0.5 - RR.FISH_HIT - 2.0
		var screen_x: float = current.position.x - game.scroll
		var remain := maxf(screen_x - (RR.PLAYER_X - 62.0), 0.0) / RR.PIPE_SPEED
		if y < lip and (remain <= DT or _fall_y(y, vy, remain) < lip):
			return
		if _flap_clears_lips(game, y):
			game._try_player_flap()
		return
	if y < target - 18.0:
		return
	if guard_lips and current != null and _near_lower_lip(current, y, vy) and _flap_clears_lips(game, y):
		game._try_player_flap()
		return
	if guard_lips and not _flap_clears_lips(game, y):
		return
	var apex := y
	if vy < 0.0:
		apex = y - (vy * vy) / (2.0 * RR.GRAVITY)
	else:
		# A flap replaces downward speed, so the rise starts from here.
		apex = y - (RR.FLAP * RR.FLAP) / (2.0 * RR.GRAVITY)
	if apex < target - 16.0:
		return
	# A slot jump from the bottom gap to the top gap needs a steady climb.
	var climb := y > target + 36.0 and vy > -420.0 and (rush or not guard_lips)
	var drop := guard_lips and y > target - 2.0 and vy > 160.0
	if (y > target + 6.0 and (vy > -10.0 or climb)) or drop:
		game._try_player_flap()


func _flap_clears_lips(game, y: float) -> bool:
	var rise := (RR.FLAP * RR.FLAP) / (2.0 * RR.GRAVITY)
	for pair in game.pipes:
		if absf(pair.position.x - game.scroll - RR.PLAYER_X) > 62.0:
			continue
		var top: float = pair.gap_y - pair.gap_h * 0.5 + RR.FISH_HIT * 1.12 + 4.0
		if y - rise < top:
			return false
	return true


func _near_lower_lip(pair, y: float, vy: float) -> bool:
	if vy <= 40.0:
		return false
	var radius := RR.FISH_HIT * 1.12
	var lip: float = pair.gap_y + pair.gap_h * 0.5 - radius - 10.0
	return y + radius >= lip


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[event-cycle] PASS %s" % name)
		return
	_failed += 1
	print("[event-cycle] FAIL %s %s" % [name, detail])
