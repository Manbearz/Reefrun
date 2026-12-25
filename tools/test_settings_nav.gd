extends SceneTree

# Main menu settings navigation. Headless cannot present the native UMP form.
# Godot --headless --path . --script res://tools/test_settings_nav.gd


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed = 0
	var session = root.get_node("GameSession")
	var saved_id = str(session.player_id)
	var saved_phase = str(session.account_deletion_phase)
	var menu = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(menu)
	menu.set_process(false)
	menu.set_process_input(false)
	await process_frame
	var hold = menu.get_node_or_null("ProfileHoldNotice")
	if hold != null:
		hold.visible = false
		hold.free()
	failed += _check("production_hides_diagnostics", _production_quiet(menu))
	failed += _check("production_hides_mission_diagnostics", _production_mission_gate())
	failed += _check("editor_keeps_mission_diagnostics", _editor_mission_panel(menu))
	failed += _check("player_missions_remain", _player_missions(menu))
	failed += _check("home_has_cog_only", _cog(menu))
	failed += _check("iphone13_safe_cog", _iphone_cog(menu))
	failed += _check("settings_account_round_trip", _account_round_trip(menu, session))
	failed += _check("privacy_round_trip", _privacy_round_trip(menu))
	await process_frame
	failed += _check("ump_opens_only_when_required", _ump(menu))
	await process_frame
	failed += _check("rapid_taps_stay_single", _rapid(menu))
	failed += _check("modal_blocks_menu", _blocked(menu))
	failed += _check("iphone13_panels_match", _panels_match())
	failed += _check("pause_privacy_remains", _pause_label())
	var diag = _diagnostic_menu()
	failed += _check("diagnostic_keeps_speed_log", diag)
	session.player_id = saved_id
	session.account_deletion_phase = saved_phase
	print("[settings-nav] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _production_quiet(menu) -> bool:
	var ads = load("res://scripts/ads/ad_config.gd")
	if str(ads.mode_for_platform("ios")) != "production":
		return false
	if str(ads.monetization_mode()) == "diagnostic":
		return false
	if menu.find_child("SpeedLogButton", true, false) != null:
		return false
	if menu.find_child("AdDiagnosticsButton", true, false) != null:
		return false
	for child in menu.get_children():
		var script = child.get_script()
		if script != null and str(script.resource_path).ends_with("consent_debug_panel.gd"):
			return false
	return _home_button(menu, "SettingsButton") != null and _production_developer_gates()


func _production_mission_gate() -> bool:
	var diag = FileAccess.get_file_as_string("res://scripts/mission_diagnostics.gd")
	var menu = FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var enabled_at = diag.find("static func enabled()")
	var enabled_fn = diag.substr(enabled_at, 220) if enabled_at >= 0 else ""
	return (
		enabled_at >= 0
		and enabled_fn.find("EventLab.allowed()") >= 0
		and diag.find("TESTFLIGHT_PANEL") < 0
		and diag.find("StoreKit/receipt") < 0
		and diag.find("sandboxReceipt") < 0
		and menu.find("if not MissionDiagScript.enabled() or _mission_diag_row != null:") >= 0
		and menu.find('panel.name = "MissionDiagnostics"') >= 0
	)


func _production_developer_gates() -> bool:
	var menu = FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var game = FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var lab = FileAccess.get_file_as_string("res://scripts/events/event_lab.gd")
	var ads = FileAccess.get_file_as_string("res://scenes/menu/ad_diagnostics_panel.gd")
	var consent = FileAccess.get_file_as_string("res://scenes/menu/consent_debug_panel.gd")
	var speed = FileAccess.get_file_as_string("res://scripts/swim_speed_probe.gd")
	var session = FileAccess.get_file_as_string("res://autoload/game_session.gd")
	var dive = FileAccess.get_file_as_string("res://scripts/deep_dive/dive_test_mode.gd")
	return (
		lab.find("return str(config.monetization_mode()) == \"diagnostic\"") >= 0
		and lab.find("return OS.has_feature(\"editor\") and not OS.has_feature(\"template\")") >= 0
		and ads.find("return AdConfig.monetization_mode() == \"diagnostic\"") >= 0
		and consent.find("AdConfig.monetization_mode() != \"diagnostic\"") >= 0
		and speed.find("AdConfig.monetization_mode() == \"diagnostic\"") >= 0
		and session.find("return str(config.monetization_mode()) == \"diagnostic\"") >= 0
		and dive.find("return OS.has_feature(\"editor\") and not OS.has_feature(\"template\")") >= 0
		and menu.find("if not EventLab.allowed() or _event_test_row != null:") >= 0
		and menu.find("if not _editor_daily_debug_allowed() or _modes == null:") >= 0
		and menu.find("if AdConfig.monetization_mode() == \"diagnostic\":") >= 0
		and game.find("if EventLab.offered_on_pause():") >= 0
		and game.find("ad_diagnostics_panel.gd\").offered()") >= 0
	)


func _editor_mission_panel(menu) -> bool:
	var diag = load("res://scripts/mission_diagnostics.gd")
	return (
		OS.has_feature("editor")
		and not OS.has_feature("template")
		and bool(diag.enabled())
		and menu.find_child("MissionDiagnostics", true, false) != null
	)


func _player_missions(menu) -> bool:
	var source = FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	return (
		source.find("_mission_button = _hotspot(MODE_MISSIONS, _open_missions") >= 0
		and source.find("func _open_missions()") >= 0
		and source.find("_open_missions") >= 0
	)


func _cog(menu) -> bool:
	var button = _home_button(menu, "SettingsButton")
	if button == null:
		return false
	var icon = button.get_node_or_null("SettingsIcon") as TextureRect
	if icon == null or icon.texture == null:
		return false
	var image = icon.texture.get_image()
	if image == null or image.get_width() < 8:
		return false
	var corner = image.get_pixel(0, 0)
	var home_account = false
	var home = button.get_parent()
	for node in home.find_children("", "SpriteText", true, false):
		if str(node._text) == "ACCOUNT" or str(node._text) == "PRIVACY CHOICES":
			home_account = true
	var ratio = float(icon.texture.get_width()) / float(icon.texture.get_height())
	var center = button.position + button.size * 0.5
	var shadow = button.get_node_or_null("SettingsShadow") as TextureRect
	return (
		corner.a < 0.05
		and icon.size.x + 8.0 < button.size.x
		and icon.size.y + 8.0 < button.size.y
		and is_equal_approx(icon.size.x, 64.0)
		and is_equal_approx(icon.size.y, 64.0)
		and is_equal_approx(button.size.x, 93.6)
		and is_equal_approx(button.size.y, 93.6)
		and is_equal_approx(center.x, 48.0)
		and is_equal_approx(center.y, 48.0)
		and is_equal_approx(icon.position.x, (button.size.x - icon.size.x) * 0.5)
		and is_equal_approx(icon.position.y, (button.size.y - icon.size.y) * 0.5)
		and ratio > 0.9
		and ratio < 1.1
		and icon.material is ShaderMaterial
		and shadow != null
		and shadow.size.x > icon.size.x
		and shadow.modulate.r < 0.15
		and not home_account
	)


func _iphone_cog(menu) -> bool:
	var screen = Vector2(540.0, 540.0 * 844.0 / 390.0)
	var insets = Vector4(0.0, 47.0 * 540.0 / 390.0, 0.0, 34.0 * 540.0 / 390.0)
	var rect: Rect2 = menu._settings_button_rect(screen, insets)
	var center = rect.position + rect.size * 0.5
	var expected = Vector2(insets.x, insets.y) + Vector2(48.0, 48.0)
	var min_touch = 44.0 * 540.0 / 360.0
	return (
		absf(center.x - expected.x) < 0.2
		and absf(center.y - expected.y) < 0.2
		and rect.position.x >= insets.x - 0.1
		and rect.position.y >= insets.y - 0.1
		and rect.end.x <= screen.x - insets.z + 0.1
		and rect.end.y <= screen.y - insets.w + 0.1
		and rect.size.x >= min_touch
		and rect.size.y >= min_touch
		and rect.size.x >= 52.0 + 16.0
		and rect.size.y >= 52.0 + 16.0
	)


func _account_round_trip(menu, session) -> bool:
	session.player_id = "settings-nav-player"
	menu._open_settings()
	menu._open_settings()
	var settings = menu.get_node_or_null("SettingsOverlay")
	if settings == null or not _has_label(settings, "ACCOUNT") or not _has_label(settings, "PRIVACY SETTINGS"):
		return false
	if settings.get_node_or_null("AdDiagnosticsButton") != null:
		return false
	if settings.get_node_or_null("DailyStatusButton") != null:
		return false
	if not _inside(settings):
		return false
	if not _press_label(settings, "ACCOUNT"):
		return false
	if settings.visible or menu._account_sheet == null or not menu._account_sheet.visible:
		return false
	var sheet_prompt = _visible_prompt(menu._account_sheet)
	var body = ""
	var text = sheet_prompt.get_node_or_null("Body") if sheet_prompt != null else null
	if text != null:
		body = str(text._text)
	var art = str(sheet_prompt.get_meta("art_id", "")) if sheet_prompt != null else ""
	var confirming = (body.find("DELETE THIS ACCOUNT") >= 0 or art == "account_panel") and _has_label(sheet_prompt, "DELETE ACCOUNT") and _has_label(sheet_prompt, "CANCEL") and not _has_label(sheet_prompt, "PRIVACY POLICY")
	var phase_before = str(session.account_deletion_phase)
	if not confirming or not _press_label(sheet_prompt, "CANCEL"):
		return false
	return (
		not menu._account_sheet.visible
		and settings.visible
		and str(session.account_deletion_phase) == phase_before
		and menu.get_node_or_null("SettingsOverlay") != null
	)


func _privacy_round_trip(menu) -> bool:
	var settings = menu.get_node_or_null("SettingsOverlay")
	if settings == null or not settings.visible:
		menu._open_settings()
		settings = menu.get_node_or_null("SettingsOverlay")
	if settings == null or not _press_label(settings, "PRIVACY SETTINGS"):
		return false
	menu._open_privacy_settings()
	var privacy = menu.get_node_or_null("PrivacySettings")
	if privacy == null or settings.visible or not privacy.visible:
		return false
	if not _unavailable(privacy):
		return false
	if not _inside(privacy):
		return false
	if not _press_close(privacy):
		return false
	return not privacy.visible and settings.visible and not _has_label(privacy, "PRIVACY CHOICES")


func _ump(menu) -> bool:
	var ads = root.get_node("RewardedAds")
	var saved = ads._provider
	var probe = PrivacyProbe.new()
	ads._provider = probe
	probe.required = false
	menu._open_privacy_settings()
	var privacy = menu.get_node_or_null("PrivacySettings")
	if privacy == null:
		ads._provider = saved
		probe.free()
		return false
	menu._fill_privacy_settings()
	var blocked: bool = _unavailable(privacy) and probe.opened == 0
	menu._open_privacy_choices()
	blocked = blocked and probe.opened == 0
	probe.required = true
	menu._fill_privacy_settings()
	var opened = false
	var available = str(privacy.get_meta("art_id", "")) == "privacy_panel"
	var note = privacy.get_node_or_null("UnavailableNote")
	available = available and (note == null or not note.visible)
	if available and _has_label(privacy, "PRIVACY CHOICES") and _press_label(privacy, "PRIVACY CHOICES"):
		opened = probe.opened == 1 and privacy.visible
	probe.required = false
	menu._fill_privacy_settings()
	var dropped: bool = _unavailable(privacy) and probe.opened == 1
	if privacy.visible:
		menu._close_privacy_settings()
	var settings = menu.get_node_or_null("SettingsOverlay")
	var back: bool = settings != null and settings.visible
	ads._provider = saved
	probe.free()
	return blocked and opened and dropped and back


func _rapid(menu) -> bool:
	for _i in 4:
		menu._open_settings()
	var count = 0
	for child in menu.get_children():
		if str(child.name) == "SettingsOverlay":
			count += 1
	if count != 1:
		return false
	for _j in 3:
		menu._open_privacy_settings()
	var privacy_count = 0
	for child in menu.get_children():
		if str(child.name) == "PrivacySettings":
			privacy_count += 1
	return privacy_count == 1


func _blocked(menu) -> bool:
	var settings = menu.get_node_or_null("SettingsOverlay")
	if settings == null:
		return false
	if settings.visible == false:
		menu._close_privacy_settings()
	var launching_before: bool = bool(menu._launching)
	menu._on_menu_touch_press(Vector2(270, 700))
	var consumed: bool = menu._modal_touch(Vector2(2, 2))
	if not (bool(menu._launching) == launching_before and consumed and settings.visible):
		return false
	if not _press_close(settings):
		return false
	return not settings.visible and menu._account_sheet != null and not menu._account_sheet.visible and not menu._modal_open()


func _diagnostic_menu() -> bool:
	OS.set_environment("REEFRUN_SWIM_DIAG", "1")
	var menu = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(menu)
	menu.set_process(false)
	menu.set_process_input(false)
	var speed = menu.find_child("SpeedLogButton", true, false)
	var cog = menu.find_child("SettingsButton", true, false)
	var consent = false
	for child in menu.get_children():
		var script = child.get_script()
		if script != null and str(script.resource_path).ends_with("consent_debug_panel.gd"):
			consent = true
	var ok = speed != null and cog != null and not consent
	menu.free()
	OS.set_environment("REEFRUN_SWIM_DIAG", "")
	return ok


func _unavailable(privacy) -> bool:
	var note = privacy.get_node_or_null("UnavailableNote")
	return (
		str(privacy.get_meta("art_id", "")) == "privacy_panel_unavailable"
		and note != null
		and note.visible
		and str(note._text) == "CHOICES UNAVAILABLE"
		and not _has_label(privacy, "PRIVACY CHOICES")
		and _has_label(privacy, "PRIVACY POLICY")
	)


func _panels_match() -> bool:
	var screen = Vector2(540.0, 540.0 * 844.0 / 390.0)
	var insets = Vector4(0.0, 47.0 * 540.0 / 390.0, 0.0, 34.0 * 540.0 / 390.0)
	var ids = ["settings_panel", "privacy_panel", "privacy_panel_unavailable", "account_panel"]
	var width = -1.0
	var center = -1.0
	for id in ids:
		var tex = root.get_node("Sprites").tex(id)
		if tex == null:
			return false
		var extra = 0.0
		if id == "privacy_panel_unavailable":
			extra = 42.0
		var rect = load("res://scripts/art_prompt.gd").fitted_panel(tex.get_size(), screen, insets, extra)
		var tex_size = tex.get_size()
		var aspect = tex_size.x / tex_size.y
		if absf(rect.size.x / rect.size.y - aspect) > 0.01:
			return false
		if rect.size.x < 460.0:
			return false
		var mid = rect.position.x + rect.size.x * 0.5
		if width < 0.0:
			width = rect.size.x
			center = mid
		elif absf(rect.size.x - width) > 1.0 or absf(mid - center) > 1.0:
			return false
	var safe_center = insets.x + (screen.x - insets.x - insets.z) * 0.5
	return absf(center - safe_center) < 1.0


func _pause_label() -> bool:
	var menu = FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var game = FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var choices = menu.find("func _open_privacy_choices")
	var show = menu.find("show_privacy_options()", choices)
	var gate = menu.find("privacy_options_required()", choices)
	return (
		game.find("PRIVACY CHOICES") >= 0
		and menu.find("PRIVACY CHOICES") >= 0
		and choices >= 0
		and gate >= 0
		and show > gate
		and menu.find('monetization_mode() == "diagnostic"') >= 0
	)


func _home_button(menu, node_name: String):
	return menu.find_child(node_name, true, false)


func _has_label(prompt, label: String) -> bool:
	for child in prompt.get_children():
		if child is BaseButton and child.visible and str(child.get_meta("prompt_label", "")) == label:
			return true
	return false


func _press_label(prompt, label: String) -> bool:
	for child in prompt.get_children():
		if child is BaseButton and child.visible and str(child.get_meta("prompt_label", "")) == label:
			return bool(prompt.press_at(child.get_global_rect().get_center()))
	return false


func _press_close(prompt) -> bool:
	var close = prompt.get_node_or_null("ClosePrompt") as Control
	if close == null:
		return false
	return bool(prompt.press_at(close.get_global_rect().get_center()))


func _visible_prompt(sheet):
	if sheet == null:
		return null
	for child in sheet.get_children():
		if child.visible:
			return child
	return null


func _inside(prompt) -> bool:
	var panel = prompt.get_node_or_null("Panel") as Control
	var close = prompt.get_node_or_null("ClosePrompt") as Control
	if panel == null or close == null:
		return false
	var screen = RR.screen_size()
	var panel_rect = Rect2(panel.position, panel.size)
	var close_rect = Rect2(close.position, close.size)
	if panel_rect.size.x < 64.0 or panel_rect.size.y < 64.0:
		return false
	if not Rect2(Vector2.ZERO, screen).encloses(panel_rect):
		return false
	return panel_rect.grow(4.0).encloses(close_rect)


func _check(name: String, ok: bool) -> int:
	print("[settings-nav] %s %s" % ["ok" if ok else "FAIL", name])
	return 0 if ok else 1


class PrivacyProbe extends RewardedAdProvider:
	var required = false
	var opened = 0

	func privacy_options_required() -> bool:
		return required

	func show_privacy_options() -> void:
		if not required:
			return
		opened += 1
