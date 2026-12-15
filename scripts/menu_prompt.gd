class_name MenuPrompt
extends Control

# Shared menu dialog for the account sheet and the profile-hold notice.
# The project has no dedicated prompt texture. Share, coin, mode, mission,
# and scoreboard images are baked screens, so this plate stays the existing
# reef panel instead of borrowing one of them.

const PANEL_COLOR := Color(0.03, 0.16, 0.28, 1)
const SHADE_COLOR := Color(0, 0.035294, 0.12549, 0.72)
const BODY_PX := 18.0
const BUTTON_PX := 16.0
const PAD_X := 28.0
const PAD_Y := 28.0
const BUTTON_H := 40.0
const BUTTON_GAP := 12.0
const BODY_GAP := 18.0
const SCREEN_MARGIN := 24.0
const CLOSE_SIZE := 48.0
const CLOSE_INSET := 10.0

var _shade: ColorRect
var _panel: ColorRect
var _body: SpriteText
var _close: TextureButton
var _buttons: Array[Button] = []
var _message := ""
var _actions: Array = []
var _close_call := Callable()
var _laying := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = ColorRect.new()
	_shade.name = "Shade"
	_shade.color = SHADE_COLOR
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_shade)
	_panel = ColorRect.new()
	_panel.name = "Panel"
	_panel.color = PANEL_COLOR
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_body = SpriteText.new()
	_body.name = "Body"
	add_child(_body)
	if _message != "":
		_sync_actions()
		_sync_close()
		_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _message != "" and _panel != null and not _laying:
		_layout()


func show_message(message: String, actions: Array, close_call: Callable = Callable()) -> void:
	_message = message
	_actions = actions.duplicate()
	_close_call = close_call
	visible = true
	if _panel == null:
		return
	_sync_actions()
	_sync_close()
	_layout()


func press_at(pos: Vector2) -> bool:
	if _close != null and _close.visible and _close.get_global_rect().has_point(pos):
		_close.pressed.emit()
		return true
	for i in range(_buttons.size() - 1, -1, -1):
		var btn := _buttons[i]
		if not btn.visible or btn.disabled:
			continue
		if btn.get_global_rect().has_point(pos):
			btn.pressed.emit()
			return true
	return false


func _sync_actions() -> void:
	while _buttons.size() < _actions.size():
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var label := SpriteText.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(label)
		btn.pressed.connect(_on_pressed.bind(btn))
		add_child(btn)
		_buttons.append(btn)
	for i in _buttons.size():
		var btn := _buttons[i]
		if i >= _actions.size():
			btn.visible = false
			continue
		var action: Dictionary = _actions[i]
		btn.visible = true
		btn.disabled = bool(action.get("disabled", false))
		btn.set_meta("prompt_call", action.get("call", Callable()))
		btn.set_meta("prompt_label", str(action.get("label", "")))


func _on_pressed(btn: Button) -> void:
	var call: Callable = btn.get_meta("prompt_call", Callable())
	if call.is_valid():
		call.call()


func _sync_close() -> void:
	var show := _close_call.is_valid()
	if show and _close == null:
		_close = TextureButton.new()
		_close.name = "ClosePrompt"
		_close.texture_normal = Sprites.tex("btn_close")
		_close.ignore_texture_size = true
		_close.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		_close.focus_mode = Control.FOCUS_NONE
		_close.mouse_filter = Control.MOUSE_FILTER_STOP
		_close.pressed.connect(_on_close_pressed)
		add_child(_close)
	if _close != null:
		_close.visible = show


func _on_close_pressed() -> void:
	if _close_call.is_valid():
		_close_call.call()


func _layout() -> void:
	if _panel == null or _body == null or _laying:
		return
	_laying = true
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var avail_w := maxf(220.0, screen.x - insets.x - insets.z - SCREEN_MARGIN * 2.0)
	var avail_h := maxf(180.0, screen.y - insets.y - insets.w - SCREEN_MARGIN * 2.0)
	var panel_w := clampf(avail_w, 280.0, 468.0)
	var inner_w := panel_w - PAD_X * 2.0
	var body_px := BODY_PX
	var button_h := BUTTON_H
	var button_gap := BUTTON_GAP
	var body_h := 0.0
	var shown := 0
	var header := _header_height()
	for attempt in 6:
		body_h = _body.configure_block(_message, body_px, inner_w, HORIZONTAL_ALIGNMENT_CENTER, 8.0)
		shown = _visible_button_count()
		var stack := _stack_height(shown, button_h, button_gap)
		var panel_h := PAD_Y + header + body_h + (BODY_GAP + stack if shown > 0 else 0.0) + PAD_Y
		if panel_h <= avail_h or attempt == 5:
			break
		body_px = maxf(13.0, body_px - 1.0)
		if attempt >= 3:
			button_h = 36.0
			button_gap = 8.0
	var stack_h := _stack_height(shown, button_h, button_gap)
	var panel_h := PAD_Y + header + body_h + (BODY_GAP + stack_h if shown > 0 else 0.0) + PAD_Y
	var safe := Rect2(insets.x, insets.y, screen.x - insets.x - insets.z, screen.y - insets.y - insets.w)
	var origin := safe.position + Vector2(safe.size.x - panel_w, safe.size.y - panel_h) * 0.5
	origin.x = clampf(origin.x, safe.position.x, maxf(safe.position.x, safe.position.x + safe.size.x - panel_w))
	origin.y = clampf(origin.y, safe.position.y, maxf(safe.position.y, safe.position.y + safe.size.y - panel_h))
	_panel.position = origin
	_panel.size = Vector2(panel_w, panel_h)
	if _close != null and _close.visible:
		_close.position = origin + Vector2(panel_w - CLOSE_INSET - CLOSE_SIZE, CLOSE_INSET)
		_close.size = Vector2(CLOSE_SIZE, CLOSE_SIZE)
	_body.position = origin + Vector2(PAD_X, PAD_Y + header)
	var y := origin.y + PAD_Y + header + body_h + BODY_GAP
	var button_w := inner_w
	for btn in _buttons:
		if not btn.visible:
			continue
		btn.position = Vector2(origin.x + PAD_X, y)
		btn.size = Vector2(button_w, button_h)
		btn.custom_minimum_size = btn.size
		var label := btn.get_child(0) as SpriteText
		if label:
			label.position = Vector2(0, (button_h - 28.0) * 0.5)
			label.configure(str(btn.get_meta("prompt_label", "")), BUTTON_PX, Vector2(button_w, 28), HORIZONTAL_ALIGNMENT_CENTER, false, true)
		y += button_h + button_gap
	_laying = false


func _header_height() -> float:
	if _close == null or not _close.visible:
		return 0.0
	return CLOSE_INSET + CLOSE_SIZE + 8.0 - PAD_Y


func _visible_button_count() -> int:
	var count := 0
	for btn in _buttons:
		if btn.visible:
			count += 1
	return count


func _stack_height(count: int, button_h: float, button_gap: float) -> float:
	if count <= 0:
		return 0.0
	return count * button_h + float(count - 1) * button_gap
