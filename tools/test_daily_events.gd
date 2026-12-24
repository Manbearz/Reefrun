extends SceneTree

# Short Daily integration check for the four-event course.
# Starts a Daily challenge and swims the real pipe schedule. It does not use Event Lab.
# Godot --headless --path . --script res://tools/test_daily_events.gd

const DAY := "2026-12-21"
const DT := 1.0 / 60.0

var _failed := 0
var _fly_vy := 0.0
var _fly_target := 400.0
var _fly_aim := -1.0
var _fly_clock := -1.0
var _flap_calls := 0
var _flap_blocked := 0
var _trace := PackedStringArray()
var _last_score := -1
var _last_logged_state := -1


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	await process_frame
	Engine.max_physics_steps_per_frame = 1
	var session := root.get_node("GameSession")
	var saved := _snapshot(session)
	_check_layout_parse()
	_check_same_course()
	_check_old_ghosts()
	await _swim_daily(session)
	await _practice_stays_local(session)
	_restore(session, saved)
	_check_physics()
	print("[daily-events] failed=%d" % _failed)
	print("[daily-events] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check_layout_parse() -> void:
	var made := DailyChallenge.make(DAY, true, 0)
	var events_id := DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, DailyChallenge.EVENTS_LAYOUT_VERSION)
	var parsed: Dictionary = DailyChallenge.from_server([{
		"challenge_id": events_id,
		"challenge_date": DAY,
		"course_seed": made["course_seed"],
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
	}])
	var live: Dictionary = DailyChallenge.from_server([{
		"challenge_id": DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 5),
		"challenge_date": DAY,
		"course_seed": made["course_seed"],
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
	}])
	_check("client_reads_layout6", str(parsed.get("challenge_id", "")) == events_id and int(parsed.get("dive_layout_version", 0)) == 6, str(parsed))
	_check("layout5_challenge_stays_layout5", DailyChallenge.current_layout_version() == 5 and int(live.get("dive_layout_version", 0)) == 5 and DailyChallenge.claim_layout_version(live) == 5)
	_check("layout6_claim_matches_published_id", DailyChallenge.claim_layout_version(parsed) == 6)
	_check("production_layout_file_stays_5", FileAccess.get_file_as_string("res://scripts/deep_dive/dive_course.gd").contains("LAYOUT_VERSION := 5"))


func _check_same_course() -> void:
	var seed := DailyChallenge.derive_seed(DAY)
	var first := CourseStreams.fingerprint(seed, EventRotation.LAYOUT_EVENTS)
	var same := true
	for _attempt in 3:
		if CourseStreams.fingerprint(DailyChallenge.derive_seed(DAY), EventRotation.LAYOUT_EVENTS) != first:
			same = false
	var other := CourseStreams.fingerprint(DailyChallenge.derive_seed("2026-12-22"), EventRotation.LAYOUT_EVENTS)
	var order := EventRotation.order(seed, 4, EventRotation.LAYOUT_EVENTS)
	var bag := {}
	for kind in order:
		bag[kind] = true
	var next_bag := {}
	for kind in EventRotation.order(seed, 8, EventRotation.LAYOUT_EVENTS):
		next_bag[kind] = true
	_check("three_attempts_share_course", same and first != other)
	_check("first_bag_has_all_four", bag.size() == 4 and order.size() == 4, str(order))
	_check("second_bag_has_all_four", next_bag.size() == 4)
	_check("durations_are_twenty", is_equal_approx(EventRotation.HARPOON_ACTIVE, 20.0) and is_equal_approx(EventRotation.SHARK_ACTIVE, 20.0) and is_equal_approx(EventRotation.CORAL_DURATION, 20.0) and is_equal_approx(DeepDiveConfig.DURATION, 20.0))
	_check("three_attempt_limit", DailyAttempt.ATTEMPT_LIMIT == 3)
	_check("event_art_and_sound_present", ResourceLoader.exists("res://assets/shark_attack/shark_blue.png") and ResourceLoader.exists("res://assets/coral_caverns/top_flat.png") and ResourceLoader.exists("res://assets/sfx/shark_chomp.mp3") and ResourceLoader.exists("res://assets/sfx/dive_ocean.wav") and ResourceLoader.exists("res://scripts/deep_dive/dive_rings.gd"))


func _check_old_ghosts() -> void:
	var seed := DailyChallenge.derive_seed(DAY)
	var old := GhostRun.new()
	old.course_seed = seed
	old.course_version = RR.COURSE_VERSION
	old.layout_version = 0
	old.physics_version = RR.PHYSICS_VERSION
	old.version = GhostRun.VERSION
	var current := GhostRun.new()
	current.course_seed = seed
	current.course_version = GhostRun.COURSE_VERSION_EVENTS
	current.layout_version = EventRotation.LAYOUT_EVENTS
	current.physics_version = RR.PHYSICS_VERSION
	current.version = GhostRun.VERSION_HOLDS
	current.hold_spans = PackedInt32Array([10, 20])
	var stale := GhostRun.new()
	stale.course_seed = seed
	stale.course_version = 23
	stale.layout_version = EventRotation.LAYOUT_EVENTS
	stale.physics_version = RR.PHYSICS_VERSION
	stale.version = GhostRun.VERSION_HOLDS
	_check("old_layout_ghost_rejected", not old.matches_course(seed, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("older_event_ghost_rejected", not stale.matches_course(seed, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("layout6_ghost_matches", current.matches_course(seed, GhostRun.COURSE_VERSION_EVENTS, EventRotation.LAYOUT_EVENTS, RR.PHYSICS_VERSION))
	_check("layout6_hold_replays", current.hold_at(12) and not current.hold_at(20))


func _swim_daily(session: Node) -> void:
	var challenge := _daily_challenge()
	session.practice_daily = false
	session.match_mode = "daily"
	session.commit_match_challenge(challenge)
	var wallet_before := int(session.coins)
	var game = await _boot()
	_check("daily_uses_layout6", game._events != null and int(game._events.rotation_layout) == EventRotation.LAYOUT_EVENTS, "layout=%s" % (game._events.rotation_layout if game._events else "none"))
	var fallback = load("res://scripts/fallback_ghost_factory.gd").make(int(challenge["course_seed"]), 0, game.layout, str(challenge["challenge_id"]), 6)
	for slot in 12:
		var candidate = load("res://scripts/fallback_ghost_factory.gd").make(int(challenge["course_seed"]), slot, game.layout, str(challenge["challenge_id"]), 6)
		if int(candidate.death_tick) > int(fallback.death_tick):
			fallback = candidate
	game._attach_ghosts([fallback])
	if not game.ghosts.is_empty():
		game.ghosts[0].visible = true
		game.ghosts[0].started = true
	var seen := {}
	var resumed := {}
	var durations := {}
	var presented := {}
	var coins_before := int(game._run_coins)
	var score_before_coral := -1
	var coral_scored := false
	var hold_seen := false
	var ghost_alive_in := {}
	var last_state := 0
	var guard := 0
	game.set_physics_process(true)
	while guard < 60 * 280 and resumed.size() < 4:
		guard += 1
		if game.player == null or not game.player.alive:
			var gap_h := 0.0
			for pair in game.pipes:
				if pair.position.x - game.scroll > RR.PLAYER_X - 90.0:
					gap_h = pair.gap_h
					break
			var hits := PackedStringArray()
			if game.player._hit_area:
				for area in game.player._hit_area.get_overlapping_areas():
					var parent = area.get_parent()
					hits.append(str(parent.name) if parent else area.name)
			var near := PackedStringArray()
			for pair in game.pipes:
				near.append("%.0f:%.0f:%.0f" % [pair.global_position.x, pair.gap_y, pair.gap_h])
			var hit_at := ""
			if game.player._hit_area:
				for area in game.player._hit_area.get_overlapping_areas():
					hit_at += " %.0f,%.0f" % [area.global_position.x, area.global_position.y]
			print("[daily-events] died tick=%d y=%.1f/%.1f vy=%.1f score=%d last=%s target=%.1f flaps=%d blocked=%d near=%s trace=%s" % [guard, game.player.position.y, game.player.global_position.y, game.player.velocity.y, game.score, last_state, _pipe_gap(game), _flap_calls, _flap_blocked, str(near), str(_trace)])
			if game.player._hit_area:
				for area in game.player._hit_area.get_overlapping_areas():
					var rect := Vector2.ZERO
					for child in area.get_children():
						if child is CollisionShape2D and child.shape is RectangleShape2D:
							rect = child.shape.size
					print("[daily-events] overlap parent=%s area=%s rect=%s" % [area.get_parent().get_class(), area.global_position, rect])
			if game.player._hit_area:
				for area in game.player._hit_area.get_overlapping_areas():
					var shape := area.get_node_or_null("CollisionShape2D") as CollisionShape2D
					if shape and shape.shape:
						print("[daily-events] hit shape %s" % str(shape.shape.get_rect().size if shape.shape is RectangleShape2D else shape.shape))
			break
		_drive(game)
		await physics_frame
		_trace.append("%d:%.0f:%.0f:%.0f:%s:%.2f" % [guard, game.player.position.y, game.player.velocity.y, _pipe_gap(game), game.player.swim_lock, game._coral_weight()])
		if _trace.size() > 48:
			_trace.remove_at(0)
		if game._events == null:
			break
		if int(game._events.state) != GameplayEvents.State.GAME_OVER:
			last_state = int(game._events.state)
		var kind := _kind_for_state(int(game._events.state))
		if kind != "":
			seen[kind] = true
			_note_presentation(game, kind, presented)
			if not game.ghosts.is_empty() and game.ghosts[0].alive:
				ghost_alive_in[kind] = true
			if kind == "coral":
				if score_before_coral < 0:
					score_before_coral = int(game.score)
				if int(game.score) > score_before_coral:
					coral_scored = true
				if game._coral_held():
					hold_seen = true
			if kind == "harpoon":
				durations["harpoon"] = maxf(float(durations.get("harpoon", 0.0)), float(game._harpoon_clock))
			if kind == "shark" and game._events.state == GameplayEvents.State.SHARK_ACTIVE:
				durations["shark"] = maxf(float(durations.get("shark", 0.0)), float(game._events.phase_time))
			if kind == "dive":
				durations["dive"] = maxf(float(durations.get("dive", 0.0)), float(game._events.active_dive_time))
			if kind == "coral":
				durations["coral"] = maxf(float(durations.get("coral", 0.0)), float(game._events.coral_time))
		elif seen.size() > resumed.size() and game._events.state == GameplayEvents.State.NORMAL:
			for name in seen.keys():
				if not resumed.has(name):
					resumed[name] = _nearest_new_pipe(game) > RR.VIEW_W
	var order := PackedStringArray()
	for entry in game._events.fired_log:
		order.append(str(entry).split(":")[0])
	var alive_detail := "alive=%s state=%s score=%s clock=%.2f y=%.1f" % [game.player.alive if game.player else false, game._events.state if game._events else "none", game.score, game._harpoon_clock, game.player.position.y if game.player else -1.0]
	print("[daily-events] swim end %s durations=%s" % [alive_detail, str(durations)])
	_check("daily_reached_all_four", seen.size() == 4 and resumed.size() == 4, "seen=%s resumed=%s order=%s ticks=%d %s" % [str(seen.keys()), str(resumed.keys()), str(order), guard, alive_detail])
	_check("daily_order_matches_seed", order.size() >= 4 and order.slice(0, 4) == EventRotation.order(int(challenge["course_seed"]), 4, EventRotation.LAYOUT_EVENTS), str(order))
	_check("pipes_resume_after_events", resumed.size() == 4 and not resumed.values().has(false), str(resumed))
	_check("harpoon_active_about_20", float(durations.get("harpoon", 0.0)) >= 20.0, str(durations))
	_check("shark_active_about_20", float(durations.get("shark", 0.0)) >= 19.5, str(durations))
	_check("dive_active_about_20", float(durations.get("dive", 0.0)) >= 19.5, str(durations))
	_check("coral_active_about_20", float(durations.get("coral", 0.0)) >= 19.5, str(durations))
	_check("coral_score_counts", coral_scored, "score=%s" % game.score)
	_check("coral_hold_used", hold_seen)
	_check("event_presentation_ready", presented.size() == 4, str(presented))
	_check("event_coins_collected", int(game._run_coins) > coins_before and int(session.coins) > wallet_before, "run=%s wallet=%s" % [game._run_coins, session.coins])
	_check("fallback_ghost_attached", not game.ghosts.is_empty() and int(fallback.layout_version) == 6, "death_tick=%s seen=%s" % [fallback.death_tick, str(ghost_alive_in)])
	game._save_ghost_run()
	var saved = _saved_layout6(int(challenge["course_seed"]), str(challenge["challenge_id"]))
	_check("layout6_ghost_saved", saved != null and int(saved.layout_version) == 6 and int(saved.course_version) == GhostRun.COURSE_VERSION_EVENTS and not saved.hold_spans.is_empty() and not saved.flap_ticks.is_empty(), "saved=%s holds=%s flaps=%s" % [saved != null, saved.hold_spans.size() if saved else -1, saved.flap_ticks.size() if saved else -1])
	print("[daily-events] before death alive=%s" % (game.player.alive if game.player else false))
	await _death_reward(game, session)
	game.queue_free()
	await process_frame
	if saved != null:
		await _replay_saved_ghost(session, challenge, saved)


func _death_reward(game: Node, session: Node) -> void:
	if game.player == null:
		_check("daily_event_death_reward", false, "no player")
		return
	if game.player == null or not game.player.alive:
		_check("daily_event_death_opens_reward", false, "player already dead")
		return
	game.finished = false
	var wallet := int(session.coins)
	var expect := maxi(int(game._run_coins), 1)
	game.player.kill()
	var guard := 0
	while guard < 40 and (game._coin_reward == null or not game._coin_reward.is_open()):
		guard += 1
		await process_frame
	var reward = game._coin_reward
	var opened: bool = reward != null and reward.is_open()
	_check("daily_event_death_opens_reward", opened)
	if not opened:
		return
	reward.set_process(false)
	var hold := 0
	while reward.is_open() and not reward.awaiting_continue() and hold < 900:
		reward.advance(1.0 / 60.0)
		hold += 1
	_check("daily_reward_holds_total", reward.awaiting_continue() and int(reward.displayed()) >= expect, "shown=%s expect=%s" % [reward.displayed(), expect])
	var crowned: bool = (int(reward._bonus) >= 10 and int(reward._kind) == 2) or (int(reward._bonus) == 5 and int(reward._kind) == 1) or int(reward._bonus) <= 0
	_check("death_crown_matches_bonus", crowned, "kind=%s bonus=%s" % [reward._kind, reward._bonus])
	reward.skip()
	var offer_wait := 0
	while offer_wait < 30 and reward.is_open():
		reward.advance(1.0 / 60.0)
		offer_wait += 1
	if reward.is_open():
		reward.skip()
	await process_frame
	_check("daily_death_offers_double", bool(game._coin_offer_open), "offer=%s open=%s" % [game._coin_offer_open, reward.is_open()])
	_check("daily_death_keeps_wallet_path", int(session.coins) >= wallet)
	reward.reset()
	reward.open_reward(2, 10, 12, Callable())
	_check("gold_crown_celebration", int(reward._kind) == 2 and int(reward._bonus) == 10, "kind=%s bonus=%s" % [reward._kind, reward._bonus])
	reward.reset()
	reward.open_reward(2, 5, 7, Callable())
	_check("silver_crown_celebration", int(reward._kind) == 1 and int(reward._bonus) == 5, "kind=%s bonus=%s" % [reward._kind, reward._bonus])


func _practice_stays_local(session: Node) -> void:
	var before := int(session.coins)
	var attempts_before := int(session.daily_attempt_used)
	var lives_before := int(session.editor_daily_test_lives)
	session.practice_daily = true
	session.match_mode = "daily"
	session.commit_match_challenge(_daily_challenge())
	var game = await _boot()
	_check("practice_daily_leaves_events_off", game._events == null)
	game._run_coins = 4
	game.player.kill()
	var until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until and int(game._run_coins) != 0:
		await process_frame
	_check("practice_daily_awards_no_coins", int(session.coins) == before and int(game._run_coins) == 0, "wallet=%s run=%s" % [session.coins, game._run_coins])
	_check("practice_daily_keeps_attempts", int(session.daily_attempt_used) == attempts_before and int(session.editor_daily_test_lives) == lives_before, "used=%s lives=%s" % [session.daily_attempt_used, session.editor_daily_test_lives])
	game.queue_free()
	await process_frame
	session.practice_daily = false


func _daily_challenge() -> Dictionary:
	var made := DailyChallenge.make(DAY, true, 0)
	made["challenge_id"] = DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 6)
	made["dive_layout_version"] = 6
	made["attempt_id"] = "local-daily-events"
	return made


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
	game._bind_rewarded_ads()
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
	game.set_physics_process(false)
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
		_steer_coral(game)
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
	var center: Vector2 = CoralCourse.sample_at(field._course, field._distance)
	return center.x


func _steer_coral(game) -> void:
	game._pointer_down = game.player.position.y > _coral_target(game) + 6.0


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
	if clock >= _fly_aim:
		if SharkPattern._threatened(clock, attacks):
			_fly_target = SharkPattern._aim(game.player.position.y, clock, attacks, lanes)
		_fly_aim = clock + 0.08
	if game.player.position.y > _fly_target + 5.0 or (game.player.position.y > _fly_target - 2.0 and game.player.velocity.y > 40.0):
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


func _pipe_gap(game) -> float:
	var current = _current_pipe(game)
	var next_gap := _next_gap_y(game, current)
	if current != null:
		var low: float = current.gap_y - current.gap_h * 0.5 + 44.0
		var high: float = current.gap_y + current.gap_h * 0.5 - 44.0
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


func _kind_for_state(state: int) -> String:
	match state:
		GameplayEvents.State.HARPOON_PENDING, GameplayEvents.State.HARPOON_WARNING, GameplayEvents.State.HARPOON_ACTIVE, GameplayEvents.State.HARPOON_CLEANUP:
			return "harpoon"
		GameplayEvents.State.DIVE_PENDING, GameplayEvents.State.DIVE_TRANSITION_IN, GameplayEvents.State.DEEP_DIVE, GameplayEvents.State.DIVE_TRANSITION_OUT, GameplayEvents.State.RESUME_SWIMMING:
			return "dive"
		GameplayEvents.State.SHARK_PENDING, GameplayEvents.State.SHARK_INTRO, GameplayEvents.State.SHARK_ACTIVE, GameplayEvents.State.SHARK_CLEANUP:
			return "shark"
		GameplayEvents.State.CORAL_PENDING, GameplayEvents.State.CORAL_INTRO, GameplayEvents.State.CORAL_ACTIVE, GameplayEvents.State.CORAL_EXIT:
			return "coral"
	return ""


func _nearest_new_pipe(game) -> float:
	var best := 100000.0
	for pair in game.pipes:
		var screen_x: float = pair.position.x - game.scroll
		if screen_x > RR.PLAYER_X - 40.0:
			best = minf(best, screen_x)
	return best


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
			_flap_calls += 1
		return
	if y < target - 18.0:
		return
	if guard_lips and current != null and _near_lower_lip(current, y, vy) and _flap_clears_lips(game, y):
		game._try_player_flap()
		_flap_calls += 1
		return
	if guard_lips and not _flap_clears_lips(game, y):
		return
	var apex := y
	if vy < 0.0:
		apex = y - (vy * vy) / (2.0 * RR.GRAVITY)
	else:
		apex = y - (RR.FLAP * RR.FLAP) / (2.0 * RR.GRAVITY)
	if apex < target - 16.0:
		return
	# A slot jump from the bottom gap to the top gap needs a steady climb.
	var climb := y > target + 36.0 and vy > -420.0 and (rush or not guard_lips)
	var drop := guard_lips and y > target - 2.0 and vy > 160.0
	if (y > target + 6.0 and (vy > -10.0 or climb)) or drop:
		var before: float = game.player.velocity.y
		game._try_player_flap()
		_flap_calls += 1
		if is_equal_approx(game.player.velocity.y, before):
			_flap_blocked += 1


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


func _note_presentation(game, kind: String, presented: Dictionary) -> void:
	if presented.has(kind):
		return
	if kind == "harpoon" and game._harpoons.size() > 0:
		presented[kind] = true
	elif kind == "dive" and game._dive_field != null and game._dive_rings != null:
		presented[kind] = true
	elif kind == "shark" and game._shark_field != null:
		presented[kind] = true
	elif kind == "coral" and game._coral_field != null:
		presented[kind] = true


func _saved_layout6(seed: int, challenge_id: String):
	var bank = load("res://scripts/ghost_bank.gd").new()
	for run in bank.get_runs(seed):
		if str(run.challenge_id) == challenge_id and int(run.layout_version) == 6:
			return run
	return null


func _replay_saved_ghost(session: Node, challenge: Dictionary, saved) -> void:
	session.practice_daily = false
	session.match_mode = "daily"
	session.commit_match_challenge(challenge)
	var game = await _boot()
	game._attach_ghosts([saved])
	if game.ghosts.is_empty():
		_check("saved_ghost_replays_events", false, "ghost rejected")
		game.queue_free()
		await process_frame
		return
	game.ghosts[0].visible = true
	game.ghosts[0].started = true
	var seen := {}
	var guard := 0
	var coral_alive := false
	game.set_physics_process(true)
	while guard < 60 * 280 and seen.size() < 4:
		guard += 1
		if game.player == null or not game.player.alive or game.ghosts[0] == null or not game.ghosts[0].alive:
			var run = game.ghosts[0].ghost_run if game.ghosts[0] else null
			print("[daily-events] replay stop tick=%d match=%d player=%s ghost=%s y=%.1f ghost_y=%.1f hold=%s spans=%s state=%s score=%d" % [guard, game.match_tick, game.player.alive if game.player else false, game.ghosts[0].alive if game.ghosts[0] else false, game.player.position.y if game.player else -1.0, game.ghosts[0].position.y if game.ghosts[0] else -1.0, run.hold_at(game.match_tick) if run else false, str(run.hold_spans) if run else "", game._events.state if game._events else "none", game.score])
			break
		_drive(game)
		await physics_frame
		var kind := _kind_for_state(int(game._events.state))
		if kind != "":
			seen[kind] = game.ghosts[0].alive
			if kind == "coral" and game.ghosts[0].alive:
				coral_alive = true
		elif seen.size() == 4 and game._events.state == GameplayEvents.State.NORMAL:
			break
	_check("saved_ghost_replays_events", seen.size() == 4 and not seen.values().has(false) and coral_alive, "seen=%s coral=%s ghost_alive=%s player_alive=%s ticks=%d" % [str(seen), coral_alive, game.ghosts[0].alive, game.player.alive, guard])
	game.queue_free()
	await process_frame


func _snapshot(session: Node) -> Dictionary:
	return {
		"mode": str(session.match_mode),
		"seed": int(session.course_seed),
		"practice": bool(session.practice_daily),
		"coins": int(session.coins),
		"attempts": int(session.daily_attempt_used),
		"challenge": session.active_challenge.duplicate(true),
	}


func _restore(session: Node, saved: Dictionary) -> void:
	session.match_mode = str(saved["mode"])
	session.course_seed = int(saved["seed"])
	session.practice_daily = bool(saved["practice"])
	session.coins = int(saved["coins"])
	session.daily_attempt_used = int(saved["attempts"])
	session.active_challenge = saved["challenge"]
	EventLab.disarm()


func _check_physics() -> void:
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_unchanged", project.contains("common/physics_ticks_per_second=60") and project.contains("common/physics_interpolation=true"))


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[daily-events] PASS %s" % name)
		return
	_failed += 1
	print("[daily-events] FAIL %s %s" % [name, detail])
