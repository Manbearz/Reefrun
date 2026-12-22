extends SceneTree

# Coral Caverns swimming and cave sounds stay off. Music, coins, death,
# and the Deep Dive ring sounds are left alone.
# Godot --headless --path . --script res://tools/test_coral_audio.gd

const TAG := "[coral_audio]"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var sfx = root.get_node("Sfx")
	var field_src := FileAccess.get_file_as_string("res://scripts/events/coral_field.gd")
	_check("cave_has_no_sound_triggers", field_src.find("play_coral_") < 0 and field_src.find("set_coral_ambience\", true") < 0)
	var before := _counts(sfx)
	sfx.play_coral_enter()
	sfx.play_coral_hit()
	sfx.play_coral_clear()
	sfx.set_coral_thrust(true)
	sfx.set_coral_ambience(true)
	_check("cave_cues_do_not_play", _counts(sfx) == before and not sfx._coral_thrust.playing and not sfx._coral_ambience.playing)

	var course := CoralCourse.build(4242, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var fish = load("res://scenes/game/fish.gd").new()
	fish.setup("fish_blue", true, Vector2(RR.PLAYER_X, 360.0), "T")
	root.add_child(fish)
	fish.started = true
	var dt := 1.0 / 60.0
	field._time = CoralCourse.blend_in_start() - 0.05
	field._distance = CoralCourse.travel(field._time)
	for _i in 20:
		field.tick(dt, fish, true)
		fish.tick(dt)
	field._time = CoralCourse.blend_out_start() - 0.02
	field._distance = CoralCourse.travel(field._time)
	field._phase = "exit"
	field._ring_in_fired = true
	fish.position.y = field._rings.exit_center_y()
	for _j in 30:
		field.tick(dt, fish, false)
		fish.tick(dt)
	_check("cave_run_starts_no_cave_sounds", _counts(sfx) == before, str(_counts(sfx)))
	_check("no_cave_loop_during_the_run", not sfx._coral_thrust.playing and not sfx._coral_ambience.playing)
	_check("rings_still_cross_without_a_sound", field._ring_in_fired and field._ring_out_fired and sfx.coral_ring_in_plays == int(before["in"]) and sfx.coral_ring_out_plays == int(before["out"]))
	_check("gameplay_music_still_running", sfx._music != null and sfx._music.playing)

	var coin = (sfx.get("_streams") as Dictionary).get("coin")
	sfx.play("coin", -8.0)
	_check("coin_sound_still_plays", _voice_playing(sfx, coin))
	var death_before := _voice_playing(sfx, (sfx.get("_streams") as Dictionary).get("death"))
	sfx.play_death(-10.0)
	_check("death_sound_still_available", sfx.has_method("play_death") and not death_before)
	var dive_before: int = sfx.coral_ring_in_plays
	sfx.play_coral_ring_in()
	_check("deep_dive_ring_sound_still_plays", sfx.coral_ring_in_plays == dive_before + 1)
	_check("reward_sounds_still_loaded", (sfx.get("_streams") as Dictionary).get("silver_reward") != null and (sfx.get("_streams") as Dictionary).get("gold_reward") != null)

	fish.queue_free()
	field.queue_free()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _counts(sfx: Node) -> Dictionary:
	return {
		"enter": sfx.coral_enter_plays,
		"hit": sfx.coral_hit_plays,
		"clear": sfx.coral_clear_plays,
		"in": sfx.coral_ring_in_plays,
		"out": sfx.coral_ring_out_plays,
	}


func _voice_playing(sfx: Node, stream: AudioStream) -> bool:
	if stream == null:
		return false
	for player in sfx._players:
		if player.playing and player.stream == stream:
			return true
	return false


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])
