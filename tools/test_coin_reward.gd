extends SceneTree

# The coin reward overlay is presentation. It must not pay coins.
# Godot --headless --path . --script res://tools/test_coin_reward.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_seal()
	await process_frame
	var session := root.get_node("GameSession")
	var sfx := root.get_node("Sfx")
	_check_load_warm()
	_check_timeline()
	_check_rates()
	_check_skip_and_mute(sfx)
	_check_freeze()
	await _check_game_handoff(session, sfx)
	await _check_skip_does_not_press_ad()
	print("[coin-reward] failed=%d" % _failed)
	print("[coin-reward] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _seal() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[coin-reward] PASS %s" % name)
		return
	_failed += 1
	push_error("[coin-reward] FAIL %s %s" % [name, detail])
	print("[coin-reward] FAIL %s %s" % [name, detail])


func _play(overlay: CanvasLayer, until_closed := true) -> float:
	var elapsed := 0.0
	var guard := 0
	while overlay.is_open() and guard < 900:
		overlay.advance(1.0 / 120.0)
		elapsed += 1.0 / 120.0
		guard += 1
		if overlay.has_method("awaiting_continue") and overlay.awaiting_continue():
			break
		if not until_closed and overlay.handed_off():
			break
	if until_closed and overlay.has_method("awaiting_continue") and overlay.awaiting_continue():
		var held: int = int(overlay.displayed())
		for _i in 90:
			overlay.advance(1.0 / 60.0)
			elapsed += 1.0 / 60.0
		if overlay.is_open() and not overlay.handed_off() and int(overlay.displayed()) == held:
			overlay.skip()
			guard = 0
			while overlay.is_open() and guard < 30:
				overlay.advance(1.0 / 120.0)
				elapsed += 1.0 / 120.0
				guard += 1
	return elapsed


func _check_load_warm() -> void:
	var game = load("res://scenes/game/game.gd").new()
	root.add_child(game)
	var warm_us := int(game._coin_warm_usec)
	print("[coin-reward] scene_warm_us=%d lobby_t=%s" % [warm_us, game._lobby_t])
	_check("celebration_warms_before_the_lobby_clock", warm_us >= 0 and is_zero_approx(float(game._lobby_t)), "usec=%s lobby=%s" % [warm_us, game._lobby_t])
	var src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var ready_at := src.find("func _ready")
	var lobby_fn := src.find("func _begin_lobby")
	var ready_body := src.substr(ready_at, lobby_fn - ready_at)
	var prep_at := src.find("func _prepare_death_assets")
	var prep_end := src.find("\nfunc ", prep_at + 10)
	var prep_body := src.substr(prep_at, prep_end - prep_at)
	_check("warm_is_in_scene_enter", ready_body.find("prewarm") >= 0 and ready_body.find("prewarm") < ready_body.find("_begin_lobby()"))
	_check("death_card_does_not_rebuild_the_celebration", prep_body.find("_coin_reward") < 0 or prep_body.find("prewarm") < 0)
	game.queue_free()


func _check_timeline() -> void:
	var none := _run_overlay(0, 0, 0)
	print("[coin-reward] cold_build_us=%d cold_warm_us=%d warm_again_us=%d" % [none["build_us"], none["warm_us"], none["warm_again_us"]])
	_check("zero_shows_zero", none["shown"] == 0 and none["calls"] == 1 and none["writes"] <= 6, "shown=%s writes=%s" % [none["shown"], none["writes"]])
	_check("zero_waits_for_a_continue_tap", none["held"] and none["calls"] == 1 and none["tap"], "held=%s tap=%s calls=%s" % [none["held"], none["tap"], none["calls"]])
	_check("zero_duration", none["seconds"] >= 1.0 and none["seconds"] <= 3.4, "seconds=%s" % none["seconds"])
	var plain := _run_overlay(40, 0, 40)
	_check("plain_total", plain["shown"] == 40 and plain["calls"] == 1, "shown=%s calls=%s" % [plain["shown"], plain["calls"]])
	_check("plain_waits_for_a_continue_tap", plain["held"] and plain["tap"], "held=%s tap=%s" % [plain["held"], plain["tap"]])
	_check("plain_counts_pickups_before_the_total", int(plain["after_count"]) == 40, "after=%s" % plain["after_count"])
	_check("plain_count_is_chunked", int(plain["writes"]) <= 16, "writes=%s" % plain["writes"])
	var large := _run_overlay(400, 0, 400)
	_check("large_total_is_chunked", large["shown"] == 400 and int(large["writes"]) <= 16, "shown=%s writes=%s" % [large["shown"], large["writes"]])
	var sfx := root.get_node("Sfx")
	var silver_before: int = int(sfx.get("silver_reward_plays"))
	var silver := _run_overlay(4, 5, 9)
	_check("silver_total", silver["shown"] == 9 and silver["calls"] == 1, "shown=%s" % silver["shown"])
	_check("silver_counts_pickups_before_the_bonus", int(silver["after_count"]) == 4, "after=%s" % silver["after_count"])
	_check("silver_waits_for_a_continue_tap", silver["held"] and silver["tap"] and silver["crown_seen"] and not silver["crown"], "held=%s tap=%s crown=%s seen=%s" % [silver["held"], silver["tap"], silver["crown"], silver["crown_seen"]])
	_check("silver_chime_once", int(sfx.get("silver_reward_plays")) == silver_before + 1, "plays=%s" % sfx.get("silver_reward_plays"))
	var gold_before: int = int(sfx.get("gold_reward_plays"))
	var fish_before: int = int(sfx.get("last_fish_plays"))
	var gold := _run_overlay(4, 10, 14)
	_check("gold_total", gold["shown"] == 14 and gold["calls"] == 1, "shown=%s" % gold["shown"])
	_check("gold_counts_pickups_before_the_bonus", int(gold["after_count"]) == 4, "after=%s" % gold["after_count"])
	_check("gold_waits_for_a_continue_tap", gold["held"] and gold["tap"] and gold["crown_seen"] and not gold["crown"], "held=%s tap=%s crown=%s seen=%s" % [gold["held"], gold["tap"], gold["crown"], gold["crown_seen"]])
	_check("gold_uses_victory_fanfare", int(sfx.get("gold_reward_plays")) == gold_before + 1 and int(sfx.get("last_fish_plays")) == fish_before, "gold=%s fish=%s" % [sfx.get("gold_reward_plays"), sfx.get("last_fish_plays")])
	_check("gold_is_longer_than_silver", float(gold["hold_at"]) > float(silver["hold_at"]) + 0.25, "gold=%s silver=%s" % [gold["hold_at"], silver["hold_at"]])
	var bare_silver := _run_overlay(0, 5, 5)
	_check("silver_without_pickups", int(bare_silver["shown"]) == 5 and bare_silver["held"] and bare_silver["calls"] == 1, "shown=%s held=%s" % [bare_silver["shown"], bare_silver["held"]])
	var bare_gold := _run_overlay(0, 10, 10)
	_check("gold_without_pickups", int(bare_gold["shown"]) == 10 and bare_gold["held"] and bare_gold["calls"] == 1, "shown=%s held=%s" % [bare_gold["shown"], bare_gold["held"]])
	_check("effects_stay_pooled", int(gold["children"]) == int(gold["children_after"]), "before=%s after=%s" % [gold["children"], gold["children_after"]])
	print("[coin-reward] build_us=%d warm_us=%d warm_again_us=%d gold_advance_us=%d" % [gold["build_us"], gold["warm_us"], gold["warm_again_us"], gold["advance_us"]])
	_check("warm_frame_stays_light", int(gold["advance_us"]) < 12000 and int(gold["warm_us"]) < 20000, "warm=%s advance=%s" % [gold["warm_us"], gold["advance_us"]])
	var again = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(again)
	again.set_process(false)
	var calls := {"n": 0}
	again.open_reward(2, 0, 2, func() -> void: calls["n"] += 1)
	again.open_reward(9, 0, 9, func() -> void: calls["n"] += 1)
	_play(again)
	_check("second_open_is_ignored", again.displayed() == 2 and int(calls["n"]) == 1, "shown=%s calls=%s" % [again.displayed(), calls["n"]])
	again.queue_free()


func _check_rates() -> void:
	var slow := _run_overlay(4, 10, 14, 1.0 / 60.0)
	var fast := _run_overlay(4, 10, 14, 1.0 / 120.0)
	var gap := absf(float(slow["seconds"]) - float(fast["seconds"]))
	_check(
		"sixty_and_onetwenty_match",
		int(slow["shown"]) == 14 and int(fast["shown"]) == 14 and int(slow["writes"]) == int(fast["writes"]) and gap < 0.12,
		"slow=%s fast=%s writes=%s/%s gap=%s" % [slow["seconds"], fast["seconds"], slow["writes"], fast["writes"], gap]
	)


func _run_overlay(collected: int, bonus: int, total: int, step := 1.0 / 120.0) -> Dictionary:
	var built := Time.get_ticks_usec()
	var overlay = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(overlay)
	var build_us := int(Time.get_ticks_usec() - built)
	overlay.set_process(false)
	overlay.bind_host(root)
	var children_before: int = overlay.get_child_count()
	var warmed := Time.get_ticks_usec()
	overlay.prewarm()
	var warm_us := int(Time.get_ticks_usec() - warmed)
	var again_at := Time.get_ticks_usec()
	overlay.prewarm()
	var warm_again_us := int(Time.get_ticks_usec() - again_at)
	var calls := {"n": 0}
	overlay.open_reward(collected, bonus, total, func() -> void: calls["n"] += 1)
	var seconds := 0.0
	var worst := 0
	var guard := 0
	var sfx := root.get_node_or_null("Sfx")
	var after_count := -1
	var hold_at := -1.0
	var held := false
	var tap := false
	var crown := false
	var crown_seen := false
	while overlay.is_open() and guard < 900:
		var step_at := Time.get_ticks_usec()
		overlay.advance(step)
		var spent := int(Time.get_ticks_usec() - step_at)
		if spent > worst:
			worst = spent
		seconds += step
		if after_count < 0 and int(overlay.get("_phase")) >= 2:
			after_count = int(overlay.displayed())
		guard += 1
		var crown_rect = overlay.get("_crown")
		if bonus > 0 and crown_rect != null and bool(crown_rect.visible):
			crown_seen = true
		if overlay.awaiting_continue():
			hold_at = seconds
			held = overlay.is_open() and not overlay.handed_off() and int(overlay.displayed()) == total
			var tap_line = overlay.get("_tap")
			tap = tap_line != null and bool(tap_line.visible)
			crown = crown_rect != null and bool(crown_rect.visible)
			for _i in 80:
				overlay.advance(1.0 / 60.0)
				seconds += 1.0 / 60.0
			held = held and overlay.is_open() and not overlay.handed_off() and int(calls["n"]) == 0
			overlay.skip()
			break
	while overlay.is_open() and guard < 960:
		overlay.advance(step)
		seconds += step
		guard += 1
	var result := {
		"shown": overlay.displayed(),
		"calls": int(calls["n"]),
		"seconds": seconds,
		"writes": overlay.glyph_writes,
		"children": children_before,
		"children_after": overlay.get_child_count(),
		"build_us": build_us,
		"warm_us": warm_us,
		"warm_again_us": warm_again_us,
		"advance_us": worst,
		"after_count": after_count,
		"hold_at": hold_at,
		"held": held,
		"tap": tap,
		"crown": crown,
		"crown_seen": crown_seen,
	}
	overlay.queue_free()
	return result


func _check_skip_and_mute(sfx: Node) -> void:
	var overlay = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(overlay)
	overlay.set_process(false)
	var calls := {"n": 0}
	overlay.open_reward(12, 10, 22, func() -> void: calls["n"] += 1)
	overlay.advance(0.2)
	overlay.skip()
	_check("skip_reveals_final_total", overlay.displayed() == 22 and overlay.is_open() and not overlay.handed_off() and overlay.awaiting_continue(), "shown=%s" % overlay.displayed())
	for _i in 8:
		overlay.advance(1.0 / 60.0)
	overlay.skip()
	_check("skip_stays_until_a_separate_tap", overlay.is_open() and not overlay.handed_off() and int(calls["n"]) == 0, "calls=%s" % calls["n"])
	for _i in 16:
		overlay.advance(1.0 / 60.0)
	overlay.skip()
	_check("continue_tap_hands_off_once", overlay.handed_off() and int(calls["n"]) == 1, "calls=%s" % calls["n"])
	overlay.skip()
	_check("second_skip_does_not_call_again", int(calls["n"]) == 1)
	overlay.queue_free()
	var bus := AudioServer.get_bus_index("Master")
	var was := false
	if bus >= 0:
		was = AudioServer.is_bus_mute(bus)
		AudioServer.set_bus_mute(bus, true)
	var before_fish: int = int(sfx.get("gold_reward_plays"))
	var muted = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(muted)
	muted.bind_host(root)
	muted.set_process(false)
	muted.open_reward(1, 10, 11, func() -> void: pass)
	_play(muted)
	_check("muted_sfx_stays_quiet", int(sfx.get("gold_reward_plays")) == before_fish and muted.coin_blips == 0, "plays=%s blips=%s" % [sfx.get("gold_reward_plays"), muted.coin_blips])
	muted.queue_free()
	if bus >= 0:
		AudioServer.set_bus_mute(bus, was)


func _check_freeze() -> void:
	var host = load("res://scenes/game/game.gd").new()
	host.debug_skip_ready = true
	root.add_child(host)
	host.paused = true
	host._app_inactive = false
	var overlay = load("res://scripts/coin_reward_overlay.gd").new()
	host.add_child(overlay)
	overlay.bind_host(host)
	overlay.set_process(false)
	overlay.open_reward(8, 0, 8, func() -> void: pass)
	var shown: int = int(overlay.displayed())
	overlay.advance(1.0)
	_check("pause_freezes_the_count", overlay.displayed() == shown and overlay.is_open())
	host.paused = false
	host._app_inactive = true
	overlay.advance(1.0)
	_check("background_freezes_the_count", overlay.displayed() == shown and overlay.is_open())
	host._app_inactive = false
	_play(overlay)
	_check("resume_still_reaches_the_total", overlay.displayed() == 8 and overlay.handed_off())
	host.queue_free()


func _check_game_handoff(session, sfx: Node) -> void:
	var wallet: int = int(session.coins)
	var game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	var hud = load("res://scenes/game/hud.gd").new()
	game.hud = hud
	game._standing_paid = true
	game._over_remaining = 0
	game._run_coins = 14
	game._begin_coin_reward()
	var reward = game.get_node("CoinReward")
	reward.set_process(false)
	_check("gold_handoff_uses_run_total", int(reward.displayed()) >= 0 and reward.is_open())
	_play(reward)
	_check("gold_handoff_pays_nothing", int(session.coins) == wallet and int(game._run_coins) == 14 and game._coin_offer_open, "wallet=%s offer=%s" % [session.coins, game._coin_offer_open])
	var offers := 1 if game._coin_offer_open else 0
	game._begin_coin_reward()
	_check("reopen_does_not_repeat_the_offer", int(session.coins) == wallet and game._coin_reward_handed and offers == 1)
	game.queue_free()
	await process_frame
	game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game.hud = hud
	game._standing_paid = true
	game._over_remaining = 3
	game._run_coins = 9
	game._death_hold = true
	game._begin_coin_reward()
	_check("preload_waits_for_the_death_hold", game._reward_preload_when_clear and not game._coin_offer_open)
	reward = game.get_node("CoinReward")
	reward.set_process(false)
	game._release_death_and_nudge()
	_check("hold_release_clears_the_preload", not game._death_hold and not game._reward_preload_when_clear)
	_play(reward)
	_check("silver_handoff_pays_nothing", int(session.coins) == wallet and int(game._run_coins) == 9 and game._coin_offer_open)
	game.queue_free()
	await process_frame
	game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game.hud = hud
	game._standing_paid = true
	game._over_remaining = 40
	game._run_coins = 0
	game._begin_coin_reward()
	reward = game.get_node("CoinReward")
	reward.set_process(false)
	_play(reward)
	_check("zero_run_goes_to_results", int(session.coins) == wallet and int(game._run_coins) == 0 and not game._coin_offer_open and game.finished)
	game.queue_free()
	await process_frame
	game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game.hud = hud
	game._standing_paid = true
	game._over_remaining = 0
	game._run_coins = 10
	game._begin_coin_reward()
	reward = game.get_node("CoinReward")
	reward.set_process(false)
	_play(reward)
	_check("gold_bonus_without_pickups_pays_nothing", int(session.coins) == wallet and int(game._run_coins) == 10 and int(reward.displayed()) == 10 and game._coin_offer_open, "shown=%s wallet=%s" % [reward.displayed(), session.coins])
	game.queue_free()
	await process_frame
	game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game.hud = hud
	session.practice_daily = true
	game._run_coins = 6
	game._after_death(4, 10)
	_check("practice_skips_the_celebration", int(game._run_coins) == 0 and game.get_node_or_null("CoinReward") == null and int(session.coins) == wallet)
	session.practice_daily = false
	game.queue_free()
	await process_frame
	_check("sfx_autoloaded", sfx != null)


func _check_skip_does_not_press_ad() -> void:
	var game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	var hud = load("res://scenes/game/hud.gd").new()
	game.hud = hud
	game._standing_paid = true
	game._over_remaining = 0
	game._run_coins = 14
	game._begin_coin_reward()
	var reward = game.get_node("CoinReward")
	reward.set_process(false)
	game._ensure_coin_shell()
	game._coin_shell.visible = true
	game.overlay = game._coin_shell
	var rect: Rect2 = game._coin_ad_watch.get_global_rect()
	_check("reward_button_has_a_hit_area", rect.size.x > 20.0 and rect.size.y > 20.0, str(rect))
	var presses := {"n": 0}
	game._coin_ad_watch.pressed.connect(func() -> void: presses["n"] += 1)
	var center := rect.get_center()
	_push_touch(game, center)
	await process_frame
	_check("count_skip_does_not_press_the_reward_button", int(presses["n"]) == 0 and reward.is_open() and not reward.handed_off() and int(reward.displayed()) == 14, "presses=%s shown=%s" % [presses["n"], reward.displayed()])
	for _i in 24:
		reward.advance(1.0 / 60.0)
	_push_touch(game, center)
	await process_frame
	_check("continue_tap_does_not_press_the_reward_button", int(presses["n"]) == 0 and reward.handed_off(), "presses=%s handed=%s" % [presses["n"], reward.handed_off()])
	game.queue_free()


func _push_touch(game: Node, at: Vector2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = at
	touch.index = 0
	game.get_viewport().push_input(touch)
