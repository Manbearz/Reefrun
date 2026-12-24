extends SceneTree

# Layout 5 to layout 6 Daily cutover checks. Local only. No network.

const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const EventRotationScript := preload("res://scripts/events/event_rotation.gd")

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_parse_and_claim()
	_check_midnight()
	await _check_daily_play()
	print("[layout-cutover] failed=%d" % _failed)
	print("[layout-cutover] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[layout-cutover] ok %s" % name)
	else:
		_failed += 1
		print("[layout-cutover] FAIL %s %s" % [name, detail])


func _row(day: String, layout: int) -> Dictionary:
	var made := DailyChallengeScript.make(day, true, 0)
	return {
		"challenge_id": DailyChallengeScript.layout_challenge_id(day, RR.COURSE_VERSION, RR.PHYSICS_VERSION, layout),
		"challenge_date": day,
		"course_seed": made["course_seed"],
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
	}


func _check_parse_and_claim() -> void:
	var five: Dictionary = DailyChallengeScript.from_server([_row("2026-12-23", 5)])
	var six: Dictionary = DailyChallengeScript.from_server([_row("2026-12-25", 6)])
	_check("layout5_parses", int(five.get("dive_layout_version", 0)) == 5 and DailyChallengeScript.claim_layout_version(five) == 5, str(five))
	_check("layout6_parses", int(six.get("dive_layout_version", 0)) == 6 and DailyChallengeScript.claim_layout_version(six) == 6, str(six))
	_check("claim_follows_published_layout", DailyChallengeScript.claim_layout_version(five) == 5 and DailyChallengeScript.claim_layout_version(six) == 6)
	_check("layout5_claim_is_not_layout6", DailyChallengeScript.claim_layout_version(five) != DailyChallengeScript.claim_layout_version(six))
	_check("unknown_layout_cannot_claim", DailyChallengeScript.claim_layout_version({"challenge_id": "daily:2026-12-23:cv1:pv1"}) == 0)
	_check("dive_course_constant_stays_5", DailyChallengeScript.current_layout_version() == 5)
	var seven: Dictionary = DailyChallengeScript.from_server([_row("2026-12-25", 7)])
	_check("layout7_parses", int(seven.get("dive_layout_version", 0)) == 7 and DailyChallengeScript.claim_layout_version(seven) == 7, str(seven))
	_check("layout6_claim_is_not_layout7", DailyChallengeScript.claim_layout_version(six) != DailyChallengeScript.claim_layout_version(seven))


func _check_midnight() -> void:
	var before := DailyChallengeScript.eastern_midnight_unix(2026, 12, 25) - 1
	var at := DailyChallengeScript.eastern_midnight_unix(2026, 12, 25)
	_check("second_before_cutover_midnight_is_previous_day", DailyChallengeScript.challenge_date_from_unix(before) == "2026-12-24", DailyChallengeScript.challenge_date_from_unix(before))
	_check("cutover_midnight_starts_new_day", DailyChallengeScript.challenge_date_from_unix(at) == "2026-12-25", DailyChallengeScript.challenge_date_from_unix(at))
	_check("december_midnight_is_0500_utc", at == DailyChallengeScript.unix_utc(2026, 12, 25, 5), str(at))


func _check_daily_play() -> void:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved: Dictionary = session.current_challenge().duplicate(true)
	session.practice_daily = false
	session.match_mode = "daily"
	var five := DailyChallengeScript.from_server([_row("2026-12-23", 5)])
	session.commit_match_challenge(five)
	var layout5 = await _boot()
	_check("layout5_daily_keeps_production_schedule", layout5._events != null and int(layout5._events.rotation_layout) == EventRotationScript.LAYOUT_PRODUCTION, str(layout5._events.rotation_layout if layout5._events else "none"))
	_check("layout5_claim_matches_played_board", DailyChallengeScript.claim_layout_version(five) == 5 and int(layout5._events.rotation_layout) < EventRotationScript.LAYOUT_EVENTS)
	_check_production_slots(layout5)
	layout5.queue_free()
	await process_frame
	var six := DailyChallengeScript.from_server([_row("2026-12-25", 6)])
	session.commit_match_challenge(six)
	var layout6 = await _boot()
	_check("layout6_daily_uses_event_cycle", layout6._events != null and int(layout6._events.rotation_layout) == EventRotationScript.LAYOUT_EVENTS, str(layout6._events.rotation_layout if layout6._events else "none"))
	_check("layout6_claim_matches_played_board", DailyChallengeScript.claim_layout_version(six) == 6 and int(layout6._events.rotation_layout) == EventRotationScript.LAYOUT_EVENTS)
	var order := EventRotationScript.order(int(six["course_seed"]), 4, EventRotationScript.LAYOUT_EVENTS)
	_check("layout6_order_is_deterministic", order == EventRotationScript.order(int(six["course_seed"]), 4, EventRotationScript.LAYOUT_EVENTS) and order.size() == 4, str(order))
	_check_event_slots(layout6, order)
	_check("layout6_keeps_build33_openings", _opening_matches(layout6, false), str(layout6.layout[1]["gap_y"] if layout6.layout.size() > 1 else "none"))
	layout6.queue_free()
	await process_frame
	var seven := DailyChallengeScript.from_server([_row("2026-12-25", 7)])
	session.commit_match_challenge(seven)
	var layout7 = await _boot()
	_check("layout7_daily_uses_event_cycle", layout7._events != null and int(layout7._events.rotation_layout) == DailyChallengeScript.WIDE_LAYOUT_VERSION, str(layout7._events.rotation_layout if layout7._events else "none"))
	_check("layout7_claim_matches_played_board", DailyChallengeScript.claim_layout_version(seven) == 7 and int(layout7._events.rotation_layout) == DailyChallengeScript.WIDE_LAYOUT_VERSION)
	_check("layout7_uses_wide_openings", _opening_matches(layout7, true), str(layout7.layout[1]["gap_y"] if layout7.layout.size() > 1 else "none"))
	_check("layout7_keeps_layout6_event_order", EventRotationScript.order(int(seven["course_seed"]), 4, 7) == EventRotationScript.order(int(seven["course_seed"]), 4, 6))
	layout7.queue_free()
	await process_frame
	session.match_mode = saved_mode
	if not saved.is_empty():
		session.commit_match_challenge(saved)


func _kinds(game) -> PackedStringArray:
	var out := PackedStringArray()
	if game._events == null:
		return out
	for entry in game._events.fired_log:
		out.append(str(entry).split(":")[0])
	return out


func _advance(game, pipes: int) -> void:
	game._events.note_pipes_passed(pipes)
	game._events.set_corridor_clear(true)
	game._events.set_coral_ready(true)
	game._events.tick(1.0 / 60.0)
	game._events.debug_force_state(game._events.State.NORMAL)


func _check_production_slots(game) -> void:
	_advance(game, 14)
	_check("layout5_silent_before_pipe_15", _kinds(game).is_empty(), str(_kinds(game)))
	_advance(game, 15)
	_check("layout5_harpoon_on_pipe_15", _kinds(game) == PackedStringArray(["harpoon"]), str(_kinds(game)))
	_advance(game, 30)
	_check("layout5_dive_on_pipe_30", _kinds(game) == PackedStringArray(["harpoon", "dive"]), str(_kinds(game)))


func _check_event_slots(game, order: PackedStringArray) -> void:
	_advance(game, 14)
	_check("layout6_silent_before_pipe_15", _kinds(game).is_empty(), str(_kinds(game)))
	var passed := 0
	for slot in 4:
		passed += 15
		_advance(game, passed)
		_check("layout6_slot_%d" % (slot + 1), _kinds(game).size() == slot + 1 and _kinds(game)[slot] == order[slot], str(_kinds(game)))


func _opening_matches(game, wide: bool) -> bool:
	var CourseBuilderScript = load("res://scripts/course_builder.gd")
	var placement: int = CourseBuilderScript.PLACEMENT_WIDE if wide else CourseBuilderScript.PLACEMENT_LEGACY
	var expect: Array = CourseBuilderScript.generate(int(game._active_course_seed()), RR.PIPE_COUNT, 0, placement)["layout"]
	return game.layout.size() == expect.size() and is_equal_approx(float(game.layout[1]["gap_y"]), float(expect[1]["gap_y"]))


func _boot():
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.world = load("res://scenes/game/world.gd").new()
	game.add_child(game.world)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game.call("_build_layout")
	game.call("_spawn_player")
	return game
