extends SceneTree

# Targeted spent-fish texture check. Remaining-lives counts are not enough.
# Godot --headless --path . --script res://tools/test_daily_fish_paint.gd

const DailyAttemptScript := preload("res://scripts/daily_attempt.gd")
const ReportGate := preload("res://scripts/daily_status_report.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var ok := true
	ok = _check("gray_assets_match_fish_art", _gray_assets()) and ok
	ok = _check("spent_fish_use_gray_textures", _spent_textures()) and ok
	ok = _check("compressed_source_becomes_gray", _compressed_source()) and ok
	ok = _check("missing_gray_does_not_keep_color", _missing_gray()) and ok
	ok = _check("daily_status_report_is_disabled", _status_report_disabled()) and ok
	ok = _check("status_report_reads_fish_pixels", _status_report()) and ok
	print("[daily-fish-paint] ok=%s" % ok)
	quit(0 if ok else 1)


func _check(name: String, passed: bool) -> bool:
	print("[daily-fish-paint] %s %s" % ["ok" if passed else "FAIL", name])
	return passed


func _gray_assets() -> bool:
	var sprites := root.get_node_or_null("Sprites")
	if sprites == null:
		return false
	for fish_id in RR.FISH_IDS:
		var color_tex: Texture2D = sprites.tex(str(fish_id))
		var gray_path := "res://assets/sprites/daily_gray/%s.png" % fish_id
		if color_tex == null or not ResourceLoader.exists(gray_path):
			print("[daily-fish-paint] missing ", fish_id)
			return false
		var gray_tex: Texture2D = load(gray_path)
		if gray_tex == null:
			return false
		if gray_tex.get_width() != color_tex.get_width() or gray_tex.get_height() != color_tex.get_height():
			print("[daily-fish-paint] size ", fish_id)
			return false
		if _has_color(gray_tex) or not _has_color(color_tex):
			print("[daily-fish-paint] pixels ", fish_id)
			return false
	return true


func _spent_textures() -> bool:
	var menu = _menu()
	if menu == null:
		return false
	var sprites := root.get_node_or_null("Sprites")
	var color_tex: Texture2D = sprites.tex("fish_blue")
	menu._daily_fish_id = "fish_blue"
	menu._remember_fish_color(color_tex)
	menu._layout_daily_fish()
	color_tex = menu._daily_fish_color
	var placed: Array = menu.daily_fish_screen_rects(Rect2(Vector2.ZERO, Vector2(menu.MODE_W, menu.MODE_H)))
	var sizes_ok: bool = color_tex != null
	for i in 3:
		var icon: TextureRect = menu._daily_fish[i]
		if icon.size != placed[i].size or icon.position != placed[i].position:
			sizes_ok = false
	var cases := [
		[3, [true, true, true]],
		[2, [true, true, false]],
		[1, [true, false, false]],
		[0, [false, false, false]],
	]
	var matched: bool = sizes_ok and menu._daily_fish_gray_tex != null and menu._daily_fish_gray_tex != color_tex
	for case in cases:
		menu._apply_attempt_fish(int(case[0]))
		if not _icons_match(menu, case[1], color_tex):
			matched = false
			print("[daily-fish-paint] lives ", case[0], " textures did not match")
	menu._modes.free()
	return matched


func _compressed_source() -> bool:
	var menu = _menu()
	if menu == null:
		return false
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.12, 0.45, 0.92, 1.0))
	if img.compress(Image.COMPRESS_ETC2) != OK:
		menu._modes.free()
		return false
	var tex := ImageTexture.create_from_image(img)
	menu._daily_fish_id = ""
	menu._remember_fish_color(tex)
	menu._apply_attempt_fish(1)
	var gray_ok: bool = menu._daily_fish_gray_tex != null and not menu._texture_has_color(menu._daily_fish_gray_tex)
	var spent_ok := _icons_match(menu, [true, false, false], tex)
	menu._modes.free()
	return gray_ok and spent_ok


func _missing_gray() -> bool:
	var menu = _menu()
	if menu == null:
		return false
	var sprites := root.get_node_or_null("Sprites")
	var color_tex: Texture2D = sprites.tex("fish_blue")
	menu._daily_fish_id = "fish_blue"
	menu._remember_fish_color(color_tex)
	menu._daily_fish_gray_tex = null
	menu._apply_attempt_fish(1)
	var kept_color := false
	for i in 3:
		var icon: TextureRect = menu._daily_fish[i]
		var lit := DailyAttemptScript.fish_lit(i, 1)
		if lit:
			if icon.texture != color_tex or icon.material != null:
				kept_color = true
		elif icon.texture == color_tex and icon.material == null:
			kept_color = true
		elif icon.material == null:
			kept_color = true
	menu._modes.free()
	return not kept_color


func _status_report_disabled() -> bool:
	var panel := load("res://scenes/menu/daily_status_report_panel.gd")
	var settings := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	return (
		not ReportGate.enabled()
		and panel != null
		and not panel.offered()
		and settings.find("if preload(\"res://scripts/daily_status_report.gd\").enabled():") >= 0
		and settings.find("DAILY STATUS") >= 0
	)


func _status_report() -> bool:
	var menu = _menu()
	if menu == null:
		return false
	var sprites := root.get_node_or_null("Sprites")
	menu._daily_fish_id = "fish_blue"
	menu._remember_fish_color(sprites.tex("fish_blue"))
	menu._last_daily_status = {
		"ok": true,
		"error": "",
		"challenge_id": "daily:test",
		"attempts_used": 2,
		"attempts_remaining": 1,
	}
	menu._note_daily_status_history(menu._last_daily_status)
	menu._apply_attempt_fish(1)
	var text: String = menu.daily_status_report_text()
	var needed := [
		"player_prefix=",
		"challenge_id=daily:test",
		"rpc=ok",
		"server_attempts_used=2",
		"server_attempts_remaining=1",
		"cached_attempts_used=",
		"ui_lives=1",
		"colored_pixels=true",
		"colored_pixels=false",
		"refresh_history:",
	]
	var found := true
	for piece in needed:
		if text.find(piece) < 0:
			print("[daily-fish-paint] report missing ", piece)
			found = false
	menu._modes.free()
	return found


func _menu():
	var menu_script: GDScript = load("res://scenes/menu/main_menu.gd") as GDScript
	if menu_script == null:
		return null
	var menu = menu_script.new()
	var host := Control.new()
	menu._modes = host
	menu._mode_origin = Vector2.ZERO
	menu._mode_scale = Vector2.ONE
	menu._build_daily_fish()
	return menu


func _icons_match(menu, lit: Array, color_tex: Texture2D) -> bool:
	if menu._daily_fish.size() != 3:
		return false
	for i in 3:
		var icon: TextureRect = menu._daily_fish[i]
		if icon.modulate != Color.WHITE or icon.self_modulate != Color.WHITE or icon.use_parent_material:
			return false
		var want_color: bool = bool(lit[i])
		if want_color:
			if icon.texture != color_tex or icon.material != null or not menu._texture_has_color(icon.texture):
				return false
		else:
			if icon.texture != menu._daily_fish_gray_tex or icon.material != null:
				return false
			if icon.texture == null or menu._texture_has_color(icon.texture):
				return false
	return true


func _has_color(tex: Texture2D) -> bool:
	var menu_script: GDScript = load("res://scenes/menu/main_menu.gd") as GDScript
	var menu = menu_script.new()
	var colored: bool = menu._texture_has_color(tex)
	menu.free()
	return colored
