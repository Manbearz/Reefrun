extends SceneTree

# Drives the real menu with raw touches. PhoneKeyboard repeats how Godot 4.7.2
# turns edits in the hidden iOS and Android text fields into key events, so a
# caret the native side was not told about shows up as a wrong name here.


class PhoneKeyboard:
	var ios := true
	var shown := 0
	var text := ""
	var from := 0
	var to := 0
	var limit := 0
	var had_selection := false

	func show(value: String, max_length: int, start: int, end: int) -> void:
		shown += 1
		from = start
		to = start if end < 0 else end
		had_selection = to > from
		if ios:
			text = value
			limit = 0
		else:
			# Android keeps only the text before the caret and caps the rest.
			text = value.substr(0, to)
			limit = max_length - (value.length() - to)

	func type(letters: String) -> void:
		for letter in letters:
			_replace(from, to, letter)

	func backspace() -> void:
		if to > from:
			_replace(from, to, "")
		elif from > 0:
			_replace(from - 1, from, "")
		elif not ios and text == "":
			_key(KEY_BACKSPACE, 0)

	func _replace(start: int, end: int, letters: String) -> void:
		if not ios:
			letters = letters.substr(0, maxi(0, limit - (text.length() - (end - start))))
			if letters == "" and start == end:
				return
		var before := text
		var old_from := from
		var old_selected := to > from
		text = before.substr(0, start) + letters + before.substr(end)
		from = start + letters.length()
		to = from
		if ios:
			if old_selected:
				_key(KEY_BACKSPACE, 0)
				var begin := mini(old_from, from)
				_enter(text.substr(begin, from - begin))
				return
			var gone := before.substr(0, old_from)
			var head := text.substr(0, from)
			var same := 0
			while same < mini(gone.length(), head.length()) and gone[same] == head[same]:
				same += 1
			for i in gone.length() - same:
				_key(KEY_BACKSPACE, 0)
			_enter(head.substr(same))
			return
		for i in end - start:
			_key(KEY_BACKSPACE, 0)
			if had_selection:
				had_selection = false
				break
		_enter(letters)

	func _enter(letters: String) -> void:
		for letter in letters:
			_key(KEY_NONE, letter.unicode_at(0))

	func _key(code: Key, unicode: int) -> void:
		for pressed in [true, false]:
			var event := InputEventKey.new()
			event.keycode = code
			event.physical_keycode = code
			event.unicode = unicode
			event.pressed = pressed
			Input.parse_input_event(event)


var _menu: Control
var _field
var _phone: PhoneKeyboard
var _session: Node


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_session = root.get_node("GameSession")
	_session.player_name = "CORALS"
	_menu = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(_menu)
	await _frames(4)
	_field = _menu.get("_name_edit")
	# Editor-only test panels sit over the name field and take mouse clicks.
	for panel_name in ["EventDiagnostics", "EditorDailyTest"]:
		var panel := _menu.get_node_or_null(panel_name) as Control
		if panel != null:
			panel.visible = false
	var ok := true
	ok = _check(_test_setup(), "setup") and ok
	for ios in [true, false]:
		var label := "ios" if ios else "android"
		_phone = PhoneKeyboard.new()
		_phone.ios = ios
		_field.keyboard_override = _phone.show
		ok = _check(await _test_caret(), label + " caret") and ok
		ok = _check(await _test_edit_middle(), label + " edit middle") and ok
		ok = _check(await _test_move_again(), label + " move while open") and ok
		ok = _check(await _test_replace_all(), label + " replace all") and ok
		ok = _check(await _test_drag_select(), label + " drag select") and ok
		ok = _check(await _test_limit(), label + " limit") and ok
		ok = _check(await _test_clear(), label + " clear") and ok
		ok = _check(await _test_cancel(), label + " cancel") and ok
	ok = _check(await _test_mouse(), "mouse") and ok
	ok = _check(_test_validation(), "validation") and ok
	ok = _check(await _test_identity(), "identity") and ok
	ok = _check(_test_web(), "web") and ok
	print("[name-input] ok=%s" % ok)
	_menu.queue_free()
	await process_frame
	quit(0 if ok else 1)


func _test_setup() -> bool:
	return (
		not bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch"))
		and _field.text == "CORALS"
		and _field.max_length == _session.NAME_MAX_LEN
		and _session.NAME_MAX_LEN == 7
	)


func _test_caret() -> bool:
	await _reset("CORALS")
	for column in [0, 1, 3, 5, 6]:
		await _tap(column)
		if _field.caret_column != column:
			push_error("[name-input] tap for %d placed the caret at %d" % [column, _field.caret_column])
			return false
		if _phone.from != column or _phone.to != column or _field.has_selection():
			push_error("[name-input] keyboard caret %d-%d, expected %d" % [_phone.from, _phone.to, column])
			return false
	# The painted caret has to agree with the hit test.
	var margin: float = _field.get_theme_stylebox("normal").get_margin(SIDE_LEFT)
	await _touch(_field.global_position + Vector2(margin * 0.5, _field.size.y * 0.5))
	return _field.caret_column == 0 and _field.has_focus() and _field.is_editing()


func _test_edit_middle() -> bool:
	await _reset("CORALS")
	await _tap(3)
	_phone.backspace()
	await _frames(2)
	if _field.text != "COALS" or _field.caret_column != 2:
		return _wrong("COALS")
	_phone.type("RR")
	await _frames(2)
	return (_field.text == "CORRALS" and _session.player_name == "CORRALS") or _wrong("CORRALS")


func _test_move_again() -> bool:
	await _reset("CORALS")
	await _tap(6)
	_phone.backspace()
	await _frames(2)
	await _tap(1)
	_phone.backspace()
	await _frames(2)
	if _field.text != "ORAL":
		return _wrong("ORAL")
	await _tap(4)
	_phone.type("S")
	await _frames(2)
	return _field.text == "ORALS" or _wrong("ORALS")


func _test_replace_all() -> bool:
	await _reset("CORALS")
	var spot := _spot(3)
	await _touch(spot)
	await _touch(spot)
	if _field.get_selected_text() != "CORALS" or _phone.from != 0 or _phone.to != 6:
		push_error("[name-input] double tap selected '%s'" % _field.get_selected_text())
		return false
	_phone.type("NEMO")
	await _frames(2)
	if _field.text != "NEMO":
		return _wrong("NEMO")
	await create_timer(0.4).timeout
	await _touch(_spot(2))
	await _touch(_spot(2))
	_phone.backspace()
	await _frames(2)
	return (_field.text == "" and _session.player_name == "") or _wrong("")


func _test_drag_select() -> bool:
	await _reset("CORALS")
	await _drag(1, 4)
	if _field.get_selected_text() != "ORA":
		push_error("[name-input] drag selected '%s'" % _field.get_selected_text())
		return false
	_phone.backspace()
	await _frames(2)
	if _field.text != "CLS":
		return _wrong("CLS")
	_phone.type("A")
	await _frames(2)
	if _field.text != "CALS":
		return _wrong("CALS")
	await _drag(4, 2)
	return _field.get_selected_text() == "LS"


func _test_limit() -> bool:
	await _reset("CORALS")
	await _tap(6)
	_phone.type("XYZ")
	await _frames(3)
	if _field.text != "CORALSX":
		return _wrong("CORALSX")
	# Rejected letters must not stay in the native copy, or this deletes nothing.
	_phone.backspace()
	await _frames(2)
	if _field.text != "CORALS":
		return _wrong("CORALS")
	_phone.type("Y")
	await _frames(2)
	await _tap(2)
	_phone.type("Q")
	await _frames(3)
	_phone.backspace()
	await _frames(2)
	return _field.text == "CRALSY" or _wrong("CRALSY")


func _test_clear() -> bool:
	await _reset("CORALS")
	var button: Control = _field.get_node("ClearName")
	if not button.visible or not Rect2(Vector2.ZERO, _field.size).encloses(Rect2(button.position, button.size)):
		push_error("[name-input] clear button is not inside the field")
		return false
	if _field.column_x(7) > button.position.x + 0.5:
		push_error("[name-input] clear button covers the name")
		return false
	var before := _phone.shown
	await _touch(button.get_global_rect().get_center())
	if _field.text != "" or _session.player_name != "" or button.visible:
		return _wrong("")
	if not _field.is_editing() or _phone.shown == before or _phone.text != "":
		push_error("[name-input] clear did not leave the keyboard ready")
		return false
	_phone.type("DORY")
	await _frames(2)
	return (_field.text == "DORY" and button.visible) or _wrong("DORY")


func _test_cancel() -> bool:
	await _reset("CORALS")
	var spot: Vector2 = _field.get_node("ClearName").get_global_rect().get_center()
	_send_touch(spot, true)
	_send_touch(spot, false, true)
	await _frames(2)
	if _field.text != "CORALS":
		return _wrong("CORALS")
	_send_touch(spot, true)
	_send_drag(_spot(1))
	_send_touch(_spot(1), false)
	await _frames(2)
	return _field.text == "CORALS" or _wrong("CORALS")


func _test_mouse() -> bool:
	_field.keyboard_override = Callable()
	await _reset("CORALS")
	_click(_spot(2))
	await _frames(2)
	if _field.caret_column != 2:
		push_error("[name-input] mouse caret %d" % _field.caret_column)
		return false
	_click(_field.get_node("ClearName").get_global_rect().get_center())
	await _frames(2)
	return _field.text == "" or _wrong("")


func _test_validation() -> bool:
	_field.text = "  AB  "
	_field.text_changed.emit(_field.text)
	if _session.player_name != "AB" or _session.visible_player_name() != "AB":
		return false
	_field.text = "    "
	_field.text_changed.emit(_field.text)
	return _session.player_name == "" and _session.visible_player_name() == "GUEST"


func _test_identity() -> bool:
	_session.coins = 1234
	_session.best_score = 57
	_session.best_score_unlimited = 57
	_session.best_score_daily = 31
	_session.games_played = 12
	_session.owned_fish = PackedInt32Array([1, 3])
	_session.owned_hats = PackedInt32Array([0, 2])
	_session.hat_index = 2
	_session.applied_mission_reward_coins = 40
	_session.mission_board = {"date": "2026-12-28", "progress": [3, 5, 1]}
	await _reset("CORALS")
	var before := _snapshot()
	var disk_before := _saved_profile()
	if before.size() < 5 or str(before.get("player_id", "")) == "":
		push_error("[name-input] snapshot is too small %s" % [before.keys()])
		return false
	_phone = PhoneKeyboard.new()
	_field.keyboard_override = _phone.show
	await _touch(_field.get_node("ClearName").get_global_rect().get_center())
	_phone.type("NEWNAME")
	await _frames(3)
	if _session.player_name != "NEWNAME":
		return _wrong("NEWNAME")
	var after := _snapshot()
	for key in before:
		if before[key] != after.get(key):
			push_error("[name-input] renaming changed %s" % key)
			return false
	var disk_after := _saved_profile()
	if not disk_before.has("player/coins") or disk_before != disk_after:
		push_error("[name-input] renaming changed the saved profile")
		return false
	return before.size() == after.size()


# The profile on disk, without the name and the write counter.
func _saved_profile() -> Dictionary:
	var out := {}
	var cfg := ConfigFile.new()
	if cfg.load("user://reefrun.cfg") != OK:
		return out
	for section in cfg.get_sections():
		for key in cfg.get_section_keys(section):
			var path := section + "/" + key
			if path != "player/name" and path != "meta/generation":
				out[path] = var_to_str(cfg.get_value(section, key))
	return out


func _test_web() -> bool:
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	var session := FileAccess.get_file_as_string("res://autoload/game_session.gd")
	return (
		preset.contains("html/experimental_virtual_keyboard=true")
		and session.contains("interactive-widget=overlays-content")
		and session.contains("'font-size', '16px'")
	)


# Every saved value on the session except the name and transient engine state.
func _snapshot() -> Dictionary:
	var out := {}
	for property in _session.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var key := str(property.name)
		# Saving a name is supposed to raise the save counter and its timing.
		if key in ["player_name", "save_writes", "last_save_usec"] or key.begins_with("_"):
			continue
		var value: Variant = _session.get(key)
		if value is Object or value is Callable or value is Signal:
			continue
		out[key] = var_to_str(value)
	return out


func _reset(value: String) -> void:
	_field.release_focus()
	_field.text = value
	_field.text_changed.emit(value)
	await create_timer(0.4).timeout


func _spot(column: int) -> Vector2:
	return _field.global_position + Vector2(_field.column_x(column), _field.size.y * 0.5)


func _tap(column: int) -> void:
	await create_timer(0.4).timeout
	await _touch(_spot(column))


func _touch(pos: Vector2) -> void:
	_send_touch(pos, true)
	_send_touch(pos, false)
	await _frames(2)


func _drag(from: int, to: int) -> void:
	await create_timer(0.4).timeout
	_send_touch(_spot(from), true)
	_send_drag(_spot(from).lerp(_spot(to), 0.5))
	_send_drag(_spot(to))
	_send_touch(_spot(to), false)
	await _frames(2)


func _send_touch(pos: Vector2, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = pos
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func _send_drag(pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = pos
	root.push_input(event, true)


func _click(pos: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = pos
		event.global_position = pos
		event.pressed = pressed
		root.push_input(event, true)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wrong(expected: String) -> bool:
	push_error("[name-input] name is '%s' caret %d, expected '%s'" % [_field.text, _field.caret_column, expected])
	return false


func _check(passed: bool, name: String) -> bool:
	print("[name-input] %s %s" % ["pass" if passed else "FAIL", name])
	return passed
