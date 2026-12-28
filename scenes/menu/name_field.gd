extends LineEdit

# Player name field for touch screens.
#
# The project keeps emulate_mouse_from_touch off, and LineEdit places its caret
# only from mouse events. The menu forwards raw touches here instead.
#
# The phone keyboard edits a hidden native copy of the text and replays the
# changes from the caret it was last given. Every caret or selection change has
# to be sent to that copy, or the next key edits the wrong letters.

const DOUBLE_TAP_MSEC := 350
const DOUBLE_TAP_DIST := 24.0
const DRAG_START := 6.0
const TOUCH_GROW := 8.0
const INK := Color("16324a")
const CLEAR_FILL := Color(0.42, 0.55, 0.66, 1.0)
const CLEAR_FILL_PRESSED := Color(0.27, 0.40, 0.52, 1.0)

# Tests replace this to stand in for a phone keyboard.
# Arguments: text, max length, selection start, selection end (-1 for a caret).
var keyboard_override := Callable()

var _clear: Control
var _clear_pressed := false
var _tracking := false
var _on_clear := false
var _dragging := false
var _selected_by_tap := false
var _press_pos := Vector2.ZERO
var _anchor := 0
var _last_tap_msec := -100000
var _last_tap_pos := Vector2.ZERO
var _sync_queued := false
var _seen_text := ""


func _init() -> void:
	# The keyboard opens on release, once the caret is known.
	virtual_keyboard_show_on_focus = false
	add_theme_color_override("selection_color", Color(0.55, 0.83, 0.94, 1.0))
	add_theme_color_override("font_selected_color", INK)
	add_theme_constant_override("caret_width", 2)
	_clear = Control.new()
	_clear.name = "ClearName"
	_clear.mouse_filter = Control.MOUSE_FILTER_STOP
	_clear.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_clear.tooltip_text = "Clear name"
	_clear.draw.connect(_draw_clear)
	_clear.gui_input.connect(_on_clear_input)
	add_child(_clear)
	resized.connect(_layout_clear)
	text_changed.connect(func(_value: String) -> void: _refresh_clear())
	text_change_rejected.connect(func(_rejected: String) -> void: _queue_sync())


func _ready() -> void:
	_layout_clear()
	_refresh_clear()
	# The browser keyboard can empty the field without emitting text_changed.
	set_process(OS.has_feature("web"))
	# The browser input takes focus from the game window while it is open, and
	# LineEdit hides its caret in an unfocused window.
	if OS.has_feature("web"):
		editing_toggled.connect(func(on: bool) -> void: caret_force_displayed = on)


func _process(_delta: float) -> void:
	if text == _seen_text:
		return
	_refresh_clear()
	text_changed.emit(text)


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
		_queue_sync()


func touch_contains(global_pos: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().grow_individual(0.0, TOUCH_GROW, 0.0, TOUCH_GROW).has_point(global_pos)


func is_touch_tracking() -> bool:
	return _tracking


func touch_press(global_pos: Vector2) -> void:
	var pos := _local(global_pos)
	_tracking = true
	_dragging = false
	_selected_by_tap = false
	_press_pos = pos
	_on_clear = _clear.visible and pos.x >= _clear.position.x
	if _on_clear:
		_set_clear_pressed(true)
		return
	if not has_focus():
		grab_focus()
	elif not is_editing():
		edit()
	var now := Time.get_ticks_msec()
	var again := now - _last_tap_msec <= DOUBLE_TAP_MSEC and pos.distance_to(_last_tap_pos) <= DOUBLE_TAP_DIST
	_last_tap_msec = -100000 if again else now
	_last_tap_pos = pos
	if again and text != "":
		_selected_by_tap = true
		select_all()
		caret_column = text.length()
		return
	_anchor = column_at(pos.x)
	deselect()
	caret_column = _anchor


func touch_drag(global_pos: Vector2) -> void:
	if not _tracking:
		return
	var pos := _local(global_pos)
	if _on_clear:
		_set_clear_pressed(_over_clear(pos))
		return
	if _selected_by_tap:
		return
	if not _dragging and absf(pos.x - _press_pos.x) < DRAG_START:
		return
	_dragging = true
	_last_tap_msec = -100000
	var column := column_at(pos.x)
	caret_column = column
	if column == _anchor:
		deselect()
	else:
		select(mini(_anchor, column), maxi(_anchor, column))


func touch_release(global_pos: Vector2, canceled := false) -> void:
	if not _tracking:
		return
	_tracking = false
	if _on_clear:
		_on_clear = false
		_set_clear_pressed(false)
		if not canceled and _over_clear(_local(global_pos)):
			clear_name()
		return
	# Browsers open their keyboard only while the touch is being handled, so
	# this call cannot be deferred.
	if not canceled:
		sync_keyboard()


func clear_name() -> void:
	if not has_focus():
		grab_focus()
	elif not is_editing():
		edit()
	if text != "":
		text = ""
		text_changed.emit("")
	sync_keyboard()


# The caret position nearest to a horizontal point inside the field.
func column_at(x: float) -> int:
	if text == "":
		return 0
	var line := _shaped()
	return clampi(line.hit_test(x - _text_left(line)), 0, text.length())


# Horizontal position of a caret column. Used by tests and matches column_at.
func column_x(column: int) -> float:
	var left := _text_left(_shaped())
	if column <= 0:
		return left
	var head := TextLine.new()
	head.add_string(text.substr(0, column), get_theme_font("font"), get_theme_font_size("font_size"))
	return left + head.get_line_width()


func sync_keyboard() -> void:
	_sync_queued = false
	if not is_editing():
		return
	var from := caret_column
	var to := -1
	if has_selection():
		from = get_selection_from_column()
		to = get_selection_to_column()
	if keyboard_override.is_valid():
		keyboard_override.call(text, max_length, from, to)
		return
	if not virtual_keyboard_enabled or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	if OS.has_feature("web"):
		_sync_web(from, from if to < 0 else to)
		return
	DisplayServer.virtual_keyboard_show(text, get_global_rect(), DisplayServer.KEYBOARD_TYPE_DEFAULT, max_length, from, to)


# Reopening the browser keyboard blurs its input, which can close it on a phone.
# An input that is already open is updated in place.
func _sync_web(from: int, to: int) -> void:
	if _update_web_input(from, to):
		return
	DisplayServer.virtual_keyboard_show(text, get_global_rect(), DisplayServer.KEYBOARD_TYPE_DEFAULT, max_length, from, to)
	_update_web_input(from, to)


func _update_web_input(from: int, to: int) -> bool:
	var code := """
	(function(value, from, to, limit){
		var el = document.activeElement;
		if (!el || el.tagName !== 'INPUT') return false;
		el.maxLength = limit;
		el.autocomplete = 'off';
		el.spellcheck = false;
		el.setAttribute('autocorrect', 'off');
		if (el.value !== value) el.value = value;
		// Brings back a keyboard the player dismissed.
		el.focus({preventScroll: true});
		el.setSelectionRange(from, to);
		return true;
	})(%s, %d, %d, %d)
	""" % [JSON.stringify(text), from, to, max_length]
	return bool(JavaScriptBridge.eval(code, true))


func _queue_sync() -> void:
	if _sync_queued:
		return
	_sync_queued = true
	sync_keyboard.call_deferred()


func _local(global_pos: Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * global_pos


func _shaped() -> TextLine:
	var line := TextLine.new()
	line.add_string(text, get_theme_font("font"), get_theme_font_size("font_size"))
	return line


# LineEdit's own centered layout, including its scroll for long text.
func _text_left(line: TextLine) -> float:
	var box := get_theme_stylebox("normal")
	var left := box.get_margin(SIDE_LEFT)
	var scroll := get_scroll_offset()
	if not is_zero_approx(scroll):
		return left + scroll
	var room := size.x - left - box.get_margin(SIDE_RIGHT)
	return left + maxf(0.0, floorf((room - line.get_line_width()) * 0.5))


func _layout_clear() -> void:
	_clear.size = Vector2(size.y, size.y)
	_clear.position = Vector2(size.x - size.y, 0.0)
	_clear.queue_redraw()


func _refresh_clear() -> void:
	_seen_text = text
	_clear.visible = text != ""


func _over_clear(pos: Vector2) -> bool:
	return Rect2(_clear.position, _clear.size).grow(TOUCH_GROW).has_point(pos)


func _set_clear_pressed(pressed: bool) -> void:
	if _clear_pressed == pressed:
		return
	_clear_pressed = pressed
	_clear.queue_redraw()


func _on_clear_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT:
		return
	_clear.accept_event()
	if button.pressed:
		_set_clear_pressed(true)
		return
	var hit := _clear_pressed and Rect2(Vector2.ZERO, _clear.size).has_point(button.position)
	_set_clear_pressed(false)
	if hit:
		clear_name()


func _draw_clear() -> void:
	var center := _clear.size * 0.5
	var radius := _clear.size.y * 0.27
	var arm := radius * 0.42
	_clear.draw_circle(center, radius, CLEAR_FILL_PRESSED if _clear_pressed else CLEAR_FILL, true, -1.0, true)
	_clear.draw_line(center - Vector2(arm, arm), center + Vector2(arm, arm), Color.WHITE, 2.0, true)
	_clear.draw_line(center + Vector2(-arm, arm), center + Vector2(arm, -arm), Color.WHITE, 2.0, true)
