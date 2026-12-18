extends Control

# Temporary on-device view of the shared rewarded-ad loader.
# The report is the same text the Copy button puts on the clipboard.
# Public production builds do not show the button. An internal diagnostic
# TestFlight still can.

const AdConfig := preload("res://scripts/ads/ad_config.gd")
const _PANEL := preload("res://scenes/menu/ad_diagnostics_panel.gd")


static func offered() -> bool:
	return AdConfig.monetization_mode() == "diagnostic"


static func open_on(host: Node) -> void:
	if host == null or not offered():
		return
	var existing := host.get_node_or_null("AdDiagnostics")
	if existing != null:
		existing.queue_free()
	var panel := _PANEL.new()
	panel.name = "AdDiagnostics"
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(panel)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200
	var dim := ColorRect.new()
	dim.color = Color(0, 0.035, 0.125, 0.92)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var title := Label.new()
	title.text = "AD DIAGNOSTICS"
	title.position = Vector2(24, 28)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.96, 0.91, 0.72))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	var body := Label.new()
	body.name = "Report"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.position = Vector2(24, 68)
	body.add_theme_font_size_override("font_size", 16)
	body.add_theme_color_override("font_color", Color(0.93, 0.95, 0.98))
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(body)
	var copy := Button.new()
	copy.text = "COPY"
	copy.focus_mode = Control.FOCUS_NONE
	copy.pressed.connect(_copy)
	add_child(copy)
	var close := Button.new()
	close.text = "CLOSE"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(queue_free)
	add_child(close)
	var note := Label.new()
	note.name = "Copied"
	note.add_theme_font_size_override("font_size", 16)
	note.add_theme_color_override("font_color", Color(0.96, 0.91, 0.72))
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(note)
	_layout()
	_refresh()
	if not get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.connect(_layout)


func _process(_delta: float) -> void:
	_refresh()


func _layout() -> void:
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var body := get_node_or_null("Report") as Label
	var copy := _button("COPY")
	var close := _button("CLOSE")
	var note := get_node_or_null("Copied") as Label
	if body == null or copy == null or close == null or note == null:
		return
	var width := maxf(120.0, screen.x - insets.x - insets.z - 48.0)
	body.position = Vector2(insets.x + 24.0, insets.y + 56.0)
	body.size = Vector2(width, maxf(80.0, screen.y - insets.y - insets.w - 160.0))
	copy.position = Vector2(insets.x + 24.0, screen.y - insets.w - 64.0)
	copy.size = Vector2(140.0, 44.0)
	close.position = Vector2(copy.position.x + 156.0, copy.position.y)
	close.size = Vector2(140.0, 44.0)
	note.position = Vector2(close.position.x + 156.0, copy.position.y + 10.0)
	note.size = Vector2(160.0, 28.0)


func _refresh() -> void:
	var body := get_node_or_null("Report") as Label
	if body == null:
		return
	var next := _report()
	if body.text == next:
		return
	body.text = next


func _report() -> String:
	var ads := get_node_or_null("/root/RewardedAds")
	if ads != null and ads.has_method("diagnostic_report"):
		return str(ads.diagnostic_report())
	return "ReefRun ad diagnostics\nprovider=missing"


func _copy() -> void:
	var text := _report()
	DisplayServer.clipboard_set(text)
	var note := get_node_or_null("Copied") as Label
	if note != null:
		note.text = "COPIED"


func _button(label: String) -> Button:
	for child in get_children():
		if child is Button and str(child.text) == label:
			return child
	return null
