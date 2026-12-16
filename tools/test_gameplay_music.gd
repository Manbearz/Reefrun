extends SceneTree

const GAME_PATH := "res://scenes/game/game.tscn"
const MENU_PATH := "res://scenes/menu/main_menu.tscn"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := 0
	var sfx = root.get_node("Sfx")
	sfx.set_process(false)
	var music = sfx._music
	var stream = music.stream
	var wav := music.stream as AudioStreamWAV
	failed += _check("menu_bed", music != null and music.playing and is_equal_approx(music.volume_db, -16.0) and music.process_mode == Node.PROCESS_MODE_ALWAYS)
	failed += _check("loops", wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end > wav.loop_begin and wav.get_length() > 10.0)
	var imported := load("res://assets/sfx/ambient.wav") as AudioStreamWAV
	var region := 0
	if wav != null:
		region = int(round(wav.mix_rate * wav.get_length()))
	var import_end := -1
	var runtime_end := -1
	if imported != null:
		import_end = imported.loop_end
	if wav != null:
		runtime_end = wav.loop_end
	var import_ignored: bool = imported != null and imported.loop_end <= 0
	var runtime_region: bool = wav != null and abs(wav.loop_end - region) <= 1 and wav.loop_begin == 0
	failed += _check("import_loop_repaired", import_ignored and runtime_region, "import_end=%s runtime_end=%s samples=%s" % [import_end, runtime_end, region])
	var master := AudioServer.get_bus_index("Master")
	var music_bus: String = str(music.bus)
	if music_bus == "":
		music_bus = "Master"
	failed += _check("music_bus", AudioServer.bus_count == 1 and AudioServer.get_bus_name(0) == "Master" and AudioServer.get_bus_index(music_bus) == master and not AudioServer.is_bus_mute(master))
	failed += _check("one_player", _music_players(sfx, stream) == 1)
	sfx._start_music()
	failed += _check("second_start_ignored", sfx._music == music and _music_players(sfx, stream) == 1)
	var quiet := -16.0 + linear_to_db(0.12)
	var menu_lin := db_to_linear(-16.0)
	music.seek(1.25)
	sfx._note_music_scene(GAME_PATH)
	var started: float = music.get_playback_position()
	sfx._advance_music_fade(0.0)
	failed += _check("fade_holds_position", sfx._music == music and music.stream == stream and music.get_playback_position() + 0.05 >= started)
	sfx._advance_music_fade(0.375)
	var mid_ratio := db_to_linear(music.volume_db) / menu_lin
	var mid_expected := lerpf(1.0, 0.12, 0.5)
	failed += _check("half_fade", absf(mid_ratio - mid_expected) < 0.02, "ratio=%.4f" % mid_ratio)
	sfx._advance_music_fade(0.375)
	var game_ratio := db_to_linear(music.volume_db) / menu_lin
	failed += _check("gameplay_level", absf(game_ratio - 0.12) < 0.005 and is_equal_approx(music.volume_db, quiet), "db=%.2f ratio=%.4f" % [music.volume_db, game_ratio])
	failed += _check("still_playing", music.playing and not music.stream_paused and music.get_playback_position() + 0.05 >= started)
	var held: float = music.get_playback_position()
	sfx._note_music_scene("")
	sfx._note_music_scene(GAME_PATH)
	sfx._advance_music_fade(0.75)
	failed += _check("restart_keeps_bed", sfx._music == music and sfx._music_gameplay and sfx._music_fade_t >= 1.0 and absf(db_to_linear(music.volume_db) / menu_lin - 0.12) < 0.005 and music.get_playback_position() + 0.05 >= held)
	sfx.stop("grappling")
	sfx.stop("swim")
	sfx.play("grappling")
	sfx.play_lane_swim()
	var spear = _voice_for(sfx, sfx._streams["grappling"])
	var swim = _voice_for(sfx, sfx._streams["swim"])
	failed += _check("spear_and_swim_levels", spear != null and is_equal_approx(spear.volume_db, 0.0) and swim != null and is_equal_approx(swim.volume_db, 0.0))
	var before_dive: float = music.volume_db
	sfx.play_dive_descend()
	sfx.play_dive_slide(1.0, 120.0)
	sfx.play_dive_ascend()
	failed += _check("dive_and_spear_keep_bed", is_equal_approx(music.volume_db, before_dive) and sfx._music == music and music.playing and _music_players(sfx, stream) == 1)
	for _i in 3:
		sfx._note_music_scene(MENU_PATH)
		sfx._advance_music_fade(0.75)
		sfx._note_music_scene(GAME_PATH)
		sfx._advance_music_fade(0.75)
	failed += _check("repeated_runs", sfx._music == music and music.stream == stream and absf(db_to_linear(music.volume_db) / menu_lin - 0.12) < 0.005 and _music_players(sfx, stream) == 1)
	sfx._note_music_scene(MENU_PATH)
	sfx._advance_music_fade(0.75)
	failed += _check("menu_restored", not sfx._music_gameplay and is_equal_approx(music.volume_db, -16.0) and music.playing and not music.stream_paused)
	var bus := AudioServer.get_bus_index("Master")
	var was_muted := AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, true)
	var swims_before := int(sfx.lane_swim_plays)
	sfx.play_lane_swim()
	sfx._note_music_scene(GAME_PATH)
	sfx._advance_music_fade(0.75)
	var muted_ok: bool = int(sfx.lane_swim_plays) == swims_before and AudioServer.is_bus_mute(bus) and sfx._music == music and absf(db_to_linear(music.volume_db) / menu_lin - 0.12) < 0.005
	AudioServer.set_bus_mute(bus, was_muted)
	failed += _check("mute_bus", muted_ok and not AudioServer.is_bus_mute(bus))
	music.seek(2.0)
	var ad_pos: float = music.get_playback_position()
	sfx.set_suspended(true)
	failed += _check("ad_and_background_suspend", sfx._music_suspended and music.stream_paused and sfx._music == music)
	sfx._advance_music_fade(0.75)
	sfx.set_suspended(false)
	failed += _check("resume_same_player", not sfx._music_suspended and not music.stream_paused and sfx._music == music and music.playing and music.get_playback_position() + 0.05 >= ad_pos and absf(db_to_linear(music.volume_db) / menu_lin - 0.12) < 0.005)
	paused = true
	var pause_ok: bool = music.playing and not music.stream_paused and music.process_mode == Node.PROCESS_MODE_ALWAYS
	paused = false
	failed += _check("pause_keeps_music", pause_ok and not paused)
	var game_src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var sfx_src := FileAccess.get_file_as_string("res://autoload/sfx.gd")
	var inactive := game_src.find("func _on_app_inactive")
	var active := game_src.find("func _on_app_active")
	failed += _check("background_hook", inactive >= 0 and game_src.find("set_suspended(true)", inactive) > inactive and game_src.find("not _reward_showing()", inactive) > inactive and game_src.find("set_suspended(false)", active) > active)
	failed += _check("no_gameplay_load", sfx_src.count("res://assets/sfx/ambient.wav") == 1 and sfx_src.find("max_physics_steps") < 0 and sfx_src.find("time_scale") < 0)
	var project := FileAccess.get_file_as_string("res://project.godot")
	failed += _check("physics_unchanged", project.contains("common/physics_ticks_per_second=60") and project.contains("common/physics_interpolation=true"))
	sfx.set_process(true)
	sfx._note_music_scene(MENU_PATH)
	sfx._advance_music_fade(0.75)
	var clock := Time.get_ticks_msec()
	sfx._note_music_scene(GAME_PATH)
	while sfx._music_fade_t < 1.0 and Time.get_ticks_msec() - clock < 2000:
		await process_frame
	var elapsed := float(Time.get_ticks_msec() - clock) / 1000.0
	failed += _check("live_fade", elapsed >= 0.55 and elapsed <= 1.2 and absf(db_to_linear(music.volume_db) / menu_lin - 0.12) < 0.02, "elapsed=%.3f" % elapsed)
	music.stop()
	sfx._ensure_music_playing()
	failed += _check("restarts_one_player", music.playing and not music.stream_paused and sfx._music == music and _music_players(sfx, music.stream) == 1)
	print("[gameplay-music] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> int:
	if ok:
		return 0
	if detail == "":
		push_error("[gameplay-music] %s" % name)
	else:
		push_error("[gameplay-music] %s %s" % [name, detail])
	return 1


func _music_players(sfx: Node, stream: AudioStream) -> int:
	var count := 0
	for child in sfx.get_children():
		var player = child as AudioStreamPlayer
		if player != null and player.stream == stream:
			count += 1
	return count


func _voice_for(sfx: Node, stream: AudioStream):
	for player in sfx._players:
		var voice = player as AudioStreamPlayer
		if voice != null and voice.stream == stream and voice.playing:
			return voice
	return null
