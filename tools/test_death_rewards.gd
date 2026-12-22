extends SceneTree

# Short death-to-reward check for Daily and Unlimited.
# Editor mock ads only. Godot --headless --path . --script res://tools/test_death_rewards.gd

const PROFILE := "user://reefrun.cfg"

var Mock
var CoralCourse

var _passed := 0
var _failed := 0
var _profile_bytes := PackedByteArray()
var _had_profile := false
var _saved_mode := ""
var _saved_seed := 0
var _saved_practice := false
var _saved_coins := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_seal()
	await process_frame
	Mock = load("res://scripts/ads/mock_rewarded_ads.gd")
	CoralCourse = load("res://scripts/events/coral_course.gd")
	var session := root.get_node("GameSession")
	var ads := root.get_node("RewardedAds")
	_saved_mode = str(session.match_mode)
	_saved_seed = int(session.course_seed)
	_saved_practice = bool(session.practice_daily)
	_saved_coins = int(session.coins)
	_snapshot_profile()
	_check("editor_mock", ads._provider != null and ads._provider.get_script() == Mock)
	for mode in ["daily", "unlimited"]:
		await _check_mode(session, ads, mode)
	await _check_ad_rules(session, ads)
	await _check_practice(session)
	await _check_event_lab(session, ads)
	_restore(session)
	_check_physics()
	print("[death-reward] scenarios=%d passed=%d failed=%d" % [_passed + _failed, _passed, _failed])
	print("[death-reward] ok=%s" % str(_failed == 0).to_lower())
	quit(0 if _failed == 0 else 1)


func _check_mode(session, ads, mode: String) -> void:
	var deaths := [
		"pipe",
		"harpoon",
		"shark",
		"dive_rock",
		"coral_wall",
		"coral_enter",
		"coral_exit",
		"dive_enter",
		"dive_exit",
		"shark_enter",
		"shark_exit",
	]
	for kind in deaths:
		var crown := "gold" if kind == "pipe" else ("silver" if kind == "coral_wall" else "bronze")
		await _death_case(session, ads, mode, kind, crown, "decline")


func _death_case(session, ads, mode: String, kind: String, crown: String, finish: String) -> void:
	_prepare(session, mode, false)
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	var game := _boot(mode)
	if game == null:
		_check("%s_%s_boot" % [mode, kind], false, "boot failed")
		return
	var wallet_before := int(session.coins)
	_pay_run_coins(game, session, 3)
	_apply_crown(game, crown)
	var killed := await _kill(game, kind)
	_check("%s_%s_died" % [mode, kind], killed and game.player != null and not game.player.alive, "kind=%s alive=%s" % [kind, game.player.alive if game.player else "none"])
	if not killed:
		await _drop(game)
		return
	var reward_early: bool = game._coin_reward != null and game._coin_reward.is_open()
	await create_timer(0.32).timeout
	var reward = game._coin_reward
	var opened: bool = reward != null and reward.is_open()
	_check("%s_%s_death_anim_then_reward" % [mode, kind], opened and not reward_early, "open=%s early=%s" % [opened, reward_early])
	if not opened:
		await _drop(game)
		return
	reward.set_process(false)
	var bonus := 10 if crown == "gold" else (5 if crown == "silver" else 0)
	var expect := 3 + bonus
	_hold_reward(reward)
	_check("%s_%s_total_holds" % [mode, kind], reward.awaiting_continue() and int(reward.displayed()) == expect and int(game._run_coins) == expect, "shown=%s run=%s expect=%s" % [reward.displayed(), game._run_coins, expect])
	_check("%s_%s_bonus_paid_once" % [mode, kind], int(session.coins) == wallet_before + expect, "wallet=%s before=%s" % [session.coins, wallet_before])
	_continue_reward(reward)
	var offered: bool = bool(game._coin_offer_open) and game.overlay != null and game.overlay.visible
	_check("%s_%s_ad_offer" % [mode, kind], offered, "offer=%s phase=%s" % [game._coin_offer_open, ads.offer_phase()])
	if finish == "decline":
		if offered:
			game._skip_coin_ad()
		_check("%s_%s_decline_keeps_coins" % [mode, kind], int(session.coins) == wallet_before + expect and not game._coin_reward_claimed, "wallet=%s" % session.coins)
	await _drop(game)


func _check_ad_rules(session, ads) -> void:
	_prepare(session, "unlimited", false)
	var game := await _offer_after_pipe(session, ads, "unlimited")
	if game == null:
		return
	var kept := int(session.coins)
	var run := int(game._run_coins)
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, true, 0.0)
	var shows: int = int(ads.mock_show_count())
	game._watch_coin_ad()
	game._watch_coin_ad()
	await process_frame
	await process_frame
	await process_frame
	_check("ad_complete_doubles_once", int(session.coins) == kept + run and game._coin_reward_claimed and int(ads.mock_show_count()) == shows + 1, "wallet=%s kept=%s run=%s shows=%s" % [session.coins, kept, run, ads.mock_show_count()])
	var session_id: int = int(game._reward_session)
	ads.reward_earned.emit(session_id)
	_check("second_earn_pays_nothing", int(session.coins) == kept + run, "wallet=%s" % session.coins)
	await _drop(game)

	game = await _offer_after_pipe(session, ads, "daily")
	if game == null:
		return
	kept = int(session.coins)
	ads.set_mock_outcome(Mock.Outcome.CLOSED_NO_REWARD, false, 0.0)
	game._watch_coin_ad()
	await process_frame
	await process_frame
	await process_frame
	_check("early_close_keeps_original", int(session.coins) == kept and not game._coin_reward_claimed and game._coin_offer_open, "wallet=%s offer=%s" % [session.coins, game._coin_offer_open])
	game._skip_coin_ad()
	_check("early_close_decline_keeps_original", int(session.coins) == kept, "wallet=%s" % session.coins)
	await _drop(game)

	game = await _offer_after_pipe(session, ads, "unlimited")
	if game == null:
		return
	kept = int(session.coins)
	ads.set_mock_outcome(Mock.Outcome.UNAVAILABLE, false, 0.0)
	shows = int(ads.mock_show_count())
	game._watch_coin_ad()
	await process_frame
	await process_frame
	_check("unavailable_watch_keeps_original", int(session.coins) == kept and not game._coin_reward_claimed, "wallet=%s shows=%s" % [session.coins, ads.mock_show_count() - shows])
	game._skip_coin_ad()
	_check("unavailable_decline_keeps_original", int(session.coins) == kept, "wallet=%s" % session.coins)
	await _drop(game)

	ads.set_mock_offer_state("hidden", "")
	_prepare(session, "daily", false)
	game = _boot("daily")
	_pay_run_coins(game, session, 2)
	game.player.kill()
	await create_timer(0.32).timeout
	var reward = game._coin_reward
	reward.set_process(false)
	_hold_reward(reward)
	_continue_reward(reward)
	_check("hidden_ad_still_keeps_coins", int(game._run_coins) == 2 and not game._coin_offer_open and int(session.coins) >= 2, "run=%s offer=%s wallet=%s" % [game._run_coins, game._coin_offer_open, session.coins])
	ads.set_mock_offer_state("", "")
	await _drop(game)

	var mobile := FileAccess.get_file_as_string("res://scripts/ads/mobile_rewarded_ads.gd")
	var game_source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	_check("ads_preload_when_consent_allows", mobile.contains("func _on_sdk_initialized") and mobile.contains("_load_rewarded()") and mobile.contains("func nudge_offer_load"))
	_check("reward_celebration_nudges_preload", game_source.contains("_arm_reward_preload()") and game_source.contains("nudge_offer_load()"))


func _offer_after_pipe(session, ads, mode: String) -> Node:
	_prepare(session, mode, false)
	ads.set_mock_offer_state("", "")
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	var game := _boot(mode)
	_pay_run_coins(game, session, 4)
	_apply_crown(game, "gold")
	var killed := await _kill(game, "pipe")
	await create_timer(0.32).timeout
	if not killed or game._coin_reward == null or not game._coin_reward.is_open():
		_check("%s_ad_setup" % mode, false, "reward missing")
		await _drop(game)
		return null
	var reward = game._coin_reward
	reward.set_process(false)
	_hold_reward(reward)
	_continue_reward(reward)
	if not game._coin_offer_open:
		_check("%s_ad_setup" % mode, false, "offer missing")
		await _drop(game)
		return null
	return game


func _check_practice(session) -> void:
	_prepare(session, "daily", true)
	var before := int(session.coins)
	var game := _boot("daily")
	game._run_coins = 6
	game.player.kill()
	await create_timer(0.32).timeout
	var reward_open: bool = game._coin_reward != null and game._coin_reward.is_open()
	_check("practice_awards_no_permanent_coins", int(session.coins) == before and int(game._run_coins) == 0 and not reward_open, "wallet=%s run=%s reward=%s" % [session.coins, game._run_coins, reward_open])
	await _drop(game)
	session.practice_daily = false


func _check_event_lab(session, ads) -> void:
	_prepare(session, "unlimited", false)
	ads.set_mock_offer_state("", "")
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	EventLab.engage("coral", 1, 4242)
	EventLab.preview_ads = false
	var before := int(session.coins)
	var game := _boot("unlimited")
	_pay_run_coins(game, session, 2)
	game.player.kill()
	await create_timer(0.32).timeout
	_check("event_lab_awards_no_permanent_coins", int(session.coins) == before, "wallet=%s before=%s" % [session.coins, before])
	var reward = game._coin_reward
	if reward != null and reward.is_open():
		reward.set_process(false)
		_hold_reward(reward)
		_continue_reward(reward)
	_check("event_lab_hides_production_offer", not game._coin_offer_open and ads.offer_phase() == "ready", "offer=%s phase=%s" % [game._coin_offer_open, ads.offer_phase()])
	await _drop(game)
	EventLab.disarm()


func _kill(game: Node, kind: String) -> bool:
	match kind:
		"pipe":
			return await _kill_pipe(game)
		"harpoon":
			return _kill_harpoon(game)
		"shark":
			return _kill_shark(game, GameplayEvents.State.SHARK_ACTIVE)
		"shark_enter":
			return _kill_shark_phase(game, GameplayEvents.State.SHARK_INTRO)
		"shark_exit":
			return _kill_shark(game, GameplayEvents.State.SHARK_CLEANUP)
		"dive_rock":
			return _kill_dive(game, GameplayEvents.State.DEEP_DIVE)
		"dive_enter":
			return _kill_dive_transition(game, GameplayEvents.State.DIVE_TRANSITION_IN)
		"dive_exit":
			return _kill_dive_transition(game, GameplayEvents.State.DIVE_TRANSITION_OUT)
		"coral_wall":
			return _kill_coral(game, GameplayEvents.State.CORAL_ACTIVE, "run", 40.0)
		"coral_enter":
			return _kill_coral(game, GameplayEvents.State.CORAL_INTRO, "intro", 12.0)
		"coral_exit":
			return _kill_coral(game, GameplayEvents.State.CORAL_EXIT, "exit", -24.0)
	return false


func _kill_pipe(game: Node) -> bool:
	if game.pipes.is_empty():
		return false
	var pair = game.pipes[0]
	pair.position = Vector2(RR.PLAYER_X, 0.0)
	if pair.visual:
		pair.visual.position = pair.position
	pair.sync_screen()
	var gap_top: float = pair.gap_y - pair.gap_h * 0.5
	var gap_bot: float = pair.gap_y + pair.gap_h * 0.5
	var y := RR.PLAY_TOP + 12.0
	if gap_top < RR.PLAY_TOP + 40.0:
		y = minf(RR.PLAY_BOTTOM - 12.0, gap_bot + 36.0)
	game.player.position = Vector2(RR.PLAYER_X, y)
	game.player.started = true
	game.course.position.x = 0.0
	for _i in 6:
		await physics_frame
	if game.player.alive:
		game.player.tick(1.0 / 60.0)
	return not game.player.alive


func _kill_harpoon(game: Node) -> bool:
	var safe := 0
	var lane := 2
	game._safe_lane = safe
	game.player.position.y = RR.harpoon_lane_center(lane)
	game._harpoon_beat = 3
	for spear in game._harpoons:
		spear.arm()
		spear.fire()
	for _i in 40:
		game._tick_harpoons(1.0 / 60.0)
		if not game.player.alive:
			return true
	return false


func _kill_shark(game: Node, state: int) -> bool:
	game._events.state = state
	game._shark_field.preview_eat(game.player)
	for _i in 30:
		game._shark_field.tick(1.0 / 60.0, [game.player])
		if not game.player.alive:
			return true
	return false


func _kill_shark_phase(game: Node, state: int) -> bool:
	# Intro has no shark bodies yet. A death in that state must still reward.
	game._events.state = state
	game._tick_special_fields(1.0 / 60.0)
	if game.player.alive:
		game.player.kill()
	return not game.player.alive


func _kill_dive(game: Node, state: int) -> bool:
	game._events.state = state
	game.player.hold_dive(1.0)
	game.player.position = Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y)
	game._motion.reset(game.player.position.x)
	game._dive_field.start(1, 4242)
	for _i in 900:
		game._update_dive_actor(1.0 / 60.0)
		if not game.player.alive:
			return true
	return false


func _kill_dive_transition(game: Node, state: int) -> bool:
	game._events.state = state
	game.player.hold_dive(1.0)
	game.player.position = Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y)
	game._dive_origin = game.player.position
	game._dive_leave_from = game.player.position
	game._swim_home = game.player.position
	game._dive_field.start(1, 99)
	for _i in 30:
		game._update_dive_actor(1.0 / 60.0)
	# Transition ticks do not take rock hits. A death here still has to reward.
	if game.player.alive:
		game.player.kill()
	return not game.player.alive


func _kill_coral(game: Node, state: int, phase: String, local: float) -> bool:
	var course: Dictionary = CoralCourse.build(4242, 0, 1)
	if course.is_empty():
		return false
	game._events.coral_number = 1
	game._events.state = state
	game._events.phase_time = 0.0
	game._coral_field.begin(course)
	game._coral_field.set_phase(phase)
	var mouth := float(course.get("mouth", CoralCourse.approach()))
	var length := float(course.get("length", 0.0))
	var lead := float(course.get("lead", 0.0))
	var body := float(course.get("body", 0.0))
	var distance := mouth + length * 0.5
	if phase == "intro":
		distance = mouth + lead - 16.0
	elif phase == "exit":
		distance = mouth + lead + body + 16.0
	game._coral_field._time = CoralCourse.time_at(distance)
	game._coral_field._distance = distance
	var sample: Vector2 = CoralCourse.sample_at(course, distance)
	game.player.position = Vector2(RR.PLAYER_X, sample.x + sample.y + RR.FISH_HIT + 10.0)
	game._tick_special_fields(1.0 / 60.0)
	if game.player.alive:
		game._coral_field._distance = distance
		game.player.position.y = sample.x + sample.y + RR.FISH_HIT + 10.0
		game._tick_special_fields(1.0 / 60.0)
	return not game.player.alive


func _boot(mode: String) -> Node:
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._build_layout()
	game._spawn_player()
	game.hud = load("res://scenes/game/hud.gd").new()
	game.add_child(game.hud)
	game._ensure_coin_reward()
	game._bind_rewarded_ads()
	game._setup_harpoons()
	game._prewarm_pipes()
	game._ghost_match = load("res://scripts/ghost_match.gd").new()
	game._prime_opening_pipes()
	game._reset_elimination_state()
	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game.player.started = true
	game.player.alive = true
	if game.player == null:
		game.queue_free()
		return null
	game.player.control = 0
	return game


func _pay_run_coins(game: Node, session, count: int) -> void:
	for _i in count:
		game._grant_event_coin()
	if game.hud:
		game.hud.set_coins(game._run_coins)


func _apply_crown(game: Node, crown: String) -> void:
	var leave := 0
	if crown == "silver":
		leave = 98
	elif crown == "gold":
		leave = 99
	for i in leave:
		game._eliminate_participant("ghost-%d" % i)


func _hold_reward(reward) -> void:
	var guard := 0
	while reward.is_open() and not reward.awaiting_continue() and guard < 900:
		reward.advance(1.0 / 120.0)
		guard += 1
	var held: int = int(reward.displayed())
	for _i in 24:
		reward.advance(1.0 / 60.0)
	if reward.is_open() and not reward.handed_off() and int(reward.displayed()) != held:
		_check("hold_stable", false, "shown changed")


func _continue_reward(reward) -> void:
	for _i in 24:
		reward.advance(1.0 / 60.0)
	reward.skip()
	var guard := 0
	while reward.is_open() and guard < 40:
		reward.advance(1.0 / 60.0)
		guard += 1


func _prepare(session, mode: String, practice: bool) -> void:
	session.practice_daily = practice
	session.match_mode = mode
	session.course_seed = 4242
	session._profile_hold = false
	session.coins = 20
	EventLab.disarm()


func _drop(game: Node) -> void:
	if is_instance_valid(game) and game.has_method("_unbind_rewarded_ads"):
		game._unbind_rewarded_ads()
	if is_instance_valid(game):
		game.queue_free()
	await process_frame


func _seal() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	var backend := root.get_node_or_null("Backend")
	if backend == null:
		return
	backend._busy = false


func _snapshot_profile() -> void:
	_had_profile = FileAccess.file_exists(PROFILE)
	if _had_profile:
		_profile_bytes = FileAccess.get_file_as_bytes(PROFILE)


func _restore(session) -> void:
	session.match_mode = _saved_mode
	session.course_seed = _saved_seed
	session.practice_daily = _saved_practice
	session.coins = _saved_coins
	session.practice_daily = _saved_practice
	if _had_profile:
		var file := FileAccess.open(PROFILE, FileAccess.WRITE)
		if file:
			file.store_buffer(_profile_bytes)
			file.close()
	elif FileAccess.file_exists(PROFILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	EventLab.disarm()


func _check_physics() -> void:
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_unchanged", project.contains("common/physics_interpolation=true") and project.contains("common/physics_ticks_per_second=60"))


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		_passed += 1
		print("[death-reward] %s=pass" % name)
	else:
		_failed += 1
		print("[death-reward] %s=FAIL %s" % [name, detail])
