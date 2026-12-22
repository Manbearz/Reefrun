extends SceneTree

# Short check for the shark death chomp. Not a full event survey.
# Godot --headless --path . -s res://tools/test_shark_chomp.gd

var _failed := 0


class ChompFish extends Node2D:
	var is_player := true
	var alive := true
	var swim_lock := false
	var kills := 0

	func kill() -> void:
		if not alive:
			return
		alive = false
		kills += 1


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var sfx = root.get_node("Sfx")
	var stream := sfx._streams.get("shark_gulp") as AudioStream
	var length := 0.0 if stream == null else stream.get_length()
	var source := FileAccess.get_file_as_string("res://autoload/sfx.gd")
	_check("chomp_clip_is_short", stream != null and length >= 0.25 and length <= 0.4, "len %.3f" % length)
	_check("recorded_chomp_replaces_synth", source.contains("shark_chomp.mp3") and not source.contains("shark_chomp.wav") and not source.contains("[392.0, 262.0, 196.0]"))
	_check("chomp_is_preloaded", source.contains("shark_gulp") and sfx._streams.get("shark_gulp") != null)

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
	var fish := ChompFish.new()
	fish.position = Vector2(RR.PLAYER_X, 400.0)
	root.add_child(fish)
	sfx.stop_event_sounds()
	var gulp0: int = sfx.shark_gulp_plays
	var warn0: int = sfx.shark_warn_plays
	var pass0: int = sfx.shark_pass_plays
	var rush0: int = sfx.shark_rush_plays
	var swoosh0: int = sfx.shark_swoosh_plays
	field.begin(pattern)
	var hit_tick := -1
	var gulp_tick := -1
	var kill_tick := -1
	var layered := false
	for i in 180:
		field.tick(1.0 / 60.0, [fish])
		if gulp_tick < 0 and sfx.shark_gulp_plays > gulp0:
			gulp_tick = i
			sfx.play_shark_gulp()
			layered = sfx.shark_gulp_plays != gulp0 + 1 or _gulp_voices(sfx) != 1
		if hit_tick < 0 and field._eat_left > 0.0:
			hit_tick = i
		if kill_tick < 0 and fish.kills > 0:
			kill_tick = i
		await process_frame
	_check("chomp_plays_when_shark_catches_fish", gulp_tick >= 0 and hit_tick >= 0 and gulp_tick == hit_tick, "gulp %d hit %d" % [gulp_tick, hit_tick])
	_check("chomp_starts_with_the_eat", gulp_tick >= 0 and kill_tick > gulp_tick, "gulp %d kill %d" % [gulp_tick, kill_tick])
	_check("chomp_plays_once_per_death", sfx.shark_gulp_plays == gulp0 + 1 and fish.kills == 1, "gulps %d kills %d" % [sfx.shark_gulp_plays - gulp0, fish.kills])
	_check("second_chomp_does_not_layer", not layered and gulp_tick >= 0)
	_check("warning_and_pass_still_play", sfx.shark_warn_plays > warn0 and sfx.shark_pass_plays > pass0)
	_check("old_movement_clips_stay_quiet", sfx.shark_rush_plays == rush0 and sfx.shark_swoosh_plays == swoosh0)

	var ghost := Node2D.new()
	ghost.position = Vector2(RR.PLAYER_X, 400.0)
	root.add_child(ghost)
	sfx.stop_event_sounds()
	var ghost_before: int = sfx.shark_gulp_plays
	field.begin(pattern)
	field.tick(1.0, [ghost])
	_check("ghost_hit_skips_chomp", sfx.shark_gulp_plays == ghost_before)

	sfx.stop_event_sounds()
	var bus := AudioServer.get_bus_index("Master")
	var was_muted := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	var muted_before: int = sfx.shark_gulp_plays
	sfx.play_shark_gulp()
	_check("muted_chomp_stays_quiet", sfx.shark_gulp_plays == muted_before and _gulp_voices(sfx) == 0)
	AudioServer.set_bus_mute(bus, was_muted)
	sfx.play_shark_gulp()
	_check("chomp_respects_unmute", sfx.shark_gulp_plays == muted_before + 1 and _gulp_volume(sfx) == -6.0)
	sfx.play_shark_warn()
	sfx.play_shark_pass()
	_check("warn_and_swoosh_still_play", sfx.shark_warn_plays > warn0 and sfx.shark_pass_plays > pass0)
	sfx.stop_event_sounds()
	field.queue_free()
	fish.queue_free()
	ghost.queue_free()
	print("[shark_chomp] failed=%d" % _failed)
	print("[shark_chomp] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _gulp_voices(sfx) -> int:
	var stream := sfx._streams.get("shark_gulp") as AudioStream
	var count := 0
	for voice in sfx._event_players:
		if voice.playing and voice.stream == stream:
			count += 1
	return count


func _gulp_volume(sfx) -> float:
	var stream := sfx._streams.get("shark_gulp") as AudioStream
	for voice in sfx._event_players:
		if voice.playing and voice.stream == stream:
			return voice.volume_db
	return 0.0


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[shark_chomp] PASS %s" % name)
	else:
		_failed += 1
		print("[shark_chomp] FAIL %s %s" % [name, detail])
