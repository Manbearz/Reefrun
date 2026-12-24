extends Node

signal reward_earned(session_id: int)
signal ad_closed(session_id: int)
signal ad_failed(reason: String, session_id: int)
signal ad_unavailable(session_id: int)
signal privacy_options_changed(required: bool)
signal availability_changed

const AdCfg := preload("res://scripts/ads/ad_config.gd")
const MockScript := preload("res://scripts/ads/mock_rewarded_ads.gd")
const WebScript := preload("res://scripts/ads/web_rewarded_ads.gd")
const IosScript := preload("res://scripts/ads/ios_rewarded_ads.gd")
const AndroidScript := preload("res://scripts/ads/android_rewarded_ads.gd")

var _timing_origin_usec := 0
var _provider: RewardedAdProvider
var _death_notes := PackedStringArray()


static func elapsed_usec(origin_usec: int, now_usec: int) -> int:
	return maxi(now_usec - origin_usec, 0)


func mark_timing(event: String) -> void:
	var now := Time.get_ticks_usec()
	if _timing_origin_usec <= 0 or event == "death":
		_timing_origin_usec = now
	print("[ReefRun ads] timing %s +%d us" % [event, elapsed_usec(_timing_origin_usec, now)])


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_provider = _make_provider()
	add_child(_provider)
	_provider.reward_earned.connect(func(session_id: int): reward_earned.emit(session_id))
	_provider.ad_closed.connect(func(session_id: int): ad_closed.emit(session_id))
	_provider.ad_failed.connect(func(reason: String, session_id: int): ad_failed.emit(reason, session_id))
	_provider.ad_unavailable.connect(func(session_id: int): ad_unavailable.emit(session_id))
	# The autoload outlives the results scene. A later earned callback still
	# reaches this handler after the game node is freed.
	reward_earned.connect(_apply_pending_reward)
	ad_closed.connect(_note_pending_closed)
	ad_failed.connect(_note_pending_failed)
	ad_unavailable.connect(_note_pending_unavailable)
	if _provider.has_signal("privacy_options_changed"):
		_provider.privacy_options_changed.connect(func(required: bool): privacy_options_changed.emit(required))
	if _provider.has_signal("availability_changed"):
		_provider.availability_changed.connect(func(): availability_changed.emit())


func is_rewarded_ad_available() -> bool:
	return _provider != null and _provider.is_available()


func offer_phase() -> String:
	if _provider != null and _provider.has_method("offer_phase"):
		return str(_provider.offer_phase())
	if is_rewarded_ad_available():
		return "ready"
	return "hidden"


func offer_failure_code() -> String:
	if _provider != null and _provider.has_method("offer_failure_code"):
		return str(_provider.offer_failure_code())
	return ""


func diagnostic_report() -> String:
	if _provider != null and _provider.has_method("diagnostic_report"):
		return str(_provider.diagnostic_report())
	return "ReefRun ad diagnostics\nprovider=missing"


func offer_status_text() -> String:
	if _provider != null and _provider.has_method("offer_status_text"):
		return str(_provider.offer_status_text())
	return ""


func set_mock_offer_state(phase: String, status: String) -> void:
	if _provider != null and _provider.has_method("set_offer_state"):
		_provider.set_offer_state(phase, status)


func log_unready_press() -> void:
	if _provider != null and _provider.has_method("log_unready_press"):
		_provider.log_unready_press()


func nudge_offer_load() -> void:
	if _provider != null and _provider.has_method("nudge_offer_load"):
		_provider.nudge_offer_load()


func set_load_hold(hold: bool) -> void:
	if _provider != null and _provider.has_method("set_load_hold"):
		_provider.set_load_hold(hold)


func note_death(what: String) -> void:
	if what.is_empty():
		return
	_death_notes.append(what)
	if _death_notes.size() > 24:
		_death_notes.remove_at(0)


func take_death_notes() -> String:
	if _death_notes.is_empty():
		return ""
	var text := ",".join(_death_notes)
	_death_notes = PackedStringArray()
	return text


func is_show_active() -> bool:
	return _provider != null and _provider.is_show_active()


func privacy_options_required() -> bool:
	return _provider != null and _provider.privacy_options_required()


func show_privacy_options() -> void:
	if _provider != null:
		_provider.show_privacy_options()


func configure_diagnostic_consent(geography: int, device_id: String) -> bool:
	if _provider != null and _provider.has_method("configure_diagnostic_consent"):
		return bool(_provider.configure_diagnostic_consent(geography, device_id))
	return false


func begin_show_session() -> int:
	if _provider == null:
		return 0
	return _provider.begin_show_session()


func show_session(session_id: int) -> void:
	if _provider == null or session_id <= 0:
		ad_unavailable.emit(session_id)
		return
	if not _provider.is_available():
		ad_unavailable.emit(session_id)
		return
	_provider.show_session(session_id)


func show_rewarded_ad() -> int:
	var session_id := begin_show_session()
	show_session(session_id)
	return session_id


func mock_show_count() -> int:
	if _provider == null or _provider.get_script() != MockScript:
		return 0
	return int(_provider.show_calls)


func set_mock_outcome(outcome: int, duplicate_reward := false, delay := 0.0) -> bool:
	if _provider == null or _provider.get_script() != MockScript:
		return false
	_provider.mark_scripted(outcome, duplicate_reward, delay)
	return true


func prepare_interactive_simulator() -> bool:
	if not AdCfg.development_reward_simulator():
		return false
	if _provider == null or _provider.get_script() != MockScript:
		return false
	_provider.prepare_interactive()
	return true


func simulator_button(action: String) -> BaseButton:
	if _provider == null or _provider.get_script() != MockScript:
		return null
	return _provider.simulator_button(action)


# Memory only. A process kill drops an unpaid snapshot. Nothing here is written
# until a real earned callback passes accept_reward_grant and add_coins.
var _pending_session := 0
var _pending_bonus := 0
var _pending_key := ""
var _pending_player := ""
var _pending_applied := false
var _pending_saved := false
var _pending_reconcile_msec := 15000
var _pending_show_timeout := 45.0
var _pending_hard_cap := 180.0
var _pending_watch_msec := 0
var _pending_armed := false
var _pending_left_msec := 0
var _pending_mark_msec := 0
var _pending_timer_token := 0
var _pending_clock_paused := false
var _last_reward_session := 0
var _last_reward_ok := false


func testing_release_pending() -> void:
	# Editor runs only. Exported gameplay cannot clear an unpaid reward this way.
	if not OS.has_feature("editor") or OS.has_feature("template"):
		return
	_drop_pending(0)


func blocks_new_show() -> bool:
	if is_show_active():
		return true
	return _pending_payable()


func open_pending(session_id: int, bonus: int, player_id: String, grant_key: String, reconcile_msec: int, show_timeout: float, hard_cap: float) -> bool:
	if session_id <= 0 or blocks_new_show():
		return false
	_pending_timer_token += 1
	_pending_session = session_id
	_pending_bonus = maxi(bonus, 0)
	_pending_key = grant_key
	_pending_player = player_id.strip_edges()
	_pending_applied = false
	_pending_saved = false
	_pending_reconcile_msec = maxi(reconcile_msec, 0)
	_pending_show_timeout = maxf(show_timeout, 0.0)
	_pending_hard_cap = maxf(hard_cap, 0.0)
	_pending_watch_msec = Time.get_ticks_msec()
	_pending_armed = false
	_pending_left_msec = 0
	_pending_mark_msec = 0
	_schedule_pending_watchdog(session_id)
	return true


func pending_matches(session_id: int) -> bool:
	return session_id > 0 and session_id == _pending_session and _pending_payable()


func last_reward_applied(session_id: int) -> bool:
	return _last_reward_ok and session_id == _last_reward_session


func arm_pending(session_id: int, reconcile_msec: int, _force: bool) -> void:
	if session_id <= 0 or session_id != _pending_session or _pending_applied or _pending_armed:
		return
	# A visible native ad still owns this session. The 15s window starts after
	# it dismisses. Skip cannot dismiss the ad or start that window early.
	if is_show_active():
		return
	var window := reconcile_msec if reconcile_msec >= 0 else _pending_reconcile_msec
	if window <= 0:
		_expire_pending(session_id, _pending_timer_token)
		return
	_pending_reconcile_msec = window
	_pending_left_msec = window
	_pending_mark_msec = Time.get_ticks_msec()
	_pending_armed = true
	_schedule_pending_reconcile(session_id)


func pause_reward_clock() -> void:
	if _pending_clock_paused:
		return
	_settle_pending_clock()
	_pending_clock_paused = true
	_pending_timer_token += 1


func resume_reward_clock() -> void:
	if not _pending_clock_paused:
		return
	_pending_clock_paused = false
	if _pending_armed and _pending_session > 0 and not _pending_applied:
		_pending_mark_msec = Time.get_ticks_msec()
		_schedule_pending_reconcile(_pending_session)
	elif _pending_session > 0 and not _pending_applied and not _pending_armed:
		_schedule_pending_watchdog(_pending_session)


func _notification(what: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		pause_reward_clock()
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		resume_reward_clock()


func _pending_payable() -> bool:
	if _pending_session <= 0 or _pending_applied:
		return false
	if not _pending_armed:
		return true
	_settle_pending_clock()
	return _pending_left_msec > 0


func _apply_pending_reward(session_id: int) -> void:
	_last_reward_session = session_id
	_last_reward_ok = false
	if session_id <= 0 or session_id != _pending_session:
		return
	if _pending_applied:
		if _pending_key != "":
			GameSession.confirm_reward_save()
		return
	if not _pending_payable():
		return
	if _pending_player != "" and GameSession.player_id.strip_edges() != _pending_player:
		return
	_pending_applied = true
	_last_reward_ok = true
	_pending_timer_token += 1
	var bonus := _pending_bonus
	var key := _pending_key
	if GameSession.practice_daily or GameSession.diagnostic_daily_active() or GameSession.profile_save_blocked():
		bonus = 0
	if bonus > 0 and key != "":
		if GameSession.accept_reward_grant(key):
			GameSession.add_coins(bonus)
		_pending_saved = GameSession.confirm_reward_save()
		if _pending_saved:
			print("[ReefRun ads] bonus saved %d. wallet %d" % [bonus, GameSession.coins])
		else:
			print("[ReefRun ads] bonus pending save %d. wallet %d" % [bonus, GameSession.coins])
	else:
		_pending_saved = false
	if not is_show_active():
		_release_pending_native(session_id)


func _note_pending_closed(session_id: int) -> void:
	if session_id != _pending_session:
		return
	if _pending_applied:
		_release_pending_native(session_id)
		return
	# Dismissal is not a grant. The earned callback can still arrive.
	arm_pending(session_id, _pending_reconcile_msec, false)


func _note_pending_failed(_reason: String, session_id: int) -> void:
	_drop_pending(session_id)


func _note_pending_unavailable(session_id: int) -> void:
	_drop_pending(session_id)


func _drop_pending(session_id: int) -> void:
	if session_id != 0 and session_id != _pending_session:
		return
	if _pending_applied:
		return
	var closing := _pending_session
	_pending_timer_token += 1
	_pending_session = 0
	_pending_bonus = 0
	_pending_armed = false
	_pending_left_msec = 0
	_release_pending_native(closing)


func _schedule_pending_watchdog(session_id: int) -> void:
	if session_id != _pending_session or _pending_applied:
		return
	_pending_timer_token += 1
	var token := _pending_timer_token
	var wait := maxf(_pending_show_timeout, 0.05)
	var timer := get_tree().create_timer(wait, true)
	timer.timeout.connect(_on_pending_watchdog.bind(session_id, token), CONNECT_ONE_SHOT)


func _on_pending_watchdog(session_id: int, token: int) -> void:
	if token != _pending_timer_token or session_id != _pending_session or _pending_applied:
		return
	if _pending_clock_paused:
		return
	var elapsed := 0.0
	if _pending_watch_msec > 0:
		elapsed = float(Time.get_ticks_msec() - _pending_watch_msec) / 1000.0
	if is_show_active() and elapsed < _pending_hard_cap:
		_schedule_pending_watchdog(session_id)
		return
	if is_show_active():
		# The native ad is still up. Do not grant, dismiss, or replace it.
		return
	arm_pending(session_id, _pending_reconcile_msec, false)


func _schedule_pending_reconcile(session_id: int) -> void:
	_pending_timer_token += 1
	var token := _pending_timer_token
	var wait := maxf(float(_pending_left_msec) / 1000.0, 0.05)
	var timer := get_tree().create_timer(wait, true)
	timer.timeout.connect(_on_pending_reconcile.bind(session_id, token), CONNECT_ONE_SHOT)


func _on_pending_reconcile(session_id: int, token: int) -> void:
	if token != _pending_timer_token or session_id != _pending_session or _pending_applied:
		return
	if _pending_clock_paused:
		return
	_settle_pending_clock()
	if _pending_left_msec > 0:
		_schedule_pending_reconcile(session_id)
		return
	_expire_pending(session_id, token)


func _settle_pending_clock() -> void:
	if not _pending_armed or _pending_clock_paused:
		return
	var now := Time.get_ticks_msec()
	var elapsed := maxi(now - _pending_mark_msec, 0)
	_pending_mark_msec = now
	_pending_left_msec = maxi(_pending_left_msec - elapsed, 0)


func _expire_pending(session_id: int, token: int) -> void:
	if token != _pending_timer_token or session_id != _pending_session or _pending_applied:
		return
	_pending_timer_token += 1
	_pending_session = 0
	_pending_bonus = 0
	_pending_armed = false
	_pending_left_msec = 0
	_release_pending_native(session_id)


func _release_pending_native(session_id: int) -> void:
	if _provider != null and _provider.has_method("release_reward_session"):
		_provider.release_reward_session(session_id)


func _make_provider() -> RewardedAdProvider:
	if AdCfg.use_mock_provider():
		return MockScript.new()
	if OS.has_feature("web"):
		return WebScript.new()
	if OS.has_feature("ios"):
		return IosScript.new()
	if OS.has_feature("android"):
		return AndroidScript.new()
	return WebScript.new()
