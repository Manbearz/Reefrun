extends Node

const NAME_MAX_LEN := 7

const MODE_UNLIMITED := "unlimited"
const MODE_DAILY := "daily"

var fish_index: int = 0
var coins: int = 0
var owned_fish: PackedInt32Array = PackedInt32Array()
var hat_index: int = -1
var owned_hats: PackedInt32Array = PackedInt32Array()
var player_name: String = ""
var player_id: String = ""
var course_seed: int = 0
var match_mode: String = ""
var practice_daily: bool = false
# Diagnostic layout 6 Daily. Memory only. Uses the Daily swim without a server claim.
var diagnostic_daily: bool = false
# Editor-run memory only. Never written by _save.
var editor_daily_test_active: bool = false
var editor_daily_test_lives: int = -1
var editor_daily_test_show_modes: bool = false
var editor_daily_test_day: int = 0
signal editor_daily_test_changed(lives: int)
var active_challenge: Dictionary = {}
var pending_finalize_attempt: String = ""
var pending_finalize_score: int = 0
var pending_finalize_name: String = ""
var pending_finalizes: Array = []
var _result_signature := ""
var _result_upload_started := false
var _pinned_challenge_date := ""
var _pinned_challenge_id := ""
var _pinned_player_id := ""
var _staged_mission: Dictionary = {}
var _reward_grants := {}
var _reward_serial := 0
var pending_unlimited_score: int = 0
var pending_unlimited_name: String = ""
var pending_unlimited_run_id: String = ""
var pending_unlimited_terminal: bool = false
var pending_unlimited_week: String = ""
var pending_unlimited_month: String = ""
var pending_claim_key: String = ""
var pending_daily_start: Dictionary = {}
var daily_attempt_challenge: String = ""
var daily_attempt_used: int = 0
var daily_attempt_resets_unix: int = 0
var pending_referral_code: String = ""
var pending_first_run: bool = false
var share_run_synced: bool = false
var applied_share_reward_coins: int = 0
var pending_mission_runs: Array = []
var pending_mission_hold: Array = []
var mission_runs_refused: int = 0
var pending_ghost_uploads: Array = []
var account_deletion_phase: String = ""
var account_deletion_receipt: String = ""
var account_deletion_started_unix: int = 0
var defer_new_account := false
var account_deletion_notice: String = ""
var applied_mission_reward_coins: int = 0
var mission_board: Dictionary = {}
var referral_code: String = ""
var share_reward_qualified: int = 0
var last_score: int = 0
var last_rank: int = 100
var last_alive_at_death: int = 99
var _save_batch := 0
var _save_coalesced := false
var _save_dirty := false
var _save_busy := false
var _profile_hold := false
var _profile_hold_reason := ""
var _profile_hold_logged := false
var _profile_hold_notice_shown := false
var _profile_source := ""
var _disk_cfg: ConfigFile
var _profile_store
var _swim_hold := false
var _swim_flush_msec := 0
var save_writes := 0
var last_save_usec := 0
const SWIM_SAVE_MSEC := 2500
# Production uses SWIM_SAVE_MSEC. Tests may shorten this; they must not write from physics.
var swim_save_msec := SWIM_SAVE_MSEC
var best_score: int = 0
# -1 means that mode has no stored high yet, so best_score still applies.
# These do not change leaderboard submission or attempt limits.
var best_score_daily: int = -1
var best_score_unlimited: int = -1
var best_rank: int = 100
var games_played: int = 0
var daily: Array = []
var weekly: Array = []
var monthly: Array = []
var day_key: String = ""
var week_key: String = ""
var month_key: String = ""
var web_display := ""
var _vk_lock := false
var _vk_restoring := false
var _stable_win := Vector2i.ZERO
var _practice_saved_seed := 0

const CourseBuilderScript := preload("res://scripts/course_builder.gd")
const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const DailyAttemptScript := preload("res://scripts/daily_attempt.gd")
const DailyTestModeScript := preload("res://scripts/daily_test_mode.gd")
const ReferralRulesScript := preload("res://scripts/share/referral_rules.gd")
const DailyMissionsScript := preload("res://scripts/daily_missions.gd")
const MissionDiagScript := preload("res://scripts/mission_diagnostics.gd")
const ReferralLinksScript := preload("res://scripts/share/referral_links.gd")
const ConfigScript := preload("res://scripts/backend/supabase_config.gd")
const AccountDeletion := preload("res://scripts/account/account_deletion.gd")
const StoreScript := preload("res://scripts/atomic_config_store.gd")
const SAVE_PATH := "user://reefrun.cfg"
# iPhone 14/15/16 logical points. Editor play only; exported desktop stays 540x960.
const EDITOR_PREVIEW_SIZE := Vector2i(393, 852)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.max_fps = 0
	_apply_phone_aspect()
	get_window().size_changed.connect(_lock_content_scale)
	_lock_web_page_zoom()
	_capture_web_display()
	if OS.has_feature("editor"):
		_bind_reload()
		CourseBuilderScript.validate_determinism(827361)
		CourseBuilderScript.validate_determinism(1)
	_load()
	if _profile_hold:
		_log_profile_hold()
	else:
		_settle_account_deletion()
		if account_deletion_phase == "" and _ensure_player_id():
			_save()
	var incoming := ReferralLinksScript.capture()
	if incoming != "":
		remember_referral_code(incoming)
	refresh_boards()
	_announce_editor_daily_test_connected()


func _phone_web() -> bool:
	return OS.has_feature("web") or OS.has_feature("mobile") or OS.has_feature("ios") or OS.has_feature("android")


func _editor_phone_preview() -> bool:
	return OS.has_feature("editor")


func _apply_content_scale(win: Window) -> void:
	win.content_scale_size = Vector2i(int(RR.VIEW_W), int(RR.VIEW_H))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	if OS.has_feature("web"):
		# A landscape browser is wider than the portrait reef. KEEP shows the
		# whole playfield. A portrait browser keeps the phone rule and fills
		# the width, including a tall phone page.
		if win.size.x > win.size.y:
			win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		else:
			win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_WIDTH
	elif _phone_web() or _editor_phone_preview():
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_WIDTH
	else:
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP


func _apply_phone_aspect() -> void:
	var win := get_window()
	_apply_content_scale(win)
	_stable_win = win.size
	if _phone_web():
		return
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		var preview := EDITOR_PREVIEW_SIZE if _editor_phone_preview() else Vector2i(int(RR.VIEW_W), int(RR.VIEW_H))
		DisplayServer.window_set_size(preview)
		var screen := DisplayServer.screen_get_usable_rect()
		var origin := screen.position + (screen.size - preview) / 2
		DisplayServer.window_set_position(origin)
		_stable_win = preview


func _lock_content_scale() -> void:
	if _vk_restoring:
		return
	var win := get_window()
	var now := win.size
	if _vk_lock and _stable_win != Vector2i.ZERO:
		if absi(now.x - _stable_win.x) > 48:
			_vk_lock = false
			_stable_win = now
			_web_vk_eval("window.reefrunVkUnlock && window.reefrunVkUnlock();")
		elif now != _stable_win:
			_vk_restoring = true
			win.size = _stable_win
			_vk_restoring = false
			_apply_content_scale(win)
			return
	elif not _vk_lock:
		_stable_win = now
	_apply_content_scale(win)


func begin_virtual_keyboard_lock() -> void:
	if not _phone_web():
		return
	var win := get_window()
	if not _vk_lock:
		_stable_win = win.size
	_vk_lock = true
	_web_vk_eval("window.reefrunVkLock && window.reefrunVkLock();")


func end_virtual_keyboard_lock() -> void:
	if not _vk_lock:
		return
	_vk_lock = false
	_web_vk_eval("window.reefrunVkUnlock && window.reefrunVkUnlock();")


func _web_vk_eval(code: String) -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	Engine.get_singleton("JavaScriptBridge").eval(code, true)


func _lock_web_page_zoom() -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	Engine.get_singleton("JavaScriptBridge").eval(
		"""
		(function(){
			if (window.__reefrunVkInstalled) return;
			window.__reefrunVkInstalled = true;
			var locked = false;
			var layoutW = window.innerWidth;
			var layoutH = window.innerHeight;
			var watchRaf = 0;

			function canvasEl(){ return document.getElementById('canvas'); }
			function isText(el){
				if (!el) return false;
				var tag = (el.tagName || '').toLowerCase();
				return tag === 'input' || tag === 'textarea' || !!el.isContentEditable;
			}
			function bumpInputFont(el){
				if (!isText(el)) return;
				el.style.setProperty('font-size', '16px', 'important');
				el.style.setProperty('line-height', 'normal', 'important');
				el.style.setProperty('transform', 'none', 'important');
			}
			// Godot sizes the canvas from window.innerHeight on every frame,
			// so blocking the resize event alone does not hold the layout.
			// Report the height from before the keyboard until it has closed.
			var heldUntil = 0;
			var heightProp = Object.getOwnPropertyDescriptor(window, 'innerHeight');
			function realHeight(){
				return heightProp && heightProp.get ? heightProp.get.call(window) : document.documentElement.clientHeight;
			}
			function holdingHeight(){
				if (Math.abs(window.innerWidth - layoutW) > 48) return false;
				return locked || (performance.now() < heldUntil && realHeight() < layoutH);
			}
			if (heightProp && heightProp.get && heightProp.configurable) {
				Object.defineProperty(window, 'innerHeight', {
					configurable: true,
					enumerable: true,
					get: function(){ return holdingHeight() ? layoutH : realHeight(); }
				});
			}
			function captureLayout(){
				var h = window.innerHeight;
				layoutW = window.innerWidth;
				layoutH = h;
			}
			function applyCanvasLayout(){
				var c = canvasEl();
				if (!c) return;
				c.style.width = layoutW + 'px';
				c.style.height = layoutH + 'px';
				c.style.top = '0px';
				c.style.left = '0px';
				c.style.position = c.style.position || 'absolute';
			}
			function watch(){
				watchRaf = 0;
				if (!locked) return;
				applyCanvasLayout();
				watchRaf = window.requestAnimationFrame(watch);
			}
			window.reefrunVkLock = function(){
				if (!locked) captureLayout();
				locked = true;
				applyCanvasLayout();
				if (!watchRaf) watchRaf = window.requestAnimationFrame(watch);
			};
			window.reefrunVkUnlock = function(){
				if (locked) heldUntil = performance.now() + 1000;
				locked = false;
				if (watchRaf) {
					window.cancelAnimationFrame(watchRaf);
					watchRaf = 0;
				}
			};
			function onResize(e){
				if (!locked) {
					captureLayout();
					return;
				}
				if (Math.abs(window.innerWidth - layoutW) > 48) {
					window.reefrunVkUnlock();
					captureLayout();
					return;
				}
				e.stopImmediatePropagation();
				applyCanvasLayout();
			}
			window.addEventListener('resize', onResize, true);
			if (window.visualViewport) {
				window.visualViewport.addEventListener('resize', function(e){
					if (!locked) return;
					if (Math.abs(window.innerWidth - layoutW) > 48) {
						window.reefrunVkUnlock();
						return;
					}
					e.stopImmediatePropagation();
					applyCanvasLayout();
				}, true);
			}
			document.addEventListener('focusin', function(e){
				bumpInputFont(e.target);
				if (isText(e.target)) window.reefrunVkLock();
			}, true);
			document.addEventListener('focusout', function(e){
				if (!isText(e.target)) return;
				window.setTimeout(function(){
					if (!isText(document.activeElement)) window.reefrunVkUnlock();
				}, 50);
			}, true);
			var meta = document.querySelector('meta[name="viewport"]');
			if (!meta) {
				meta = document.createElement('meta');
				meta.name = 'viewport';
				document.head.appendChild(meta);
			}
			meta.setAttribute('content', 'width=device-width, initial-scale=1.0, viewport-fit=cover, interactive-widget=overlays-content');
			if (!document.getElementById('reefrun-vk-style')) {
				var style = document.createElement('style');
				style.id = 'reefrun-vk-style';
				style.textContent = 'html,body{margin:0;overflow:hidden;}canvas{touch-action:none;}input,textarea,[contenteditable]{font-size:16px !important;}';
				document.head.appendChild(style);
			}
			var obs = new MutationObserver(function(muts){
				for (var i = 0; i < muts.length; i++) {
					var nodes = muts[i].addedNodes;
					for (var j = 0; j < nodes.length; j++) {
						var n = nodes[j];
						if (!n || n.nodeType !== 1) continue;
						bumpInputFont(n);
						if (n.querySelectorAll) {
							var list = n.querySelectorAll('input,textarea');
							for (var k = 0; k < list.length; k++) bumpInputFont(list[k]);
						}
					}
				}
			});
			obs.observe(document.documentElement, {childList:true, subtree:true});
			var canvas = canvasEl();
			if (canvas) {
				canvas.style.touchAction = 'none';
				canvas.style.userSelect = 'none';
				canvas.style.webkitUserSelect = 'none';
				canvas.style.webkitTouchCallout = 'none';
			}
			captureLayout();
		})();
		""",
		true
	)


func _capture_web_display() -> void:
	var win := get_window()
	web_display = "inner=%s scale_size=%s content_scale=%.3f screen=%d refresh=%.1f dpi=%d" % [
		str(win.size),
		str(win.content_scale_size),
		win.content_scale_factor,
		DisplayServer.window_get_current_screen(),
		DisplayServer.screen_get_refresh_rate(),
		DisplayServer.screen_get_dpi(),
	]
	if not OS.has_feature("web"):
		return
	var dpr: Variant = JavaScriptBridge.eval("window.devicePixelRatio")
	var inner_w: Variant = JavaScriptBridge.eval("window.innerWidth")
	var inner_h: Variant = JavaScriptBridge.eval("window.innerHeight")
	var css_w: Variant = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');return c?c.clientWidth:0;})()")
	var css_h: Variant = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');return c?c.clientHeight:0;})()")
	var back_w: Variant = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');return c?c.width:0;})()")
	var back_h: Variant = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');return c?c.height:0;})()")
	web_display = "dpr=%s inner=%sx%s css=%sx%s backing=%sx%s godot_win=%s" % [
		str(dpr), str(inner_w), str(inner_h), str(css_w), str(css_h), str(back_w), str(back_h), str(win.size)
	]


func _bind_reload() -> void:
	if InputMap.has_action("dev_reload"):
		return
	InputMap.add_action("dev_reload")
	var f5 := InputEventKey.new()
	f5.physical_keycode = KEY_F5
	InputMap.action_add_event("dev_reload", f5)
	var ctrl_r := InputEventKey.new()
	ctrl_r.physical_keycode = KEY_R
	ctrl_r.ctrl_pressed = true
	InputMap.action_add_event("dev_reload", ctrl_r)


func _input(event: InputEvent) -> void:
	if _editor_daily_test_shortcut(event):
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("dev_reload"):
		get_tree().paused = false
		OS.set_restart_on_exit(true)
		get_tree().quit()


func _announce_editor_daily_test_connected() -> void:
	if not editor_daily_test_allowed():
		return
	print("[DAILY DEBUG] ========== EDITOR DAILY TEST CONNECTED ==========")
	print("[DAILY DEBUG] This play session can run a local Daily Challenge.")
	print("[DAILY DEBUG] Enable it with the DAILY TEST button at the top of the menu, or Ctrl+Shift+9. NEW DAY restores 3 local lives.")
	print("[DAILY DEBUG] F6 is Godot Run Current Scene. F7 pauses, F8 stops, F9 and F10 are debugger keys. The editor keeps those keys.")
	print("[DAILY DEBUG] =================================================")


func _editor_daily_test_shortcut(event: InputEvent) -> bool:
	if not event is InputEventKey:
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.alt_pressed or not key.ctrl_pressed or not key.shift_pressed:
		return false
	var code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
	if code != KEY_9:
		return false
	print("[DAILY DEBUG] Ctrl+Shift+9 reached the game input handler.")
	if not editor_daily_test_allowed():
		print("[DAILY DEBUG] REFUSED. Exported builds cannot enable the local Daily Challenge test.")
		return true
	activate_editor_daily_test()
	return true


func activate_editor_daily_test() -> bool:
	if not editor_daily_test_allowed():
		print("[DAILY DEBUG] REFUSED. Exported builds cannot enable the local Daily Challenge test.")
		return false
	if practice_daily and editor_daily_test_enabled():
		print("[DAILY DEBUG] Local test swim already running. Lives left: %d" % editor_daily_test_lives)
		return true
	if not set_editor_daily_test(3):
		print("[DAILY DEBUG] REFUSED. Exported builds cannot enable the local Daily Challenge test.")
		return false
	editor_daily_test_show_modes = true
	print("[DAILY DEBUG] ========== LOCAL DAILY TEST ON ==========")
	print("[DAILY DEBUG] Lives: 3. Open Daily Challenge and swim. Each local run spends one life.")
	print("[DAILY DEBUG] Supabase attempts, scores, ghosts, and coins are not written.")
	print("[DAILY DEBUG] ========================================")
	editor_daily_test_changed.emit(3)
	return true


# A local challenge day. Lives return to 3. No save and no Supabase call.
func simulate_editor_daily_new_day() -> bool:
	if not editor_daily_test_allowed():
		print("[DAILY DEBUG] REFUSED. Exported builds cannot simulate a local Daily Challenge day.")
		return false
	if not editor_daily_test_active:
		print("[DAILY DEBUG] REFUSED. Enable the local Daily Challenge test before simulating a new day.")
		return false
	if practice_daily:
		print("[DAILY DEBUG] Local test swim already running. Finish it before a simulated new day.")
		return false
	editor_daily_test_day += 1
	editor_daily_test_lives = DailyAttemptScript.ATTEMPT_LIMIT
	editor_daily_test_active = true
	editor_daily_test_show_modes = true
	print("[DAILY DEBUG] ========== LOCAL DAY RESET ==========")
	print("[DAILY DEBUG] Simulated challenge day %d. Lives restored to 3. Supabase was not contacted." % editor_daily_test_day)
	print("[DAILY DEBUG] ====================================")
	editor_daily_test_changed.emit(editor_daily_test_lives)
	return true


func selected_fish() -> String:
	var index := clampi(fish_index, 0, RR.FISH_IDS.size() - 1)
	return RR.FISH_IDS[index]


func owns_fish(index: int) -> bool:
	if index < 0 or index >= RR.FISH_IDS.size():
		return false
	if index < RR.FREE_FISH:
		return true
	for owned in owned_fish:
		if owned == index:
			return true
	return false


func buy_fish(index: int) -> bool:
	if _profile_hold:
		return false
	if index < 0 or index >= RR.FISH_IDS.size():
		return false
	if owns_fish(index):
		fish_index = index
		_save()
		return true
	var price := RR.fish_price(index)
	if coins < price:
		return false
	coins -= price
	owned_fish.append(index)
	fish_index = index
	_save()
	return true


func owns_hat(index: int) -> bool:
	if index < 0:
		return false
	for owned in owned_hats:
		if owned == index:
			return true
	return false


func add_coins(amount: int = 1) -> void:
	if DiveTestMode.engaged():
		return
	coins = maxi(0, coins + amount)
	# A swim keeps the new balance in memory and writes it off the physics step.
	if _swim_hold or _save_batch > 0:
		_save_dirty = true
		if _save_batch > 0:
			_save_coalesced = true
		return
	_save()


func set_swim_save_hold(active: bool) -> void:
	_swim_hold = active
	if active:
		_swim_flush_msec = Time.get_ticks_msec()
		return
	flush_pending_save()


func flush_pending_save() -> void:
	if not _save_dirty:
		return
	if _save_batch > 0:
		_save_coalesced = true
		return
	_save()


func _process(_delta: float) -> void:
	if not _swim_hold or not _save_dirty or _save_batch > 0:
		return
	var now := Time.get_ticks_msec()
	if now - _swim_flush_msec < swim_save_msec:
		return
	_swim_flush_msec = now
	call_deferred("flush_pending_save")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		flush_pending_save()


func buy_hat(index: int) -> bool:
	if _profile_hold:
		return false
	if index < 0 or index >= RR.HAT_COUNT:
		return false
	if owns_hat(index):
		equip_hat(index)
		return true
	var price := RR.hat_price(index)
	if coins < price:
		return false
	coins -= price
	owned_hats.append(index)
	equip_hat(index)
	_save()
	return true


func equip_hat(index: int) -> void:
	if index < 0:
		hat_index = -1
		_save()
		return
	if not owns_hat(index):
		return
	hat_index = index
	_save()


func clamp_player_name(value: String) -> String:
	return value.strip_edges().substr(0, NAME_MAX_LEN)


func visible_player_name() -> String:
	var name := clamp_player_name(player_name).to_upper()
	if name.is_empty():
		return "GUEST"
	return name


func is_local_player_id(id: String = "") -> bool:
	var check := player_id if id.is_empty() else id
	return check.is_empty() or check.begins_with("local_")


func has_established_supabase_id() -> bool:
	var id := player_id.strip_edges()
	return id != "" and not id.begins_with("local_")


func deletion_blocks_new_account() -> bool:
	return AccountDeletion.blocks_new_account(account_deletion_phase, defer_new_account)


func begin_account_deletion() -> bool:
	if _profile_hold:
		return false
	if account_deletion_phase == AccountDeletion.PHASE_DELETING or account_deletion_phase == AccountDeletion.PHASE_WIPE:
		return false
	if not has_established_supabase_id():
		return false
	if not AccountDeletion.receipt_key_valid(account_deletion_receipt):
		account_deletion_receipt = _new_deletion_receipt()
	if account_deletion_started_unix <= 0:
		account_deletion_started_unix = int(Time.get_unix_time_from_system())
	account_deletion_phase = AccountDeletion.PHASE_DELETING
	account_deletion_notice = ""
	_save()
	return not _save_dirty


func _new_deletion_receipt() -> String:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(32).hex_encode()


func record_account_deletion_decision(decision: String) -> String:
	account_deletion_notice = decision
	account_deletion_phase = AccountDeletion.phase_for_decision(decision)
	_save()
	if account_deletion_phase != AccountDeletion.PHASE_WIPE:
		return account_deletion_phase
	if finish_confirmed_account_wipe():
		return "wiped"
	return "wipe_failed"


func acknowledge_account_deletion_notice() -> void:
	account_deletion_notice = ""
	defer_new_account = false


func reset_device_without_server_confirmation() -> bool:
	# Player-authorized. This does not mean the server account was deleted.
	if _profile_hold or account_deletion_phase != AccountDeletion.PHASE_AMBIGUOUS:
		return false
	return _clear_local_account(AccountDeletion.DEVICE_RESET, AccountDeletion.PHASE_AMBIGUOUS)


func finish_confirmed_account_wipe() -> bool:
	if _profile_hold or account_deletion_phase != AccountDeletion.PHASE_WIPE:
		return false
	return _clear_local_account(AccountDeletion.CONFIRMED, AccountDeletion.PHASE_WIPE)


func _clear_local_account(notice: String, restore_phase: String) -> bool:
	fish_index = 0
	coins = 0
	owned_fish = PackedInt32Array()
	hat_index = -1
	owned_hats = PackedInt32Array()
	player_name = ""
	player_id = ""
	best_score = 0
	best_score_daily = -1
	best_score_unlimited = -1
	best_rank = 100
	games_played = 0
	course_seed = 0
	day_key = ""
	week_key = ""
	month_key = ""
	daily = []
	weekly = []
	monthly = []
	pending_finalize_attempt = ""
	pending_finalize_score = 0
	pending_finalize_name = ""
	pending_finalizes = []
	pending_unlimited_score = 0
	pending_unlimited_name = ""
	pending_unlimited_run_id = ""
	pending_unlimited_terminal = false
	pending_unlimited_week = ""
	pending_unlimited_month = ""
	pending_claim_key = ""
	pending_daily_start = {}
	daily_attempt_challenge = ""
	daily_attempt_used = 0
	daily_attempt_resets_unix = 0
	pending_referral_code = ""
	pending_first_run = false
	share_run_synced = false
	applied_share_reward_coins = 0
	referral_code = ""
	share_reward_qualified = 0
	pending_mission_runs = []
	pending_mission_hold = []
	mission_runs_refused = 0
	pending_ghost_uploads = []
	applied_mission_reward_coins = 0
	mission_board = {}
	last_score = 0
	var started_unix := account_deletion_started_unix
	var receipt := account_deletion_receipt
	account_deletion_phase = AccountDeletion.PHASE_NONE
	account_deletion_notice = notice
	account_deletion_receipt = ""
	account_deletion_started_unix = 0
	defer_new_account = true
	_disk_cfg = ConfigFile.new()
	_save()
	if _save_dirty:
		account_deletion_phase = restore_phase
		account_deletion_started_unix = started_unix
		if restore_phase == AccountDeletion.PHASE_AMBIGUOUS:
			account_deletion_receipt = receipt
			account_deletion_notice = ""
		defer_new_account = true
		return false
	_erase_deleted_account_files()
	return true


func _settle_account_deletion() -> void:
	var settled := AccountDeletion.normalize_loaded_phase(account_deletion_phase)
	if settled != account_deletion_phase:
		account_deletion_phase = settled
		_save()
	if account_deletion_phase == AccountDeletion.PHASE_WIPE:
		finish_confirmed_account_wipe()


func _erase_deleted_account_files() -> void:
	var backend := get_node_or_null("/root/Backend")
	if backend != null and backend.get("auth") != null and backend.auth.has_method("drop_local_session"):
		backend.auth.drop_local_session()
	else:
		_remove_store_copies(ConfigScript.SESSION_PATH)
	_remove_store_copies("user://ghost_runs")
	var dir := DirAccess.open("user://")
	if dir != null and dir.dir_exists("ghost_runs"):
		var ghosts := DirAccess.open("user://ghost_runs")
		if ghosts != null:
			ghosts.list_dir_begin()
			var name := ghosts.get_next()
			while name != "":
				if not ghosts.current_is_dir():
					ghosts.remove(name)
				name = ghosts.get_next()
			ghosts.list_dir_end()


func _remove_store_copies(path: String) -> void:
	for suffix in ["", ".tmp", ".bak", ".holding", ".bak.tmp"]:
		var candidate: String = path + str(suffix)
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(candidate))


func profile_save_blocked() -> bool:
	return _profile_hold


func claim_profile_hold_notice() -> String:
	if not _profile_hold or _profile_hold_notice_shown:
		return ""
	_profile_hold_notice_shown = true
	return "SAVE NOT READ"


func adopt_supabase_id(id: String) -> bool:
	var uid := id.strip_edges()
	if uid.is_empty() or uid.begins_with("local_"):
		return false
	if deletion_blocks_new_account():
		return false
	var previous := player_id.strip_edges()
	# An established account keeps its id, its life cache, and its pending scores.
	if previous != "" and not previous.begins_with("local_") and previous != uid:
		push_error("[auth] kept established player id")
		return false
	player_id = uid
	# A local placeholder is not an account. Its attempt floor does not carry over.
	if previous.begins_with("local_") and previous != uid:
		daily_attempt_challenge = ""
		daily_attempt_used = 0
		daily_attempt_resets_unix = 0
	_save()
	return true


func ensure_local_fallback_id() -> void:
	if not is_local_player_id():
		return
	if player_id.is_empty():
		player_id = "local_%d_%d" % [Time.get_unix_time_from_system(), randi()]
		_save()


func _ensure_player_id() -> bool:
	if not player_id.is_empty():
		return false
	if ConfigScript.is_configured():
		return false
	player_id = "local_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	return true


func start_match(mode: String = "") -> void:
	end_practice_daily()
	end_diagnostic_daily()
	var picked := mode if mode != "" else match_mode
	if picked == MODE_DAILY:
		push_warning("[rpc] claim_daily_attempt status=0 error=start_without_claim")
		return
	picked = MODE_UNLIMITED
	match_mode = picked
	var seed := randi()
	if seed == 0:
		seed = 1
	active_challenge = {
		"mode": MODE_UNLIMITED,
		"challenge_id": "",
		"course_seed": seed,
		"server_confirmed": false,
	}
	course_seed = seed
	last_score = 0
	last_rank = RR.GHOST_COUNT + 1
	last_alive_at_death = RR.GHOST_COUNT
	games_played += 1
	_save()


func begin_practice_daily(challenge: Dictionary) -> bool:
	if not DailyTestModeScript.enabled():
		return false
	var course := DailyTestModeScript.practice_course(challenge)
	if int(course.get("course_seed", 0)) == 0 or str(course.get("challenge_id", "")) == "":
		return false
	if not practice_daily:
		_practice_saved_seed = course_seed
	practice_daily = true
	match_mode = MODE_DAILY
	commit_match_challenge(course)
	return true


func end_practice_daily() -> void:
	if not practice_daily:
		return
	practice_daily = false
	match_mode = MODE_UNLIMITED
	active_challenge = {}
	course_seed = _practice_saved_seed


func is_practice_daily() -> bool:
	return practice_daily and match_mode == MODE_DAILY


# A launched game reports Engine.is_editor_hint() false. Export templates
# report the template feature, including debug TestFlight, Android, and web.
func editor_daily_test_allowed() -> bool:
	return OS.has_feature("editor") and not OS.has_feature("template")


func diagnostic_daily_allowed() -> bool:
	if OS.has_feature("editor") and not OS.has_feature("template"):
		return true
	var config = load("res://scripts/ads/ad_config.gd")
	if config == null or not config.has_method("monetization_mode"):
		return false
	return str(config.monetization_mode()) == "diagnostic"


func diagnostic_daily_active() -> bool:
	return diagnostic_daily and diagnostic_daily_allowed()


func begin_diagnostic_daily() -> bool:
	if not diagnostic_daily_allowed():
		return false
	end_practice_daily()
	var day := DailyChallengeScript.challenge_date_from_unix(int(Time.get_unix_time_from_system()))
	var seed := DailyChallengeScript.derive_seed(day)
	var challenge := {
		"challenge_id": DailyChallengeScript.layout_challenge_id(day, RR.COURSE_VERSION, RR.PHYSICS_VERSION, DailyChallengeScript.WIDE_LAYOUT_VERSION),
		"challenge_date": day,
		"course_seed": seed,
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
		"dive_layout_version": DailyChallengeScript.WIDE_LAYOUT_VERSION,
		"server_confirmed": false,
	}
	if seed == 0:
		return false
	practice_daily = false
	diagnostic_daily = true
	match_mode = MODE_DAILY
	commit_match_challenge(challenge)
	last_score = 0
	last_rank = RR.GHOST_COUNT + 1
	last_alive_at_death = RR.GHOST_COUNT
	return true


func end_diagnostic_daily() -> void:
	if not diagnostic_daily:
		return
	diagnostic_daily = false
	if match_mode == MODE_DAILY and not practice_daily:
		match_mode = MODE_UNLIMITED
		active_challenge = {}


func editor_daily_test_enabled() -> bool:
	return editor_daily_test_allowed() and editor_daily_test_active


func set_editor_daily_test(lives: int) -> bool:
	if not editor_daily_test_allowed():
		return false
	if lives < 0:
		editor_daily_test_active = false
		editor_daily_test_lives = -1
		editor_daily_test_show_modes = false
		return true
	editor_daily_test_active = true
	editor_daily_test_lives = clampi(lives, 0, DailyAttemptScript.ATTEMPT_LIMIT)
	return true


func consume_editor_daily_test_life() -> int:
	if not editor_daily_test_enabled():
		return -1
	if editor_daily_test_lives <= 0:
		return 0
	editor_daily_test_lives -= 1
	return editor_daily_test_lives


func begin_editor_daily_test(challenge: Dictionary) -> bool:
	if not editor_daily_test_enabled() or editor_daily_test_lives <= 0:
		return false
	var course := challenge.duplicate(true)
	course.erase("attempt_id")
	course["server_confirmed"] = false
	course["practice"] = true
	if int(course.get("course_seed", 0)) == 0 or str(course.get("challenge_id", "")).strip_edges() == "":
		return false
	if not practice_daily:
		_practice_saved_seed = course_seed
	practice_daily = true
	match_mode = MODE_DAILY
	commit_match_challenge(course)
	last_score = 0
	last_rank = RR.GHOST_COUNT + 1
	last_alive_at_death = RR.GHOST_COUNT
	return true


func begin_claimed_daily(challenge: Dictionary) -> void:
	end_practice_daily()
	end_diagnostic_daily()
	if str(challenge.get("attempt_id", "")).strip_edges() == "":
		push_warning("[rpc] claim_daily_attempt status=0 error=missing_attempt")
		return
	match_mode = MODE_DAILY
	commit_match_challenge(challenge)
	if not pending_daily_start.is_empty():
		pending_daily_start["phase"] = "entered"
	pending_claim_key = ""
	last_score = 0
	last_rank = RR.GHOST_COUNT + 1
	last_alive_at_death = RR.GHOST_COUNT
	games_played += 1
	_save()


func ensure_challenge() -> void:
	if match_mode == MODE_DAILY:
		return
	if match_mode == MODE_UNLIMITED and course_seed != 0:
		return
	start_match(MODE_UNLIMITED)


func commit_match_challenge(challenge: Dictionary) -> void:
	active_challenge = challenge.duplicate(true)
	course_seed = int(active_challenge.get("course_seed", 0))
	if course_seed == 0:
		course_seed = 1
		active_challenge["course_seed"] = course_seed


func current_challenge() -> Dictionary:
	return active_challenge


func current_challenge_id() -> String:
	return str(active_challenge.get("challenge_id", ""))


func preview_next_challenge(candidate: Dictionary) -> Dictionary:
	return candidate.duplicate(true)


func _next_challenge() -> Dictionary:
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("challenge_for_new_match"):
		var got: Variant = backend.challenge_for_new_match()
		if typeof(got) == TYPE_DICTIONARY and int(got.get("course_seed", 0)) != 0:
			return got
	return {}


func prepare_dive_test(test_seed: int) -> void:
	if not DiveTestMode.engaged():
		return
	# Memory only. games_played, coins, boards, and the save file stay put.
	match_mode = MODE_UNLIMITED
	practice_daily = false
	var picked := test_seed if test_seed != 0 else 1
	course_seed = picked
	active_challenge = {
		"mode": MODE_UNLIMITED,
		"challenge_id": "",
		"course_seed": picked,
		"server_confirmed": false,
		"dive_test": true,
	}


func record_run(score: int, rank: int, alive_at_death: int, upload: bool = true, unlimited_run_id: String = "") -> void:
	if practice_daily or diagnostic_daily_active() or DiveTestMode.engaged():
		return
	var signature := "%s|%d|%d|%d" % [_result_token(), score, rank, alive_at_death]
	if signature != _result_signature:
		_result_signature = signature
		_result_upload_started = false
		last_score = score
		last_rank = rank
		last_alive_at_death = alive_at_death
		var mode_prior := personal_best_for(match_mode)
		if score > best_score:
			best_score = score
		if rank < best_rank:
			best_rank = rank
		_store_mode_best(mode_prior, score)
		refresh_boards()
		var name := visible_player_name()
		_upsert(daily, name, score)
		_upsert(weekly, name, score)
		_upsert(monthly, name, score)
		if not share_run_synced:
			pending_first_run = true
		_store_staged_mission()
		_save()
		var attempt_id := str(active_challenge.get("attempt_id", "")).strip_edges()
		if DailyAttemptScript.should_finalize(match_mode, attempt_id):
			remember_pending_finalize(attempt_id, score, name)
		elif match_mode == MODE_DAILY:
			push_warning("[rpc] finalize_daily_attempt status=0 error=no_attempt")
		elif match_mode == MODE_UNLIMITED and score > 0:
			remember_pending_unlimited(score, name, unlimited_run_id)
	elif _save_dirty:
		_save()
	if upload:
		_upload_recorded_run()


func personal_best_for(mode: String) -> int:
	if mode == MODE_DAILY and best_score_daily >= 0:
		return best_score_daily
	if mode == MODE_UNLIMITED and best_score_unlimited >= 0:
		return best_score_unlimited
	return best_score


func _store_mode_best(prior: int, score: int) -> void:
	var next := maxi(prior, score)
	if match_mode == MODE_DAILY:
		best_score_daily = next
	elif match_mode == MODE_UNLIMITED:
		best_score_unlimited = next


func _result_token() -> String:
	var attempt_id := str(active_challenge.get("attempt_id", "")).strip_edges()
	if attempt_id != "":
		return "daily:" + attempt_id
	return "play:%d" % games_played


func _upload_recorded_run() -> void:
	if _result_upload_started or practice_daily or diagnostic_daily_active() or DiveTestMode.engaged() or EventLab.engaged():
		return
	_result_upload_started = true
	var backend := get_node_or_null("/root/Backend")
	if backend == null:
		return
	var name := visible_player_name()
	var attempt_id := str(active_challenge.get("attempt_id", "")).strip_edges()
	if DailyAttemptScript.should_finalize(match_mode, attempt_id):
		if backend.has_method("finalize_daily_attempt"):
			backend.finalize_daily_attempt(attempt_id, last_score, name)
		return
	if match_mode != MODE_UNLIMITED or last_score <= 0:
		return
	if backend.has_method("submit_unlimited_score"):
		backend.submit_unlimited_score(last_score, name, pending_unlimited_run_id)


func accept_reward_grant(grant_key: String) -> bool:
	var key := grant_key.strip_edges()
	if key == "" or _profile_hold or _reward_grants.has(key):
		return false
	_reward_grants[key] = true
	return true


func confirm_reward_save() -> bool:
	if _profile_hold:
		return false
	if _save_dirty:
		_save()
	return not _profile_hold and not _save_dirty


func grant_reward_coins(amount: int, grant_key: String) -> bool:
	var key := grant_key.strip_edges()
	if key == "":
		return false
	if not _reward_grants.has(key):
		if not accept_reward_grant(key):
			return false
		if amount <= 0:
			_reward_grants.erase(key)
			return false
		add_coins(amount)
	return confirm_reward_save()


func stage_mission_run(run_id: String, pipes: int, seconds: int, gameplay_coins: int, dive: Dictionary) -> void:
	_staged_mission = {
		"id": run_id,
		"pipes": pipes,
		"seconds": seconds,
		"coins": gameplay_coins,
		"dive": dive.duplicate(true),
	}


func _store_staged_mission() -> void:
	if _staged_mission.is_empty():
		return
	var staged: Dictionary = _staged_mission
	_staged_mission = {}
	remember_mission_run(
		str(staged.get("id", "")),
		int(staged.get("pipes", 0)),
		int(staged.get("seconds", 0)),
		int(staged.get("coins", 0)),
		staged.get("dive", {}),
		false
	)


func pin_result_identity() -> void:
	_pinned_challenge_date = str(active_challenge.get("challenge_date", "")).substr(0, 10)
	_pinned_challenge_id = str(active_challenge.get("challenge_id", "")).strip_edges()
	_pinned_player_id = player_id.strip_edges()


func reward_grant_key() -> String:
	return mint_reward_grant_key()


func mint_reward_grant_key() -> String:
	_reward_serial += 1
	var attempt := str(active_challenge.get("attempt_id", "")).strip_edges()
	return "reward:%s:%s:%d:%d" % [match_mode, attempt, games_played, _reward_serial]


func refresh_boards() -> bool:
	var dk := current_day_key()
	var wk := current_week_key()
	var mk := current_month_key()
	var changed := false
	if dk != day_key:
		day_key = dk
		daily.clear()
		changed = true
	if wk != week_key:
		week_key = wk
		weekly.clear()
		changed = true
	if mk != month_key:
		month_key = mk
		monthly.clear()
		changed = true
	if changed:
		_save()
	return changed


func current_day_key() -> String:
	var unix := _server_period_unix()
	if unix <= 0:
		return day_key
	return DailyChallengeScript.challenge_date_from_unix(unix)


func current_week_key() -> String:
	var unix := _server_period_unix()
	if unix <= 0:
		return week_key
	return DailyChallengeScript.week_key(DailyChallengeScript.utc_date_from_unix(unix))


func current_month_key() -> String:
	var unix := _server_period_unix()
	if unix <= 0:
		return month_key
	return DailyChallengeScript.utc_date_from_unix(unix).substr(0, 7)


func _server_period_unix() -> int:
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("estimated_server_unix"):
		return int(backend.estimated_server_unix())
	return 0


func _decode_json_array(text: String) -> Array:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_ARRAY:
		return parsed
	return []


func _decode_json_dict(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {}


func _upsert(board: Array, name: String, score: int) -> void:
	if score <= 0:
		return
	for entry in board:
		if str(entry.get("name", "")) == name:
			if score > int(entry.get("score", 0)):
				entry["score"] = score
			_sort_board(board)
			return
	board.append({"name": name, "score": score})
	_sort_board(board)
	if board.size() > 10:
		board.resize(10)


func _sort_board(board: Array) -> void:
	board.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0))
	)


func _profile_files():
	if _profile_store == null:
		_profile_store = StoreScript.new()
	return _profile_store


func _log_profile_hold() -> void:
	if _profile_hold_logged:
		return
	_profile_hold_logged = true
	push_error("[save] profile hold reason=%s" % _profile_hold_reason)


func _load() -> void:
	var found: Dictionary = _profile_files().recover(SAVE_PATH, Callable(StoreScript, "profile_verdict"))
	_profile_hold = bool(found.get("blocked", false))
	_profile_hold_reason = str(found.get("reason", ""))
	_profile_source = str(found.get("source", ""))
	if _profile_hold:
		_log_profile_hold()
		return
	if not bool(found.get("ok", false)):
		_disk_cfg = ConfigFile.new()
		_profile_source = "new_install"
		return
	var cfg: ConfigFile = found.get("cfg", null)
	if cfg == null:
		_profile_hold = true
		_profile_hold_reason = "unrecoverable"
		_log_profile_hold()
		return
	_disk_cfg = cfg
	if _profile_source != "primary" and _profile_source != "":
		push_warning("[save] profile recovered source=%s" % _profile_source)
	fish_index = int(cfg.get_value("player", "fish", 0))
	owned_fish = PackedInt32Array()
	var raw_fish: Variant = cfg.get_value("player", "owned_fish", PackedInt32Array())
	if raw_fish is PackedInt32Array:
		owned_fish = raw_fish
	elif raw_fish is Array:
		for v in raw_fish:
			owned_fish.append(int(v))
	fish_index = clampi(fish_index, 0, RR.FISH_IDS.size() - 1)
	if not owns_fish(fish_index):
		fish_index = 0
	player_name = clamp_player_name(str(cfg.get_value("player", "name", "")))
	player_id = str(cfg.get_value("player", "player_id", ""))
	coins = int(cfg.get_value("player", "coins", 0))
	hat_index = int(cfg.get_value("player", "hat", -1))
	owned_hats = PackedInt32Array()
	var raw_hats: Variant = cfg.get_value("player", "owned_hats", PackedInt32Array())
	if raw_hats is PackedInt32Array:
		owned_hats = raw_hats
	elif raw_hats is Array:
		for v in raw_hats:
			owned_hats.append(int(v))
	if hat_index >= 0 and not owns_hat(hat_index):
		hat_index = -1
	best_score = int(cfg.get_value("stats", "best_score", 0))
	best_score_daily = int(cfg.get_value("stats", "best_score_daily", -1))
	best_score_unlimited = int(cfg.get_value("stats", "best_score_unlimited", -1))
	best_rank = int(cfg.get_value("stats", "best_rank", 100))
	games_played = int(cfg.get_value("stats", "games", 0))
	course_seed = int(cfg.get_value("match", "course_seed", 0))
	day_key = str(cfg.get_value("boards", "day_key", ""))
	week_key = str(cfg.get_value("boards", "week_key", ""))
	month_key = str(cfg.get_value("boards", "month_key", ""))
	daily = _decode_board(cfg.get_value("boards", "daily", PackedStringArray()))
	weekly = _decode_board(cfg.get_value("boards", "weekly", PackedStringArray()))
	monthly = _decode_board(cfg.get_value("boards", "monthly", PackedStringArray()))
	pending_finalize_attempt = str(cfg.get_value("pending", "attempt_id", "")).strip_edges()
	pending_finalize_score = int(cfg.get_value("pending", "score", 0))
	pending_finalize_name = str(cfg.get_value("pending", "name", ""))
	pending_finalizes = _clean_pending_finalizes(_decode_json_array(str(cfg.get_value("pending", "finalizes", "[]"))))
	if pending_finalize_attempt != "" and not _pending_finalize_has(pending_finalize_attempt):
		pending_finalizes.append({
			"attempt_id": pending_finalize_attempt,
			"score": pending_finalize_score,
			"name": pending_finalize_name,
		})
	pending_unlimited_score = int(cfg.get_value("pending", "unlimited_score", 0))
	pending_unlimited_name = str(cfg.get_value("pending", "unlimited_name", ""))
	pending_unlimited_run_id = str(cfg.get_value("pending", "unlimited_run_id", "")).strip_edges()
	pending_unlimited_terminal = bool(cfg.get_value("pending", "unlimited_terminal", false))
	pending_unlimited_week = str(cfg.get_value("pending", "unlimited_week", "")).strip_edges()
	pending_unlimited_month = str(cfg.get_value("pending", "unlimited_month", "")).strip_edges()
	pending_claim_key = str(cfg.get_value("pending", "claim_key", "")).strip_edges()
	pending_daily_start = _decode_json_dict(str(cfg.get_value("pending", "daily_start", "{}")))
	daily_attempt_challenge = str(cfg.get_value("pending", "daily_challenge", "")).strip_edges()
	daily_attempt_used = clampi(int(cfg.get_value("pending", "daily_used", 0)), 0, DailyAttemptScript.ATTEMPT_LIMIT)
	daily_attempt_resets_unix = int(cfg.get_value("pending", "daily_resets", 0))
	pending_referral_code = ReferralRulesScript.normalize_code(str(cfg.get_value("share", "pending_code", "")))
	pending_first_run = bool(cfg.get_value("share", "pending_run", false))
	share_run_synced = bool(cfg.get_value("share", "run_synced", false))
	applied_share_reward_coins = int(cfg.get_value("share", "applied_reward", 0))
	referral_code = ReferralRulesScript.normalize_code(str(cfg.get_value("share", "code", "")))
	share_reward_qualified = int(cfg.get_value("share", "qualified", 0))
	pending_mission_runs = _decode_json_array(str(cfg.get_value("missions", "pending", "[]")))
	pending_mission_hold = _decode_json_array(str(cfg.get_value("missions", "hold", "[]")))
	mission_runs_refused = int(cfg.get_value("missions", "refused", 0))
	pending_ghost_uploads = _decode_json_array(str(cfg.get_value("ghosts", "pending", "[]")))
	applied_mission_reward_coins = int(cfg.get_value("missions", "applied", 0))
	mission_board = _decode_json_dict(str(cfg.get_value("missions", "board", "{}")))
	account_deletion_phase = str(cfg.get_value("account", "deletion_phase", "")).strip_edges()
	account_deletion_receipt = str(cfg.get_value("account", "deletion_receipt", "")).strip_edges()
	account_deletion_started_unix = int(cfg.get_value("account", "deletion_started", 0))
	if int(mission_board.get("server_now", 0)) > 0:
		mission_board["fetched_ticks"] = Time.get_ticks_msec()


func begin_save_batch() -> void:
	_save_batch += 1


func end_save_batch() -> void:
	if _save_batch > 0:
		_save_batch -= 1
	if _save_batch == 0 and _save_coalesced:
		_save_coalesced = false
		_save()


func _save() -> void:
	# Death records the ghost, the mission, and the score together. One write
	# replaces the three full saves that used to land on the same frame.
	if _profile_hold:
		_save_dirty = true
		_log_profile_hold()
		return
	if _save_batch > 0:
		_save_coalesced = true
		_save_dirty = true
		return
	if _save_busy:
		_save_dirty = true
		_save_coalesced = true
		return
	_save_busy = true
	var started := Time.get_ticks_usec()
	var cfg := _build_profile_cfg()
	var err: Error = _profile_files().commit(SAVE_PATH, cfg, Callable(StoreScript, "profile_verdict"))
	last_save_usec = Time.get_ticks_usec() - started
	_save_busy = false
	if err != OK:
		_save_dirty = true
		push_warning("[save] profile write failed code=%d" % err)
		return
	_save_dirty = false
	save_writes += 1
	_disk_cfg = cfg
	_profile_source = "primary"
	if _save_coalesced:
		_save_coalesced = false
		_save()


func _build_profile_cfg() -> ConfigFile:
	# Start from the file we loaded so unknown keys survive the next write.
	var cfg := StoreScript.copy_config(_disk_cfg)
	cfg.set_value("player", "fish", fish_index)
	cfg.set_value("player", "owned_fish", owned_fish)
	cfg.set_value("player", "name", player_name)
	var id_to_store := player_id
	if id_to_store.is_empty() and _disk_cfg != null:
		var existing := str(_disk_cfg.get_value("player", "player_id", ""))
		if not existing.is_empty() and not existing.begins_with("local_"):
			id_to_store = existing
			player_id = existing
	cfg.set_value("player", "player_id", id_to_store)
	cfg.set_value("player", "coins", coins)
	cfg.set_value("player", "hat", hat_index)
	cfg.set_value("player", "owned_hats", owned_hats)
	cfg.set_value("stats", "best_score", best_score)
	cfg.set_value("stats", "best_score_daily", best_score_daily)
	cfg.set_value("stats", "best_score_unlimited", best_score_unlimited)
	cfg.set_value("stats", "best_rank", best_rank)
	cfg.set_value("stats", "games", games_played)
	cfg.set_value("match", "course_seed", course_seed)
	cfg.set_value("boards", "day_key", day_key)
	cfg.set_value("boards", "week_key", week_key)
	cfg.set_value("boards", "month_key", month_key)
	cfg.set_value("boards", "daily", _encode_board(daily))
	cfg.set_value("boards", "weekly", _encode_board(weekly))
	cfg.set_value("boards", "monthly", _encode_board(monthly))
	cfg.set_value("pending", "attempt_id", pending_finalize_attempt)
	cfg.set_value("pending", "score", pending_finalize_score)
	cfg.set_value("pending", "name", pending_finalize_name)
	cfg.set_value("pending", "finalizes", JSON.stringify(pending_finalizes))
	cfg.set_value("pending", "unlimited_score", pending_unlimited_score)
	cfg.set_value("pending", "unlimited_name", pending_unlimited_name)
	cfg.set_value("pending", "unlimited_run_id", pending_unlimited_run_id)
	cfg.set_value("pending", "unlimited_terminal", pending_unlimited_terminal)
	cfg.set_value("pending", "unlimited_week", pending_unlimited_week)
	cfg.set_value("pending", "unlimited_month", pending_unlimited_month)
	cfg.set_value("pending", "claim_key", pending_claim_key)
	cfg.set_value("pending", "daily_start", JSON.stringify(pending_daily_start))
	cfg.set_value("pending", "daily_challenge", daily_attempt_challenge)
	cfg.set_value("pending", "daily_used", daily_attempt_used)
	cfg.set_value("pending", "daily_resets", daily_attempt_resets_unix)
	cfg.set_value("share", "pending_code", pending_referral_code)
	cfg.set_value("share", "pending_run", pending_first_run)
	cfg.set_value("share", "run_synced", share_run_synced)
	cfg.set_value("share", "applied_reward", applied_share_reward_coins)
	cfg.set_value("share", "code", referral_code)
	cfg.set_value("share", "qualified", share_reward_qualified)
	cfg.set_value("missions", "pending", JSON.stringify(pending_mission_runs))
	cfg.set_value("missions", "hold", JSON.stringify(pending_mission_hold))
	cfg.set_value("missions", "refused", mission_runs_refused)
	cfg.set_value("ghosts", "pending", JSON.stringify(pending_ghost_uploads))
	cfg.set_value("missions", "applied", applied_mission_reward_coins)
	cfg.set_value("missions", "board", JSON.stringify(mission_board))
	cfg.set_value("account", "deletion_phase", account_deletion_phase)
	cfg.set_value("account", "deletion_receipt", account_deletion_receipt)
	cfg.set_value("account", "deletion_started", account_deletion_started_unix)
	cfg.set_value("meta", "schema", StoreScript.SCHEMA_VERSION)
	cfg.set_value("meta", "generation", StoreScript.generation_of(_disk_cfg) + 1)
	return cfg


func remember_referral_code(code: String) -> bool:
	var clean := ReferralRulesScript.normalize_code(code)
	if clean.is_empty() or pending_referral_code != "":
		return false
	pending_referral_code = clean
	_save()
	return true


func remember_mission_run(run_id: String, pipes: int, seconds: int, gameplay_coins: int, dive: Dictionary = {}, upload: bool = true) -> void:
	var diagnostic := editor_daily_test_enabled() or diagnostic_daily_active() or DiveTestMode.engaged() or EventLab.engaged()
	if not DailyMissionsScript.should_report(match_mode, practice_daily, diagnostic):
		return
	var entered := int(dive.get("dives_entered", 0))
	if not DailyMissionsScript.valid_run_id(run_id) or not DailyMissionsScript.accept_run(pipes, seconds, gameplay_coins, entered, dive) or not DailyMissionsScript.accept_dive(pipes, dive):
		push_warning("[missions] run not counted pipes=%d seconds=%d coins=%d" % [pipes, seconds, gameplay_coins])
		MissionDiagScript.saved("REJECTED on phone, not saved: pipes=%d seconds=%d coins=%d" % [pipes, seconds, gameplay_coins])
		return
	var owner := _owner_for_new_pending()
	var mission_date := DailyChallengeScript.challenge_date_from_unix(int(Time.get_unix_time_from_system()))
	var queued: Array = DailyMissionsScript.enqueue(pending_mission_runs, run_id, pipes, seconds, gameplay_coins, dive, owner, mission_date)
	if queued != pending_mission_runs:
		pending_mission_runs = queued
		_save()
	elif not DailyMissionsScript.contains_run(pending_mission_runs, run_id) and not DailyMissionsScript.contains_run(pending_mission_hold, run_id):
		var held: Array = DailyMissionsScript.enqueue(pending_mission_hold, run_id, pipes, seconds, gameplay_coins, dive, owner, mission_date)
		if held != pending_mission_hold:
			pending_mission_hold = held
			_save()
		elif pending_mission_runs.size() >= DailyMissionsScript.MAX_PENDING_RUNS and pending_mission_hold.size() >= DailyMissionsScript.MAX_MISSION_HOLD and DailyMissionsScript.valid_run_id(run_id) and DailyMissionsScript.accept_run(pipes, seconds, gameplay_coins, entered, dive) and DailyMissionsScript.accept_dive(pipes, dive):
			mission_runs_refused += 1
			push_warning("[missions] queue full; run %s was not stored. Older unsubmitted runs were kept." % run_id)
			_save()
	elif _save_dirty:
		_save()
	if DailyMissionsScript.contains_run(pending_mission_runs, run_id):
		MissionDiagScript.saved("run queued on phone for upload (pipes=%d coins=%d)" % [pipes, gameplay_coins])
	elif DailyMissionsScript.contains_run(pending_mission_hold, run_id):
		MissionDiagScript.saved("queue full; run held on phone")
	if not upload:
		return
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("flush_daily_missions"):
		backend.flush_daily_missions()


func drop_mission_run(run_id: String) -> void:
	var kept: Array = []
	var changed := false
	for run in pending_mission_runs:
		if typeof(run) == TYPE_DICTIONARY and str(run.get("id", "")) == run_id:
			changed = true
			continue
		kept.append(run)
	if not changed:
		return
	pending_mission_runs = kept
	while pending_mission_runs.size() < DailyMissionsScript.MAX_PENDING_RUNS and not pending_mission_hold.is_empty():
		pending_mission_runs.append(pending_mission_hold.pop_front())
	_save()


func apply_mission_board(board: Dictionary) -> int:
	if not bool(board.get("ok", false)):
		return 0
	var previous := mission_board
	mission_board = DailyMissionsScript.settle_board(mission_board, board)
	MissionDiagScript.board_applied(previous, board, mission_board)
	mission_board["fetched_ticks"] = Time.get_ticks_msec()
	var server_now := int(mission_board.get("server_now", 0))
	if server_now > 0:
		mission_board["fetched_at"] = server_now
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("note_server_unix"):
		backend.note_server_unix(server_now)
	var total := int(board.get("mission_reward_coins", applied_mission_reward_coins))
	var delta := DailyMissionsScript.reward_delta(applied_mission_reward_coins, total)
	if delta > 0:
		applied_mission_reward_coins += delta
		add_coins(delta)
		return delta
	_save()
	return 0


func apply_share_result(parsed: Dictionary, http_status: int, ok: bool) -> int:
	if not ok:
		return 0
	var code := str(parsed.get("code", ""))
	if code != "":
		referral_code = code
	share_reward_qualified = int(parsed.get("qualified", share_reward_qualified))
	if bool(parsed.get("first_run", false)):
		pending_first_run = false
		share_run_synced = true
	if ReferralRulesScript.clear_pending_code(http_status, str(parsed.get("attach", ""))):
		pending_referral_code = ""
	var delta := ReferralRulesScript.coin_delta(applied_share_reward_coins, int(parsed.get("granted_coins", 0)))
	if delta > 0:
		applied_share_reward_coins += delta
		add_coins(delta)
		return delta
	_save()
	return 0


func remember_claim_key(key: String) -> void:
	var next := key.strip_edges()
	if next == pending_claim_key:
		return
	pending_claim_key = next
	_save()


func clear_claim_key() -> void:
	if pending_claim_key == "":
		return
	pending_claim_key = ""
	_save()


func pending_daily_phase() -> String:
	return str(pending_daily_start.get("phase", "")).strip_edges()


func has_unresolved_daily_start() -> bool:
	var phase := pending_daily_phase()
	return phase == "claim" or phase == "start"


func pending_daily_attempt_id() -> String:
	return str(pending_daily_start.get("attempt_id", "")).strip_edges()


func pending_daily_player_id() -> String:
	return str(pending_daily_start.get("player_id", "")).strip_edges()


func pending_day_is_older_than(server_date: String) -> bool:
	var pending_day := str(pending_daily_start.get("challenge_date", "")).substr(0, 10)
	var server_day := server_date.strip_edges().substr(0, 10)
	if pending_day.length() != 10 or server_day.length() != 10:
		return false
	return pending_day < server_day


func challenge_is_older_than_saved(challenge_id: String) -> bool:
	var incoming := DailyAttemptScript.challenge_day(challenge_id)
	var kept := DailyAttemptScript.challenge_day(daily_attempt_challenge)
	return kept != "" and incoming != "" and incoming < kept


func stage_daily_claim(key: String) -> bool:
	var next := key.strip_edges()
	if next == "":
		return false
	if _profile_hold:
		return false
	if pending_daily_phase() == "start":
		return false
	if pending_daily_phase() == "claim":
		var existing := str(pending_daily_start.get("key", ""))
		if existing != "" and existing != next:
			return false
		if existing == next:
			return true
	var previous := pending_daily_start.duplicate(true)
	var previous_key := pending_claim_key
	pending_daily_start = {
		"phase": "claim",
		"key": next,
		"player_id": player_id,
	}
	pending_claim_key = next
	if not _commit_profile():
		pending_daily_start = previous
		pending_claim_key = previous_key
		return false
	return true


func remember_claimed_course(challenge: Dictionary) -> bool:
	if _profile_hold or pending_daily_phase() == "start" or pending_daily_phase() == "entered":
		return false
	var attempt_id := str(challenge.get("attempt_id", "")).strip_edges()
	if attempt_id == "" or pending_daily_phase() != "claim":
		return false
	var previous := pending_daily_start.duplicate(true)
	pending_daily_start["attempt_id"] = attempt_id
	pending_daily_start["challenge_id"] = str(challenge.get("challenge_id", "")).strip_edges()
	pending_daily_start["challenge_date"] = str(challenge.get("challenge_date", "")).substr(0, 10)
	pending_daily_start["course_seed"] = int(challenge.get("course_seed", 0))
	pending_daily_start["course_version"] = int(challenge.get("course_version", 0))
	pending_daily_start["physics_version"] = int(challenge.get("physics_version", 0))
	pending_daily_start["dive_layout_version"] = int(challenge.get("dive_layout_version", challenge.get("layout_version", 0)))
	pending_daily_start["resets_at_unix"] = int(challenge.get("resets_at_unix", pending_daily_start.get("resets_at_unix", 0)))
	pending_daily_start["player_id"] = player_id
	if not _commit_profile():
		pending_daily_start = previous
		return false
	return true


func stage_daily_start(challenge: Dictionary) -> bool:
	if _profile_hold:
		return false
	var attempt_id := str(challenge.get("attempt_id", "")).strip_edges()
	if attempt_id == "" or pending_daily_phase() == "entered":
		return false
	var existing := pending_daily_attempt_id()
	if pending_daily_phase() == "start" and existing != "" and existing != attempt_id:
		return false
	if pending_daily_phase() == "start" and existing == attempt_id:
		return true
	var previous := pending_daily_start.duplicate(true)
	var previous_key := pending_claim_key
	if not pending_daily_start.has("key"):
		pending_daily_start["key"] = pending_claim_key
	pending_daily_start["phase"] = "start"
	pending_daily_start["attempt_id"] = attempt_id
	pending_daily_start["challenge_id"] = str(challenge.get("challenge_id", "")).strip_edges()
	pending_daily_start["challenge_date"] = str(challenge.get("challenge_date", "")).substr(0, 10)
	pending_daily_start["course_seed"] = int(challenge.get("course_seed", 0))
	pending_daily_start["course_version"] = int(challenge.get("course_version", 0))
	pending_daily_start["physics_version"] = int(challenge.get("physics_version", 0))
	pending_daily_start["dive_layout_version"] = int(challenge.get("dive_layout_version", challenge.get("layout_version", 0)))
	pending_daily_start["player_id"] = player_id
	if pending_claim_key == "":
		pending_claim_key = str(pending_daily_start.get("key", ""))
	if not _commit_profile():
		pending_daily_start = previous
		pending_claim_key = previous_key
		return false
	return true


func stored_daily_challenge() -> Dictionary:
	var challenge := {
		"attempt_id": pending_daily_attempt_id(),
		"challenge_id": str(pending_daily_start.get("challenge_id", "")),
		"challenge_date": str(pending_daily_start.get("challenge_date", "")),
		"course_seed": int(pending_daily_start.get("course_seed", 0)),
		"course_version": int(pending_daily_start.get("course_version", 0)),
		"physics_version": int(pending_daily_start.get("physics_version", 0)),
		"dive_layout_version": int(pending_daily_start.get("dive_layout_version", 0)),
		"server_confirmed": true,
	}
	return challenge


func abandon_failed_claim() -> void:
	if pending_daily_phase() == "start":
		return
	pending_daily_start = {}
	if pending_claim_key == "":
		_save()
		return
	pending_claim_key = ""
	_save()


func retire_daily_start_for_new_day() -> void:
	if pending_daily_start.is_empty():
		return
	pending_daily_start = {}
	pending_claim_key = ""
	_save()


func _commit_profile() -> bool:
	if _profile_hold:
		return false
	var before := save_writes
	_save()
	return not _profile_hold and not _save_dirty and save_writes > before


# Confirmed starts for one server challenge. A different challenge id replaces
# the day. Practice does not write. A lower count is kept only when the server
# sent a matching attempts_used and attempts_remaining pair.
func note_ranked_attempts(challenge_id: String, used: int, resets_unix: int = -1, authoritative: bool = false) -> void:
	if DailyTestModeScript.enabled():
		return
	var cid := challenge_id.strip_edges()
	if cid == "":
		return
	if challenge_is_older_than_saved(cid):
		return
	var next := clampi(used, 0, DailyAttemptScript.ATTEMPT_LIMIT)
	if not authoritative and cid == daily_attempt_challenge and next < daily_attempt_used:
		next = daily_attempt_used
	var changed := cid != daily_attempt_challenge or next != daily_attempt_used
	daily_attempt_challenge = cid
	daily_attempt_used = next
	if resets_unix >= 0 and resets_unix != daily_attempt_resets_unix:
		daily_attempt_resets_unix = resets_unix
		changed = true
	if changed:
		_save()


func _owner_for_new_pending() -> String:
	var backend := get_node_or_null("/root/Backend")
	if backend != null and backend.has_method("has_session") and backend.has_session():
		var uid := str(backend.auth.user_id).strip_edges()
		if uid != "" and not uid.begins_with("local_"):
			return uid
	return player_id.strip_edges()


func has_pending_finalize() -> bool:
	return not pending_finalize_entries().is_empty()


func pending_finalize_entries() -> Array:
	var out: Array = []
	var seen := {}
	for row in pending_finalizes:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var id := str(row.get("attempt_id", "")).strip_edges()
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		out.append(_finalize_row(id, int(row.get("score", 0)), str(row.get("name", "")), row))
	var scalar := pending_finalize_attempt.strip_edges()
	if scalar != "" and not seen.has(scalar):
		out.append({
			"attempt_id": scalar,
			"score": pending_finalize_score,
			"name": pending_finalize_name,
		})
	return out


func remember_pending_finalize(attempt_id: String, score: int, player_label: String) -> void:
	var id := attempt_id.strip_edges()
	if id == "":
		return
	var previous := {}
	var kept: Array = []
	for row in pending_finalizes:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var existing := str(row.get("attempt_id", "")).strip_edges()
		if existing == "":
			continue
		if existing == id:
			previous = row
			continue
		kept.append(row)
	var challenge_date := str(previous.get("challenge_date", "")).substr(0, 10)
	if challenge_date == "":
		challenge_date = _pinned_challenge_date
	if challenge_date == "":
		challenge_date = str(active_challenge.get("challenge_date", "")).substr(0, 10)
	var challenge_id := str(previous.get("challenge_id", "")).strip_edges()
	if challenge_id == "":
		challenge_id = _pinned_challenge_id
	if challenge_id == "":
		challenge_id = str(active_challenge.get("challenge_id", "")).strip_edges()
	var owner := str(previous.get("player_id", "")).strip_edges()
	if previous.is_empty():
		owner = _owner_for_new_pending()
	var stored_score := score
	if not previous.is_empty():
		stored_score = int(previous.get("score", score))
	kept.append({
		"attempt_id": id,
		"score": stored_score,
		"name": player_label if str(previous.get("name", "")) == "" else str(previous.get("name", player_label)),
		"challenge_date": challenge_date,
		"challenge_id": challenge_id,
		"player_id": owner,
		"terminal": bool(previous.get("terminal", false)),
		"detail": str(previous.get("detail", "")),
	})
	pending_finalizes = kept
	pending_finalize_attempt = id
	pending_finalize_score = stored_score
	pending_finalize_name = str(kept[kept.size() - 1].get("name", player_label))
	_save()


func clear_pending_finalize(attempt_id: String = "") -> void:
	var target := attempt_id.strip_edges()
	if target == "":
		if pending_finalize_attempt == "" and pending_finalizes.is_empty():
			return
		pending_finalizes = []
		pending_finalize_attempt = ""
		pending_finalize_score = 0
		pending_finalize_name = ""
		_save()
		return
	var kept: Array = []
	for row in pending_finalizes:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if str(row.get("attempt_id", "")).strip_edges() == target:
			continue
		kept.append(row)
	pending_finalizes = kept
	if pending_finalize_attempt == target:
		if kept.is_empty():
			pending_finalize_attempt = ""
			pending_finalize_score = 0
			pending_finalize_name = ""
		else:
			var head: Dictionary = kept[0]
			pending_finalize_attempt = str(head.get("attempt_id", ""))
			pending_finalize_score = int(head.get("score", 0))
			pending_finalize_name = str(head.get("name", ""))
	_save()


func _pending_finalize_has(attempt_id: String) -> bool:
	for row in pending_finalizes:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("attempt_id", "")).strip_edges() == attempt_id:
			return true
	return false


func _clean_pending_finalizes(rows: Array) -> Array:
	var out: Array = []
	var seen := {}
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var id := str(row.get("attempt_id", "")).strip_edges()
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		out.append(_finalize_row(id, int(row.get("score", 0)), str(row.get("name", "")), row))
	return out


func _finalize_row(id: String, score: int, player_label: String, source: Dictionary) -> Dictionary:
	return {
		"attempt_id": id,
		"score": score,
		"name": player_label,
		"challenge_date": str(source.get("challenge_date", "")).substr(0, 10),
		"challenge_id": str(source.get("challenge_id", "")).strip_edges(),
		"player_id": str(source.get("player_id", "")).strip_edges(),
		"terminal": bool(source.get("terminal", false)),
		"detail": str(source.get("detail", "")),
	}


func unlimited_week_key(unix_utc: int = -1) -> String:
	if unix_utc < 0:
		unix_utc = int(Time.get_unix_time_from_system())
	var day := Time.get_datetime_dict_from_unix_time(unix_utc)
	var back := (int(day.weekday) + 6) % 7
	var monday := Time.get_datetime_dict_from_unix_time(unix_utc - back * 86400)
	return "%04d-%02d-%02d" % [int(monday.year), int(monday.month), int(monday.day)]


func unlimited_month_key(unix_utc: int = -1) -> String:
	if unix_utc < 0:
		unix_utc = int(Time.get_unix_time_from_system())
	var day := Time.get_datetime_dict_from_unix_time(unix_utc)
	return "%04d-%02d" % [int(day.year), int(day.month)]


func pending_unlimited_period_open() -> bool:
	if pending_unlimited_score <= 0 or pending_unlimited_terminal:
		return false
	# A score earned before these keys existed is tied to the period it is
	# first seen in, then dropped if that weekly or monthly board ends.
	if pending_unlimited_week == "" or pending_unlimited_month == "":
		pending_unlimited_week = unlimited_week_key()
		pending_unlimited_month = unlimited_month_key()
		_save()
	if pending_unlimited_week == unlimited_week_key() and pending_unlimited_month == unlimited_month_key():
		return true
	mark_pending_unlimited_terminal()
	return false


func has_pending_unlimited() -> bool:
	return pending_unlimited_period_open()


func remember_pending_unlimited(score: int, player_label: String, run_id: String = "") -> void:
	if score <= 0 or score < pending_unlimited_score:
		return
	pending_unlimited_score = score
	pending_unlimited_name = player_label
	pending_unlimited_run_id = run_id.strip_edges()
	pending_unlimited_terminal = false
	pending_unlimited_week = unlimited_week_key()
	pending_unlimited_month = unlimited_month_key()
	_save()


func mark_pending_unlimited_terminal() -> void:
	if pending_unlimited_score <= 0 or pending_unlimited_terminal:
		return
	pending_unlimited_terminal = true
	_save()


func clear_pending_unlimited_if(score: int) -> void:
	if pending_unlimited_score <= 0 or pending_unlimited_score > score:
		return
	pending_unlimited_score = 0
	pending_unlimited_name = ""
	pending_unlimited_run_id = ""
	pending_unlimited_terminal = false
	pending_unlimited_week = ""
	pending_unlimited_month = ""
	_save()


func _encode_board(board: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for entry in board:
		out.append("%s\t%d" % [str(entry.get("name", "")), int(entry.get("score", 0))])
	return out


func _decode_board(raw: Variant) -> Array:
	var board: Array = []
	if raw is PackedStringArray:
		for line in raw:
			var parts := String(line).split("\t")
			if parts.size() < 2:
				continue
			board.append({"name": parts[0], "score": int(parts[1])})
	_sort_board(board)
	if board.size() > 10:
		board.resize(10)
	return board
