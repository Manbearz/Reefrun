extends SceneTree

# Rewarded-ad callback order, session isolation, and persistence.
# Editor mock and in-memory SDK handlers only. No live AdMob request.
# Godot --headless --path . --script res://tools/test_rewarded_lifecycle.gd

const Mock := preload("res://scripts/ads/mock_rewarded_ads.gd")
const AdCfg := preload("res://scripts/ads/ad_config.gd")
const AdBuild := preload("res://scripts/ads/ad_build_mode.gd")
const StoreScript := preload("res://scripts/atomic_config_store.gd")
const PROFILE := "user://reefrun.cfg"
const PLAYER := "player-lifecycle"

var _passed := 0
var _failed := 0
var _dead: DeadNet


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_seal_network()
	await process_frame
	var ads := root.get_node_or_null("RewardedAds")
	var session := root.get_node("GameSession")
	if ads == null:
		print("[reward-lifecycle] ads_missing=FAIL")
		print("[reward-lifecycle] failed=1")
		print("[reward-lifecycle] ok=false")
		quit(1)
		return
	session.player_id = PLAYER
	session.practice_daily = false
	session.match_mode = session.MODE_UNLIMITED
	session._profile_hold = false
	StoreScript.fault = ""
	_check("editor_uses_mock", ads._provider != null and ads._provider.get_script() == Mock)
	_check_configuration()
	await _test_success(ads, session)
	await _test_standing_bonus_doubles_once(ads, session)
	await _test_unavailable_and_failures(ads, session)
	await _test_callback_order(ads, session)
	await _test_isolation(ads, session)
	await _test_background(ads, session)
	await _test_persistence(ads, session)
	await _test_identity_and_overlap(ads, session)
	await _test_survives_scene(ads, session)
	await _test_plugin_uid()
	_test_mobile_duplicates()
	StoreScript.fault = ""
	session._profile_hold = false
	if session.player_id != PLAYER:
		session.player_id = PLAYER
	session._save()
	print("[reward-lifecycle] scenarios=%d passed=%d failed=%d" % [_passed + _failed, _passed, _failed])
	print("[reward-lifecycle] failed=%d" % _failed)
	print("[reward-lifecycle] ok=%s" % str(_failed == 0).to_lower())
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		_passed += 1
		print("[reward-lifecycle] %s=pass" % name)
	else:
		_failed += 1
		print("[reward-lifecycle] %s=FAIL %s" % [name, detail])


func _seal_network() -> void:
	var backend := root.get_node_or_null("Backend")
	if backend == null:
		return
	if _dead == null:
		_dead = DeadNet.new()
	backend._client = _dead
	backend._busy = false


func _boot() -> Node:
	var game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game._bind_rewarded_ads()
	return game


func _drop(game: Node) -> void:
	if is_instance_valid(game) and game.has_method("_unbind_rewarded_ads"):
		game._unbind_rewarded_ads()
	if is_instance_valid(game):
		game.queue_free()
	await process_frame


func _stall(ads: Node) -> void:
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	if ads._provider != null:
		ads._provider.show_active = false


func _offer(game: Node, run_coins: int) -> void:
	game._run_coins = run_coins
	game._over_rank = 4
	game._over_remaining = 90
	game.score = run_coins
	game._show_coin_ad()


func _wallet(session) -> int:
	return int(session.coins)


func _disk_coins() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) != OK:
		return -1
	return int(cfg.get_value("player", "coins", -1))


func _prepare(session, amount: int) -> void:
	var ads := root.get_node_or_null("RewardedAds")
	if ads != null and ads.has_method("testing_release_pending"):
		ads.testing_release_pending()
		var provider = ads.get("_provider")
		if provider != null and provider.get("show_active") != null:
			provider.show_active = false
	session._profile_hold = false
	StoreScript.fault = ""
	session.practice_daily = false
	session.player_id = PLAYER
	session.coins = 0
	session.add_coins(amount)
	session._save()


func _skip(game: Node) -> void:
	for child in game.overlay.get_children():
		if child is Button and child != game._coin_ad_watch and str(child.name) != "AdDiagnosticsButton":
			child.pressed.emit()
			return


func _check_configuration() -> void:
	var game_source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var project := FileAccess.get_file_as_string("res://project.godot")
	var plugin := FileAccess.get_file_as_string("res://addons/admob/plugin.cfg")
	var workflow := FileAccess.get_file_as_string("res://.github/workflows/ios-build.yml")
	var session_source := FileAccess.get_file_as_string("res://autoload/game_session.gd")
	var earned := game_source.substr(game_source.find("func _on_rewarded_ad_earned"), 700)
	_check("production_ios_ids_unchanged", AdCfg.IOS_APP_ID == "ca-app-pub-5190108736982657~5175195159" and AdCfg.IOS_REWARDED_UNIT_ID == "ca-app-pub-5190108736982657/2549031818")
	_check("diagnostic_test_unit_unchanged", AdCfg.IOS_TEST_REWARDED_UNIT_ID == "ca-app-pub-3940256099942544/1712485313" and AdCfg.ANDROID_TEST_REWARDED_UNIT_ID == "ca-app-pub-3940256099942544/5224354917")
	_check("android_unit_unchanged", AdCfg.ANDROID_REWARDED_UNIT_ID == "ca-app-pub-5190108736982657/3355591884" and AdCfg.ANDROID_APP_ID == "ca-app-pub-5190108736982657~2452653885")
	_check("build_modes_unchanged", AdBuild.IOS_MODE == "production" and AdBuild.ANDROID_MODE == "production" and AdBuild.IOS_OUTPUT_MARKER == "REEFRUN_IOS_AD_MODE=production" and AdBuild.ANDROID_OUTPUT_MARKER == "REEFRUN_ANDROID_AD_MODE=production")
	_check("workflow_keeps_diagnostic_and_production", workflow.contains("ca-app-pub-5190108736982657/2549031818") and workflow.contains("ca-app-pub-3940256099942544/1712485313") and workflow.contains("diagnostic"))
	_check("ios27_toolchain_is_pinned", workflow.contains("runs-on: xcode-27") and workflow.contains("stable Xcode 27.2") and workflow.contains("required_xcode = (27, 2)") and workflow.contains("required_sdk = (27, 2)") and not workflow.contains("runs-on: macos-26"))
	var ads_plugin := FileAccess.get_file_as_string("res://addons/admob/ios/bin/ads/poing_godot_admob_ads.gd")
	_check("mobile_ads_sdk_is_13_13", ads_plugin.contains("\"version\": \"13.13.0\"") and ads_plugin.contains("\"version\": \"3.1.0\"") and not ads_plugin.contains("13.9.0"))
	_check("plugin_version_unchanged", plugin.contains("version=\"5.1.0\""))
	_check("no_new_web_placement", AdCfg.WEB_PLACEMENT_ID == "" and AdCfg.WEB_TEST_PLACEMENT_ID == "")
	_check("physics_unchanged", project.contains("common/physics_interpolation=true") and project.contains("common/physics_ticks_per_second=60"))
	_check("swim_save_interval_unchanged", session_source.contains("SWIM_SAVE_MSEC := 2500"))
	_check("export_cannot_force_a_reward", not earned.contains("OS.has_feature") and game_source.contains("var _reward_reconcile_msec := 15000"))
	var menu_source := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var panel_source := FileAccess.get_file_as_string("res://scenes/menu/ad_diagnostics_panel.gd")
	_check("public_build_hides_ad_diagnostics", game_source.contains("ad_diagnostics_panel.gd\").offered()") and menu_source.contains("ad_diagnostics_panel.gd\").offered()") and panel_source.contains("monetization_mode() == \"diagnostic\""))


func _test_success(ads: Node, session) -> void:
	_prepare(session, 10)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	_offer(game, 10)
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("successful_reward_once", _wallet(session) == 20 and game._coin_reward_claimed and _disk_coins() == 20, "wallet=%d disk=%d" % [_wallet(session), _disk_coins()])
	await _drop(game)


func _test_standing_bonus_doubles_once(ads: Node, session) -> void:
	# A gold finish pays 10 once. The rewarded ad adds the run total, which
	# already includes that 10, exactly once. A second watch and a second
	# bonus call do not pay again.
	_prepare(session, 4)
	var game := _boot()
	var hud = load("res://scenes/game/hud.gd").new()
	hud._coins = 14
	game.hud = hud
	game._run_coins = 4
	game._standing_paid = false
	game._grant_standing_bonus(0)
	game._grant_standing_bonus(0)
	_check("standing_bonus_once", _wallet(session) == 14 and int(game._run_coins) == 14 and game._standing_paid, "wallet=%d run=%d" % [_wallet(session), int(game._run_coins)])
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	var shows_before: int = int(ads.mock_show_count())
	_offer(game, int(game._run_coins))
	game._coin_ad_watch.pressed.emit()
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("standing_double_pays_once", _wallet(session) == 28 and game._coin_reward_claimed and int(ads.mock_show_count()) == shows_before + 1, "wallet=%d shows=%d" % [_wallet(session), int(ads.mock_show_count())])
	await _drop(game)


func _test_unavailable_and_failures(ads: Node, session) -> void:
	_prepare(session, 5)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.UNAVAILABLE, false, 0.0)
	_offer(game, 5)
	var shows: int = ads.mock_show_count()
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("ad_unavailable_pays_nothing", _wallet(session) == 5 and ads.mock_show_count() == shows and not game._coin_reward_claimed)
	await _drop(game)
	_prepare(session, 5)
	game = _boot()
	ads.set_mock_outcome(Mock.Outcome.FAILED, false, 0.0)
	_offer(game, 5)
	game._coin_ad_watch.pressed.emit()
	var failed_session: int = game._reward_session
	await process_frame
	await process_frame
	ads.reward_earned.emit(failed_session)
	_check("show_failure_pays_nothing", _wallet(session) == 5 and not game._coin_reward_claimed and game._coin_offer_open, "wallet=%d" % _wallet(session))
	await _drop(game)
	var mobile = load("res://scripts/ads/mobile_rewarded_ads.gd").new()
	var loads := [0]
	mobile.reward_earned.connect(func(_session_id: int) -> void: loads[0] += 1)
	mobile._ads_request_allowed = false
	mobile._on_ad_failed_to_load(null)
	_check("load_failure_pays_nothing", int(loads[0]) == 0 and mobile._load_failures == 1 and not mobile._loading)
	mobile.free()


func _test_callback_order(ads: Node, session) -> void:
	_prepare(session, 4)
	var game := _boot()
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var session_id: int = game._reward_session
	ads.ad_closed.emit(session_id)
	_check("close_before_earn_pays_nothing", _wallet(session) == 4 and game._coin_offer_open and not game._coin_reward_claimed)
	await _drop(game)
	_prepare(session, 4)
	game = _boot()
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	session_id = game._reward_session
	game._run_coins = 11
	ads.reward_earned.emit(session_id)
	ads.ad_closed.emit(session_id)
	_check("reward_before_dismissal_uses_offer_amount", _wallet(session) == 8 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads.reward_earned.emit(session_id)
	ads.ad_closed.emit(session_id)
	_check("duplicate_reward_and_dismissal_pay_once", _wallet(session) == 8)
	await _drop(game)
	_prepare(session, 4)
	game = _boot()
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	session_id = game._reward_session
	ads.ad_closed.emit(session_id)
	ads.ad_closed.emit(session_id)
	game._run_coins = 11
	ads.reward_earned.emit(session_id)
	_check("dismissal_before_reward_uses_offer_amount", _wallet(session) == 8 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	await _drop(game)
	_prepare(session, 6)
	game = _boot()
	game._reward_show_timeout = 0.2
	_stall(ads)
	_offer(game, 6)
	game._watch_coin_ad()
	session_id = game._reward_session
	await create_timer(0.35).timeout
	_check("watchdog_timeout_does_not_grant", _wallet(session) == 6 and game._coin_offer_open and not game._coin_reward_claimed)
	ads.reward_earned.emit(session_id)
	_check("late_reward_after_watchdog_pays_once", _wallet(session) == 12 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads.reward_earned.emit(session_id)
	_check("late_reward_after_watchdog_not_twice", _wallet(session) == 12)
	await _drop(game)
	_prepare(session, 6)
	game = _boot()
	game._reward_reconcile_msec = 200
	_stall(ads)
	_offer(game, 6)
	game._watch_coin_ad()
	session_id = game._reward_session
	ads.ad_closed.emit(session_id)
	await create_timer(0.55).timeout
	ads.reward_earned.emit(session_id)
	_check("late_reward_after_window_pays_nothing", _wallet(session) == 6 and not game._coin_reward_claimed and game._coin_offer_open, "wallet=%d" % _wallet(session))
	await _drop(game)
	_prepare(session, 5)
	game = _boot()
	_stall(ads)
	_offer(game, 5)
	game._watch_coin_ad()
	session_id = game._reward_session
	ads.ad_closed.emit(session_id)
	game._run_coins = 99
	_skip(game)
	_check("skip_during_reconcile_shows_results", game._wipe_again != null and not game._coin_offer_open and _wallet(session) == 5)
	ads.reward_earned.emit(session_id)
	_check("skip_during_reconcile_pays_original_once", _wallet(session) == 10 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads.reward_earned.emit(session_id)
	_check("skip_during_reconcile_duplicate_ignored", _wallet(session) == 10)
	await _drop(game)


func _test_isolation(ads: Node, session) -> void:
	_prepare(session, 3)
	var game := _boot()
	_stall(ads)
	_offer(game, 3)
	game._watch_coin_ad()
	var old_session: int = game._reward_session
	ads.ad_closed.emit(old_session)
	_offer(game, 8)
	var shows_before_new: int = ads.mock_show_count()
	game._watch_coin_ad()
	_check("new_show_blocked_while_old_unresolved", ads.mock_show_count() == shows_before_new and game._reward_session == 0 and game._run_coins == 8)
	ads.reward_earned.emit(old_session)
	_check("old_callback_during_newer_offer_pays_original", _wallet(session) == 6 and game._run_coins == 8 and game._coin_offer_open and not game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	game._watch_coin_ad()
	var current: int = game._reward_session
	ads.reward_earned.emit(old_session)
	_check("old_callback_after_new_show_pays_nothing", _wallet(session) == 6 and current != old_session and game._run_coins == 8)
	ads.reward_earned.emit(current)
	_check("newer_offer_pays_its_own_amount", _wallet(session) == 14 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	await _drop(game)
	_prepare(session, 6)
	game = _boot()
	_stall(ads)
	_offer(game, 6)
	game._watch_coin_ad()
	old_session = game._reward_session
	ads.ad_closed.emit(old_session)
	_skip(game)
	await _drop(game)
	ads.reward_earned.emit(old_session)
	_check("earned_after_scene_destroyed_pays_original", _wallet(session) == 12, "wallet=%d" % _wallet(session))
	ads.reward_earned.emit(old_session)
	_check("duplicate_after_scene_destroyed_pays_once", _wallet(session) == 12)
	var menu := _boot()
	_offer(menu, 2)
	ads.reward_earned.emit(old_session)
	_check("earned_after_menu_does_not_touch_new_results", _wallet(session) == 12 and menu._coin_offer_open and menu._run_coins == 2 and not menu._coin_reward_claimed, "wallet=%d" % _wallet(session))
	await _drop(menu)


func _test_background(ads: Node, session) -> void:
	var sfx := root.get_node("Sfx")
	_prepare(session, 7)
	var game := _boot()
	_stall(ads)
	_offer(game, 7)
	if game._app_inactive:
		game._on_app_active()
	game._watch_coin_ad()
	var loading: int = game._reward_session
	game._on_app_inactive()
	_check("background_during_load_pays_nothing", _wallet(session) == 7 and game._coin_offer_open and not game.overlay.visible and game._reward_session == loading and sfx._music_suspended and not game._reward_showing())
	game._on_app_active()
	_check("resume_during_load_restores_audio", not sfx._music_suspended and game._reward_session == loading and _wallet(session) == 7)
	ads._provider.show_active = true
	game._on_app_inactive()
	_check("background_during_playback_keeps_ad", _wallet(session) == 7 and not game.overlay.visible and game._reward_session == loading and not sfx._music_suspended and not game._coin_reward_claimed)
	ads.reward_earned.emit(loading)
	_check("resume_callback_after_background_pays_once", _wallet(session) == 14 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads._provider.show_active = false
	game._on_app_active()
	ads.reward_earned.emit(loading)
	_check("resume_after_reward_does_not_duplicate", _wallet(session) == 14 and not sfx._music_suspended)
	await _drop(game)
	_prepare(session, 4)
	game = _boot()
	game._reward_reconcile_msec = 250
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var suspended: int = game._reward_session
	ads.ad_closed.emit(suspended)
	game._on_app_inactive()
	await create_timer(0.4).timeout
	ads.reward_earned.emit(suspended)
	_check("background_does_not_consume_reconcile_window", _wallet(session) == 8 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	game._on_app_active()
	ads._provider.show_active = false
	await _drop(game)
	_prepare(session, 4)
	game = _boot()
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var lost: int = game._reward_session
	ads.ad_failed.emit("offline", lost)
	ads.reward_earned.emit(lost)
	_check("network_loss_pays_nothing", _wallet(session) == 4 and not game._coin_reward_claimed and game._coin_offer_open, "wallet=%d" % _wallet(session))
	if game._app_inactive:
		game._on_app_active()
	await _drop(game)


func _test_persistence(ads: Node, session) -> void:
	_prepare(session, 9)
	var game := _boot()
	_stall(ads)
	_offer(game, 9)
	game._watch_coin_ad()
	var session_id: int = game._reward_session
	StoreScript.fault = "busy"
	ads.reward_earned.emit(session_id)
	var pending: bool = _wallet(session) == 18 and _disk_coins() == 9 and session._save_dirty and game._coin_reward_claimed
	_check("failed_reward_persistence_keeps_memory_once", pending, "wallet=%d disk=%d dirty=%s" % [_wallet(session), _disk_coins(), session._save_dirty])
	StoreScript.fault = ""
	ads.reward_earned.emit(session_id)
	_check("persistence_retry_saves_without_second_grant", _wallet(session) == 18 and _disk_coins() == 18 and not session._save_dirty, "wallet=%d disk=%d" % [_wallet(session), _disk_coins()])
	await _drop(game)
	_prepare(session, 9)
	game = _boot()
	_stall(ads)
	_offer(game, 9)
	game._watch_coin_ad()
	session_id = game._reward_session
	session._profile_hold = true
	ads.reward_earned.emit(session_id)
	var held: bool = _wallet(session) == 9 and _disk_coins() == 9 and not session._save_dirty
	ads.reward_earned.emit(session_id)
	session._profile_hold = false
	_check("profile_hold_blocks_reward", held and _wallet(session) == 9 and _disk_coins() == 9, "wallet=%d" % _wallet(session))
	await _drop(game)


func _test_identity_and_overlap(ads: Node, session) -> void:
	_prepare(session, 5)
	var game := _boot()
	_stall(ads)
	_offer(game, 5)
	game._watch_coin_ad()
	var session_id: int = game._reward_session
	session.player_id = "player-other"
	ads.reward_earned.emit(session_id)
	_check("identity_mismatch_pays_nothing", _wallet(session) == 5 and not game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	session.player_id = PLAYER
	ads.reward_earned.emit(session_id)
	_check("original_identity_still_pays_once", _wallet(session) == 10 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	await _drop(game)
	_prepare(session, 5)
	game = _boot()
	_stall(ads)
	_offer(game, 5)
	game._watch_coin_ad()
	var first: int = game._reward_session
	var shows: int = ads.mock_show_count()
	ads._provider.show_active = true
	game._watch_coin_ad()
	_check("overlapping_show_is_rejected", ads.mock_show_count() == shows and game._reward_session == first and _wallet(session) == 5)
	ads.reward_earned.emit(first)
	_check("original_show_still_pays_after_rejected_overlap", _wallet(session) == 10 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads._provider.show_active = false
	await _drop(game)


func _test_survives_scene(ads: Node, session) -> void:
	_prepare(session, 4)
	var game := _boot()
	game._reward_reconcile_msec = 0
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var missed: int = game._reward_session
	ads.ad_closed.emit(missed)
	await _drop(game)
	_check("no_earned_callback_pays_nothing", _wallet(session) == 4, "wallet=%d" % _wallet(session))
	_prepare(session, 4)
	game = _boot()
	game._reward_reconcile_msec = 200
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var expired: int = game._reward_session
	ads.ad_closed.emit(expired)
	_check("reconcile_blocks_show_but_not_navigation", ads.blocks_new_show() and not ads.is_show_active() and not game.get_tree().paused)
	await _drop(game)
	await create_timer(0.55).timeout
	ads.reward_earned.emit(expired)
	_check("reconcile_expiry_after_scene_destroyed_pays_nothing", _wallet(session) == 4 and not ads.blocks_new_show(), "wallet=%d" % _wallet(session))
	_prepare(session, 9)
	game = _boot()
	_stall(ads)
	_offer(game, 9)
	game._watch_coin_ad()
	var saved_session: int = game._reward_session
	await _drop(game)
	StoreScript.fault = "busy"
	ads.reward_earned.emit(saved_session)
	var pending: bool = _wallet(session) == 18 and _disk_coins() == 9 and session._save_dirty
	_check("failed_persistence_after_scene_destroyed", pending, "wallet=%d disk=%d" % [_wallet(session), _disk_coins()])
	StoreScript.fault = ""
	ads.reward_earned.emit(saved_session)
	_check("persistence_retry_after_scene_destroyed", _wallet(session) == 18 and _disk_coins() == 18 and not session._save_dirty, "wallet=%d disk=%d" % [_wallet(session), _disk_coins()])
	_prepare(session, 5)
	game = _boot()
	_stall(ads)
	_offer(game, 5)
	game._watch_coin_ad()
	var ident: int = game._reward_session
	await _drop(game)
	session.player_id = "player-other"
	ads.reward_earned.emit(ident)
	_check("identity_mismatch_after_scene_destroyed", _wallet(session) == 5, "wallet=%d" % _wallet(session))
	session.player_id = PLAYER
	ads.reward_earned.emit(ident)
	_check("original_identity_after_scene_destroyed_pays_once", _wallet(session) == 10, "wallet=%d" % _wallet(session))
	_prepare(session, 5)
	game = _boot()
	_stall(ads)
	_offer(game, 5)
	game._watch_coin_ad()
	var held_session: int = game._reward_session
	await _drop(game)
	session._profile_hold = true
	ads.reward_earned.emit(held_session)
	var held: bool = _wallet(session) == 5 and _disk_coins() == 5
	session._profile_hold = false
	ads.reward_earned.emit(held_session)
	_check("profile_hold_after_scene_destroyed", held and _wallet(session) == 5, "wallet=%d" % _wallet(session))
	_prepare(session, 6)
	game = _boot()
	game._reward_show_timeout = 0.12
	game._reward_hard_cap = 0.25
	_stall(ads)
	_offer(game, 6)
	game._watch_coin_ad()
	var capped: int = game._reward_session
	ads._provider.show_active = true
	await create_timer(0.4).timeout
	var shows: int = ads.mock_show_count()
	game._watch_coin_ad()
	_check("watchdog_cap_keeps_native_ad", ads._provider.show_active and _wallet(session) == 6 and game._reward_session == capped and ads.mock_show_count() == shows and not game.overlay.visible)
	ads.reward_earned.emit(capped)
	_check("watchdog_cap_late_reward_pays_once", _wallet(session) == 12 and game._coin_reward_claimed, "wallet=%d" % _wallet(session))
	ads._provider.show_active = false
	await _drop(game)
	_prepare(session, 4)
	game = _boot()
	game._reward_reconcile_msec = 250
	_stall(ads)
	_offer(game, 4)
	game._watch_coin_ad()
	var suspended: int = game._reward_session
	ads.ad_closed.emit(suspended)
	game._on_app_inactive()
	await _drop(game)
	await create_timer(0.4).timeout
	ads.reward_earned.emit(suspended)
	_check("suspension_after_scene_destroyed_keeps_reward", _wallet(session) == 8, "wallet=%d" % _wallet(session))
	ads.resume_reward_clock()
	var sfx := root.get_node("Sfx")
	sfx.set_suspended(false)


func _test_plugin_uid() -> void:
	var first = load("res://addons/admob/gdscript/src/api/RewardedAd.gd").new(11)
	var second = load("res://addons/admob/gdscript/src/api/RewardedAd.gd").new(22)
	var heard := [0, 0]
	var listener_a = load("res://addons/admob/gdscript/src/api/listeners/OnUserEarnedRewardListener.gd").new()
	var listener_b = load("res://addons/admob/gdscript/src/api/listeners/OnUserEarnedRewardListener.gd").new()
	listener_a.on_user_earned_reward = func(_item) -> void: heard[0] += 1
	listener_b.on_user_earned_reward = func(_item) -> void: heard[1] += 1
	first._on_user_earned_reward_listener = listener_a
	second._on_user_earned_reward_listener = listener_b
	first._on_rewarded_ad_user_earned_reward(11, {"amount": 1, "type": "coin"})
	first._on_rewarded_ad_user_earned_reward(22, {"amount": 1, "type": "coin"})
	second._on_rewarded_ad_user_earned_reward(22, {"amount": 1, "type": "coin"})
	await process_frame
	_check("plugin_uid_routes_callback_to_its_own_ad", int(heard[0]) == 1 and int(heard[1]) == 1, "a=%d b=%d" % [int(heard[0]), int(heard[1])])


func _test_mobile_duplicates() -> void:
	var mobile = load("res://scripts/ads/mobile_rewarded_ads.gd").new()
	root.add_child(mobile)
	var rewards := [0]
	var closes := [0]
	mobile.reward_earned.connect(func(_session_id: int) -> void: rewards[0] += 1)
	mobile.ad_closed.connect(func(_session_id: int) -> void: closes[0] += 1)
	mobile._ads_request_allowed = false
	mobile._on_user_earned_reward(null, 8)
	mobile._on_user_earned_reward(null, 8)
	mobile._on_ad_dismissed(8)
	mobile._on_ad_dismissed(8)
	_check("mobile_duplicate_callbacks_once", int(rewards[0]) == 1 and int(closes[0]) == 1, "rewards=%d closes=%d" % [int(rewards[0]), int(closes[0])])
	mobile._on_user_earned_reward(null, 9)
	_check("mobile_other_session_still_distinct", int(rewards[0]) == 2 and int(closes[0]) == 1)
	mobile.queue_free()


class DeadNet:
	func cancel() -> void:
		pass

	func is_ready() -> bool:
		return true

	func auth_headers(_access_token: String = "") -> PackedStringArray:
		return PackedStringArray()

	func request_json(_method: String, _url: String, _headers: PackedStringArray, _body: String = "") -> Dictionary:
		return {"ok": false, "status": 0, "data": null, "error": "blocked", "godot_http_result": HTTPRequest.RESULT_CANT_CONNECT}

	func request_json_independent(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return request_json(method, url, headers, body)
