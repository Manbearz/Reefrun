extends "res://tools/test_event_cycle.gd"

# The surviving-fish count, crowns and finish bonus in the real game scene.
# Godot --headless --path . --script res://tools/test_standing.gd
# REEFRUN_STANDING_PART=finishes|events|deaths limits the run. Use an isolated profile.

const Mock := preload("res://scripts/ads/mock_rewarded_ads.gd")

# Loaded at run time: preloading these compiles the sprite text before the
# autoloads it names exist.
var Celebrations: GDScript
var Diag: GDScript

# daily_prepared is the online Daily path, daily_spread the fallback path.
const PATHS := ["unlimited", "daily_prepared", "daily_spread"]
const BONUS := {"bronze": 0, "silver": 5, "gold": 10}
const PICKUPS := 3


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	Celebrations = load("res://scripts/run_celebrations.gd")
	Diag = load("res://scripts/mission_diagnostics.gd")
	var session := root.get_node("GameSession")
	session.player_id = "standing-test"
	var part := OS.get_environment("REEFRUN_STANDING_PART")
	# A downloaded ghost names its skin by index. Each must map to a real sprite.
	var reader = load("res://scripts/backend/supabase_ghost_repository.gd").new()
	var wrong := PackedStringArray()
	for i in RR.FISH_IDS.size():
		var run = reader._from_row({"fish_id": float(i)})
		if run.fish_id != RR.FISH_IDS[i] or root.get_node("Sprites").tex(run.fish_id) == null:
			wrong.append(str(i))
	_check("server_skins_have_sprites", wrong.is_empty(), ",".join(wrong))
	if part == "" or part == "finishes":
		for path in PATHS:
			for finish in ["bronze", "silver", "gold"]:
				await _finish_case(session, path, finish)
	Engine.physics_ticks_per_second = 240
	if part == "" or part == "events":
		for path in ["unlimited", "daily_prepared"]:
			await _events_case(session, path)
	if part == "" or part == "deaths":
		# Die while each event is running, having just reached silver or gold.
		for path in ["unlimited", "daily_prepared"]:
			var flip: bool = path == "daily_prepared"
			for pair in [["harpoon", "silver"], ["dive", "gold"], ["shark", "silver"], ["coral", "gold"]]:
				var finish: String = pair[1]
				if flip:
					finish = "gold" if finish == "silver" else "silver"
				await _death_case(session, path, pair[0], finish)
	print("[standing] failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)


func _start(session: Node, path: String):
	var backend := root.get_node("Backend")
	session.practice_daily = false
	session.match_mode = session.MODE_UNLIMITED if path == "unlimited" else session.MODE_DAILY
	backend._roster = {}
	if path == "unlimited":
		session.course_seed = 424242
	else:
		var challenge := DailyChallenge.make(DAY, true, 0)
		challenge["challenge_id"] = DailyChallenge.layout_challenge_id(DAY, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 6)
		challenge["dive_layout_version"] = 6
		challenge["layout_version"] = 6
		challenge["attempt_id"] = "local-standing"
		session.commit_match_challenge(challenge)
		if path == "daily_prepared":
			backend._challenge = challenge
			backend._daily_stop = false
			await backend._build_roster()
			_check("%s_roster_prepared" % path, backend.prepared_roster(challenge).size() == RR.GHOST_COUNT)
	var game = await _boot()
	game._celebrations = Celebrations.new()
	game.add_child(game._celebrations)
	game._celebrations.setup(game)
	game._bind_rewarded_ads()
	game._attach_ghosts(await game._load_roster())
	game.started = false
	game._begin_run()
	return game


func _finish_case(session: Node, path: String, finish: String) -> void:
	var tag := "%s_%s" % [path, finish]
	var ads := root.get_node("RewardedAds")
	if ads.has_method("testing_release_pending"):
		ads.testing_release_pending()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	var sfx := root.get_node("Sfx")
	var chimes := int(sfx.last_fish_plays)
	var game = await _start(session, path)
	var attached: int = game.ghosts.size() + game.logical_death.size()
	_check("%s_full_field" % tag, attached == RR.GHOST_COUNT and game.swimming == 100, "attached=%d swimming=%d" % [attached, game.swimming])
	var target: int = {"bronze": 100, "silver": 5, "gold": 1}[finish]
	var tick := 0
	while game.swimming > target and tick < 6000:
		tick += 1
		game.match_tick = tick
		game._advance_playback()
	var standing: int = game.swimming
	var drawn := 0
	var undrawn := 0
	for ghost in game.ghosts:
		if ghost.alive and ghost._sprite.texture != null:
			drawn += 1
	for flag in game.logical_alive:
		undrawn += int(flag)
	# A count the player can check: with few left, each one has a sprite.
	if standing <= RR.GHOST_DRAW:
		_check("%s_survivors_drawn" % tag, drawn == standing - 1 and undrawn == 0, "drawn=%d undrawn=%d count=%d" % [drawn, undrawn, standing])
	var report: String = Diag.report(session, root.get_node("Backend"))
	_check("%s_ghost_diagnostics" % tag, report.contains("recorded ghosts spawned 0, simulated fish spawned 99") and report.contains("drawn as sprites 24, wrong-course replaced 0"), Diag.ghost_lines())
	game.hud.refresh(standing, game.score, true, true)
	game._note_celebrations()
	_check("%s_hud" % tag, game.hud._crown_metal == finish and game.hud.crown.visible and game.hud._alive == standing, "count=%d crown=%s" % [standing, game.hud._crown_metal])
	var chimed: int = int(sfx.last_fish_plays) - chimes
	_check("%s_last_fish_cue" % tag, game._celebrations._last_done == (finish == "gold") and chimed == (1 if finish == "gold" else 0), "chimes=%d" % chimed)
	game._run_coins = PICKUPS
	session.add_coins(PICKUPS)
	var wallet := int(session.coins)
	var bonus: int = BONUS[finish]
	game.player.kill()
	await process_frame
	game._on_player_died()
	game._grant_standing_bonus(game._final_remaining)
	_check("%s_bonus_paid_once" % tag, int(session.coins) - wallet == bonus and game._final_remaining == standing - 1, "paid=%d left=%d" % [int(session.coins) - wallet, game._final_remaining])
	_check("%s_diagnostics" % tag, Diag.standing.get("surviving") == standing and Diag.standing.get("eliminated", 100 - standing) == 100 - standing and Diag.standing.get("crown") == finish and Diag.standing.get("best") == finish and Diag.standing.get("expected") == bonus and Diag.standing.get("awarded") == bonus, str(Diag.standing))
	await create_timer(game.DEATH_CARD_DELAY + 0.4).timeout
	await _check_reward(session, ads, game, tag, finish, wallet)


func _check_reward(session: Node, ads: Node, game, tag: String, finish: String, wallet: int) -> void:
	var bonus: int = BONUS[finish]
	var reward = game._coin_reward
	var kind: int = {"bronze": reward.KIND_NONE, "silver": reward.KIND_SILVER, "gold": reward.KIND_GOLD}[finish]
	_check("%s_reward_screen" % tag, reward.is_open() and reward._bonus == bonus and reward._collected == PICKUPS and reward._kind == kind, "open=%s bonus=%d collected=%d kind=%d" % [reward.is_open(), reward._bonus, reward._collected, reward._kind])
	reward.set_process(false)
	var steps := 0
	var burst := false
	while reward.is_open() and not reward.handed_off() and steps < 1800:
		steps += 1
		reward.advance(1.0 / 120.0)
		burst = burst or reward._crown_gone
		# The player taps to leave the total. The first taps are locked out.
		if reward.awaiting_continue():
			reward.skip()
	_check("%s_crown_burst" % tag, burst == (bonus > 0), "burst=%s" % burst)
	await process_frame
	_check("%s_double_offer" % tag, game._coin_offer_open and game._run_coins == PICKUPS + bonus, "offer=%s run=%d" % [game._coin_offer_open, game._run_coins])
	if game._coin_offer_open:
		game._coin_ad_watch.pressed.emit()
		await process_frame
		await process_frame
	var extra := int(session.coins) - wallet - bonus
	_check("%s_double_includes_bonus" % tag, extra == PICKUPS + bonus, "ad added %d" % extra)
	await _end(game)


func _end(game) -> void:
	game._unbind_rewarded_ads()
	game.queue_free()
	await process_frame
	await process_frame


func _dead_fish(game) -> int:
	var dead := 0
	for ghost in game.ghosts:
		if not ghost.alive:
			dead += 1
	for flag in game.logical_alive:
		if flag == 0:
			dead += 1
	return dead


func _events_case(session: Node, path: String) -> void:
	var tag := "%s_events" % path
	var game = await _start(session, path)
	# Five extra-long-lived competitors: one is eliminated inside each event and
	# the fifth after the last, so every crown change happens around events.
	var held: Array = []
	for i in 5:
		var index: int = game.logical_death.size() - 1 - i
		game.logical_death[index] = 1000000
		held.append(index)
	var buried := {}
	var broken := PackedStringArray()
	var seen := PackedStringArray()
	var crowns := PackedStringArray()
	var log := PackedStringArray()
	var event := ""
	var due := -1
	var last_count: int = game.swimming
	var guard := 0
	while guard < 60 * 330 and game.player.alive and broken.size() < 4:
		guard += 1
		_drive(game)
		game._process(DT)
		if game.hud._alive != game.swimming or game.hud._crown_metal != game.hud._crown_for(game.swimming, true, true):
			broken.append("hud %d/%s count %d" % [game.hud._alive, game.hud._crown_metal, game.swimming])
		if crowns.is_empty() or crowns[-1] != game.hud._crown_metal:
			crowns.append(game.hud._crown_metal)
		game._physics_process(DT)
		await physics_frame
		var state: int = game._events.state
		var kind := _event_name(state)
		if kind != "" and event == "":
			event = kind
			seen.append(kind)
			# A dive freezes the course clock, so its fish goes right after it.
			if kind != "dive" and not held.is_empty():
				due = game.match_tick + 90
				game.logical_death[held.pop_back()] = due
			log.append("%s in at %d" % [kind, game.swimming])
		elif state == GameplayEvents.State.NORMAL and event != "":
			if event == "dive" and not held.is_empty():
				game.logical_death[held.pop_back()] = game.match_tick + 30
			log.append("%s out at %d" % [event, game.swimming])
			event = ""
		if game.swimming > last_count:
			broken.append("count rose %d to %d" % [last_count, game.swimming])
		last_count = game.swimming
		if game.swimming != 100 - _dead_fish(game) or game._elimination_count != game._eliminated.size() or game._eliminated.size() != _dead_fish(game):
			broken.append("count %d dead %d recorded %d" % [game.swimming, _dead_fish(game), game._eliminated.size()])
		for ghost in game.ghosts:
			if not ghost.alive:
				buried[ghost] = true
		for ghost in buried:
			if ghost.alive or ghost.visible:
				broken.append("eliminated fish came back in state %d" % state)
				break
		if seen.size() >= 4 and event == "" and held.size() == 1 and game.match_tick > due + 120:
			game.logical_death[held.pop_back()] = game.match_tick + 1
		if seen.size() >= 4 and event == "" and held.is_empty() and game.swimming == 1 and game.hud._crown_metal == "gold":
			break
	print("[standing] %s %s" % [path, "; ".join(log)])
	_check("%s_four_events" % tag, seen.size() >= 4 and ["harpoon", "dive", "shark", "coral"].all(func(k): return seen.has(k)), str(seen))
	_check("%s_count_stayed_true" % tag, broken.is_empty(), "; ".join(broken))
	_check("%s_crowns_in_order" % tag, crowns == PackedStringArray(["bronze", "silver", "gold"]), str(crowns))
	_check("%s_gold_announced" % tag, game.player.alive and game.swimming == 1 and game._celebrations._last_done, "alive=%s count=%d" % [game.player.alive, game.swimming])
	var wallet := int(session.coins)
	game.player.kill()
	await process_frame
	game._on_player_died()
	_check("%s_gold_paid_once" % tag, int(session.coins) - wallet == 10, "paid=%d" % (int(session.coins) - wallet))
	await create_timer(game.DEATH_CARD_DELAY + 0.4).timeout
	_check("%s_gold_reward_screen" % tag, game._coin_reward.is_open() and game._coin_reward._bonus == 10 and game._coin_reward._kind == game._coin_reward.KIND_GOLD)
	await _end(game)


func _death_case(session: Node, path: String, target: String, finish: String) -> void:
	var tag := "%s_die_in_%s_%s" % [path, target, finish]
	var game = await _start(session, path)
	var keep := 4 if finish == "silver" else 0
	var held := {}
	for i in keep:
		var index: int = game.logical_death.size() - 1 - i
		game.logical_death[index] = 1000000
		held[index] = true
	var guard := 0
	var inside := 0
	while guard < 60 * 330 and game.player.alive and inside < 30:
		guard += 1
		_drive(game)
		game._process(DT)
		game._physics_process(DT)
		await physics_frame
		inside = inside + 1 if _event_name(game._events.state) == target else 0
	# Everyone else is eliminated now, the same way playback does it.
	for ghost in game.ghosts:
		if ghost.alive:
			ghost.kill()
	for i in game.logical_alive.size():
		if game.logical_alive[i] == 1 and not held.has(i):
			game.logical_alive[i] = 0
			game._eliminate_participant("l:%d" % i)
	await process_frame
	game._process(DT)
	var at_death := _event_name(game._events.state)
	var bonus: int = BONUS[finish]
	_check("%s_hud" % tag, game.player.alive and at_death == target and game.swimming == keep + 1 and game.hud._crown_metal == finish, "alive=%s event=%s count=%d crown=%s" % [game.player.alive, at_death, game.swimming, game.hud._crown_metal])
	var wallet := int(session.coins)
	game.player.kill()
	await process_frame
	game._on_player_died()
	_check("%s_paid" % tag, int(session.coins) - wallet == bonus and game._final_remaining == keep, "paid=%d left=%d" % [int(session.coins) - wallet, game._final_remaining])
	await create_timer(game.DEATH_CARD_DELAY + 0.4).timeout
	var reward = game._coin_reward
	var kind: int = reward.KIND_SILVER if finish == "silver" else reward.KIND_GOLD
	_check("%s_reward_screen" % tag, reward.is_open() and reward._bonus == bonus and reward._kind == kind, "open=%s bonus=%d kind=%d" % [reward.is_open(), reward._bonus, reward._kind])
	await _end(game)


func _event_name(state: int) -> String:
	if state == GameplayEvents.State.HARPOON_ACTIVE:
		return "harpoon"
	if state == GameplayEvents.State.DEEP_DIVE:
		return "dive"
	if state == GameplayEvents.State.SHARK_ACTIVE:
		return "shark"
	if state == GameplayEvents.State.CORAL_ACTIVE:
		return "coral"
	return ""
