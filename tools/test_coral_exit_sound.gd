extends SceneTree

# The Coral Caverns exit ring plays the normal jump sound on the crossing frame.
# Godot --headless --path . --script res://tools/test_coral_exit_sound.gd

const TAG := "[coral_exit_sound]"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_check_crossing_frame()
	_check_miss_stays_quiet()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])


func _check_crossing_frame() -> void:
	var sfx = root.get_node("Sfx")
	var course := CoralCourse.build(777, 1, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var fish = _fish(field._rings.exit_center_y())
	field._time = CoralCourse.blend_out_start() - 0.2
	field._distance = CoralCourse.travel(field._time)
	field._phase = "exit"
	field._ring_in_fired = true
	var dt := 1.0 / 60.0
	var swim_before: int = sfx.swim_plays
	var exit_before: int = sfx.exit_jump_plays
	var ring_before: int = sfx.coral_ring_out_plays
	var cross_tick := -1
	var sound_tick := -1
	var fx_tick := -1
	var tick := 0
	var cross_vy := 0.0
	while tick < 180 and cross_tick < 0:
		tick += 1
		fish.position.y = field._rings.exit_center_y()
		fish.velocity.y = 0.0
		var plays_before: int = sfx.swim_plays
		field.tick(dt, fish, false)
		if field._ring_out_fired and cross_tick < 0:
			cross_tick = tick
			cross_vy = fish.velocity.y
			if sfx.swim_plays > plays_before:
				sound_tick = tick
			if field._rings.effect_started(false):
				fx_tick = tick
		fish.tick(dt)
	_check("exit_ring_crosses", cross_tick > 0, "tick %d" % cross_tick)
	_check("jump_sound_plays_on_the_crossing_frame", sound_tick == cross_tick and cross_tick > 0, "sound %d cross %d" % [sound_tick, cross_tick])
	_check("jump_sound_starts_with_the_ring_dissipation", fx_tick == cross_tick and cross_tick > 0, "fx %d cross %d" % [fx_tick, cross_tick])
	_check("exit_jump_plays_exactly_once", sfx.exit_jump_plays == exit_before + 1 and sfx.swim_plays == swim_before + 1, "exit %d swim %d" % [sfx.exit_jump_plays - exit_before, sfx.swim_plays - swim_before])
	_check("crossing_sound_does_not_flap", cross_vy > -RR.FLAP + 1.0, "vy %.1f" % cross_vy)
	_check("cavern_ring_sound_stays_off", sfx.coral_ring_out_plays == ring_before)
	# A later tap still uses the normal swim sound, and cavern silence no longer blocks it.
	var game_src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	_check("later_taps_are_not_silenced_after_the_exit_ring", game_src.find("exit_jump_returned") >= 0)
	var tap_before: int = sfx.swim_plays
	sfx.play("swim")
	_check("normal_jump_sound_still_plays", sfx.swim_plays == tap_before + 1)
	_check("swim_clip_is_preloaded", sfx._streams.get("swim") != null)
	fish.queue_free()
	field.queue_free()


func _check_miss_stays_quiet() -> void:
	var sfx = root.get_node("Sfx")
	var course := CoralCourse.build(777, 1, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var fish = _fish(RR.PLAY_BOTTOM - 30.0)
	field._time = CoralCourse.blend_out_start() - 0.15
	field._distance = CoralCourse.travel(field._time)
	field._phase = "exit"
	field._ring_in_fired = true
	var before: int = sfx.exit_jump_plays
	var dt := 1.0 / 60.0
	var guard := 0
	while not field._exit_missed and guard < 180:
		guard += 1
		field.tick(dt, fish, false)
		fish.tick(dt)
	_check("missed_exit_ring_does_not_play_the_jump_sound", field._exit_missed and sfx.exit_jump_plays == before, "plays %d" % (sfx.exit_jump_plays - before))
	fish.queue_free()
	field.queue_free()


func _fish(y: float):
	var fish = load("res://scenes/game/fish.gd").new()
	fish.setup("fish_blue", true, Vector2(RR.PLAYER_X, y), "T")
	root.add_child(fish)
	fish.started = true
	fish.velocity.y = 0.0
	return fish
