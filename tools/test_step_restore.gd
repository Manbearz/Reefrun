extends SceneTree

const DT := 1.0 / 60.0

# Drives the real catch-up methods through launch, ads, focus, pause, and a
# dive/spear swim. The cap returns to 8 only after one single-step frame.
# Godot --headless --path . --script res://tools/test_step_restore.gd


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := 0
	failed += _check("launch_floor", _launch())
	failed += _check("gameplay_stays_open", _steady())
	failed += _check("background_discards_before_restore", _background(false))
	failed += _check("focus_return_discards_before_restore", _background(true))
	failed += _check("reward_dismiss_restores", _reward(false))
	failed += _check("reward_failure_restores", _reward(true))
	failed += _check("manual_pause_keeps_cap", _manual_pause())
	failed += _check("specials_keep_speed", _specials())
	var probe_src := FileAccess.get_file_as_string("res://scripts/swim_speed_probe.gd")
	var log_src := FileAccess.get_file_as_string("res://scripts/swim_speed_log.gd")
	failed += _check("log_is_memory_only", probe_src.find("FileAccess") < 0 and log_src.find("FileAccess") < 0 and log_src.find("clipboard_set") >= 0)
	failed += _check("log_text_is_copyable", _log_panel())
	print("[step-restore] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _game():
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	var fish = load("res://scenes/game/fish.gd").new()
	fish.alive = true
	fish.started = true
	fish.is_player = true
	game.add_child(fish)
	game.player = fish
	game.started = true
	game.finished = false
	game.paused = false
	root.get_node("GameSession").practice_daily = true
	return game


func _launch() -> bool:
	Engine.max_physics_steps_per_frame = 1
	var game = _game()
	game._adopt_step_budget()
	var ok := Engine.max_physics_steps_per_frame == 8 and int(game._physics_step_cap) == 8 and int(game._step_hold) == 0
	_free(game)
	return ok


func _steady() -> bool:
	var game = _game()
	game._adopt_step_budget()
	var ok := true
	for _i in 6:
		game._note_step_hold_frame()
		game._service_step_budget()
		if Engine.max_physics_steps_per_frame != 8:
			ok = false
	_free(game)
	return ok


func _background(second_cycle: bool) -> bool:
	var game = _game()
	game._adopt_step_budget()
	var scroll_before := float(game.scroll)
	if second_cycle:
		game._on_app_inactive()
		game._on_app_active()
		_release_hold(game)
	game._on_app_inactive()
	if not bool(game.paused) or Engine.max_physics_steps_per_frame != 1:
		_free(game)
		return false
	game._note_step_hold_frame()
	game._service_step_budget()
	if Engine.max_physics_steps_per_frame != 1 or float(game.scroll) != scroll_before:
		_free(game)
		return false
	game._on_app_active()
	if not bool(game.paused) or Engine.max_physics_steps_per_frame != 1:
		_free(game)
		return false
	game._set_paused(false)
	# Process runs before the next physics step and must not open the cap yet.
	game._service_step_budget()
	var held: bool = Engine.max_physics_steps_per_frame == 1 and int(game._step_hold) >= 1
	game._note_step_hold_frame()
	var discarded: bool = Engine.max_physics_steps_per_frame == 1 and int(game._step_hold) == 0
	game._service_step_budget()
	var restored: bool = Engine.max_physics_steps_per_frame == 8 and float(game.scroll) == scroll_before
	_free(game)
	return held and discarded and restored


func _reward(as_failure: bool) -> bool:
	var game = _game()
	game._adopt_step_budget()
	var ads = root.get_node("RewardedAds")
	var provider = ads._provider
	if provider == null or not provider.has_method("is_show_active"):
		_free(game)
		return false
	provider.show_active = true
	game._on_app_inactive()
	if bool(game.paused) or Engine.max_physics_steps_per_frame != 1:
		provider.show_active = false
		_free(game)
		return false
	game._note_step_hold_frame()
	game._service_step_budget()
	provider.show_active = false
	if as_failure:
		game._on_rewarded_ad_failed("no fill", 0)
	else:
		game._on_rewarded_ad_closed(0)
	game._on_app_active()
	game._service_step_budget()
	var waiting: bool = Engine.max_physics_steps_per_frame == 1
	game._note_step_hold_frame()
	game._service_step_budget()
	var restored: bool = waiting and Engine.max_physics_steps_per_frame == 8 and not bool(game.paused)
	provider.show_active = false
	_free(game)
	return restored


func _manual_pause() -> bool:
	var game = _game()
	game._adopt_step_budget()
	game._set_paused(true)
	game._set_paused(false)
	var ok := Engine.max_physics_steps_per_frame == 8 and int(game._step_hold) == 0 and not bool(game.paused)
	_free(game)
	return ok


func _specials() -> bool:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved_practice: bool = session.practice_daily
	var saved_seed: int = session.course_seed
	session.match_mode = session.MODE_UNLIMITED
	session.practice_daily = false
	# Unlimited runs the four-event cycle. This loop has no rendered frames for
	# the coral or shark builds, so pick a course that opens with harpoon and dive.
	var seed := 1
	while not (EventRotation.order(seed, 2).has("harpoon") and EventRotation.order(seed, 2).has("dive")):
		seed += 1
	session.course_seed = seed
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	game.set_process(false)
	game.set_physics_process(false)
	root.add_child(game)
	game.course = Node2D.new()
	game.course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.course_draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game._setup_harpoons()
	game._prewarm_pipes()
	Engine.max_physics_steps_per_frame = 1
	game._adopt_step_budget()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.alive = true
	game.player.started = true
	if game.player.died.is_connected(Callable(game, "_on_player_died")):
		game.player.died.disconnect(Callable(game, "_on_player_died"))
	var events = game._events
	var saw_harpoon := false
	var saw_dive := false
	var cycles := 0
	var last_state := -1
	var swim_ticks := 0
	var scroll_gain := 0.0
	var cap_ok := Engine.max_physics_steps_per_frame == 8
	var steps := 0
	while steps < 20000 and int(game.score) < 48:
		steps += 1
		game.player.alive = true
		game.finished = false
		game._note_step_hold_frame()
		game._service_step_budget()
		if Engine.max_physics_steps_per_frame < 8:
			cap_ok = false
		var diving: bool = events != null and events.blocks_swim()
		if int(game._harpoon_beat) >= 2 and not diving:
			game.player.position.y = RR.harpoon_lane_center(int(game._safe_lane))
		if int(game._harpoon_beat) >= 2:
			for spear in game._harpoons:
				spear.tick(DT)
			if int(game._harpoon_beat) == 2:
				game._warn_t -= DT
		if events != null:
			var state := int(events.state)
			if state != last_state:
				if state == GameplayEvents.State.HARPOON_CLEANUP or state == GameplayEvents.State.HARPOON_ACTIVE:
					saw_harpoon = true
				if state == GameplayEvents.State.DEEP_DIVE:
					saw_dive = true
				if last_state == GameplayEvents.State.HARPOON_CLEANUP or last_state == GameplayEvents.State.RESUME_SWIMMING:
					if state == GameplayEvents.State.NORMAL:
						cycles += 1
				last_state = state
			game._step_coral_prepare()
			events.set_coral_ready(game._coral_prepare_ready())
			events.set_corridor_clear(game._corridor_clear())
			game._step_shark_prepare()
			events.tick(DT)
			if game._harpoon_live():
				game._tick_harpoons(DT)
			game._sync_events()
			game._tick_special_fields(DT)
			diving = events.blocks_swim()
		if not diving:
			var before := float(game.scroll)
			game.scroll += RR.PIPE_SPEED * DT
			scroll_gain += float(game.scroll) - before
			swim_ticks += 1
			if game.player:
				game.player.position.y = game._upcoming_gap()
		if game._can_spawn_pipes():
			game._spawn_pipes()
		game._cull_pipes()
		if diving:
			game._update_dive_actor(DT)
		if events != null:
			game._tick_dive_rings(DT)
		if not diving and game._scoring_open():
			game.player.alive = true
			game._score_pipes()
		if events == null:
			break
	var expected := float(swim_ticks) * RR.PIPE_SPEED * DT
	var speed_ok := absf(scroll_gain - expected) < 0.01 and swim_ticks > 0
	var done: bool = saw_harpoon and saw_dive and cycles >= 2 and cap_ok and speed_ok and int(game.score) >= 36
	if not done:
		print("[step-restore] specials score=%d harpoon=%s dive=%s cycles=%d cap=%s speed=%s ticks=%d state=%d spawn=%d pipes=%d" % [
			int(game.score), saw_harpoon, saw_dive, cycles, cap_ok, speed_ok, swim_ticks,
			-1 if events == null else int(events.state), int(game.spawn_index), game.pipes.size(),
		])
	_free(game)
	session.match_mode = saved_mode
	session.practice_daily = saved_practice
	session.course_seed = saved_seed
	return done


func _log_panel() -> bool:
	var probe = load("res://scripts/swim_speed_probe.gd").new()
	probe.begin("after_dive", 0)
	var tick := 0
	for _pipe in 8:
		for _step in 90:
			tick += 1
			probe.note_tick(DT, RR.PIPE_SPEED * DT, 12.0, 1.0, 8, 0.001, tick * 16667)
		probe.note_pipe()
	var text := str(load("res://scripts/swim_speed_probe.gd").summary_text())
	var host := Node.new()
	root.add_child(host)
	load("res://scripts/swim_speed_log.gd").present(host)
	var layer := host.get_node_or_null("SwimSpeedLog")
	var box := layer.find_child("SpeedText", true, false) if layer != null else null
	var copy := layer.find_child("CopySpeed", true, false) if layer != null else null
	var shown := "" if box == null else str(box.text)
	var ok := text.find("after_dive") >= 0 and text.find("healthy") >= 0 and box != null and copy != null and shown.find("after_dive") >= 0
	if not ok:
		print("[step-restore] log text=%s box=%s" % [text.substr(0, 180), shown.substr(0, 80)])
	if layer:
		layer.queue_free()
	host.queue_free()
	return ok


func _release_hold(game) -> void:
	game._set_paused(false)
	game._note_step_hold_frame()
	game._service_step_budget()


func _free(game) -> void:
	paused = false
	if is_instance_valid(game):
		game.free()


func _check(name: String, ok: bool) -> int:
	print("[step-restore] %s %s" % ["ok" if ok else "FAIL", name])
	return 0 if ok else 1
