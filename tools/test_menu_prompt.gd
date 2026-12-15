extends SceneTree

# Layout for the shared menu dialog. There is no prompt texture; the plate is
# the reef panel, and long account copy has to wrap inside it.
# Scripts load after autoloads exist. A top-level preload compiles the glyph
# text before the Sprites autoload is in scope.
# Godot --headless --path . --script res://tools/test_menu_prompt.gd


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := 0
	var text_script = load("res://scripts/sprite_text.gd")
	var prompt_script = load("res://scripts/menu_prompt.gd")
	if text_script == null or prompt_script == null:
		_check("scripts_load", false)
		quit(1)
		return
	var body = text_script.new()
	root.add_child(body)
	var sentence := "Delete this account? Scores, the name, ghosts, missions, coins, and cosmetics on this device are erased. This cannot be undone."
	var height: float = body.configure_block(sentence, 18.0, 412.0)
	failed += _check("body_wraps", int(body.get("block_lines")) >= 2 and body.size.x <= 412.5 and height > 18.0 and height == body.size.y)
	body.queue_free()
	var hits := {"n": 0}
	var prompt = prompt_script.new()
	root.add_child(prompt)
	await process_frame
	prompt.show_message(
		"The connection failed. The server did not confirm deletion. The account may still exist. Nothing on this device was erased.",
		[
			{"label": "PRIVACY POLICY", "call": func() -> void: hits["n"] += 1},
			{"label": "SUPPORT", "call": Callable()},
			{"label": "TRY AGAIN", "call": Callable()},
			{"label": "RESET DEVICE", "call": Callable()},
			{"label": "CLOSE", "call": Callable()},
		]
	)
	await process_frame
	failed += _check("prompt_contains_copy", _contained(prompt))
	var buttons := _buttons(prompt)
	failed += _check("prompt_has_actions", buttons.size() == 5)
	if buttons.size() > 0:
		var hit: bool = prompt.press_at(buttons[0].get_global_rect().get_center())
		failed += _check("prompt_button_receives_tap", hit and int(hits["n"]) == 1)
	failed += _check("prompt_miss_does_not_activate", not prompt.press_at(Vector2(1, 1)))
	prompt.show_message(("Account deletion stays on the reef. ").repeat(40), [
		{"label": "CANCEL", "call": Callable()},
	])
	await process_frame
	failed += _check("long_copy_stays_inside", _contained(prompt))
	var menu := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	var touch := _slice(menu, "func _on_menu_touch_press", "func _on_menu_touch_release")
	failed += _check("menu_blocks_modal_taps", touch.find("_modal_touch(pos)") >= 0 and touch.find("_modal_touch(pos)") < touch.find("_press_button_at"))
	var sheet := FileAccess.get_file_as_string("res://scenes/menu/account_sheet.gd")
	failed += _check("sheet_uses_shared_prompt", sheet.find("MenuPromptScript.new()") >= 0 and sheet.find("may still exist") >= 0)
	print("[menu-prompt] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _contained(prompt: Node) -> bool:
	var panel := prompt.get_node_or_null("Panel") as Control
	var text := prompt.get_node_or_null("Body") as Control
	if panel == null or text == null:
		return false
	var screen := RR.screen_size()
	var panel_rect := Rect2(panel.position, panel.size)
	var text_rect := Rect2(text.position, text.size)
	if not _inside(panel_rect, Rect2(Vector2.ZERO, screen), 1.0):
		return false
	if not _inside(text_rect, panel_rect, 1.0):
		return false
	if int(text.get("block_lines")) < 2:
		return false
	var previous := text_rect.end.y
	for btn in _buttons(prompt):
		var rect := Rect2(btn.position, btn.size)
		if rect.position.y + 0.5 < previous:
			return false
		if not _inside(rect, panel_rect, 1.0):
			return false
		previous = rect.end.y
	return true


func _inside(inner: Rect2, outer: Rect2, slop: float) -> bool:
	return (
		inner.position.x >= outer.position.x - slop
		and inner.position.y >= outer.position.y - slop
		and inner.end.x <= outer.end.x + slop
		and inner.end.y <= outer.end.y + slop
	)


func _buttons(prompt: Node) -> Array[Button]:
	var found: Array[Button] = []
	for child in prompt.get_children():
		if child is Button and (child as Button).visible:
			found.append(child)
	return found


func _slice(src: String, start: String, stop: String) -> String:
	var at := src.find(start)
	if at < 0:
		return ""
	var end := src.find(stop, at + start.length())
	if end < 0:
		return src.substr(at)
	return src.substr(at, end - at)


func _check(name: String, ok: bool) -> int:
	print("[menu-prompt] %s %s" % ["ok" if ok else "FAIL", name])
	return 0 if ok else 1
