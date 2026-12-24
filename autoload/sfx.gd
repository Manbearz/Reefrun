extends Node

const POOL_SIZE := 8
const DIVE_VOICES := 3
# Slide clips stay under the coin, harpoon, and death cues.
const SLIDE_VOLUME := -20.0
# Entrance and exit rushes are the brighter water loops, so they sit 70% quieter.
const RUSH_VOLUME := -32.5
# The continuous rush is the same running-water loop, cut by 70%.
const DIVE_RUSH_DB := -44.5
# The darker ambience is cut by 50%.
const DIVE_OCEAN_DB := -44.0
# Bubbles were -30 dB. 15% louder is that level times 1.15.
const DIVE_BUBBLE_DB := -30.0
const DIVE_BUBBLE_GAIN := 1.15
# Previous waits were 2.3-4.1s, with a 1.6-2.8s first cue. Half of those
# doubles the playback rate across the dive, and the range stays irregular.
const DIVE_BUBBLE_FIRST_MIN := 0.8
const DIVE_BUBBLE_FIRST_MAX := 1.4
const DIVE_BUBBLE_WAIT_MIN := 1.15
const DIVE_BUBBLE_WAIT_MAX := 2.05
const DIVE_FADE_SEC := 0.5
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
var swim_plays := 0
var exit_jump_plays := 0
var last_fish_plays := 0
var new_best_plays := 0
var silver_reward_plays := 0
var gold_reward_plays := 0
var haptic_nudges := 0
var shark_warn_plays := 0
var shark_rush_plays := 0
var shark_swoosh_plays := 0
var shark_pass_plays := 0
var _shark_pass_frame := -1
var shark_gulp_plays := 0
var coral_enter_plays := 0
var coral_hit_plays := 0
var coral_clear_plays := 0
var coral_ring_in_plays := 0
var coral_ring_out_plays := 0
var _event_players: Array[AudioStreamPlayer] = []
var _event_next := 0
var _coral_thrust: AudioStreamPlayer
var _coral_ambience: AudioStreamPlayer
var _dive_rush: AudioStreamPlayer
var _dive_ocean: AudioStreamPlayer
var _dive_rock: AudioStreamPlayer
var _dive_rush_on := false
var _dive_ocean_on := false
var _dive_bubbles_on := false
var _dive_bubble_wait := 0.0
var _dive_near_at := -1.0
var _dive_rock_at := -1.0
var dive_bubble_plays := 0
var dive_near_plays := 0
var dive_rock_plays := 0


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
	_streams["dive_rush"] = load("res://assets/sfx/dive_rush.wav")
	_streams["dive_ocean"] = load("res://assets/sfx/dive_ocean.wav")
	_streams["dive_near"] = load("res://assets/sfx/dive_near.wav")
	_streams["dive_rock"] = load("res://assets/sfx/dive_rock.wav")
	_streams["dive_bubble_1"] = load("res://assets/sfx/dive_bubble_1.wav")
	_streams["dive_bubble_2"] = load("res://assets/sfx/dive_bubble_2.wav")
	_streams["dive_bubble_3"] = load("res://assets/sfx/dive_bubble_3.wav")
	# Built once at boot. Last fish is a short major arpeggio; the personal
	# best is a higher, shorter sparkle. Silver reward is a separate bright
	# metallic figure so the finish chime is not the victory fanfare.
	_streams["last_fish"] = _make_chime([523.25, 659.25, 783.99], 0.16, 0.15)
	_streams["new_best"] = _make_chime([1174.66, 1567.98, 1975.53, 2349.32], 0.07, 0.55)
	# Reward-screen chimes. The in-run last-fish cue stays on last_fish.
	_streams["silver_reward"] = _make_chime([659.25, 987.77, 1318.51, 1567.98], 0.085, 0.7)
	_streams["gold_reward"] = _make_chime([523.25, 659.25, 783.99, 1046.5, 1318.51], 0.09, 0.78)
	_streams["shark_warn"] = _make_chime([660.0, 880.0], 0.07, 0.05)
	_streams["shark_rush"] = _make_noise(0.22, 0.16, 180.0)
	_streams["shark_swoosh"] = _make_swoosh(0.26, 0.18, 480.0, 160.0)
	_streams["shark_pass"] = load("res://assets/sfx/shark_pass.wav")
	# The supplied shark chomp recording. Played as imported, with no added effects.
	_streams["shark_gulp"] = load("res://assets/sfx/shark_chomp.mp3")
	_streams["coral_enter"] = _make_chime([349.23, 440.0, 523.25], 0.12, 0.08)
	_streams["coral_hit"] = _make_noise(0.18, 0.22, 90.0)
	_streams["coral_clear"] = _make_chime([523.25, 659.25, 783.99], 0.09, 0.2)
	_streams["coral_thrust"] = _make_noise(0.4, 0.05, 240.0)
	_streams["coral_bed"] = _make_noise(0.8, 0.03, 110.0)
	# Short underwater passes. The exit sits a little lower, to match its ring.
	_streams["coral_ring_in"] = _make_swoosh(0.28, 0.16, 520.0, 240.0)
	_streams["coral_ring_out"] = _make_swoosh(0.28, 0.16, 400.0, 180.0)
	_streams["coral_ring_splash"] = _make_noise(0.12, 0.1, 640.0)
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
	for i in 8:
		var event_voice := AudioStreamPlayer.new()
		event_voice.bus = "Master"
		add_child(event_voice)
		_event_players.append(event_voice)
	_coral_thrust = _loop_player("coral_thrust", -24.0)
	_coral_ambience = _loop_player("coral_bed", -28.0)
	_dive_rush = _loop_player("dive_rush", -60.0)
	_dive_ocean = _loop_player("dive_ocean", -60.0)
	_dive_rock = AudioStreamPlayer.new()
	_dive_rock.bus = "Master"
	add_child(_dive_rock)
	_start_music()
	prewarm()


func _process(delta: float) -> void:
	_sync_music_scene()
	_advance_music_fade(delta)
	_ensure_music_playing()
	_advance_dive_audio(delta)


func play_last_fish() -> void:
	if not _effects_open():
		return
	play("last_fish", -8.0)
	last_fish_plays += 1
	# The chime stays on this frame. The haptic can wait until the swim has drawn.
	call_deferred("_nudge_haptic")


func play_shark_warn() -> void:
	if not _play_event("shark_warn", -8.0, false):
		return
	shark_warn_plays += 1


func play_shark_rush() -> void:
	# Shark movement has no sound. The old rush clip was a noise burst.
	return


func play_shark_swoosh() -> void:
	# The old pass clip was a noise swoosh. Shark passes use shark_pass instead.
	return


func play_shark_pass() -> void:
	# One water pass. Sharks that cross on the same frame share it.
	# A later pass restarts this one voice so the sounds do not stack.
	var frame := Engine.get_process_frames()
	if frame == _shark_pass_frame:
		return
	_stop_shark_pass()
	if not _play_event("shark_pass", -16.0, false):
		return
	_shark_pass_frame = frame
	shark_pass_plays += 1


func play_shark_gulp() -> void:
	# One chomp per death. A second call while it is sounding does not layer.
	if _shark_gulp_playing():
		return
	if not _play_event("shark_gulp", -6.0, true):
		return
	shark_gulp_plays += 1


func play_coral_enter() -> void:
	return


func play_coral_hit() -> void:
	return


func play_coral_clear() -> void:
	return


func play_coral_ring_in() -> void:
	if not _play_event("coral_ring_in", -11.0, true):
		return
	# The splash clip is noise and reads as static. The crossing keeps the swoosh.
	_nudge_haptic()
	coral_ring_in_plays += 1


func play_coral_ring_out() -> void:
	if not _play_event("coral_ring_out", -11.0, true):
		return
	_nudge_haptic()
	coral_ring_out_plays += 1


func set_coral_thrust(_active: bool) -> void:
	# The hold-to-rise loop is retired. Calls can only stop a leftover voice.
	_set_loop(_coral_thrust, false)


func set_coral_ambience(_active: bool) -> void:
	# Cave ambience is off. A call can only stop a leftover loop.
	_set_loop(_coral_ambience, false)


func stop_event_sounds() -> void:
	for voice in _event_players:
		if voice.playing:
			voice.stop()
	_set_loop(_coral_thrust, false)
	_set_loop(_coral_ambience, false)


func _shark_pass_voices() -> int:
	var stream := _streams.get("shark_pass") as AudioStream
	if stream == null:
		return 0
	var count := 0
	for voice in _event_players:
		if voice.playing and voice.stream == stream:
			count += 1
	return count


func _shark_gulp_playing() -> bool:
	var stream := _streams.get("shark_gulp") as AudioStream
	if stream == null:
		return false
	for voice in _event_players:
		if voice.playing and voice.stream == stream:
			return true
	return false


func _stop_shark_pass() -> void:
	var stream := _streams.get("shark_pass") as AudioStream
	if stream == null:
		return
	for voice in _event_players:
		if voice.playing and voice.stream == stream:
			voice.stop()


func _play_event(id: String, volume_db: float, priority: bool) -> bool:
	if not _effects_open() or _music_suspended or _event_players.is_empty():
		return false
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return false
	var playing := 0
	for voice in _event_players:
		if voice.playing:
			playing += 1
	if playing >= 7 and not priority:
		return false
	var player: AudioStreamPlayer = null
	for _i in _event_players.size():
		var voice := _event_players[_event_next]
		_event_next = (_event_next + 1) % _event_players.size()
		if not voice.playing or priority:
			player = voice
			break
	if player == null:
		return false
	if player.playing:
		player.stop()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = 1.0
	player.play()
	return true


func _set_loop(player: AudioStreamPlayer, active: bool) -> void:
	if player == null:
		return
	if not active or not _effects_open() or _music_suspended:
		if player.playing:
			player.stop()
		return
	if player.playing:
		return
	player.play()


func _loop_player(id: String, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = "Master"
	player.volume_db = volume_db
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	var stream := _streams.get(id) as AudioStreamWAV
	if stream != null:
		var copy := stream.duplicate() as AudioStreamWAV
		copy.loop_mode = AudioStreamWAV.LOOP_FORWARD
		copy.loop_begin = 0
		copy.loop_end = maxi(1, int(copy.data.size() / 2))
		player.stream = copy
	add_child(player)
	return player


# A short pass through water: noise and a tone that falls from one pitch to
# another, with a quick rise and a soft tail.
func _make_swoosh(seconds: float, volume: float, from_hz: float, to_hz: float) -> AudioStreamWAV:
	var rate := 22050
	var count := maxi(1, int(round(float(rate) * seconds)))
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	var state := 7
	var phase := 0.0
	for s in count:
		state = int((state * 1103515245 + 12345) & 0x7fffffff)
		var noise := float(state % 2000) / 1000.0 - 1.0
		var u := float(s) / float(count)
		var hz := lerpf(from_hz, to_hz, u)
		phase += TAU * hz / float(rate)
		var rise := clampf(u / 0.12, 0.0, 1.0)
		var fall := clampf((1.0 - u) / 0.55, 0.0, 1.0)
		var env := rise * fall * fall
		var wave := noise * 0.55 + sin(phase) * 0.45
		var sample := clampf(wave * env * volume, -1.0, 1.0)
		pcm.encode_s16(s * 2, int(sample * 32767.0))
	var built := AudioStreamWAV.new()
	built.format = AudioStreamWAV.FORMAT_16_BITS
	built.mix_rate = rate
	built.stereo = false
	built.loop_mode = AudioStreamWAV.LOOP_DISABLED
	built.data = pcm
	return built


func _make_noise(seconds: float, volume: float, tone: float) -> AudioStreamWAV:
	var rate := 22050
	var count := maxi(1, int(round(float(rate) * seconds)))
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	var state := 1
	for s in count:
		state = int((state * 1103515245 + 12345) & 0x7fffffff)
		var noise := float(state % 2000) / 1000.0 - 1.0
		var t := float(s) / float(rate)
		var edge := clampf(minf(float(s), float(count - 1 - s)) / 80.0, 0.0, 1.0)
		var wave := noise * 0.4 + sin(TAU * tone * t) * 0.6
		var sample := clampf(wave * edge * volume, -1.0, 1.0)
		pcm.encode_s16(s * 2, int(sample * 32767.0))
	var built := AudioStreamWAV.new()
	built.format = AudioStreamWAV.FORMAT_16_BITS
	built.mix_rate = rate
	built.stereo = false
	built.loop_mode = AudioStreamWAV.LOOP_DISABLED
	built.data = pcm
	return built


func play_silver_reward() -> void:
	if not _effects_open():
		return
	play("silver_reward", -7.0)
	silver_reward_plays += 1
	_nudge_haptic()


func play_gold_reward() -> void:
	if not _effects_open():
		return
	play("gold_reward", -6.0)
	gold_reward_plays += 1
	_nudge_haptic()


func nudge_celebration() -> void:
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


func prepare_swim() -> void:
	if _streams.get("swim") == null:
		_streams["swim"] = load("res://assets/sfx/swim.mp3")
	var stream := _streams.get("swim") as AudioStream
	if stream == null or _players.is_empty():
		return
	var player := _players[0]
	if player.playing and player.stream == stream:
		return
	player.stream = stream
	player.volume_db = -80.0
	player.pitch_scale = 1.0
	player.play()
	player.stop()


# The exit-ring cue is the normal jump clip. It ignores cavern silence and
# any flap cooldown, and it does not move the fish.
func play_exit_jump() -> void:
	prepare_swim()
	if bypass_swim:
		return
	play("swim")
	exit_jump_plays += 1


func play(id: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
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
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()
	if id == "swim":
		swim_plays += 1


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
	begin_dive_audio()


func play_dive_ascend() -> void:
	_play_rush("dive_ascend", true)
	end_dive_audio()


func begin_dive_audio() -> void:
	_dive_ocean_on = true
	_dive_rush_on = true
	_dive_bubbles_on = true
	if _dive_bubble_wait <= 0.0:
		_dive_bubble_wait = _next_bubble_wait(true)


func set_dive_rush(active: bool) -> void:
	_dive_rush_on = active
	if not active:
		_dive_bubbles_on = false


func end_dive_audio() -> void:
	_dive_rush_on = false
	_dive_ocean_on = false
	_dive_bubbles_on = false
	_dive_bubble_wait = 0.0


func play_dive_near() -> void:
	var now := Time.get_ticks_msec() * 0.001
	if now - _dive_near_at < 0.42:
		return
	if not _play_event("dive_near", -26.0, false):
		return
	_dive_near_at = now
	dive_near_plays += 1


func play_dive_rock() -> void:
	var now := Time.get_ticks_msec() * 0.001
	if now - _dive_rock_at < 0.3:
		return
	if not _effects_open() or _music_suspended or _dive_rock == null:
		return
	var stream := _streams.get("dive_rock") as AudioStream
	if stream == null:
		return
	_dive_rock.stream = stream
	_dive_rock.volume_db = -16.0
	_dive_rock.pitch_scale = randf_range(0.96, 1.02)
	_dive_rock.play()
	_dive_rock_at = now
	dive_rock_plays += 1


func dive_bed_playing() -> bool:
	return (_dive_rush != null and _dive_rush.playing) or (_dive_ocean != null and _dive_ocean.playing)


func stop_dive() -> void:
	for voice in _dive_players:
		voice.stop()
	_slide_lock_until = 0.0
	_slide_distance = 0.0
	_slide_direction = 0.0
	end_dive_audio()
	_silence_dive_beds()


func stop(id: String) -> void:
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return
	for player in _players:
		if player.playing and player.stream == stream:
			player.stop()


func prewarm() -> void:
	for id in ["swim", "checkpoint", "coin", "grappling", "whoosh", "last_fish", "new_best", "silver_reward", "gold_reward"]:
		play(id, -80.0)
	# The ring passes are event voices, so warm those streams the same quiet way.
	for id in ["coral_ring_in", "coral_ring_out", "shark_warn", "shark_pass", "shark_gulp"]:
		_play_event(id, -80.0, true)
	if _dive_players.is_empty():
		return
	var voice := _dive_players[0]
	for id in ["dive_slide_short", "dive_slide_mid", "dive_slide_long", "dive_descend", "dive_ascend", "dive_near", "dive_rock", "dive_bubble_1", "dive_bubble_2", "dive_bubble_3"]:
		var stream := _streams.get(id) as AudioStream
		if stream == null:
			continue
		voice.stream = stream
		voice.volume_db = -80.0
		voice.pitch_scale = 1.0
		voice.play()
		voice.stop()


func _advance_dive_audio(delta: float) -> void:
	var open := _effects_open() and not _music_suspended
	_fade_dive_bed(_dive_rush, _dive_rush_on and open, DIVE_RUSH_DB, delta)
	_fade_dive_bed(_dive_ocean, _dive_ocean_on and open, DIVE_OCEAN_DB, delta)
	if not _dive_bubbles_on or not open:
		return
	_dive_bubble_wait -= delta
	if _dive_bubble_wait > 0.0:
		return
	# One bubble voice at a time. A second clip waits instead of stacking.
	if _dive_bubble_playing():
		_dive_bubble_wait = 0.04
		return
	if _play_dive_bubble():
		dive_bubble_plays += 1
		_dive_bubble_wait = _next_bubble_wait(false)
	else:
		_dive_bubble_wait = 0.08


func _next_bubble_wait(first: bool) -> float:
	var wait := randf_range(DIVE_BUBBLE_FIRST_MIN, DIVE_BUBBLE_FIRST_MAX) if first else randf_range(DIVE_BUBBLE_WAIT_MIN, DIVE_BUBBLE_WAIT_MAX)
	# A small extra offset keeps the doubled cadence from landing on a beat.
	wait += randf_range(-0.06, 0.06)
	if first:
		return clampf(wait, 0.72, 1.48)
	return clampf(wait, 1.05, 2.15)


func _dive_bubble_playing() -> bool:
	for voice in _event_players:
		if voice.playing and _is_dive_bubble(voice.stream):
			return true
	return false


func _is_dive_bubble(stream: AudioStream) -> bool:
	if stream == null:
		return false
	var path := str(stream.resource_path)
	return path.contains("dive_bubble_")


func _play_dive_bubble() -> bool:
	if not _effects_open() or _music_suspended or _event_players.is_empty():
		return false
	var id := "dive_bubble_%d" % randi_range(1, 3)
	var stream := _streams.get(id) as AudioStream
	if stream == null:
		return false
	var player: AudioStreamPlayer = null
	for _i in _event_players.size():
		var voice := _event_players[_event_next]
		_event_next = (_event_next + 1) % _event_players.size()
		if not voice.playing:
			player = voice
			break
	if player == null:
		return false
	player.stream = stream
	player.volume_db = DIVE_BUBBLE_DB + linear_to_db(DIVE_BUBBLE_GAIN)
	player.pitch_scale = randf_range(0.94, 1.06)
	player.play()
	return true


func _fade_dive_bed(player: AudioStreamPlayer, active: bool, target_db: float, delta: float) -> void:
	if player == null:
		return
	var goal := target_db if active else -60.0
	var step := (absf(target_db + 60.0) / DIVE_FADE_SEC) * maxf(delta, 0.0)
	player.volume_db = move_toward(player.volume_db, goal, step)
	if active:
		if not player.playing:
			player.volume_db = -60.0
			player.play()
	elif player.playing and player.volume_db <= -59.5:
		player.stop()


func _silence_dive_beds() -> void:
	if _dive_rush:
		_dive_rush.stop()
		_dive_rush.volume_db = -60.0
	if _dive_ocean:
		_dive_ocean.stop()
		_dive_ocean.volume_db = -60.0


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
		stop_event_sounds()
		_silence_dive_beds()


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
