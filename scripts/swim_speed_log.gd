extends RefCounted

const Probe := preload("res://scripts/swim_speed_probe.gd")

# Diagnostic copy panel. It is created only when the tester opens it, after
# the windows are already recorded. It does not draw during the swim.


static func present(host: Node) -> void:
	if host == null or not is_instance_valid(host) or host.get_node_or_null("SwimSpeedLog") != null:
		return
	var layer := CanvasLayer.new()
	layer.name = "SwimSpeedLog"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(root)
	var shade := ColorRect.new()
	shade.color = Color(0, 0.035294, 0.12549, 0.94)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(shade)
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var box := TextEdit.new()
	box.name = "SpeedText"
	box.editable = false
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.scroll_fit_content_height = false
	box.position = Vector2(insets.x + 16.0, insets.y + 16.0)
	box.size = Vector2(maxf(120.0, screen.x - insets.x - insets.z - 32.0), maxf(120.0, screen.y - insets.y - insets.w - 132.0))
	box.add_theme_color_override("font_color", Color(0.93, 0.97, 1.0))
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.03, 0.12, 0.18, 1)
	plate.set_content_margin_all(12)
	box.add_theme_stylebox_override("normal", plate)
	root.add_child(box)
	box.text = Probe.summary_text()
	var copy := Button.new()
	copy.name = "CopySpeed"
	copy.text = "Copy"
	copy.focus_mode = Control.FOCUS_NONE
	copy.position = Vector2(insets.x + 16.0, screen.y - insets.w - 88.0)
	copy.size = Vector2(148.0, 48.0)
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(box.text)
		copy.text = "Copied"
	)
	root.add_child(copy)
	var close := Button.new()
	close.name = "CloseSpeed"
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.position = Vector2(insets.x + 180.0, screen.y - insets.w - 88.0)
	close.size = Vector2(148.0, 48.0)
	close.pressed.connect(func() -> void: layer.queue_free())
	root.add_child(close)
