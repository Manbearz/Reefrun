extends SceneTree

# Short frame-time probe for the 2 surviving fish -> Last Fish Standing transition.
# Godot --path . --script res://tools/test_last_fish_frames.gd --rendering-driver opengl3 --resolution 540x1170

const DailyChallenge := preload("res://scripts/daily_challenge.gd")
const DAY := "2026-12-23"
const BEFORE := 24
const AFTER := 36

var _failed := 0
var _rows: Array[String] = []
var _step_dt := 1.0 / 60.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("[last-fish-frames] skip headless")
		print("[last-fish-frames] ok")
		quit(0)
		return
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await process_frame
	var cases := [
		["unlimited", 60, ""],
		["unlimited", 120, ""],
		["daily", 60, ""],
		["daily", 120, ""],
		["unlimited", 60, "shark"],
		["unlimited", 60, "harpoon"],
		["unlimited", 120, "dive"],
		["daily", 60, "coral"],
		["daily", 120, "shark"],
		["unlimited", 120, "coral"],
	]
	var only := OS.get_environment("REEFRUN_LAST_FISH_CASE")
	for item in cases:
		var tag := "%s_%d_%s" % [item[0], item[1], item[2] if str(item[2]) != "" else "swim"]
		if only != "" and only != tag:
			continue
		await _case(str(item[0]), int(item[1]), str(item[2]), tag)
	for row in _rows:
		print(row)
	print("[last-fish-frames] failed=%d" % _failed)
	print("[last-fish-frames] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _case(mode: String, hz: int, event: String, tag: String) -> void:
	Engine.max_fps = 0
	_step_dt = 1.0 / float(hz)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var game = await _boot(mode)
	if game == null:
		_check(tag + "_boot", false, "game missing")
		return
	await _settle(8)
	_begin(game)
	game.set_process(false)
	game.set_physics_process(false)
	if game._celebrations:
		game._celebrations.set_process(false)
		await RenderingServer.frame_post_draw
		game._celebrations._process(1.0 / 60.0)
		await RenderingServer.frame_post_draw
		game._celebrations._process(1.0 / 60.0)
	await _settle(12)
	if OS.get_environment("REEFRUN_LAST_FISH_PREDRAW") == "1":
		await _measure_first_draws(game, tag)
	_thin_to_two(game)
	await _settle(10)
	if event != "":
		_enter_event(game, event)
		await _settle(18)
	_check(tag + "_two_left", game.player.alive and int(game.swimming) == 2, "alive=%s swimming=%s" % [game.player.alive, game.swimming])
	_check(tag + "_silver", str(game.hud._crown_metal) == "silver", str(game.hud._crown_metal))
	var before := await _sample(game, BEFORE, false)
	var trigger := await _sample_transition(game)
	var after := await _sample(game, AFTER, true)
	var baseline := _median(before.frames)
	var peak := _peak(trigger.frames)
	var after_peak := _peak(after.frames)
	var scroll_gap := _scroll_ratio(before.scrolls, trigger.scrolls)
	var prior := _tail_peak(before.frames, 4)
	var trigger_us := int(trigger.frames[0]) if not trigger.frames.is_empty() else 0
	var row := "[last-fish-frames] %s hz=%d baseline_us=%d prior_us=%d trigger_us=%d trigger_peak_us=%d after_peak_us=%d scroll_gap=%.3f crown=%s banner=%s swimming=%s" % [
		tag, hz, baseline, prior, trigger_us, peak, after_peak, scroll_gap, str(game.hud._crown_metal), str(game._celebrations.active_announcement()), str(game.swimming)
	]
	_rows.append(row)
	print(row)
	_print_frames(tag + "_before", before.frames)
	_print_frames(tag + "_trigger", trigger.frames)
	_print_frames(tag + "_after", after.frames)
	_print_scrolls(tag + "_trigger_scroll", trigger.scrolls)
	_check(tag + "_became_last", game.player.alive and int(game.swimming) == 1, "swimming=%s" % game.swimming)
	_check(tag + "_gold_crown", str(game.hud._crown_metal) == "gold" and game.hud.crown.visible, str(game.hud._crown_metal))
	_check(tag + "_banner", str(game._celebrations.active_announcement()) == "LAST FISH STANDING!" or bool(game._celebrations._last_done), str(game._celebrations.active_announcement()))
	_check(tag + "_no_gold_burst", game._celebrations.get_node_or_null("GoldBurst") == null and game.hud.get_node_or_null("GoldBurst") == null)
	# A transition spike is a frame more than 8 ms over the settled baseline,
	# or a scroll step that stalls while the swim is still running.
	_check(tag + "_frame_spike", trigger_us <= prior + 4000, "trigger=%d prior=%d" % [trigger_us, prior])
	if event != "dive":
		_check(tag + "_scroll_kept_moving", scroll_gap > 0.4, "ratio=%.3f" % scroll_gap)
	game.queue_free()
	await process_frame
	await process_frame


func _boot(mode: String):
	var session := root.get_node("GameSession")
	var backend := root.get_node("Backend")
	session.practice_daily = false
	session.match_mode = session.MODE_UNLIMITED if mode == "unlimited" else session.MODE_DAILY
	backend._roster = {}
	if mode == "unlimited":
		session.course_seed = 424242
	else:
		var challenge := DailyChallenge.make(DAY, true, 0)
		challenge["challenge_id"] = DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 6)
		challenge["dive_layout_version"] = 6
		challenge["layout_version"] = 6
		challenge["attempt_id"] = "local-last-fish"
		session.commit_match_challenge(challenge)
	var game = load("res://scenes/game/game.tscn").instantiate()
	root.add_child(game)
	var guard := 0
	while guard < 600 and not bool(game.get("_roster_ready")):
		guard += 1
		await process_frame
	if not bool(game.get("_roster_ready")):
		_check(mode + "_roster", false, "roster timeout")
		return null
	return game


func _begin(game) -> void:
	game._in_lobby = false
	game._lobby_t = game._lobby_len
	game.swimming = 1 + RR.GHOST_COUNT
	if game.has_method("_reveal_ghosts"):
		game._reveal_ghosts(game.ghosts.size())
	if game.hud:
		game.hud.set_lobby(false, 0)
	if not game.started:
		game._begin_run()
	game.player.alive = true
	game.player.started = true


func _thin_to_two(game) -> void:
	# Leave the player and one opponent. Every other fish uses the same
	# elimination path the swim uses, then the field settles before timing.
	var kept := false
	for ghost in game.ghosts:
		if ghost.alive and not kept:
			kept = true
			continue
		if ghost.alive:
			ghost.kill()
	for i in game.logical_alive.size():
		if game.logical_alive[i] == 0:
			continue
		if not kept:
			kept = true
			continue
		game.logical_alive[i] = 0
		game._eliminate_participant("l:%d" % i)
	game.hud.refresh(game.swimming, game.score, true, game.player.alive)
	game._note_celebrations()


func _enter_event(game, event: String) -> void:
	if game._events == null:
		return
	var state: int = game._events.State.SHARK_ACTIVE
	if event == "harpoon":
		state = game._events.State.HARPOON_ACTIVE
	elif event == "dive":
		state = game._events.State.DEEP_DIVE
	elif event == "coral":
		state = game._events.State.CORAL_ACTIVE
	game._events.debug_force_state(state)
	if game.has_method("_sync_events"):
		game._sync_events()


func _kill_frozen_opponent(game) -> void:
	# Deep Dive holds ghost playback, so the last opponent is removed through
	# the same death signal the swim uses once that fish is already gone.
	for ghost in game.ghosts:
		if ghost.alive:
			ghost.kill()
			return
	for i in game.logical_alive.size():
		if game.logical_alive[i] == 0:
			continue
		game.logical_alive[i] = 0
		if game._eliminate_participant("l:%d" % i):
			game.hud.show_elimination(game.logical_names[i])
		return


func _arm_last_opponent(game) -> void:
	# Die on the next physics tick, the same way a recorded opponent does.
	var due: int = int(game.match_tick) + 1
	for ghost in game.ghosts:
		if ghost.alive and ghost.ghost_run != null:
			ghost.ghost_run.death_tick = due
			return
	for i in game.logical_alive.size():
		if game.logical_alive[i] == 0:
			continue
		game.logical_death[i] = due
		return


func _sample_transition(game) -> Dictionary:
	var frames: Array[int] = []
	var scrolls: Array[float] = []
	var last_scroll := float(game.scroll)
	if str(game._events.state) != "" and game._events_on() and game._events.ghosts_frozen():
		_kill_frozen_opponent(game)
	else:
		_arm_last_opponent(game)
	frames.append(await _step_cost(game))
	scrolls.append(float(game.scroll) - last_scroll)
	last_scroll = float(game.scroll)
	for _i in 3:
		frames.append(await _step_cost(game))
		scrolls.append(float(game.scroll) - last_scroll)
		last_scroll = float(game.scroll)
	return {"frames": frames, "scrolls": scrolls}


func _sample(game, count: int, require_last: bool) -> Dictionary:
	var frames: Array[int] = []
	var scrolls: Array[float] = []
	var last_scroll := float(game.scroll)
	for _i in count:
		frames.append(await _step_cost(game))
		scrolls.append(float(game.scroll) - last_scroll)
		last_scroll = float(game.scroll)
		if require_last and int(game.swimming) != 1:
			break
	return {"frames": frames, "scrolls": scrolls}


func _step_cost(game) -> int:
	_drive(game)
	var started := Time.get_ticks_usec()
	game._physics_process(_step_dt)
	game._process(_step_dt)
	if game._celebrations:
		game._celebrations._process(_step_dt)
	await RenderingServer.frame_post_draw
	return Time.get_ticks_usec() - started


func _drive(game) -> void:
	if game == null or game.player == null or not game.player.alive:
		return
	game.player.started = true
	if game.player.position.y > RR.PLAY_BOTTOM - 80.0:
		game._try_player_flap()


func _measure_first_draws(game, tag: String) -> void:
	# The lobby warmers sit off screen. These draws use the same HUD crown
	# and banner the swim shows, so a first-draw hitch shows up here.
	var hud = game.hud
	game._celebrations.set_process(false)
	var banner: Control = game._celebrations._last_line
	var crown_first := await _draw_cost()
	hud.crown.texture = hud._crown_tex["gold"]
	hud.crown.visible = true
	var crown_swap := await _draw_cost()
	var crown_again := await _draw_cost()
	hud._crown_metal = ""
	hud.refresh(game.swimming, game.score, true, game.player.alive)
	if banner:
		banner.visible = true
		banner.modulate.a = 1.0
		banner.position = Vector2(0, 120)
	var banner_first := await _draw_cost()
	var banner_again := await _draw_cost()
	if banner:
		banner.visible = false
	game._celebrations.set_process(true)
	var sfx := root.get_node("Sfx")
	var chime_at := Time.get_ticks_usec()
	sfx.play_last_fish()
	var chime_us := Time.get_ticks_usec() - chime_at
	print("[last-fish-frames] %s first_draw idle_us=%d gold_swap_us=%d gold_redraw_us=%d banner_us=%d banner_redraw_us=%d chime_us=%d" % [
		tag, crown_first, crown_swap, crown_again, banner_first, banner_again, chime_us
	])


func _draw_cost() -> int:
	var started := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	return Time.get_ticks_usec() - started


func _settle(frames: int) -> void:
	for _i in frames:
		await process_frame


func _median(frames: Array[int]) -> int:
	if frames.is_empty():
		return 0
	var copy := frames.duplicate()
	copy.sort()
	return int(copy[copy.size() / 2])


func _tail_peak(frames: Array[int], count: int) -> int:
	var peak := 0
	var start := maxi(0, frames.size() - count)
	for i in range(start, frames.size()):
		peak = maxi(peak, int(frames[i]))
	return peak


func _peak(frames: Array[int]) -> int:
	var peak := 0
	for frame in frames:
		peak = maxi(peak, int(frame))
	return peak


func _scroll_ratio(before: Array[float], trigger: Array[float]) -> float:
	var base := _median_f(before)
	if base <= 0.001 or trigger.is_empty():
		return 0.0
	var worst := trigger[0]
	for step in trigger:
		worst = minf(worst, step)
	return worst / base


func _median_f(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var copy := values.duplicate()
	copy.sort()
	return float(copy[copy.size() / 2])


func _print_frames(tag: String, frames: Array[int]) -> void:
	var bits: PackedStringArray = PackedStringArray()
	for frame in frames:
		bits.append(str(frame))
	print("[last-fish-frames] %s %s" % [tag, ",".join(bits)])


func _print_scrolls(tag: String, scrolls: Array[float]) -> void:
	var bits: PackedStringArray = PackedStringArray()
	for step in scrolls:
		bits.append("%.3f" % step)
	print("[last-fish-frames] %s %s" % [tag, ",".join(bits)])


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		return
	_failed += 1
	print("[last-fish-frames] FAIL %s %s" % [name, detail])
