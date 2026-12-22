extends SceneTree

# Short check for the shark pass swoosh. Not a full event survey.
# Godot --headless --path . -s res://tools/test_shark_pass.gd

var _failed := 0


class PassFish extends Node2D:
	var is_player := true
	var alive := true


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var sfx = root.get_node("Sfx")
	var stream := sfx._streams.get("shark_pass") as AudioStream
	var length := 0.0 if stream == null else stream.get_length()
	_check("pass_clip_is_short", stream != null and length >= 0.3 and length <= 0.5, "len %.3f" % length)
	_check("old_movement_clips_stay_silent", _old_clips_silent(sfx))

	var field: SharkField = load("res://scripts/events/shark_field.gd").new()
	root.add_child(field)
	field.setup()
	var pattern := SharkPattern.make(4242, 3, 1)
	var fish := PassFish.new()
	# Keep the fish off the shark rows so a hit cannot stop the event early.
	fish.position = Vector2(RR.PLAYER_X, -4000.0)
	root.add_child(fish)
	sfx.stop_event_sounds()
	var pass0: int = sfx.shark_pass_plays
	var warn0: int = sfx.shark_warn_plays
	var gulp0: int = sfx.shark_gulp_plays
	var rush0: int = sfx.shark_rush_plays
	var swoosh0: int = sfx.shark_swoosh_plays
	field.begin(pattern)
	var dt := 1.0 / 60.0
	var guard := 0
	var crossed := 0
	var waves := 0
	var stacked := false
	var early := false
	var prev_x: Dictionary = {}
	while not field.finished() and guard < 60 * 30:
		guard += 1
		var before: int = sfx.shark_pass_plays
		field.tick(dt, [fish])
		var now_cross := 0
		for i in field._sharks.size():
			var shark = field._sharks[i]
			var was := float(prev_x.get(i, SharkPattern.SPAWN_X))
			var x: float = shark.position.x if shark.visible else was
			if shark.visible and was > RR.PLAYER_X and x <= RR.PLAYER_X:
				now_cross += 1
				crossed += 1
			if shark.visible:
				prev_x[i] = shark.position.x
			elif was > RR.PLAYER_X:
				prev_x[i] = SharkPattern.SPAWN_X
		var gained: int = sfx.shark_pass_plays - before
		if now_cross > 0:
			waves += 1
			if gained != 1:
				stacked = true
		elif gained != 0:
			early = true
		if now_cross > 1 and gained != 1:
			stacked = true
		await process_frame
	var passes: int = sfx.shark_pass_plays - pass0
	_check("pass_plays_once_per_crossing_wave", crossed > 0 and waves > 0 and passes == waves and not stacked, "crossed %d waves %d passes %d stacked %s" % [crossed, waves, passes, stacked])
	_check("no_pass_on_spawn_or_despawn", not early, "passes %d" % passes)
	_check("warning_still_plays", sfx.shark_warn_plays > warn0, "warn %d" % (sfx.shark_warn_plays - warn0))
	_check("rush_and_old_swoosh_stay_quiet", sfx.shark_rush_plays == rush0 and sfx.shark_swoosh_plays == swoosh0)
	_check("gulp_counter_untouched_by_pass", sfx.shark_gulp_plays == gulp0)

	sfx.stop_event_sounds()
	var bus := AudioServer.get_bus_index("Master")
	var was_muted := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	var muted_before: int = sfx.shark_pass_plays
	sfx.play_shark_pass()
	_check("muted_pass_stays_quiet", sfx.shark_pass_plays == muted_before)
	AudioServer.set_bus_mute(bus, was_muted)
	sfx.play_shark_pass()
	_check("pass_respects_unmute", sfx.shark_pass_plays == muted_before + 1 and _pass_volume(sfx) == -16.0)
	var again: int = sfx.shark_pass_plays
	sfx.play_shark_pass()
	_check("overlapping_pass_does_not_stack", sfx.shark_pass_plays == again and sfx._shark_pass_voices() == 1)
	await process_frame
	sfx.play_shark_pass()
	_check("later_pass_restarts_one_voice", sfx.shark_pass_plays == again + 1 and sfx._shark_pass_voices() == 1)
	sfx.play_shark_warn()
	sfx.play_shark_gulp()
	_check("warn_and_gulp_still_play", sfx.shark_warn_plays > warn0 and sfx.shark_gulp_plays == gulp0 + 1)
	sfx.stop_event_sounds()
	field.queue_free()
	fish.queue_free()
	await _check_gameplay()
	print("[shark_pass] failed=%d" % _failed)
	print("[shark_pass] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _pass_volume(sfx) -> float:
	var stream := sfx._streams.get("shark_pass") as AudioStream
	for voice in sfx._event_players:
		if voice.playing and voice.stream == stream:
			return voice.volume_db
	return 0.0


func _check_gameplay() -> void:
	var EventLab = load("res://scripts/events/event_lab.gd")
	EventLab.engage("shark", 2, 4242)
	var session := root.get_node("GameSession")
	session.match_mode = "unlimited"
	session.course_seed = 4242
	session.practice_daily = false
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game._setup_harpoons()
	game._setup_deep_dive()
	game._prewarm_pipes()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.alive = true
	game.player.started = true
	var died := Callable(game, "_on_player_died")
	if game.player.died.is_connected(died):
		game.player.died.disconnect(died)
	game._events.lab_begin("shark")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	var sfx = root.get_node("Sfx")
	sfx.stop_event_sounds()
	var pass0: int = sfx.shark_pass_plays
	var warn0: int = sfx.shark_warn_plays
	var rush0: int = sfx.shark_rush_plays
	var swoosh0: int = sfx.shark_swoosh_plays
	var dt := 1.0 / 60.0
	var guard := 0
	var saw_active := false
	var saw_pass := false
	var early := false
	var prev_x: Dictionary = {}
	while guard < 60 * 12:
		guard += 1
		game.player.started = true
		game.finished = false
		var hold_y := 400.0
		if game._shark_field != null and not game._shark_field._pattern.is_empty():
			hold_y = float(game._shark_field._pattern.get("start_y", hold_y))
		game.player.position.y = hold_y
		game.player.velocity.y = 0.0
		game._physics_process(dt)
		var crossed := false
		if game._shark_field != null and game._events.state == GameplayEvents.State.SHARK_ACTIVE:
			saw_active = true
			for i in game._shark_field._sharks.size():
				var shark = game._shark_field._sharks[i]
				var was := float(prev_x.get(i, SharkPattern.SPAWN_X))
				var x: float = shark.position.x if shark.visible else was
				if shark.visible and was > game.player.position.x and x <= game.player.position.x:
					crossed = true
				if shark.visible:
					prev_x[i] = shark.position.x
				elif was > game.player.position.x:
					prev_x[i] = SharkPattern.SPAWN_X
		var gained: int = sfx.shark_pass_plays - pass0
		if crossed:
			saw_pass = gained > 0
			break
		if gained > 0:
			early = true
			break
		await process_frame
	_check("gameplay_pass_waits_for_the_fish", saw_active and saw_pass and not early, "active %s pass %s early %s warn %d" % [saw_active, saw_pass, early, sfx.shark_warn_plays - warn0])
	_check("gameplay_keeps_warning_and_old_clips_quiet", sfx.shark_warn_plays > warn0 and sfx.shark_rush_plays == rush0 and sfx.shark_swoosh_plays == swoosh0)
	sfx.stop_event_sounds()
	game.queue_free()
	EventLab.disarm()
	await process_frame


func _old_clips_silent(sfx) -> bool:
	var rush0: int = sfx.shark_rush_plays
	var swoosh0: int = sfx.shark_swoosh_plays
	sfx.play_shark_rush()
	sfx.play_shark_swoosh()
	return sfx.shark_rush_plays == rush0 and sfx.shark_swoosh_plays == swoosh0


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[shark_pass] PASS %s" % name)
	else:
		_failed += 1
		print("[shark_pass] FAIL %s %s" % [name, detail])
