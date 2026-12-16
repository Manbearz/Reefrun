class_name ArtPrompt
extends Control

# Painted settings cards. The lettering is in the texture, so the buttons are
# invisible hit targets over those shapes. Normalized rects are fractions of
# the cropped artwork.

const SHADE_COLOR := Color(0, 0.035294, 0.12549, 0.72)
const SCREEN_MARGIN := 24.0
const FOOTER_GAP := 10.0
const FOOTER_H := 32.0

const SETTINGS_REGIONS := {
	"ACCOUNT": Rect2(0.1116, 0.3821, 0.7738, 0.1801),
	"PRIVACY SETTINGS": Rect2(0.1116, 0.5950, 0.7738, 0.1801),
	"close": Rect2(0.8839, 0.0524, 0.1116, 0.1692),
}
const PRIVACY_REGIONS := {
	"PRIVACY CHOICES": Rect2(0.1223, 0.4002, 0.7482, 0.1715),
	"PRIVACY POLICY": Rect2(0.1223, 0.6653, 0.7482, 0.1507),
	"close": Rect2(0.8885, 0.0572, 0.1043, 0.1611),
}
const ACCOUNT_REGIONS := {
	"DELETE ACCOUNT": Rect2(0.1718, 0.3850, 0.6586, 0.1400),
	"SUPPORT": Rect2(0.1718, 0.5450, 0.6586, 0.1400),
	"CANCEL": Rect2(0.1718, 0.7050, 0.6586, 0.1400),
	"close": Rect2(0.8912, 0.0550, 0.1002, 0.1450),
}

var _shade: ColorRect
var _panel: TextureRect
var _close: Button
var _buttons: Array[Button] = []
var _texture_id := ""
var _actions: Array = []
var _regions: Dictionary = {}
var _close_call := Callable()
var _note := ""
var _note_label: SpriteText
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
	_panel = TextureRect.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_panel.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_panel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_panel)
	if _texture_id != "":
		_apply()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _texture_id != "" and _panel != null and not _laying:
		_layout()


func show_art(texture_id: String, actions: Array, close_call: Callable, regions: Dictionary, note: String = "") -> void:
	_texture_id = texture_id
	_actions = actions.duplicate()
	_close_call = close_call
	_regions = regions.duplicate()
	_note = note
	set_meta("art_id", texture_id)
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _panel == null:
		return
	_apply()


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


func _apply() -> void:
	var tex := Sprites.tex(_texture_id)
	if tex != null:
		_panel.texture = tex
	_sync_actions()
	_sync_close()
	_sync_note()
	_layout()


func _sync_actions() -> void:
	while _buttons.size() < _actions.size():
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var empty := StyleBoxEmpty.new()
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			btn.add_theme_stylebox_override(state, empty)
		btn.pressed.connect(_on_pressed.bind(btn))
		add_child(btn)
		_buttons.append(btn)
	for i in _buttons.size():
		var btn := _buttons[i]
		if i >= _actions.size():
			btn.visible = false
			continue
		var action: Dictionary = _actions[i]
		var label := str(action.get("label", ""))
		btn.visible = _regions.has(label) or bool(action.get("footer", false))
		btn.disabled = bool(action.get("disabled", false))
		btn.set_meta("prompt_call", action.get("call", Callable()))
		btn.set_meta("prompt_label", label)
		btn.set_meta("prompt_footer", bool(action.get("footer", false)))
		_sync_footer_label(btn, label)


func _sync_footer_label(btn: Button, label: String) -> void:
	var footer := bool(btn.get_meta("prompt_footer", false))
	var text := btn.get_node_or_null("FooterLabel") as SpriteText
	if not footer:
		if text != null:
			text.visible = false
		return
	if text == null:
		text = SpriteText.new()
		text.name = "FooterLabel"
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(text)
	text.visible = true
	text.configure(label, 16.0, Vector2(320, 28), HORIZONTAL_ALIGNMENT_CENTER, false, true)


func _on_pressed(btn: Button) -> void:
	var call: Callable = btn.get_meta("prompt_call", Callable())
	if call.is_valid():
		call.call()


func _sync_note() -> void:
	var show := _note != ""
	if show and _note_label == null:
		_note_label = SpriteText.new()
		_note_label.name = "UnavailableNote"
		_note_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_note_label)
	if _note_label != null:
		_note_label.visible = show


func _sync_close() -> void:
	var show := _close_call.is_valid() and _regions.has("close")
	if show and _close == null:
		_close = Button.new()
		_close.name = "ClosePrompt"
		_close.flat = true
		_close.focus_mode = Control.FOCUS_NONE
		_close.mouse_filter = Control.MOUSE_FILTER_STOP
		var empty := StyleBoxEmpty.new()
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			_close.add_theme_stylebox_override(state, empty)
		_close.pressed.connect(_on_close_pressed)
		add_child(_close)
	if _close != null:
		_close.visible = show


func _on_close_pressed() -> void:
	if _close_call.is_valid():
		_close_call.call()


static func fitted_panel(tex_size: Vector2, screen: Vector2, insets: Vector4, extra_below: float = 0.0) -> Rect2:
	var safe := Rect2(insets.x, insets.y, screen.x - insets.x - insets.z, screen.y - insets.y - insets.w)
	var avail := safe.size - Vector2(SCREEN_MARGIN, SCREEN_MARGIN) * 2.0
	avail.y = maxf(120.0, avail.y - extra_below)
	var aspect := tex_size.x / maxf(tex_size.y, 1.0)
	var panel_w := minf(avail.x, 520.0)
	var panel_h := panel_w / aspect
	if panel_h > avail.y:
		panel_h = avail.y
		panel_w = panel_h * aspect
	var total_h := panel_h + extra_below
	var origin := safe.position + Vector2(safe.size.x - panel_w, safe.size.y - total_h) * 0.5
	origin.x = clampf(origin.x, safe.position.x, maxf(safe.position.x, safe.end.x - panel_w))
	origin.y = clampf(origin.y, safe.position.y, maxf(safe.position.y, safe.end.y - total_h))
	return Rect2(origin, Vector2(panel_w, panel_h))


func _layout() -> void:
	if _panel == null or _panel.texture == null or _laying:
		return
	_laying = true
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var extra := FOOTER_GAP + FOOTER_H if _note != "" or _footer_button() != null else 0.0
	var fitted := fitted_panel(_panel.texture.get_size(), screen, insets, extra)
	var origin := fitted.position
	var panel_w := fitted.size.x
	var panel_h := fitted.size.y
	_panel.position = origin
	_panel.size = fitted.size
	if _note_label != null and _note_label.visible:
		_note_label.configure(_note, 18.0, Vector2(panel_w, FOOTER_H), HORIZONTAL_ALIGNMENT_CENTER, false, true)
		_note_label.position = Vector2(origin.x, origin.y + panel_h + FOOTER_GAP)
	for btn in _buttons:
		if not btn.visible:
			continue
		if bool(btn.get_meta("prompt_footer", false)):
			btn.position = Vector2(origin.x, origin.y + panel_h + FOOTER_GAP)
			btn.size = Vector2(panel_w, FOOTER_H)
			var text := btn.get_node_or_null("FooterLabel") as SpriteText
			if text != null:
				text.position = Vector2((panel_w - text.size.x) * 0.5, 2.0)
			continue
		var region: Rect2 = _regions[str(btn.get_meta("prompt_label", ""))]
		btn.position = origin + Vector2(region.position.x * panel_w, region.position.y * panel_h)
		btn.size = Vector2(region.size.x * panel_w, region.size.y * panel_h)
	if _close != null and _close.visible:
		var close_region: Rect2 = _regions["close"]
		_close.position = origin + Vector2(close_region.position.x * panel_w, close_region.position.y * panel_h)
		_close.size = Vector2(close_region.size.x * panel_w, close_region.size.y * panel_h)
	_laying = false


func _footer_button() -> Button:
	for btn in _buttons:
		if btn.visible and bool(btn.get_meta("prompt_footer", false)):
			return btn
	return null
