extends SceneTree

# Short Deep Dive audio and gameplay check.
# Godot --headless --path . -s res://tools/test_dive_audio.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var sfx = root.get_node("Sfx")
	var streams: Dictionary = sfx.get("_streams")
	_check("recorded_dive_beds_loaded", _longer(streams, "dive_rush", 2.0) and _longer(streams, "dive_ocean", 4.0))
	_check("recorded_dive_cues_loaded", _longer(streams, "dive_descend", 1.0) and _longer(streams, "dive_ascend", 0.9) and _longer(streams, "dive_near", 0.2) and _longer(streams, "dive_rock", 0.2) and _longer(streams, "dive_bubble_1", 0.2))
	_check("coin_and_ring_sounds_kept", streams.get("coin") != null and streams.get("coral_ring_in") != null and streams.get("coral_ring_out") != null)
	_check("gameplay_music_still_running", sfx.get("_music") != null and sfx._music.playing)

	var game = await _boot(4242)
	var dt := 1.0 / 60.0
	var guard := 0
	var heard_bed := false
	var heard_bubble := false
	var heard_near := false
	var rush_db := 0.0
	var ocean_db := 0.0
	var beds_balanced := false
	var bubble_kept := false
	var bubble_pitched := false
	var music_kept := true
	var saw_dive := false
	var saw_exit := false
	var stopped_after := false
	var bubble_volume := -30.0 + linear_to_db(1.15)
	var dive_bubbles := 0
	var early_bubble := false
	var late_bubble := false
	var max_bubble_voices := 0
	var last_bubble_plays := 0
	var last_bubble_at := -1.0
	var bubble_gaps: Array[float] = []
	var bubble_pitches: Array[float] = []
	var dive_clock := 0.0
	var dive_wall := 0.0
	var dive_wall_mark := -1.0
	while guard < 60 * 40:
		guard += 1
		_drive(game)
		game._physics_process(dt)
		await process_frame
		if sfx._music == null or not sfx._music.playing:
			music_kept = false
		if sfx.dive_bed_playing():
			heard_bed = true
			if sfx._dive_rush != null and sfx._dive_ocean != null and absf(sfx._dive_rush.volume_db - (-44.5)) < 0.2 and absf(sfx._dive_ocean.volume_db - (-44.0)) < 0.2:
				rush_db = sfx._dive_rush.volume_db
				ocean_db = sfx._dive_ocean.volume_db
				beds_balanced = true
		var state: int = game._events.state
		if state == GameplayEvents.State.DEEP_DIVE:
			saw_dive = true
			dive_clock += dt
			var wall_now := Time.get_ticks_msec() * 0.001
			if dive_wall_mark < 0.0:
				dive_wall_mark = wall_now
			dive_wall = wall_now - dive_wall_mark
		var bubble_voices := 0
		for voice in sfx._event_players:
			if voice.playing and voice.stream != null and str(voice.stream.resource_path).contains("dive_bubble"):
				bubble_voices += 1
				bubble_kept = absf(voice.volume_db - bubble_volume) < 0.05
				if absf(voice.pitch_scale - 1.0) > 0.005:
					bubble_pitched = true
				if not bubble_pitches.has(voice.pitch_scale):
					bubble_pitches.append(voice.pitch_scale)
		max_bubble_voices = maxi(max_bubble_voices, bubble_voices)
		if int(sfx.dive_bubble_plays) > 0:
			heard_bubble = true
		if int(sfx.dive_bubble_plays) > last_bubble_plays:
			var now := Time.get_ticks_msec() * 0.001
			if last_bubble_at >= 0.0:
				bubble_gaps.append(now - last_bubble_at)
			last_bubble_at = now
			last_bubble_plays = int(sfx.dive_bubble_plays)
			if state == GameplayEvents.State.DEEP_DIVE:
				dive_bubbles += 1
				if dive_clock <= 8.0:
					early_bubble = true
				if dive_clock >= 12.0:
					late_bubble = true
		if int(sfx.dive_near_plays) > 0:
			heard_near = true
		if state == GameplayEvents.State.DIVE_TRANSITION_OUT:
			saw_exit = true
		if saw_exit and state == GameplayEvents.State.NORMAL:
			stopped_after = not sfx.dive_bed_playing()
			break
	_check("dive_gameplay_still_runs", saw_dive and saw_exit and game.player.alive, "state %d dive %s exit %s" % [game._events.state, saw_dive, saw_exit])
	_check("descent_bed_plays_under_music", heard_bed and music_kept)
	_check("rush_cut_70_and_ambience_cut_50", beds_balanced, "rush %.2f ocean %.2f" % [rush_db, ocean_db])
	_check("gameplay_music_level_unchanged", absf(float(sfx.MENU_MUSIC_DB) - (-16.0)) < 0.01 and absf(float(sfx.GAMEPLAY_MUSIC_SCALE) - 0.12) < 0.001)
	_check("bubble_volume_up_15", bubble_kept, "bubble %s target %.2f" % [bubble_kept, bubble_volume])
	var gap_mean := 0.0
	var gap_spread := 0.0
	if bubble_gaps.size() > 0:
		var gap_min := bubble_gaps[0]
		var gap_max := bubble_gaps[0]
		for gap in bubble_gaps:
			gap_mean += gap
			gap_min = minf(gap_min, gap)
			gap_max = maxf(gap_max, gap)
		gap_mean /= float(bubble_gaps.size())
		gap_spread = gap_max - gap_min
	# This harness steps the dive faster than real time, while bubble cues follow
	# real audio time. The doubled rate is the gap, and the count follows the
	# wall-clock length of the dive.
	var rate_ok := gap_mean >= 1.05 and gap_mean <= 2.3 and dive_bubbles >= maxi(3, int(dive_wall / 2.4))
	_check("bubble_rate_doubled", rate_ok, "dives %d mean %.2f wall %.2f" % [dive_bubbles, gap_mean, dive_wall])
	_check("bubble_intervals_randomized", bubble_gaps.size() >= 4 and gap_spread >= 0.12, "gaps %d spread %.2f" % [bubble_gaps.size(), gap_spread])
	_check("bubbles_cover_the_dive", early_bubble and late_bubble, "early %s late %s clock %.2f" % [early_bubble, late_bubble, dive_clock])
	_check("bubble_pitch_varies", bubble_pitched and bubble_pitches.size() >= 2, "pitches %d" % bubble_pitches.size())
	_check("bubbles_do_not_overlap", max_bubble_voices <= 1, "voices %d" % max_bubble_voices)
	await create_timer(0.3).timeout
	sfx.play_dive_descend()
	var descend = sfx._dive_players[1] if sfx._dive_players.size() > 1 else null
	var entrance_db: float = descend.volume_db if descend != null and descend.playing else 0.0
	sfx.play_dive_ascend()
	var ascend = sfx._dive_players[2] if sfx._dive_players.size() > 2 else null
	var exit_db: float = ascend.volume_db if ascend != null and ascend.playing else 0.0
	sfx.stop_dive()
	_check("entrance_and_exit_rushes_cut_70", entrance_db <= -31.5 and entrance_db >= -34.0 and exit_db <= -31.5 and exit_db >= -34.0, "in %.2f out %.2f" % [entrance_db, exit_db])
	_check("bubbles_play_during_the_dive", heard_bubble, "plays %d" % int(sfx.dive_bubble_plays))
	_check("close_rock_swoosh_can_play", heard_near, "plays %d" % int(sfx.dive_near_plays))
	_check("dive_sounds_stop_after_exit", stopped_after)

	var before_near: int = sfx.dive_near_plays
	var bus := AudioServer.get_bus_index("Master")
	var was := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	sfx.play_dive_near()
	sfx.play_dive_rock()
	var muted: bool = int(sfx.dive_near_plays) == before_near and not sfx._dive_rock.playing
	AudioServer.set_bus_mute(bus, was)
	_check("sfx_mute_keeps_dive_cues_quiet", muted)

	sfx.play_dive_rock()
	var rock_on: bool = sfx._dive_rock != null and sfx._dive_rock.playing
	var rock_db: float = sfx._dive_rock.volume_db if rock_on else 0.0
	sfx.stop_dive()
	_check("rock_impact_survives_the_dive_stop", rock_on and sfx._dive_rock.playing and not sfx.dive_bed_playing() and absf(rock_db - (-16.0)) < 0.05, "rock %.2f" % rock_db)
	_check("other_dive_levels_unchanged", absf(float(sfx.DIVE_RUSH_DB) - (-44.5)) < 0.01 and absf(float(sfx.DIVE_OCEAN_DB) - (-44.0)) < 0.01 and absf(float(sfx.RUSH_VOLUME) - (-32.5)) < 0.01)
	game.queue_free()
	EventLab.disarm()
	await process_frame
	print("[dive_audio] failed=%d" % _failed)
	print("[dive_audio] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _longer(streams: Dictionary, id: String, seconds: float) -> bool:
	var stream := streams.get(id) as AudioStream
	return stream != null and stream.get_length() >= seconds


func _boot(seed: int):
	EventLab.engage("dive", 0, seed)
	var session := root.get_node("GameSession")
	session.match_mode = "unlimited"
	session.course_seed = seed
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
	game._events.lab_begin("dive")
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	return game


func _drive(game) -> void:
	if game.player == null:
		return
	game.player.alive = true
	game.player.started = true
	game.finished = false
	game._death_tumble = false
	if game._events != null and game._events.state == GameplayEvents.State.DEEP_DIVE and game._dive_field != null:
		var center: float = game._dive_field.next_gap_center()
		if center > 0.0:
			game._motion.x = center
			game.player.position.x = center
	elif game.player.position.y > 520.0:
		game.player.velocity.y = -RR.FLAP


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[dive_audio] PASS %s" % name)
	else:
		_failed += 1
		print("[dive_audio] FAIL %s %s" % [name, detail])
