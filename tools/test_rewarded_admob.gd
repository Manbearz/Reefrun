extends SceneTree

# Real post-run offer driven by the editor mock ad bridge.
# Mobile SDK callbacks are exercised only where they do not touch a native plugin.
# Godot --headless --path . --script res://tools/test_rewarded_admob.gd

const Mock := preload("res://scripts/ads/mock_rewarded_ads.gd")
const AdCfg := preload("res://scripts/ads/ad_config.gd")
const MobileScript := preload("res://scripts/ads/mobile_rewarded_ads.gd")

var _passed := 0
var _failed := 0
var _warnings: PackedStringArray = PackedStringArray()
var _dead: DeadNet
var _live_http := 0


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	var session := ConfigFile.new()
	session.set_value("session", "access_token", "offline-test-token")
	session.set_value("session", "refresh_token", "")
	session.set_value("session", "user_id", "11111111-1111-4111-8111-111111111111")
	session.set_value("session", "expires_at", int(Time.get_unix_time_from_system()) + 86400)
	session.save("user://supabase_session.cfg")
	call_deferred("_seal_network")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var version := Engine.get_version_info()
	var version_text := "%s.%s.%s" % [version.major, version.minor, version.patch]
	print("[admob-test] godot=%s status=%s" % [version_text, str(version.get("status", ""))])
	_seal_network()
	await process_frame
	_seal_network()
	var ads := root.get_node_or_null("RewardedAds")
	if ads == null:
		print("[admob-test] FAIL ads_missing")
		quit(1)
		return
	_check("godot_version", version_text == "4.7.2", version_text)
	_check("editor_uses_mock", ads._provider != null and ads._provider.get_script() == Mock)
	await _test_success(ads)
	await _test_cancel_and_failure(ads)
	await _test_callback_order(ads)
	await _test_old_ad_and_timeout(ads)
	await _test_mobile_guards()
	_test_platforms()
	_test_shared_sequences()
	await _test_ui_notes(ads)
	await _test_offer_enables_after_load(ads)
	await _test_unavailable_at_death(ads)
	await _test_repeat_cycles(ads)
	await _test_death_overlay_budget(ads)
	_check("network_blocked", _live_http == 0, "live_completions=%d blocked_calls=%d" % [_live_http, _dead.calls if _dead != null else -1])
	print("[admob-test] scenarios=%d passed=%d failed=%d warnings=%d" % [_passed + _failed, _passed, _failed, _warnings.size()])
	for warning in _warnings:
		print("[admob-test] WARN %s" % warning)
	print("[admob-test] ok=%s" % (_failed == 0))
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		_passed += 1
		print("[admob-test] %s=pass" % name)
	else:
		_failed += 1
		print("[admob-test] %s=FAIL %s" % [name, detail])


func _warn(text: String) -> void:
	_warnings.append(text)


func _session():
	return root.get_node("GameSession")


func _seal_network() -> void:
	var backend := root.get_node_or_null("Backend")
	if backend == null:
		return
	if _dead == null:
		_dead = DeadNet.new()
	backend._client = _dead
	var pending: Array = []
	for child in backend.get_children():
		if child is HTTPRequest:
			pending.append(child)
	for child in pending:
		var http := child as HTTPRequest
		if not http.request_completed.is_connected(_on_live_http):
			http.request_completed.connect(_on_live_http)
		http.cancel_request()
		http.queue_free()
	backend._busy = false
	backend._followup_busy = false
	backend._share_reward_busy = false
	backend._mission_busy = false


func _on_live_http(result: int, status: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and status >= 200:
		_live_http += 1


func _drop(game: Node) -> void:
	if is_instance_valid(game) and game.has_method("_unbind_rewarded_ads"):
		game._unbind_rewarded_ads()
	if is_instance_valid(game):
		game.queue_free()
	await process_frame


func _boot() -> Node:
	var game = load("res://scenes/game/game.gd").new()
	game.debug_skip_ready = true
	root.add_child(game)
	game._bind_rewarded_ads()
	var session = _session()
	session.match_mode = session.MODE_UNLIMITED
	session.practice_daily = false
	return game


func _offer(game: Node, run_coins: int, rank := 4) -> void:
	game._run_coins = run_coins
	game._over_rank = rank
	game._over_remaining = 90
	game.score = run_coins
	game._show_coin_ad()


func _note(game: Node) -> String:
	if game._coin_ad_note == null:
		return ""
	return str(game._coin_ad_note._text)


func _test_success(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(10)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	_offer(game, 10)
	var watch: Button = game._coin_ad_watch
	_check("success_offer_visible", game._coin_offer_open and watch != null and not watch.disabled and game.overlay != null and game.overlay.visible)
	watch.pressed.emit()
	watch.pressed.emit()
	await process_frame
	await process_frame
	_check("success_one_show", ads.mock_show_count() == 1, "shows=%d" % ads.mock_show_count())
	_check("success_bonus_once", int(session.coins) == 20 and game._run_coins == 0 and game._coin_reward_claimed, "wallet=%d" % int(session.coins))
	_check("success_excludes_other_rewards", int(session.coins) != 20 + 25 and int(session.coins) != 20 + 100)
	_check("success_post_run", game._wipe_again != null and not game._wipe_again.disabled and game._wipe_menu != null and not game._coin_offer_open)
	game._watch_coin_ad()
	game._on_rewarded_ad_earned(0)
	_check("success_second_redeem_ignored", int(session.coins) == 20)
	session.coins = 0
	session._load()
	_check("success_persists_restart", int(session.coins) == 20, "wallet=%d" % int(session.coins))
	await _drop(game)
	await process_frame


func _test_cancel_and_failure(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(9)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	_offer(game, 9)
	var skip: Button = null
	for child in game.overlay.get_children():
		if child is Button and child != game._coin_ad_watch:
			skip = child
	_check("cancel_no_button", skip != null)
	if skip != null:
		skip.pressed.emit()
	_check("cancel_keeps_base", int(session.coins) == 9 and game._wipe_again != null and not game._coin_offer_open, "wallet=%d" % int(session.coins))
	await _drop(game)
	session.coins = 0
	session.add_coins(8)
	game = _boot()
	game._reward_reconcile_msec = 0
	ads.set_mock_outcome(Mock.Outcome.CLOSED_NO_REWARD, false, 0.0)
	_offer(game, 8)
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("close_no_bonus", int(session.coins) == 8 and game._coin_offer_open and not game._coin_reward_claimed and game.overlay.visible)
	_check("close_can_skip_after", not game._reward_request_active)
	var skip_again: Button = null
	for child in game.overlay.get_children():
		if child is Button and child != game._coin_ad_watch:
			skip_again = child
	if skip_again != null:
		skip_again.pressed.emit()
	_check("close_then_continue", int(session.coins) == 8 and game._wipe_again != null)
	await _drop(game)
	for outcome in [Mock.Outcome.FAILED, Mock.Outcome.UNAVAILABLE]:
		session.coins = 0
		session.add_coins(5)
		game = _boot()
		ads.set_mock_outcome(outcome, false, 0.0)
		_offer(game, 5)
		var before_shows: int = ads.mock_show_count()
		game._coin_ad_watch.pressed.emit()
		var attempt_session: int = game._reward_session
		await process_frame
		await process_frame
		ads.reward_earned.emit(attempt_session)
		var label := "fail" if outcome == Mock.Outcome.FAILED else "unavailable"
		_check("%s_no_bonus" % label, int(session.coins) == 5 and not game._coin_reward_claimed and game._coin_offer_open, "wallet=%d" % int(session.coins))
		var yes_stays_closed: bool = outcome == Mock.Outcome.UNAVAILABLE
		_check("%s_note" % label, _note(game) == "NO AD AVAILABLE" and game._coin_ad_watch.disabled == yes_stays_closed, "note=%s disabled=%s" % [_note(game), game._coin_ad_watch.disabled])
		if outcome == Mock.Outcome.UNAVAILABLE:
			_check("unavailable_no_show", ads.mock_show_count() == before_shows)
		await _drop(game)
	_check("sdk_missing_stays_unavailable", not _mobile_available_without_plugin())
	_warn("A disconnect is safe when the SDK emits ad_failed or ad_closed. A disconnect that emits nothing uses the same 45s watchdog as any other stalled show.")


func _mobile_available_without_plugin() -> bool:
	if Engine.has_singleton("PoingGodotAdMob") or Engine.has_singleton("PoingGodotAdMobRewardedAd"):
		_warn("A native AdMob singleton is present. This run did not call initialize, load, or show on it.")
		return false
	var mobile = load("res://scripts/ads/mobile_rewarded_ads.gd").new()
	root.add_child(mobile)
	var available: bool = mobile.is_available()
	mobile.show_session(1)
	mobile.queue_free()
	return available


func _test_callback_order(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(4)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, true, 0.0)
	_offer(game, 4)
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("duplicate_reward_once", int(session.coins) == 8, "wallet=%d" % int(session.coins))
	await _drop(game)
	session.coins = 0
	session.add_coins(3)
	game = _boot()
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(game, 3)
	game._coin_ad_watch.pressed.emit()
	game._coin_ad_watch.pressed.emit()
	var rapid_session: int = game._reward_session
	_check("rapid_yes_one_show", ads.mock_show_count() == 1 and rapid_session > 0, "shows=%d session=%d" % [ads.mock_show_count(), rapid_session])
	ads.reward_earned.emit(rapid_session)
	ads.ad_closed.emit(rapid_session)
	_check("reward_then_close_once", int(session.coins) == 6 and game._wipe_again != null)
	ads.reward_earned.emit(rapid_session)
	_check("late_reward_after_finish_ignored", int(session.coins) == 6)
	await _drop(game)
	session.coins = 0
	session.add_coins(2)
	game = _boot()
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(game, 2)
	game._coin_ad_watch.pressed.emit()
	var close_session: int = game._reward_session
	ads.ad_closed.emit(close_session)
	var after_close := int(session.coins)
	ads.reward_earned.emit(close_session)
	_check("close_alone_pays_nothing", after_close == 2)
	_check("reward_after_close_pays_once", int(session.coins) == 4, "wallet=%d" % int(session.coins))
	await _drop(game)
	session.coins = 0
	session.add_coins(7)
	game = _boot()
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(game, 7)
	game._watch_coin_ad()
	var leave_session: int = game._reward_session
	var skip: Button = null
	for child in game.overlay.get_children():
		if child is Button and child != game._coin_ad_watch:
			skip = child
	ads.ad_closed.emit(leave_session)
	if skip != null:
		skip.pressed.emit()
	var left := int(session.coins)
	ads.reward_earned.emit(leave_session)
	_check("late_reward_after_leave_pays_original", int(session.coins) == 14 and left == 7 and game._wipe_again != null and game._coin_reward_claimed, "wallet=%d" % int(session.coins))
	ads.reward_earned.emit(leave_session)
	_check("late_reward_after_leave_once", int(session.coins) == 14)
	await _drop(game)
	await process_frame


func _test_old_ad_and_timeout(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(5)
	var first := _boot()
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(first, 5)
	first._coin_ad_watch.pressed.emit()
	var old_session: int = first._reward_session
	await _drop(first)
	await process_frame
	var second := _boot()
	_offer(second, 8)
	var before_yes := int(session.coins)
	ads.reward_earned.emit(old_session)
	_check("old_reward_before_yes_pays_original", int(session.coins) == 10 and before_yes == 5 and second._coin_offer_open and second._run_coins == 8 and not second._coin_reward_claimed, "wallet=%d" % int(session.coins))
	second._coin_ad_watch.pressed.emit()
	var current_session: int = second._reward_session
	_check("new_yes_has_new_session", current_session > 0 and current_session != old_session, "old=%d current=%d" % [old_session, current_session])
	ads.reward_earned.emit(old_session)
	_check("old_reward_after_new_yes_pays_nothing", int(session.coins) == 10 and second._run_coins == 8, "wallet=%d" % int(session.coins))
	ads.reward_earned.emit(current_session)
	_check("current_session_pays_once", int(session.coins) == 18 and second._coin_reward_claimed and second._wipe_again != null, "wallet=%d" % int(session.coins))
	ads.reward_earned.emit(current_session)
	_check("current_session_duplicate_ignored", int(session.coins) == 18)
	await _drop(second)
	session.coins = 0
	session.add_coins(6)
	var stalled := _boot()
	stalled._reward_show_timeout = 0.2
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(stalled, 6)
	stalled._coin_ad_watch.pressed.emit()
	var stalled_session: int = stalled._reward_session
	var shows_after_yes: int = ads.mock_show_count()
	stalled.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	stalled.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check("background_does_not_grant", int(session.coins) == 6 and stalled._wipe_again == null and not stalled.overlay.visible)
	await create_timer(0.35).timeout
	_check("timeout_restores_offer", stalled._coin_offer_open and stalled.overlay.visible and not stalled._reward_request_active and _note(stalled) == "AD TIMED OUT" and ads.mock_show_count() == shows_after_yes, _note(stalled))
	_check("timeout_keeps_base", int(session.coins) == 6 and stalled._run_coins == 6)
	ads.reward_earned.emit(stalled_session)
	_check("timeout_late_reward_pays_once", int(session.coins) == 12 and stalled._coin_reward_claimed and stalled._wipe_again != null, "wallet=%d" % int(session.coins))
	ads.reward_earned.emit(stalled_session)
	_check("timeout_late_reward_not_twice", int(session.coins) == 12)
	await _drop(stalled)
	session.coins = 0
	session.add_coins(6)
	var active := _boot()
	active._reward_show_timeout = 0.12
	active._reward_hard_cap = 0.4
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(active, 6)
	active._coin_ad_watch.pressed.emit()
	ads._provider.show_active = true
	var active_session: int = active._reward_session
	await create_timer(0.2).timeout
	_check(
		"active_timeout_keeps_yes_disabled",
		active._coin_ad_watch.disabled and not active.overlay.visible and int(session.coins) == 6 and active._reward_session == active_session,
		"disabled=%s visible=%s wallet=%d" % [active._coin_ad_watch.disabled, active.overlay.visible, int(session.coins)]
	)
	active._watch_coin_ad()
	_check("active_timeout_second_yes_ignored", ads.mock_show_count() == 1 and active._reward_session == active_session, "shows=%d" % ads.mock_show_count())
	ads.reward_earned.emit(active_session)
	_check("active_timeout_late_reward_pays_once", int(session.coins) == 12 and active._coin_reward_claimed, "wallet=%d" % int(session.coins))
	ads._provider.show_active = false
	await _drop(active)
	session.coins = 0
	session.add_coins(4)
	var crossed := _boot()
	crossed._reward_show_timeout = 0.2
	ads.set_mock_outcome(Mock.Outcome.STALL, false, 0.0)
	_offer(crossed, 4)
	crossed._coin_ad_watch.pressed.emit()
	var crossed_old: int = crossed._reward_session
	_offer(crossed, 4)
	await create_timer(0.35).timeout
	_check("old_watchdog_ignores_new_offer", crossed._coin_offer_open and crossed.overlay.visible and crossed._reward_session == 0 and int(session.coins) == 4 and _note(crossed) == "", _note(crossed))
	var shows_before_second: int = ads.mock_show_count()
	crossed._coin_ad_watch.pressed.emit()
	var crossed_new: int = crossed._reward_session
	_check("new_show_waits_for_old_session", ads.mock_show_count() == shows_before_second and crossed_new == 0 and crossed._coin_offer_open)
	ads.reward_earned.emit(crossed_old)
	_check("old_timeout_reward_pays_original", int(session.coins) == 8 and crossed._run_coins == 4 and crossed._coin_offer_open and not crossed._coin_reward_claimed, "wallet=%d" % int(session.coins))
	await _drop(crossed)
	session.coins = 0
	session._save()


func _test_mobile_guards() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/ads/mobile_rewarded_ads.gd")
	var bridge := FileAccess.get_file_as_string("res://addons/admob/gdscript/src/api/RewardedAd.gd")
	_check("mobile_callbacks_wired", source.contains("on_user_earned_reward") and source.contains("on_ad_dismissed_full_screen_content") and source.contains("on_ad_failed_to_show_full_screen_content") and source.contains("on_ad_failed_to_load") and source.contains("on_initialization_complete") and bridge.contains("on_rewarded_ad_user_earned_reward") and bridge.contains("on_rewarded_ad_dismissed_full_screen_content"))
	var dismiss_body := source.substr(source.find("func _on_ad_dismissed("), 400)
	_check("mobile_close_does_not_emit_reward", dismiss_body.contains("_emit_closed(") and not dismiss_body.contains("_emit_reward(") and not dismiss_body.contains("reward_earned.emit("))
	if Engine.has_singleton("PoingGodotAdMob") or Engine.has_singleton("PoingGodotAdMobRewardedAd"):
		_warn("Native rewarded plugin is loaded, so initialize/load/show were not called. Callback guards below use the GDScript handlers only.")
	var mobile = load("res://scripts/ads/mobile_rewarded_ads.gd").new()
	root.add_child(mobile)
	var rewards := [0]
	var closes := [0]
	var fails := [0]
	mobile.reward_earned.connect(func(_session_id: int) -> void: rewards[0] += 1)
	mobile.ad_closed.connect(func(_session_id: int) -> void: closes[0] += 1)
	mobile.ad_failed.connect(func(_reason: String, _session_id: int) -> void: fails[0] += 1)
	mobile._showing = true
	mobile._on_user_earned_reward(null, 4)
	mobile._on_user_earned_reward(null, 4)
	_check("mobile_duplicate_reward_ignored", int(rewards[0]) == 1, "rewards=%d" % int(rewards[0]))
	mobile._on_user_earned_reward(null, 5)
	_check("mobile_other_session_still_emits", int(rewards[0]) == 2)
	mobile._on_ad_dismissed(4)
	_check("mobile_dismiss_closes_without_second_reward", int(closes[0]) == 1 and int(rewards[0]) == 2)
	mobile._on_ad_failed_to_show(null, 4)
	_check("mobile_show_failure_signal", int(fails[0]) == 1 and int(rewards[0]) == 2)
	mobile._ads_request_allowed = true
	mobile._on_ad_failed_to_load(null)
	mobile._on_ad_failed_to_load(null)
	_check("mobile_load_keeps_retrying", int(mobile._load_failures) == 2 and mobile._retry_pending and int(rewards[0]) == 2)
	mobile._cancel_rewarded_retry()
	await _exercise_reward_lifecycle(mobile, rewards, fails)
	if not Engine.has_singleton("PoingGodotAdMob"):
		mobile._start_sdk()
	else:
		_warn("PoingGodotAdMob is present. _start_sdk was not called, so this process did not initialize the SDK.")
	mobile._on_consent_failure(null)
	_check("consent_error_does_not_start_ads", not mobile._sdk_started and not mobile._ads_request_allowed and not mobile.is_available())
	_check("consent_obtained_allows", MobileScript.consent_status_allows(1) and MobileScript.consent_status_allows(3))
	_check("consent_unknown_or_required_blocks", not MobileScript.consent_status_allows(0) and not MobileScript.consent_status_allows(2) and not MobileScript.consent_status_allows(-1))
	_check("mobile_missing_plugin_does_not_init", not mobile._sdk_started and not mobile.is_available())
	mobile.queue_free()
	var web = load("res://scripts/ads/web_rewarded_ads.gd").new()
	root.add_child(web)
	var web_unavailable := [0]
	web.ad_unavailable.connect(func(_session_id: int) -> void: web_unavailable[0] += 1)
	var web_ready: bool = web.is_available()
	web.show_session(1)
	_check("web_and_desktop_unavailable", not web_ready and int(web_unavailable[0]) == 1)
	web.queue_free()


func _exercise_reward_lifecycle(mobile, rewards: Array, fails: Array) -> void:
	var before := int(rewards[0])
	mobile._retry_delay_scale = 0.0
	mobile._on_ad_failed_to_load(_sdk_error(1, "com.google.admob", "Request Error: No ad to show."))
	_check("ios_no_fill_does_not_pay", int(rewards[0]) == before and mobile._last_failure_kind == "no_fill" and int(mobile._last_error_code) == 1 and not mobile.is_available() and mobile._retry_pending, "kind=%s code=%s" % [mobile._last_failure_kind, mobile._last_error_code])
	await process_frame
	await process_frame
	_check("ios_no_fill_retry_does_not_pay", int(rewards[0]) == before and not mobile._retry_pending and not mobile._loading and mobile._last_failure_kind == "no_fill")
	var shows_before := int(fails[0])
	mobile._on_ad_failed_to_show(_sdk_error(1, "com.google.admob", "Request Error: No ad to show."), 11)
	_check("presentation_no_fill_does_not_pay", int(rewards[0]) == before and int(fails[0]) == shows_before + 1 and mobile._last_failure_kind == "no_fill" and int(mobile._last_error_code) == 1)
	mobile._on_ad_failed_to_load(_sdk_error(3, "com.google.android.gms.ads", "No fill."))
	_check("android_code_3_is_no_fill_and_unpaid", int(rewards[0]) == before and mobile._last_failure_kind == "no_fill" and int(mobile._last_error_code) == 3)
	await process_frame
	await process_frame
	mobile._on_ad_failed_to_load(_sdk_error(3, "", "No fill."))
	_check("internal_code_3_is_not_no_fill", int(rewards[0]) == before and mobile._last_failure_kind == "other" and int(mobile._last_error_code) == 3)
	await process_frame
	mobile._on_ad_failed_to_load(_sdk_error(3, "com.google.admob", "Server error."))
	_check("ios_code_3_is_server_error", int(rewards[0]) == before and mobile._last_failure_kind == "server")
	await process_frame
	await process_frame
	mobile._cancel_rewarded_retry()
	mobile._runtime_platform = "ios"
	mobile._ads_request_allowed = true
	mobile._consent_resolved = true
	mobile._block_reason = ""
	mobile._on_ad_loaded(RewardedAd.new(42))
	_check("retry_load_becomes_ready", mobile.is_available() and int(mobile._load_failures) == 0 and mobile._last_failure_kind == "" and mobile._rewarded_unit() == "ca-app-pub-5190108736982657/2549031818" and int(rewards[0]) == before)
	var missed := [0]
	mobile.ad_unavailable.connect(func(_session_id: int) -> void: missed[0] += 1)
	_check("first_show_consumes_ad", mobile._arm_presentation(8) and not mobile.is_available() and mobile._ad == null and mobile._presented_ad != null)
	_check("second_show_does_not_reuse_ad", not mobile._arm_presentation(8) and not mobile._arm_presentation(9) and int(missed[0]) == 2 and int(rewards[0]) == before)
	mobile._on_user_earned_reward(null, 8)
	mobile._on_user_earned_reward(null, 8)
	_check("consumed_show_pays_once", int(rewards[0]) == before + 1)
	mobile._on_ad_dismissed(8)
	_check("dismiss_after_reward_does_not_pay_again", int(rewards[0]) == before + 1 and mobile._presented_ad == null and not mobile._showing)
	for cycle in 10:
		var session_id := 100 + cycle
		mobile._block_reason = ""
		mobile._ads_request_allowed = true
		mobile._on_ad_loaded(RewardedAd.new(session_id))
		if not mobile._arm_presentation(session_id):
			_check("ten_mobile_cycles_arm", false, "cycle=%d" % cycle)
			mobile._runtime_platform = ""
			mobile._retry_delay_scale = 1.0
			mobile._cancel_rewarded_retry()
			return
		mobile._on_user_earned_reward(null, session_id)
		mobile._on_user_earned_reward(null, session_id)
		mobile._on_ad_dismissed(session_id)
	_check("ten_mobile_cycles_pay_once_each", int(rewards[0]) == before + 11 and mobile._presented_ad == null)
	mobile._runtime_platform = ""
	mobile._retry_delay_scale = 1.0
	mobile._cancel_rewarded_retry()


func _privacy_choices_are_labeled() -> bool:
	var menu := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var game := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var panel := FileAccess.get_file_as_string("res://scenes/menu/consent_debug_panel.gd")
	return (
		menu.contains("PRIVACY CHOICES")
		and game.contains("PRIVACY CHOICES")
		and not menu.contains("AD PRIVACY")
		and not game.contains("AD PRIVACY")
		and menu.contains('monetization_mode() == "diagnostic"')
		and panel.contains("queue_free")
		and panel.contains("GEO_REGULATED_US_STATE")
	)


func _sdk_error(code: int, domain: String, message: String) -> AdError:
	return AdError.new(code, domain, message, null)


func _test_unavailable_at_death(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(6)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.UNAVAILABLE, false, 0.0)
	ads.set_mock_offer_state("unavailable", "NO AD AVAILABLE")
	_offer(game, 6)
	var shows := int(ads.mock_show_count())
	_check("death_without_ad_keeps_yes_disabled", game._coin_offer_open and game._coin_ad_watch.disabled and _note(game) == "NO AD AVAILABLE", _note(game))
	for _press in 3:
		game._coin_ad_watch.pressed.emit()
	_check("death_without_ad_does_not_present", int(ads.mock_show_count()) == shows and int(session.coins) == 6 and not game._coin_reward_claimed and game._coin_ad_watch.disabled)
	var skip: Button = null
	for child in game.overlay.get_children():
		if child is Button and child != game._coin_ad_watch:
			skip = child
	_check("death_without_ad_can_continue", skip != null and not skip.disabled)
	if skip != null:
		skip.pressed.emit()
	_check("death_without_ad_keeps_base_coins", int(session.coins) == 6 and game._wipe_again != null and not game._coin_offer_open and not game._coin_reward_claimed, "wallet=%d" % int(session.coins))
	ads.set_mock_offer_state("", "")
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	await _drop(game)
	session.coins = 0
	session._save()


func _test_platforms() -> void:
	var ios := FileAccess.get_file_as_string("res://scripts/ads/ios_rewarded_ads.gd")
	var android := FileAccess.get_file_as_string("res://scripts/ads/android_rewarded_ads.gd")
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("platforms_share_mobile_provider", ios.contains("extends MobileRewardedAds") and android.contains("extends MobileRewardedAds"))
	_check("desktop_stays_on_test", AdCfg.monetization_mode() == "test" and not AdCfg.is_production_ads())
	_check("packed_ios_mode_is_production", AdCfg.mode_for_platform("ios") == "production")
	_check("packed_android_mode_is_production", AdCfg.mode_for_platform("android") == "production")
	var live_selection := AdCfg.describe_rewarded_selection("production", AdCfg.IOS_REWARDED_UNIT_ID)
	var sample_selection := AdCfg.describe_rewarded_selection("test", AdCfg.IOS_TEST_REWARDED_UNIT_ID)
	_check("selection_log_names_live_ios_unit", live_selection == "ad_mode=production unit=ca-app-pub-5190108736982657/2549031818 unit_kind=live" and AdCfg.rewarded_selection_note("production", AdCfg.IOS_REWARDED_UNIT_ID).contains("Test Ad label") and not live_selection.contains("idfa"))
	_check("selection_log_names_google_sample_unit", sample_selection == "ad_mode=test unit=ca-app-pub-3940256099942544/1712485313 unit_kind=google_sample" and AdCfg.rewarded_selection_note("test", AdCfg.IOS_TEST_REWARDED_UNIT_ID).contains("Google sample"))
	_check("packed_ios_unit_is_production", AdCfg.rewarded_unit_for("ios", AdCfg.mode_for_platform("ios")) == "ca-app-pub-5190108736982657/2549031818" and AdCfg.rewarded_unit_for("ios", AdCfg.mode_for_platform("ios")) == AdCfg.IOS_REWARDED_UNIT_ID and not AdCfg.is_google_test_rewarded_unit(AdCfg.rewarded_unit_for("ios", AdCfg.mode_for_platform("ios"))))
	var diagnostic_note := AdCfg.describe_rewarded_selection("diagnostic", AdCfg.IOS_TEST_REWARDED_UNIT_ID)
	_check("diagnostic_ios_unit_is_google_official", AdCfg.normalize_mode("diagnostic") == "diagnostic" and AdCfg.rewarded_unit_for("ios", "diagnostic") == "ca-app-pub-3940256099942544/1712485313" and AdCfg.rewarded_unit_for("ios", "diagnostic") == AdCfg.IOS_TEST_REWARDED_UNIT_ID and AdCfg.rewarded_unit_for("ios", "production") == AdCfg.IOS_REWARDED_UNIT_ID)
	_check("diagnostic_log_names_mode_and_unit", diagnostic_note == "ad_mode=diagnostic unit=ca-app-pub-3940256099942544/1712485313 unit_kind=google_sample" and AdCfg.rewarded_selection_note("diagnostic", AdCfg.IOS_TEST_REWARDED_UNIT_ID).contains("Internal TestFlight only") and not diagnostic_note.contains("secret") and AdCfg.IOS_APP_ID == "ca-app-pub-5190108736982657~5175195159")
	_check("packed_android_unit_is_production", AdCfg.rewarded_unit_for("android", AdCfg.mode_for_platform("android")) == "ca-app-pub-5190108736982657/3355591884" and AdCfg.rewarded_unit_for("android", AdCfg.mode_for_platform("android")) == AdCfg.ANDROID_REWARDED_UNIT_ID and not AdCfg.is_google_test_rewarded_unit(AdCfg.rewarded_unit_for("android", AdCfg.mode_for_platform("android"))))
	_check("android_test_unit", AdCfg.rewarded_unit_for("android", "test") == AdCfg.ANDROID_TEST_REWARDED_UNIT_ID)
	_check("ios_test_unit", AdCfg.rewarded_unit_for("ios", "test") == AdCfg.IOS_TEST_REWARDED_UNIT_ID)
	_check("ambiguous_mode_is_test", AdCfg.rewarded_unit_for("android", "") == AdCfg.ANDROID_TEST_REWARDED_UNIT_ID and AdCfg.rewarded_unit_for("ios", "release") == AdCfg.IOS_TEST_REWARDED_UNIT_ID)
	_check("android_production_unit_not_requested", AdCfg.rewarded_unit_for("android", "production") == AdCfg.ANDROID_REWARDED_UNIT_ID and AdCfg.rewarded_unit_for("android", "production") != AdCfg.ANDROID_TEST_REWARDED_UNIT_ID)
	_check("ios_production_unit_not_requested", AdCfg.rewarded_unit_for("ios", "production") == AdCfg.IOS_REWARDED_UNIT_ID and AdCfg.rewarded_unit_for("ios", "production") != AdCfg.IOS_TEST_REWARDED_UNIT_ID)
	_check("desktop_production_unit_empty", AdCfg.rewarded_unit_for("windows", "production").is_empty() and AdCfg.rewarded_unit_id().is_empty())
	_check("test_units_are_google", AdCfg.is_google_test_rewarded_unit(AdCfg.IOS_TEST_REWARDED_UNIT_ID) and AdCfg.is_google_test_rewarded_unit(AdCfg.ANDROID_TEST_REWARDED_UNIT_ID) and AdCfg.IOS_TEST_REWARDED_UNIT_ID != AdCfg.ANDROID_TEST_REWARDED_UNIT_ID)
	_check("production_units_distinct", AdCfg.IOS_REWARDED_UNIT_ID.contains("/") and AdCfg.ANDROID_REWARDED_UNIT_ID.contains("/") and not AdCfg.IOS_REWARDED_UNIT_ID.contains("~") and AdCfg.IOS_REWARDED_UNIT_ID != AdCfg.ANDROID_REWARDED_UNIT_ID)
	_check("app_ids_match_project", project.contains(AdCfg.IOS_APP_ID) and project.contains(AdCfg.ANDROID_APP_ID))
	_check("editor_mock_allowed", AdCfg.use_mock_provider())
	var mobile_source := FileAccess.get_file_as_string("res://scripts/ads/mobile_rewarded_ads.gd")
	_check("consent_missing_plugin_blocks", mobile_source.contains("consent plugin is missing. Ads will not be requested."))
	_check("privacy_options_api", mobile_source.contains("func show_privacy_options") and mobile_source.contains("PrivacyOptionsRequirementStatus.REQUIRED") and mobile_source.contains("dropped preloaded rewarded ad") and _privacy_choices_are_labeled())
	var DebugScript := preload("res://scripts/ads/consent_debug.gd")
	var forced: ConsentDebugSettings = DebugScript.settings("diagnostic", DebugScript.GEO_REGULATED_US_STATE, "hashed-device")
	_check("diagnostic_can_force_us_state", forced != null and int(forced.debug_geography) == DebugScript.GEO_REGULATED_US_STATE and forced.test_device_hashed_ids.size() == 1 and str(forced.test_device_hashed_ids[0]) == "hashed-device")
	_check("production_does_not_force_consent_geography", DebugScript.settings("production", DebugScript.GEO_EEA, "hashed-device") == null and DebugScript.settings("test", DebugScript.GEO_EEA, "hashed-device") == null and DebugScript.settings("diagnostic", DebugScript.GEO_DISABLED, "") == null)
	_check("privacy_choice_drops_only_a_preloaded_ad", MobileScript.drop_preloaded_ad(false) and not MobileScript.drop_preloaded_ad(true))
	var probe := MobileScript.new()
	_check("packed_mode_refuses_diagnostic_consent", not probe.configure_diagnostic_consent(DebugScript.GEO_EEA, "hashed-device"))
	probe.free()
	_test_att_policy(mobile_source)
	_warn("iOS and Android use one GDScript provider. The native PoingGodotAdMob singletons are not in this Windows run, so load, show, consent forms, and real callbacks were not executed. No ad request was made. The packed iOS mode selects the production iOS rewarded unit. The packed Android mode selects the production Android rewarded unit. Google's test units remain the test-mode and diagnostic units.")
	_warn("Headless mode cannot confirm the offer artwork's spacing. The Yes and No hotspots, the failure note, and the post-run buttons were exercised. A phone screenshot is still needed for alignment.")


func _test_att_policy(mobile_source: String) -> void:
	var Att := preload("res://scripts/ads/att_authorization.gd")
	const UMP_UNKNOWN := 0
	const UMP_NOT_REQUIRED := 1
	const UMP_REQUIRED := 2
	const UMP_OBTAINED := 3
	_check("first_launch_consent_required_presents_form", Att.next_step(UMP_REQUIRED, true, false, false, Att.Status.NOT_DETERMINED) == "present_form" and not Att.idfa_allowed(Att.Status.NOT_DETERMINED))
	_check("cold_launch_consent_obtained_is_silent", Att.next_step(UMP_OBTAINED, true, false, true, Att.Status.DENIED) == "request_ad" and not Att.should_present_ump_form(UMP_OBTAINED, true, false))
	_check("consent_not_required_is_silent", Att.next_step(UMP_NOT_REQUIRED, true, false, true, Att.Status.UNAVAILABLE) == "request_ad" and not Att.should_present_ump_form(UMP_NOT_REQUIRED, true, false))
	_check("consent_renewal_presents_form", Att.next_step(UMP_REQUIRED, true, false, false, Att.Status.AUTHORIZED) == "present_form")
	_check("tracking_denied_does_not_repeat_form", Att.next_step(UMP_OBTAINED, true, false, true, Att.Status.DENIED) == "request_ad" and Att.ads_allowed(true, Att.Status.DENIED) and not Att.idfa_allowed(Att.Status.DENIED))
	_check("att_allow_requests_ad_with_idfa", Att.next_step(UMP_OBTAINED, true, false, true, Att.Status.AUTHORIZED) == "request_ad" and Att.idfa_allowed(Att.Status.AUTHORIZED))
	_check("ump_denied_holds_ads", Att.next_step(UMP_REQUIRED, false, false, false, Att.Status.DENIED) == "hold_ads" and Att.next_step(UMP_UNKNOWN, false, false, false, Att.Status.AUTHORIZED) == "hold_ads")
	_check("consent_update_failure_is_not_authorization", Att.next_step(UMP_UNKNOWN, false, false, false, Att.Status.UNAVAILABLE) == "hold_ads" and not Att.idfa_allowed(Att.Status.UNAVAILABLE) and Att.next_step(UMP_OBTAINED, true, false, true, Att.Status.UNAVAILABLE) == "request_ad")
	_check("resume_does_not_repeat_obtained_form", Att.next_step(UMP_OBTAINED, true, false, true, Att.Status.NOT_DETERMINED) == "request_ad" and Att.next_step(UMP_REQUIRED, true, true, false, Att.Status.NOT_DETERMINED) == "hold_ads")
	_check("form_available_alone_does_not_present", not Att.should_present_ump_form(UMP_OBTAINED, true, false) and not Att.should_present_ump_form(UMP_NOT_REQUIRED, true, false) and not Att.should_present_ump_form(UMP_REQUIRED, false, false))
	_check("att_status_names", Att.status_name(Att.Status.NOT_DETERMINED) == "not_determined" and Att.status_name(Att.Status.AUTHORIZED) == "authorized" and Att.status_name(Att.Status.DENIED) == "denied" and Att.status_name(Att.Status.RESTRICTED) == "restricted" and Att.status_name(99) == "unavailable")
	var loaded := mobile_source.substr(mobile_source.find("func _on_consent_form_loaded"), 520)
	_check("ump_form_presents_only_when_required", mobile_source.contains("ConsentStatus.REQUIRED") and mobile_source.contains("loading required consent form before the rewarded request") and mobile_source.contains("NOTIFICATION_APPLICATION_RESUMED") and loaded.contains("should_present_ump_form") and not mobile_source.contains("should_present_ump_form(form_available, _ump_form_presented)"))
	_check("consent_requests_do_not_overlap", mobile_source.contains("if _consent_busy or _privacy_form_busy:") and mobile_source.contains("_privacy_form_busy or _showing") and mobile_source.contains("privacy choices ignored while a consent form is already open"))
	_check("manual_privacy_choices_remain", mobile_source.contains("func show_privacy_options") and mobile_source.contains("show_privacy_options_form") and mobile_source.contains("PrivacyOptionsRequirementStatus.REQUIRED"))
	_check("rewarded_init_after_valid_consent", MobileScript.consent_status_allows(UMP_OBTAINED) and MobileScript.consent_status_allows(UMP_NOT_REQUIRED) and not MobileScript.consent_status_allows(UMP_REQUIRED) and mobile_source.contains("_apply_consent_gate()") and mobile_source.contains("func _start_sdk"))
	_check("production_consent_is_not_reset_on_launch", mobile_source.find("consent_information.reset()") == mobile_source.rfind("consent_information.reset()") and mobile_source.find("consent_information.reset()") > mobile_source.find("func configure_diagnostic_consent"))
	_check("ump_form_does_not_grant_att", not mobile_source.contains("Status.AUTHORIZED") and mobile_source.contains("The form result is UMP consent, not Apple's tracking decision.") and not Att.idfa_allowed(Att.Status.UNAVAILABLE) and not Att.idfa_allowed(Att.Status.NOT_DETERMINED))
	var Mobile := preload("res://scripts/ads/mobile_rewarded_ads.gd")
	_check("offer_while_form_pending", Mobile.classify_offer(true, true, false, false, true, true, false, 0, true) == "loading")
	_check("offer_when_att_denied_but_ready", Mobile.classify_offer(true, true, true, true, false, true, false, 0, true) == "ready")
	_check("offer_when_ump_obtained_and_loading", Mobile.classify_offer(true, true, false, true, false, true, true, 0, true) == "loading")
	_check("offer_when_ump_not_required_and_waiting", Mobile.classify_offer(true, true, false, true, false, true, false, 0, true) == "loading")
	_check("offer_when_form_unavailable_and_blocked", Mobile.classify_offer(true, true, false, true, false, false, false, 0, true) == "unavailable")
	_check("offer_when_rewarded_load_failed", Mobile.classify_offer(true, true, false, true, false, true, false, 2, true) == "unavailable")
	_check("offer_retries_after_no_fill", Mobile.classify_offer(true, true, false, true, false, true, false, 2, true, true) == "loading")
	_check("offer_retries_after_network_error", Mobile.classify_offer(true, true, false, true, false, true, false, 1, true, true) == "loading")
	_check("offer_att_denied_still_loads", Mobile.classify_offer(true, true, false, true, false, true, true, 0, true) == "loading")
	_check("offer_hidden_without_mobile_unit", Mobile.classify_offer(false, false, false, true, false, false, false, 0, false) == "hidden")
	_check("no_fill_error_is_not_personal", Mobile.describe_load_error(_load_error_stub()).contains("code=1") and Mobile.describe_load_error(_load_error_stub()).contains("kind=no_fill") and not Mobile.describe_load_error(_load_error_stub()).contains("idfa-secret"))
	_check("ios_error_map", Mobile.load_failure_kind(0, "com.google.admob") == "invalid_request" and Mobile.load_failure_kind(1, "com.google.admob") == "no_fill" and Mobile.load_failure_kind(2, "com.google.admob") == "network" and Mobile.load_failure_kind(3, "com.google.admob") == "server")
	_check("android_no_fill_is_code_3", Mobile.load_failure_kind(3, "com.google.android.gms.ads") == "no_fill" and Mobile.load_failure_kind(1, "com.google.android.gms.ads") == "invalid_request" and Mobile.load_failure_kind(2, "com.google.android.gms.ads") == "network" and Mobile.load_failure_kind(0, "com.google.android.gms.ads") == "other")
	_check("missing_domain_is_not_no_fill", Mobile.load_failure_kind(1, "") == "other" and Mobile.load_failure_kind(3, "") == "other" and Mobile.status_text("unavailable", "other", false) == "NO AD AVAILABLE" and Mobile.status_text("unavailable", "no_fill", false) == Mobile.NO_FILL_NOTICE and Mobile.status_text("unavailable", "server", false) == "SERVER ERROR")
	_check("no_fill_note_is_not_loaded", Mobile.status_text("loading", "no_fill", false) == Mobile.NO_FILL_NOTICE and Mobile.status_text("loading", "no_fill", true) == "AD LOADING" and Mobile.status_text("ready", "no_fill", false) == "")
	var native := {
		"code": 1,
		"domain": "com.google.admob",
		"message": "No ad to show. 12345678-1234-1234-1234-123456789abc",
		"cause": {"code": 9, "domain": "underlying.domain", "message": "adapter failed", "cause": null},
		"response_info": {
			"response_id": "resp-9",
			"mediation_adapter_class_name": "GADMAdapterGoogleAdMobAds",
			"adapter_responses": [{
				"ad_source_name": "AdMob Network",
				"adapter_class_name": "GADMAdapterGoogleAdMobAds",
				"ad_source_id": "secret-source",
				"ad_error": {"code": 1, "domain": "com.google.admob", "message": "no fill"},
			}],
			"response_extras": {"advertising_id": "idfa-secret"},
		},
	}
	var native_text := Mobile.describe_load_error(native)
	_check("native_error_keeps_public_fields", native_text.contains("code=1") and native_text.contains("domain=com.google.admob") and native_text.contains("kind=no_fill") and native_text.contains("response_id=resp-9") and native_text.contains("cause_code=9") and native_text.contains("cause_domain=underlying.domain") and native_text.contains("source=AdMob Network"), native_text)
	_check("native_error_hides_identifiers", native_text.contains("[redacted]") and not native_text.contains("12345678-1234-1234-1234-123456789abc") and not native_text.contains("idfa-secret") and not native_text.contains("secret-source"), native_text)
	_check("backoff_keeps_sdk_no_fill_note", Mobile.classify_offer(true, true, false, true, false, true, false, 1, true, true) == "loading" and Mobile.status_text("loading", "no_fill", false) == Mobile.NO_FILL_NOTICE)
	_check("in_flight_request_says_loading", Mobile.classify_offer(true, true, false, true, false, true, true, 1, true, false) == "loading" and Mobile.status_text("loading", "no_fill", true) == "AD LOADING")
	var noted := Mobile.new()
	noted._remember_ad_error(native)
	_check("stored_error_is_the_sdk_no_fill", noted._last_failure_kind == "no_fill" and noted._last_error_domain == "com.google.admob" and int(noted._last_error_code) == 1 and noted._last_error_detail.contains("response_id=resp-9") and not noted._last_error_detail.contains("idfa-secret"))
	noted.free()
	var late := Mobile.new()
	late._load_generation = 4
	late._on_ad_failed_to_load(_sdk_error(1, "com.google.admob", "No ad to show."), 2)
	_check("late_failure_is_ignored", late._load_failures == 0 and late._last_failure_kind == "" and not late._retry_pending)
	late._runtime_platform = "ios"
	late._ads_request_allowed = true
	late._consent_resolved = true
	late._on_ad_loaded(RewardedAd.new(70), 4)
	var kept: RewardedAd = late._ad
	late._on_ad_loaded(RewardedAd.new(71), 1)
	_check("late_load_does_not_replace_ad", late._ad == kept and late.is_available())
	late._load_generation = 5
	late._on_ad_loaded(RewardedAd.new(72), 5)
	_check("current_generation_replaces_loaded_ad", late._ad != kept and late._ad != null and late.is_available())
	late.free()
	_check("retry_backoff_is_bounded", Mobile.retry_delay_for_failure(1) == 8.0 and Mobile.retry_delay_for_failure(2) == 16.0 and Mobile.retry_delay_for_failure(8) == 30.0)
	var AdsScript = load("res://autoload/rewarded_ads.gd")
	_check("timing_elapsed_is_monotonic", AdsScript.elapsed_usec(1000, 1600) == 600 and AdsScript.elapsed_usec(1600, 1000) == 0)
	_check("consent_error_keeps_code", Mobile.describe_form_error(null).contains("code=unknown"))
	var game_source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var show := game_source.substr(game_source.find("func _show_coin_ad"), 4000)
	var died_at := game_source.find("func _on_player_died")
	var persist_at := game_source.find("func _persist_death_result")
	var died := game_source.substr(died_at, persist_at - died_at)
	var watch := game_source.substr(game_source.find("func _begin_death_watch"), 900)
	var release := game_source.substr(game_source.find("func _release_death_and_nudge"), 420)
	var persist_fn := game_source.substr(persist_at, game_source.find("\nfunc ", persist_at + 1) - persist_at)
	_check("offer_paints_before_ad_request", show.find("offer_visible") != -1 and show.find("offer_visible") < show.find("nudge_offer_load") and game_source.contains("const DEATH_CARD_DELAY := 0.22") and died.contains("_begin_death_watch()") and not died.contains("_persist_death_result") and not died.contains("record_run(") and watch.contains("set_load_hold(true)") and persist_fn.find("begin_save_batch") != -1 and persist_fn.find("begin_save_batch") < persist_fn.find("record_run(") and persist_fn.find("record_run(") < persist_fn.find("end_save_batch") and release.find("_end_death_hold()") != -1 and release.find("_end_death_hold()") < release.find("nudge_offer_load") and game_source.contains("[death] frame n=%d"))
	var physics_at := game_source.find("func _physics_process")
	var physics_end := game_source.find("\nfunc ", physics_at + 1)
	var physics := game_source.substr(physics_at, physics_end - physics_at)
	var after := game_source.substr(game_source.find("func _after_death"), 900)
	_check("tumble_skips_pipe_spawn", physics.find("if _death_tumble:") != -1 and physics.find("if _death_tumble:") < physics.find("if _can_spawn_pipes():") and physics.find("if _can_spawn_pipes():") < physics.find("_spawn_pipes()"))
	_check("dive_death_halts_before_card", died.contains("_halt_dive()") and died.contains("_death_tumble = true") and died.find("_halt_dive()") < died.find("create_timer"))
	_check("daily_death_still_shows_results", after.contains("practice_daily") and after.contains("_show_over"))
	_check("death_log_is_one_summary", game_source.contains("[death] frame n=%d") and not game_source.contains("_death_log_left"))
	var mobile_load := Mobile.new()
	mobile_load._loading = true
	mobile_load._load_rewarded()
	_check("loading_blocks_second_request", mobile_load._loading and not mobile_load._load_after_hold)
	mobile_load._loading = false
	mobile_load._load_hold = true
	mobile_load._load_rewarded()
	_check("hold_defers_without_a_second_request", mobile_load._load_after_hold and not mobile_load._loading)
	mobile_load.free()
	_check("wiped_out_keeps_offer_while_loading", game_source.contains("offer_phase() != \"hidden\"") and game_source.contains("AD LOADING") and game_source.contains("NO AD AVAILABLE"))
	var load_fn := mobile_source.substr(mobile_source.find("func _load_rewarded"), 2200)
	var watch_fn := game_source.substr(game_source.find("func _watch_coin_ad"), 900)
	_check("request_cancels_pending_retry", load_fn.find("_cancel_rewarded_retry()") != -1 and load_fn.find("_cancel_rewarded_retry()") < load_fn.find("_loader.load("))
	_check("rewarded_request_asks_for_non_personalized", load_fn.find("_rewarded_request()") != -1 and mobile_source.find("request.extras = {\"npa\": npa_extra(_platform_name())}") != -1 and Mobile.npa_extra("android") == 1 and str(Mobile.npa_extra("ios")) == "1" and mobile_source.find("gad_rdp") == -1 and mobile_source.find("privacy/tracking_enabled=false") == -1)
	var nudge := Mobile.new()
	nudge._runtime_platform = "ios"
	nudge._ads_request_allowed = true
	nudge._sdk_started = true
	nudge._sdk_initialized = true
	nudge._retry_pending = true
	nudge._retry_token = 3
	nudge._load_failures = 1
	nudge._last_failure_kind = "no_fill"
	nudge.nudge_offer_load()
	_check("nudge_keeps_no_fill_backoff", nudge._retry_pending and nudge._retry_token == 3 and not nudge._loading and nudge._load_generation == 0)
	nudge._sdk_initialized = false
	nudge._retry_pending = false
	nudge.nudge_offer_load()
	_check("nudge_before_init_does_not_request", not nudge._loading and nudge._load_generation == 0 and nudge._sdk_started)
	nudge._load_rewarded()
	_check("load_waits_for_sdk_initialization", not nudge._loading and nudge._load_generation == 0)
	nudge.free()
	_check("retry_stops_when_provider_leaves_tree", mobile_source.contains("func _exit_tree()") and mobile_source.contains("not is_inside_tree()"))
	_check("yes_without_ad_logs_and_does_not_show", watch_fn.contains("log_unready_press()") and watch_fn.find("log_unready_press()") < watch_fn.find("show_session("))
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	var ios_plugin := FileAccess.get_file_as_string("res://addons/admob/ios/bin/ads/poing_godot_admob_ads.gd")
	_check("ios_tracking_declaration_present", preset.contains("NSUserTrackingUsageDescription") and preset.contains("Ads are not personalized.") and preset.contains("privacy/tracking_enabled=true") and preset.contains("privacy/collected_data/device_id/used_for_tracking=true") and preset.contains("privacy/collected_data/advertising_data/used_for_tracking=true") and ios_plugin.contains("AppTrackingTransparency.framework") and ios_plugin.contains("SKAdNetworkItems"))
	var consent_fn := mobile_source.substr(mobile_source.find("func _on_consent_success"), 1800)
	var att_hold := consent_fn.find("The ATT answer is recorded before the rewarded request")
	var consent_gate := consent_fn.find("_apply_consent_gate")
	_check("att_answer_precedes_the_rewarded_request", att_hold != -1 and consent_gate != -1 and att_hold < consent_gate)


func _test_shared_sequences() -> void:
	var session = _session()
	var prior_mode := str(session.match_mode)
	var backend_src := FileAccess.get_file_as_string("res://autoload/backend.gd")
	var mobile_src := FileAccess.get_file_as_string("res://scripts/ads/mobile_rewarded_ads.gd")
	_check("daily_server_does_not_touch_ads", not backend_src.contains("RewardedAds") and not backend_src.contains("MobileAds"))
	_check("request_log_names_mode_time_and_disposal", mobile_src.contains("rewarded request started. t=") and mobile_src.contains("rewarded nudge skipped") and mobile_src.contains("sdk init skipped") and mobile_src.contains("rewarded ad disposed") and mobile_src.contains("response_id=") and mobile_src.contains("_last_request_unix"))
	var menu_src := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var game_src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var panel_src := FileAccess.get_file_as_string("res://scenes/menu/ad_diagnostics_panel.gd")
	_check("phone_can_open_and_copy_the_report", menu_src.contains("AdDiagnosticsButton") and game_src.contains("AdDiagnosticsButton") and menu_src.contains(".offered()") and game_src.contains(".offered()") and panel_src.contains("clipboard_set") and panel_src.contains("diagnostic_report") and panel_src.contains("monetization_mode() == \"diagnostic\"") and not panel_src.contains("access_token") and not panel_src.contains("player_id"))
	session.match_mode = "unlimited"
	var mobile := MobileScript.new()
	root.add_child(mobile)
	mobile._runtime_platform = "ios"
	mobile._ads_request_allowed = true
	mobile._consent_resolved = true
	mobile._sdk_started = true
	mobile._sdk_initialized = true
	mobile._retry_delay_scale = 0.0
	_check("fresh_unlimited_has_no_carried_failure", mobile._last_failure_kind == "" and mobile._request_serial == 0 and not mobile.is_available() and not mobile._loading)
	mobile._load_generation = 1
	var loaded := RewardedAd.new(11)
	mobile._on_ad_loaded(loaded, 1)
	_check("fresh_unlimited_load_is_ready", mobile.is_available() and mobile._ad == loaded and mobile._last_failure_kind == "" and mobile.offer_status_text() == "")
	session.match_mode = "daily"
	mobile.nudge_offer_load()
	_check("daily_reuses_loaded_unlimited_ad", mobile._ad == loaded and mobile._request_serial == 0 and mobile._load_generation == 1 and mobile.is_available())
	session.match_mode = "unlimited"
	mobile.nudge_offer_load()
	_check("unlimited_reuses_loaded_daily_ad", mobile._ad == loaded and not mobile._loading and mobile._request_serial == 0)
	mobile._ad = null
	mobile._load_generation = 2
	mobile._on_ad_failed_to_load(_sdk_error(1, "com.google.admob", "Request Error: No ad to show."), 2)
	var token := int(mobile._retry_token)
	var serial := int(mobile._request_serial)
	session.match_mode = "unlimited"
	mobile.nudge_offer_load()
	_check("unlimited_after_daily_nofill_keeps_one_retry", mobile._retry_pending and int(mobile._retry_token) == token and not mobile._loading and int(mobile._request_serial) == serial and mobile._last_failure_kind == "no_fill" and not mobile.is_available())
	var failed_report := mobile.diagnostic_report()
	_check("nofill_report_has_sdk_fields", failed_report.contains("error_code=1") and failed_report.contains("error_domain=com.google.admob") and failed_report.contains("error_message=Request Error: No ad to show.") and failed_report.contains("retry_seconds=") and failed_report.contains("mode=unlimited") and failed_report.contains("consent=") and failed_report.contains("sdk=") and not failed_report.contains("offline-test-token") and not failed_report.contains("11111111-1111-4111-8111-111111111111"), failed_report)
	mobile._cancel_rewarded_retry()
	mobile._load_generation = 3
	mobile._on_ad_loaded(RewardedAd.new(12), 3)
	_check("later_load_clears_stale_nofill", mobile.is_available() and mobile._last_failure_kind == "" and mobile.offer_status_text() == "")
	var ready_report := mobile.diagnostic_report()
	_check("load_report_records_success", ready_report.contains("loads=2") and ready_report.contains("readiness=ready") and ready_report.contains("sdk=initialized") and not ready_report.contains("last_load=none") and ready_report.contains("error_code=none") and not ready_report.contains("access_token"), ready_report)
	mobile._loading = true
	var blocked := int(mobile._request_serial)
	mobile._load_rewarded()
	_check("second_request_stays_blocked", mobile._loading and int(mobile._request_serial) == blocked and mobile._load_generation == 3)
	mobile._start_sdk()
	_check("resume_does_not_initialize_sdk_again", mobile._sdk_started and int(mobile._request_serial) == blocked)
	mobile.free()
	var restarted := MobileScript.new()
	_check("restart_drops_nofill_state", restarted._last_failure_kind == "" and restarted._request_serial == 0 and not restarted._sdk_started and not restarted._retry_pending and not restarted.is_available())
	restarted.free()
	session.match_mode = prior_mode


func _test_ui_notes(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(1)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.FAILED, false, 0.0)
	_offer(game, 1)
	var buttons := 0
	for child in game.overlay.get_children():
		if child is Button and str(child.name) != "AdDiagnosticsButton":
			buttons += 1
	_check("ui_two_choices", buttons == 2 and game.overlay.visible)
	game._coin_ad_watch.pressed.emit()
	await process_frame
	_check("ui_failure_restores_yes", game.overlay.visible and not game._coin_ad_watch.disabled and _note(game) == "NO AD AVAILABLE")
	game._coin_ad_watch.pressed.emit()
	_check("ui_retry_after_failure_keeps_base", ads.mock_show_count() == 2 and int(session.coins) == 1, "shows=%d wallet=%d" % [ads.mock_show_count(), int(session.coins)])
	await _drop(game)
	session.coins = 0
	session._save()


func _test_offer_enables_after_load(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(4)
	var game := _boot()
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	ads.set_mock_offer_state("loading", MobileScript.NO_FILL_NOTICE)
	_offer(game, 4)
	_check("visible_offer_shows_no_fill", game._coin_offer_open and game._coin_ad_watch.disabled and game._coin_ad_watch.mouse_filter == Control.MOUSE_FILTER_IGNORE and _note(game) == MobileScript.NO_FILL_NOTICE.to_upper(), _note(game))
	var shows_while_blocked := int(ads.mock_show_count())
	var wallet_while_blocked := int(session.coins)
	for _press in 5:
		game._coin_ad_watch.pressed.emit()
	_check("no_fill_press_does_not_present", int(ads.mock_show_count()) == shows_while_blocked and int(session.coins) == wallet_while_blocked and not game._coin_reward_claimed and game._coin_ad_watch.disabled and _note(game) == MobileScript.NO_FILL_NOTICE.to_upper(), "shows=%d wallet=%d note=%s" % [ads.mock_show_count(), int(session.coins), _note(game)])
	var card: Node = game.overlay
	var started := Time.get_ticks_usec()
	ads.set_mock_offer_state("loading", "AD LOADING")
	await process_frame
	_check("visible_offer_stays_loading", game.overlay == card and game._coin_ad_watch.disabled and _note(game) == "AD LOADING" and Time.get_ticks_usec() - started < 200000, _note(game))
	var before := int(session.coins)
	ads.set_mock_offer_state("ready", "")
	await process_frame
	_check("late_load_enables_checkmark", not game._coin_ad_watch.disabled and game._coin_ad_watch.mouse_filter == Control.MOUSE_FILTER_STOP and _note(game) == "" and int(session.coins) == before, _note(game))
	game._coin_ad_watch.pressed.emit()
	await process_frame
	await process_frame
	_check("late_load_show_pays_once", ads.mock_show_count() == 1 and int(session.coins) == 8 and game._coin_reward_claimed, "wallet=%d shows=%d" % [int(session.coins), ads.mock_show_count()])
	ads.set_mock_offer_state("", "")
	await _drop(game)
	session.coins = 0
	session._save()


func _test_repeat_cycles(ads: Node) -> void:
	var session = _session()
	session.coins = 0
	session.add_coins(4)
	var game := _boot()
	var bound := 0
	game._bind_rewarded_ads()
	for conn in root.get_node("RewardedAds").reward_earned.get_connections():
		if conn.callable.get_object() == game:
			bound += 1
	_check("reward_signal_bound_once", bound == 1, "binds=%d" % bound)
	ads.set_mock_offer_state("ready", "")
	ads.set_mock_outcome(Mock.Outcome.SUCCESS, false, 0.0)
	var shows := int(ads.mock_show_count())
	for _i in 10:
		_offer(game, 4)
		game._coin_ad_watch.pressed.emit()
		game._coin_ad_watch.pressed.emit()
		await process_frame
		await process_frame
	_check("ten_cycles_pay_once_each", int(session.coins) == 44 and int(ads.mock_show_count()) == shows + 10, "wallet=%d shows=%d" % [int(session.coins), int(ads.mock_show_count())])
	session._load()
	_check("ten_cycles_persist", int(session.coins) == 44, "wallet=%d" % int(session.coins))
	await _drop(game)
	session.coins = 0
	session._save()


func _test_death_overlay_budget(ads: Node) -> void:
	var game := _boot()
	game.course = Node2D.new()
	game.add_child(game.course)
	game.started = true
	game.finished = false
	game.scroll = 0.0
	game.spawn_index = 0
	game._death_tumble = true
	game._physics_process(1.0 / 60.0)
	_check("tumble_keeps_the_fall_and_skips_spawn", game.scroll > 0.0 and game.spawn_index == 0, "scroll=%f spawn=%d" % [game.scroll, game.spawn_index])
	game._death_tumble = false
	var sprites = root.get_node("/root/Sprites")
	sprites.remember("coin_ad_overlay", load("res://assets/sprites/coin_ad_overlay.png"))
	var Feedback = preload("res://scripts/button_feedback.gd")
	var worst_show := 0
	var worst_pump := 0
	var scanned := false
	var cards := 0
	var nodes_after_one := 0
	for i in 10:
		var pixels := int(Feedback.main_thread_pixels)
		var started := Time.get_ticks_usec()
		_offer(game, 3)
		var show_us := Time.get_ticks_usec() - started
		if show_us > worst_show:
			worst_show = show_us
		if int(Feedback.main_thread_pixels) != pixels:
			scanned = true
		await process_frame
		await process_frame
		if int(Feedback.last_pump_usec) > worst_pump:
			worst_pump = int(Feedback.last_pump_usec)
		cards = 0
		for child in game.get_children():
			if child is CanvasLayer and int(child.layer) == 40:
				cards += 1
		if i == 0:
			nodes_after_one = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	print("[admob-test] overlay_show_max_us=%d plate_pump_max_us=%d nodes=%d->%d" % [worst_show, worst_pump, nodes_after_one, nodes_after])
	_check("ten_overlays_do_not_scan_on_show", not scanned and cards == 1, "cards=%d" % cards)
	_check("ten_overlays_keep_one_card", cards == 1, "cards=%d" % cards)
	_check("ten_overlays_do_not_accumulate_nodes", nodes_after < nodes_after_one + 40, "%d -> %d" % [nodes_after_one, nodes_after])
	_check("overlay_show_is_bounded", worst_show < 80000, str(worst_show))
	_check("plate_slice_is_bounded", worst_pump < 20000, str(worst_pump))
	Feedback.defer_heavy_plates = false
	await _drop(game)


class DeadNet:
	var calls := 0

	func cancel() -> void:
		pass

	func is_ready() -> bool:
		return true

	func auth_headers(_access_token: String = "") -> PackedStringArray:
		return PackedStringArray()

	func request_json(_method: String, _url: String, _headers: PackedStringArray, _body: String = "") -> Dictionary:
		calls += 1
		return {
			"ok": false,
			"status": 0,
			"data": null,
			"error": "blocked",
			"godot_http_result": HTTPRequest.RESULT_CANT_CONNECT,
		}

	func request_json_independent(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return request_json(method, url, headers, body)


func _load_error_stub() -> Dictionary:
	return {
		"code": 1,
		"domain": "com.google.admob",
		"message": "No ad to show.",
		"cause": null,
		"response_info": {
			"response_id": "response-1",
			"mediation_adapter_class_name": "GADMAdapterGoogleAdMobAds",
			"adapter_responses": [],
			"response_extras": {"advertising_id": "idfa-secret"},
		},
	}
