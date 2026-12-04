extends SceneTree

const MENU_FAILURE := "Couldn't open the menu."

var _boot_script = null

var _failed := 0


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_check("hooks_stay_in_editor", OS.has_feature("editor") and not OS.has_feature("template"))
	await _normal_boot()
	await _optional_stall()
	await _optional_fail()
	await _menu_failure_and_retry()
	await _rapid_retry()
	await _late_sprite()
	await _offline_startup()
	await _background_during_load()
	await _mask_fallback()
	_empty_mask_rejected()
	_boot().test_reset()
	DiveObstacle.test_release_masks()
	print("[boot-recover] failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)


func _normal_boot() -> void:
	_boot().test_reset()
	var started := Time.get_ticks_usec()
	var screen := _make()
	var max_frame := 0
	var previous := started
	for _frame in 500:
		await process_frame
		var now := Time.get_ticks_usec()
		max_frame = maxi(max_frame, now - previous)
		previous = now
		if not is_instance_valid(screen):
			break
	var timing: Dictionary = root.get_meta("boot_ms", {})
	var shown := float(timing.get("shown", -1.0))
	var spawned := float(timing.get("spawned", -1.0))
	var menu_ok := _menu_count() == 1
	_check("normal_boot_opens", menu_ok and shown > 0.0 and shown < 4000.0, "shown=%.0f" % shown)
	_check("normal_boot_not_waiting_deadline", not timing.has("deadline"), "shown=%.0f" % shown)
	_check("masks_ready_after_boot", DiveObstacle.masks_ready())
	var rock := DiveAssets.tex("rock_c")
	var mask: Dictionary = DiveObstacle._mask(rock) if rock != null else {}
	_check("rock_mask_cached", int(mask.get("w", 0)) >= 8 and int(mask.get("h", 0)) >= 8)
	_check("no_empty_masks", _masks_are_solid())
	var finish_started := Time.get_ticks_usec()
	DiveObstacle.finish_mask_warm()
	var finish_usec := Time.get_ticks_usec() - finish_started
	_check("warm_queue_already_finished", finish_usec < 50000, "usec=%d" % finish_usec)
	print("[boot-recover] normal shown=%.0f spawned=%.0f max_frame=%d finish_warm=%d" % [shown, spawned, max_frame, finish_usec])
	_drop_menus()


func _optional_stall() -> void:
	_boot().test_reset()
	_boot().test_stall_id = "background"
	_boot().test_deadline_msec = 0
	var screen := _make()
	var opened := await _wait_menu(700)
	_check("stall_still_opens", opened and _menu_count() == 1)
	_check("stall_released_optional", opened and root.get_meta("boot_ms", {}).has("deadline"))
	_boot().test_stall_id = ""
	for _frame in 40:
		await process_frame
	_check("stall_can_finish_later", _sprites().peek("background") != null)
	if is_instance_valid(screen):
		screen.queue_free()
	_drop_menus()


func _optional_fail() -> void:
	_boot().test_reset()
	_boot().test_fail_id = "background"
	_boot().test_deadline_msec = 0
	_sprites().textures.erase("background")
	var screen := _make()
	var started := Time.get_ticks_msec()
	var failures := 0
	var opened := false
	for _frame in 700:
		await process_frame
		if is_instance_valid(screen):
			failures = int(screen._failed)
		if _menu_count() == 1:
			opened = true
			break
	var elapsed := Time.get_ticks_msec() - started
	_check("failed_sprite_still_opens", opened and elapsed < 8000, "ms=%d" % elapsed)
	_check("failed_sprite_is_optional", failures > 0 and failures < 5, "failed=%d ms=%d" % [failures, elapsed])
	_drop_menus()


func _menu_failure_and_retry() -> void:
	_boot().test_reset()
	_boot().test_fail_menu = true
	_boot().test_deadline_msec = 0
	var screen := _make()
	var appeared := await _wait_retry(screen, 180)
	var button := _retry(screen)
	_check("retry_appears", appeared and button != null and str(screen._status.text) == MENU_FAILURE)
	_check("auto_retries_exhausted", int(screen._menu_retries) >= 2 and screen._menu_node == null)
	_check("retry_is_tappable", button != null and button.size.y >= 72.0, "h=%.0f" % (button.size.y if button else 0.0))
	if button == null:
		_check("failed_retry_returns", false, "no button")
		_check("manual_retry_opens", false, "no button")
		_drop_menus()
		return
	var before := _menu_count()
	button.pressed.emit()
	for _frame in 20:
		await process_frame
	button = _retry(screen)
	_check("failed_retry_returns", is_instance_valid(screen) and button != null and button.visible and screen._menu_node == null and _menu_count() == before)
	_boot().test_fail_menu = false
	button.pressed.emit()
	var opened := await _wait_menu(400)
	_check("manual_retry_opens", opened and _menu_count() == 1)
	_drop_menus()


func _rapid_retry() -> void:
	_boot().test_reset()
	_boot().test_fail_menu = true
	_boot().test_deadline_msec = 0
	var screen := _make()
	var appeared := await _wait_retry(screen, 180)
	var button := _retry(screen)
	var requests := int(screen.menu_requests)
	if appeared and button != null:
		for _tap in 5:
			button.pressed.emit()
	_check("rapid_retry_once", appeared and int(screen.retry_presses) == 1 and int(screen.menu_requests) <= requests + 1, "presses=%d requests=%d" % [int(screen.retry_presses), int(screen.menu_requests)])
	_check("rapid_retry_no_menu", screen._menu_node == null and _menu_count() == 0)
	_boot().test_fail_menu = false
	if is_instance_valid(screen):
		screen.queue_free()
	_drop_menus()


func _late_sprite() -> void:
	_boot().test_reset()
	_boot().test_stall_id = "fish_blue"
	_boot().test_deadline_msec = 0
	_sprites().textures.erase("fish_blue")
	_make()
	var opened := await _wait_menu(700)
	_boot().test_stall_id = ""
	for _frame in 40:
		await process_frame
	_check("late_sprite_after_deadline", opened and _sprites().peek("fish_blue") != null and _menu_count() == 1)
	_drop_menus()


func _offline_startup() -> void:
	_boot().test_reset()
	var backend := root.get_node("Backend")
	var session := root.get_node("GameSession")
	session.pending_daily_start = {"key": "batch-d-pending", "phase": "claim"}
	session._profile_hold = true
	session._profile_hold_notice_shown = false
	_make()
	var opened := await _wait_menu(700)
	var menu := current_scene
	var notice := menu.get_node_or_null("ProfileHoldNotice") if menu != null else null
	_check("airplane_opens_menu", opened and not backend.has_session())
	_check("auth_failure_still_opens", opened and _menu_count() == 1)
	_check("pending_daily_survives_boot", str(session.pending_daily_start.get("key", "")) == "batch-d-pending")
	_check("profile_hold_notice", notice != null)
	session.pending_daily_start = {}
	session._profile_hold = false
	_drop_menus()


func _background_during_load() -> void:
	_boot().test_reset()
	var screen := _make()
	await process_frame
	var elapsed_before := int(screen._elapsed_msec)
	screen.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	for _frame in 40:
		await process_frame
	var elapsed_after := int(screen._elapsed_msec)
	var spawned_while_paused: bool = screen._menu_node != null
	screen.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var opened := await _wait_menu(700)
	_check("pause_does_not_burn_deadline", elapsed_after - elapsed_before < 40, "before=%d after=%d" % [elapsed_before, elapsed_after])
	_check("pause_does_not_open_menu", not spawned_while_paused and opened and _menu_count() == 1)
	if is_instance_valid(screen):
		screen.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		screen.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	for _frame in 5:
		await process_frame
	_check("resume_does_not_duplicate_menu", _menu_count() == 1)
	_drop_menus()


func _mask_fallback() -> void:
	_boot().test_reset()
	DiveObstacle.test_reset_warm()
	DiveObstacle.test_forget_mask("rock_c")
	DiveObstacle.test_hold_mask("rock_c")
	_boot().test_deadline_msec = 0
	_make()
	var opened := await _wait_menu(700)
	var rock_path := "res://assets/deep_dive/rock_c.png"
	var cached_early: bool = DiveObstacle._masks.has(rock_path)
	_check("deadline_does_not_cache_held_mask", opened and not cached_early and not DiveObstacle.masks_ready())
	_check("fallback_keeps_other_masks_solid", _masks_are_solid())
	DiveObstacle.test_release_masks()
	var started := Time.get_ticks_usec()
	DiveObstacle.finish_mask_warm()
	var usec := Time.get_ticks_usec() - started
	var rock := DiveAssets.tex("rock_c")
	var mask: Dictionary = DiveObstacle._mask(rock) if rock != null else {}
	_check("fallback_builds_mask_before_play", DiveObstacle.masks_ready() and int(mask.get("w", 0)) >= 8 and int(mask.get("h", 0)) >= 8, "usec=%d" % usec)
	_check("fallback_does_not_cache_empty", _masks_are_solid())
	print("[boot-recover] mask_fallback usec=%d" % usec)
	_drop_menus()


func _empty_mask_rejected() -> void:
	var tex := PlaceholderTexture2D.new()
	tex.resource_path = "res://assets/deep_dive/__empty_boot_test.png"
	var before := DiveObstacle._masks.size()
	DiveObstacle._mask(tex)
	_check("empty_texture_not_cached", not DiveObstacle._masks.has(tex.resource_path) and DiveObstacle._masks.size() == before)


func _boot():
	if _boot_script == null:
		_boot_script = load("res://scenes/boot/loading_screen.gd")
	return _boot_script


func _sprites() -> Node:
	return root.get_node("Sprites")


func _make() -> Node:
	var screen: Node = load("res://scenes/boot/loading_screen.tscn").instantiate()
	screen.size = Vector2(1080, 1920)
	root.add_child(screen)
	return screen


func _wait_menu(frames: int) -> bool:
	for _frame in frames:
		await process_frame
		if _menu_count() == 1:
			return true
	return false


func _wait_retry(screen: Node, frames: int) -> bool:
	for _frame in frames:
		await process_frame
		if not is_instance_valid(screen):
			return false
		var button := _retry(screen)
		if button != null and button.visible and str(screen._status.text) == MENU_FAILURE:
			return true
	return false


func _retry(screen: Node) -> Button:
	if screen == null or not is_instance_valid(screen):
		return null
	return screen.find_child("BootRetry", true, false) as Button


func _menu_count() -> int:
	var count := 0
	for child in root.get_children():
		var script: Script = child.get_script() as Script
		if script != null and str(script.resource_path).ends_with("main_menu.gd"):
			count += 1
	return count


func _drop_menus() -> void:
	var doomed: Array[Node] = []
	for child in root.get_children():
		var script: Script = child.get_script() as Script
		if script != null and (str(script.resource_path).ends_with("main_menu.gd") or str(script.resource_path).ends_with("loading_screen.gd")):
			doomed.append(child)
	for node in doomed:
		if is_instance_valid(node):
			node.free()
	current_scene = null


func _masks_are_solid() -> bool:
	for path in DiveObstacle._masks.keys():
		var mask: Dictionary = DiveObstacle._masks[path]
		var w := int(mask.get("w", 0))
		var h := int(mask.get("h", 0))
		var bytes: PackedByteArray = mask.get("px", PackedByteArray())
		if w < 8 or h < 8 or bytes.size() != w * h:
			return false
	return not DiveObstacle._masks.is_empty()


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_failed += 1
		push_error("[boot-recover] %s %s" % [name, detail])
	print("[boot-recover] %s=%s %s" % [name, "ok" if ok else "FAIL", detail])
