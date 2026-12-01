extends SceneTree


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := root.get_node("GameSession")
	var attempts := int(session.daily_attempt_used)
	var challenge := str(session.daily_attempt_challenge)
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	root.add_child(game)
	game.started = true
	game.finished = false
	game.paused = false
	var fish = load("res://scenes/game/fish.gd").new()
	fish.alive = true
	fish.started = true
	fish.is_player = true
	game.add_child(fish)
	game.player = fish
	game._on_app_inactive()
	var paused_ok: bool = bool(game.paused) and paused
	var attempts_ok := int(session.daily_attempt_used) == attempts and str(session.daily_attempt_challenge) == challenge
	game._on_app_active()
	var stays: bool = bool(game.paused)
	paused = false
	game.paused = false
	game._suppress_flap_frames = 2
	game._try_player_flap()
	var swallowed: bool = not is_equal_approx(fish.velocity.y, -RR.FLAP)
	game._suppress_flap_frames = 0
	game._try_player_flap()
	var flaps: bool = is_equal_approx(fish.velocity.y, -RR.FLAP)
	var sfx := root.get_node_or_null("Sfx")
	var music_ok := true
	if sfx and sfx.has_method("set_suspended"):
		sfx.set_suspended(true)
		music_ok = bool(sfx._music == null or sfx._music.stream_paused)
		sfx.set_suspended(false)
		music_ok = music_ok and (sfx._music == null or not sfx._music.stream_paused)
	Engine.max_physics_steps_per_frame = 8
	var ok := paused_ok and attempts_ok and stays and swallowed and flaps and music_ok
	print("[focus] paused=%s stays=%s attempts=%s swallowed=%s flaps=%s music=%s" % [paused_ok, stays, attempts_ok, swallowed, flaps, music_ok])
	game.free()
	quit(0 if ok else 1)
