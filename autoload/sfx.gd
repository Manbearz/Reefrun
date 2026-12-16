extends Node

const POOL_SIZE := 8
const DIVE_VOICES := 3
# Slide clips stay under the coin, harpoon, and death cues.
const SLIDE_VOLUME := -20.0
const RUSH_VOLUME := -16.0
# Menu bed stays at the level the track already used. Gameplay is this
# fraction of that linear loudness, so 0.12 is barely there and easy to retune.
const MENU_MUSIC_DB := -16.0
const GAMEPLAY_MUSIC_SCALE := 0.12
const MUSIC_FADE_SEC := 0.75

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
var _dive_players: Array[AudioStreamPlayer2D] = []
var _music: AudioStreamPlayer
var _music_suspended := false
var _music_gameplay := false
var _music_from_db := MENU_MUSIC_DB
var _music_to_db := MENU_MUSIC_DB
var _music_fade_t := 1.0
var bypass_swim := false
var _slide_lock_until := 0.0
var _slide_distance := 0.0
var _slide_direction := 0.0
var _descend_at := -1.0
var _ascend_at := -1.0
var dive_slide_plays := 0
var lane_swim_plays := 0
var last_fish_plays := 0
var new_best_plays := 0
var haptic_nudges := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_streams["swim"] = load("res://assets/sfx/swim.mp3")
	_streams["grappling"] = load("res://assets/sfx/grappling.mp3")
	_streams["checkpoint"] = load("res://assets/sfx/checkpoint.wav")
	_streams["coin"] = load("res://assets/sfx/coin.wav")
	_streams["splat"] = load("res://assets/sfx/splat.wav")
	_streams["death"] = load("res://assets/sfx/death.wav")
	_streams["whoosh"] = load("res://assets/sfx/whoosh.wav")
	# Original synthesized clips. Short muffled noise with a soft pitch drift.
	_streams["dive_slide_short"] = load("res://assets/sfx/dive_slide_short.wav")
	_streams["dive_slide_mid"] = load("res://assets/sfx/dive_slide_mid.wav")
	_streams["dive_slide_long"] = load("res://assets/sfx/dive_slide_long.wav")
	_streams["dive_descend"] = load("res://assets/sfx/dive_descend.wav")
	_streams["dive_ascend"] = load("res://assets/sfx/dive_ascend.wav")
	# Built once at boot. Last fish is a short major arpeggio; the personal
	# best is a higher, shorter sparkle.
	_streams["last_fish"] = _make_chime([523.25, 659.25, 783.99], 0.16, 0.15)
	_streams["new_best"] = _make_chime([1174.66, 1567.98, 1975.53, 2349.32], 0.07, 0.55)
	bypass_swim = _detect_bypass_swim()
	for i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	for i in DIVE_VOICES:
		var voice := AudioStreamPlayer2D.new()
		voice.process_mode = Node.PROCESS_MODE_PAUSABLE
		voice.attenuation = 0.0
		voice.panning_strength = 0.55
		voice.max_distance = 4096.0
		voice.bus = "Master"
		add_child(voice)
		_dive_players.append(voice)
	_start_music()
	prewarm()


func _process(delta: float) -> void:
	_sync_music_scene()
	_advance_music_fade(delta)
	_ensure_music_playing()


func play_last_fish() -> void:
	if not _effects_open():
		return
	play("last_fish", -8.0)
	last_fish_plays += 1
	_nudge_haptic()


func play_new_best() -> void:
	if not _effects_open():
		return
	play("new_best", -8.0)
	new_best_plays += 1


func _nudge_haptic() -> void:
	if not _effects_open() or not OS.has_feature("mobile"):
		return
	Input.vibrate_handheld(14)
	haptic_nudges += 1


func _make_chime(freqs: Array, note_sec: float, sparkle: float) -> AudioStreamWAV:
	var rate := 22050
	var note_n := maxi(1, int(round(float(rate) * note_sec)))
	var total := note_n * freqs.size()
	var pcm := PackedByteArray()
	pcm.resize(total * 2)
	var cursor := 0
	for step in freqs.size():
		var freq := float(freqs[step])
		for s in note_n:
			var t := float(s) / float(rate)
			var env := exp(-3.2 * t / maxf(note_sec, 0.01))
			var attack := clampf(float(s) / 36.0, 0.0, 1.0)
			var wave := sin(TAU * freq * t) + sparkle * sin(TAU * freq * 2.02 * t)
			var sample := clampf(wave * env * attack * 0.22, -1.0, 1.0)
			pcm.encode_s16(cursor, int(sample * 32767.0))
			cursor += 2
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = pcm
	return stream


func play_death(volume_db: float = -10.0) -> void:
	play("splat", volume_db)
	var splat := _streams.get("splat") as AudioStream
	var wait := 0.33
	if splat:
		wait = maxf(0.08, splat.get_length() - 0.05)
	get_tree().create_timer(wait).timeout.connect(func(): play("death", volume_db))


func play(id: String, volume_db: float = 0.0) -> void:
	if id == "swim" and bypass_swim:
		return
	var stream := _streams.get(id) as AudioStream
	if stream == null or _players.is_empty():
		return
	var player := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	if player.playing:
		player.stop()
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = 1.0
	player.play()


# The same swim clip as a normal flap: volume 0, pitch 1, one voice.
# A second accepted lane change restarts that voice instead of stacking.
func play_lane_swim() -> void:
	if bypass_swim or not _effects_open():
		return
	var stream := _streams.get("swim") as AudioStream
	if stream == null or _players.is_empty():
		return
	var voice: AudioStreamPlayer = null
	for player in _players:
		if player.stream == stream and player.playing:
			voice = player
			break
	if voice == null:
		voice = _players[_next_player]
		_next_player = (_next_player + 1) % _players.size()
	if voice.playing:
		voice.stop()
	for player in _players:
		if player != voice and player.stream == stream and player.playing:
			player.stop()
	voice.process_mode = Node.PROCESS_MODE_PAUSABLE
	voice.stream = stream
	voice.volume_db = 0.0
	voice.pitch_scale = 1.0
	voice.play()
	lane_swim_plays += 1


# direction < 0 slides left. distance is the pixels the fish will actually travel.
# A tap that does not change the destination never reaches this with a real distance.
func play_dive_slide(direction: float, distance: float) -> void:
	if not _effects_open() or _dive_players.is_empty():
		return
	if absf(direction) < 0.01 or distance < 4.0:
		return
	var now := Time.get_ticks_msec() * 0.001
	var voice := _dive_players[0]
	var longer := distance > _slide_distance + 12.0
	var flipped := absf(_slide_direction) > 0.01 and signf(direction) != signf(_slide_direction)
	if now < _slide_lock_until and not longer and not flipped:
		return
	var id := "dive_slide_short"
	if distance >= 160.0:
		id = "dive_slide_long"
	elif distance >= 80.0:
		id = "dive_slide_mid"
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return
	_slide_lock_until = now + 0.09
	_slide_distance = distance
	_slide_direction = direction
	dive_slide_plays += 1
	_start_voice(voice, stream, SLIDE_VOLUME + randf_range(-1.5, 1.5), randf_range(0.92, 1.08), signf(direction) * 48.0)


func play_dive_descend() -> void:
	_play_rush("dive_descend", false)


func play_dive_ascend() -> void:
	_play_rush("dive_ascend", true)


func stop_dive() -> void:
	for voice in _dive_players:
		voice.stop()
	_slide_lock_until = 0.0
	_slide_distance = 0.0
	_slide_direction = 0.0


func stop(id: String) -> void:
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return
	for player in _players:
		if player.playing and player.stream == stream:
			player.stop()


func prewarm() -> void:
	for id in ["swim", "checkpoint", "coin", "grappling", "whoosh", "last_fish", "new_best"]:
		play(id, -80.0)
	if _dive_players.is_empty():
		return
	var voice := _dive_players[0]
	for id in ["dive_slide_short", "dive_slide_mid", "dive_slide_long", "dive_descend", "dive_ascend"]:
		var stream := _streams.get(id) as AudioStream
		if stream == null:
			continue
		voice.stream = stream
		voice.volume_db = -80.0
		voice.pitch_scale = 1.0
		voice.play()
		voice.stop()


func _play_rush(id: String, rising: bool) -> void:
	if not _effects_open() or _dive_players.size() < 3:
		return
	var now := Time.get_ticks_msec() * 0.001
	if rising:
		if now - _ascend_at < 0.25:
			return
		_ascend_at = now
	else:
		if now - _descend_at < 0.25:
			return
		_descend_at = now
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return
	var voice := _dive_players[2 if rising else 1]
	_start_voice(voice, stream, RUSH_VOLUME + randf_range(-1.0, 0.5), randf_range(0.97, 1.03), 0.0)


func _start_voice(voice: AudioStreamPlayer2D, stream: AudioStream, volume_db: float, pitch: float, pan_x: float) -> void:
	if voice.playing:
		voice.stop()
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.position = Vector2(pan_x, 0.0)
	voice.play()


func _effects_open() -> bool:
	var bus := AudioServer.get_bus_index("Master")
	return bus < 0 or not AudioServer.is_bus_mute(bus)


func _detect_bypass_swim() -> bool:
	if OS.get_cmdline_user_args().has("--bypass-swim"):
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js := Engine.get_singleton("JavaScriptBridge")
		var flag: Variant = js.eval("new URLSearchParams(location.search).get('bypass_swim')")
		if str(flag) == "1":
			return true
	return false


func set_suspended(suspended: bool) -> void:
	_music_suspended = suspended
	if _music != null:
		_music.stream_paused = suspended
		if not suspended and not _music.playing:
			_music.play()
	for voice in _dive_players:
		voice.stream_paused = suspended
		if suspended and voice.playing:
			voice.stop()
	if suspended:
		stop("swim")


func _start_music() -> void:
	if _music != null and is_instance_valid(_music):
		return
	var loaded := load("res://assets/sfx/ambient.wav") as AudioStreamWAV
	if loaded == null:
		return
	# The QOA import stores loop_end as 0, so the 18-second bed plays once
	# during boot and then stays stopped. Give this copy a real loop region.
	var stream := loaded.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = maxi(1, int(round(stream.mix_rate * stream.get_length())))
	_music = AudioStreamPlayer.new()
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	_music.bus = "Master"
	_music.stream = stream
	_music.volume_db = MENU_MUSIC_DB
	_music_from_db = MENU_MUSIC_DB
	_music_to_db = MENU_MUSIC_DB
	_music_fade_t = 1.0
	add_child(_music)
	_music.play()


func _ensure_music_playing() -> void:
	if _music == null or _music_suspended or _music.stream_paused or _music.playing:
		return
	_music.play()


func _gameplay_music_db() -> float:
	return MENU_MUSIC_DB + linear_to_db(GAMEPLAY_MUSIC_SCALE)


func _sync_music_scene() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	_note_music_scene(str(tree.current_scene.scene_file_path))


# An empty path is the gap between scenes. Hold the current bed so a restart
# does not fade up and back down, and does not start a second player.
func _note_music_scene(path: String) -> void:
	if path.is_empty() or _music == null:
		return
	var gameplay := path.ends_with("scenes/game/game.tscn")
	if gameplay == _music_gameplay:
		return
	_music_gameplay = gameplay
	_begin_music_fade(_gameplay_music_db() if gameplay else MENU_MUSIC_DB)


func _begin_music_fade(target_db: float) -> void:
	if _music == null:
		return
	if _music_fade_t >= 1.0 and is_equal_approx(_music.volume_db, target_db):
		_music_to_db = target_db
		return
	_music_from_db = _music.volume_db
	_music_to_db = target_db
	_music_fade_t = 0.0


func _advance_music_fade(delta: float) -> void:
	if _music == null or _music_fade_t >= 1.0:
		return
	var span := maxf(MUSIC_FADE_SEC, 0.01)
	_music_fade_t = minf(1.0, _music_fade_t + maxf(delta, 0.0) / span)
	var shaped := _music_fade_t * _music_fade_t * (3.0 - 2.0 * _music_fade_t)
	var mixed := lerpf(db_to_linear(_music_from_db), db_to_linear(_music_to_db), shaped)
	_music.volume_db = linear_to_db(maxf(mixed, 0.0000001))
