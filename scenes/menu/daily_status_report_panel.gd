extends Control

# Read-only Daily status report. The Copy button copies the same text.
# Production builds show this only while scripts/daily_status_report.gd stays enabled.
# Remove or disable that flag before App Store submission.

const ReportGate := preload("res://scripts/daily_status_report.gd")
const _PANEL := preload("res://scenes/menu/daily_status_report_panel.gd")


static func offered() -> bool:
	return ReportGate.enabled()


static func open_on(host: Node) -> void:
	if host == null or not offered():
		return
	var existing := host.get_node_or_null("DailyStatusReport")
	if existing != null:
		existing.queue_free()
	var panel := _PANEL.new()
	panel.name = "DailyStatusReport"
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(panel)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 210
	var dim := ColorRect.new()
	dim.color = Color(0, 0.035, 0.125, 0.94)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var title := Label.new()
	title.name = "Title"
	title.text = "DAILY STATUS"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.96, 0.91, 0.72))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	var body := TextEdit.new()
	body.name = "Report"
	body.editable = false
	body.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	body.add_theme_font_size_override("font_size", 15)
	add_child(body)
	var copy := Button.new()
	copy.name = "Copy"
	copy.text = "COPY"
	copy.focus_mode = Control.FOCUS_NONE
	copy.pressed.connect(_copy)
	add_child(copy)
	var close := Button.new()
	close.name = "Close"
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


func _layout() -> void:
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var title := get_node_or_null("Title") as Label
	var body := get_node_or_null("Report") as TextEdit
	var copy := get_node_or_null("Copy") as Button
	var close := get_node_or_null("Close") as Button
	var note := get_node_or_null("Copied") as Label
	if title == null or body == null or copy == null or close == null or note == null:
		return
	var width := maxf(120.0, screen.x - insets.x - insets.z - 48.0)
	title.position = Vector2(insets.x + 24.0, insets.y + 20.0)
	title.size = Vector2(width, 32.0)
	body.position = Vector2(insets.x + 24.0, insets.y + 60.0)
	body.size = Vector2(width, maxf(80.0, screen.y - insets.y - insets.w - 150.0))
	copy.position = Vector2(insets.x + 24.0, screen.y - insets.w - 64.0)
	copy.size = Vector2(140.0, 44.0)
	close.position = Vector2(copy.position.x + 156.0, copy.position.y)
	close.size = Vector2(140.0, 44.0)
	note.position = Vector2(close.position.x + 156.0, copy.position.y + 10.0)
	note.size = Vector2(160.0, 28.0)


func _refresh() -> void:
	var body := get_node_or_null("Report") as TextEdit
	if body == null:
		return
	var next := _report()
	if body.text != next:
		body.text = next


func _report() -> String:
	var host := get_parent()
	if host != null and host.has_method("daily_status_report_text"):
		return str(host.daily_status_report_text())
	return "Daily status report\nhost=missing"


func _copy() -> void:
	DisplayServer.clipboard_set(_report())
	var note := get_node_or_null("Copied") as Label
	if note != null:
		note.text = "COPIED"
