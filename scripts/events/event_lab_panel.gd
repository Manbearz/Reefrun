class_name EventLabPanel
extends CanvasLayer

# The full window is for choosing a test. Once a run starts it stays collapsed
# to a small edge button so the score, crown, and pause controls remain clear.
# Difficulty, seed, and the selected event live on EventLab and are not reset
# by minimizing.

const ICON_SIZE := Vector2(86.0, 32.0)
const ProfileView := preload("res://scripts/events/coral_profile_view.gd")

var _game: Node = null
var _status: Label
var _profile: Control
var _window: PanelContainer
var _icon: Button
var _collapsed := true


func _init() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func bind(game: Node) -> void:
	_game = game
	name = "EventLabPanel"
	_window = PanelContainer.new()
	_window.name = "EventLabWindow"
	_window.process_mode = Node.PROCESS_MODE_ALWAYS
	_window.position = Vector2(8, 8)
	_window.custom_minimum_size = Vector2(250, 0)
	_window.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.08, 0.14, 0.94)
	box.set_content_margin_all(8)
	_window.add_theme_stylebox_override("panel", box)
	add_child(_window)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_window.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "EVENT TESTS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var minimize := _button(header, "−", collapse)
	minimize.name = "EventLabMinimize"
	minimize.custom_minimum_size = Vector2(36, 32)
	minimize.tooltip_text = "Minimize"
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(230, 0)
	column.add_child(_status)
	# Coral Caverns only: the road of the selected seed and level, side on.
	_profile = ProfileView.new()
	_profile.visible = false
	column.add_child(_profile)
	for kind in EventLab.NAMES:
		_button(column, EventLab.label_for(kind), _play.bind(kind))
	var row := HBoxContainer.new()
	column.add_child(row)
	for level in EventLab.DIFFICULTIES.size():
		_button(row, str(EventLab.DIFFICULTIES[level]), _set_difficulty.bind(level))
	var seeds := HBoxContainer.new()
	column.add_child(seeds)
	_button(seeds, "Seed -", func() -> void: _seed(-1))
	_button(seeds, "Seed +", func() -> void: _seed(1))
	_button(seeds, "Random", func() -> void: _random_seed())
	var actions := HBoxContainer.new()
	column.add_child(actions)
	_button(actions, "Retry", func() -> void: _call("event_lab_retry"))
	_button(actions, "Menu", func() -> void: _call("event_lab_menu"))
	_button(column, "Hitboxes", func() -> void: _toggle_hitboxes())
	_button(column, "Timing", func() -> void: _toggle_perf())
	_button(column, "Simulated reward", func() -> void: _toggle_ads())
	var shark_colors := HBoxContainer.new()
	column.add_child(shark_colors)
	_button(shark_colors, "Purple", func() -> void: _shark_color(0))
	_button(shark_colors, "Blue", func() -> void: _shark_color(1))
	_button(shark_colors, "Orange", func() -> void: _shark_color(2))
	_button(shark_colors, "Any color", func() -> void: _shark_color(-1))
	var shark_views := HBoxContainer.new()
	column.add_child(shark_views)
	_button(shark_views, "Lanes", func() -> void: _toggle_shark_lanes())
	_button(shark_views, "Overlap", func() -> void: _toggle_shark_overlap())
	_button(shark_views, "Eat", func() -> void: _call("event_lab_shark_eat"))
	_icon = Button.new()
	_icon.name = "EventLabIcon"
	_icon.process_mode = Node.PROCESS_MODE_ALWAYS
	_icon.text = "DIAG (+)"
	_icon.focus_mode = Control.FOCUS_NONE
	_icon.flat = true
	_icon.modulate = Color(1, 1, 1, 0.62)
	_icon.mouse_filter = Control.MOUSE_FILTER_STOP
	var icon_box := StyleBoxFlat.new()
	icon_box.bg_color = Color(0.03, 0.08, 0.14, 0.78)
	icon_box.set_corner_radius_all(8)
	icon_box.set_content_margin_all(2)
	_icon.add_theme_stylebox_override("normal", icon_box)
	_icon.add_theme_stylebox_override("hover", icon_box)
	_icon.add_theme_stylebox_override("pressed", icon_box)
	_icon.add_theme_font_size_override("font_size", 12)
	_icon.pressed.connect(expand)
	add_child(_icon)
	collapse()


func is_collapsed() -> bool:
	return _collapsed


func collapse() -> void:
	_collapsed = true
	if _window:
		_window.visible = false
		_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _icon:
		# The game keeps the button off the screen while the player swims.
		_icon.visible = _game == null or not _game.has_method("lab_button_wanted") or bool(_game.lab_button_wanted())
		_icon.mouse_filter = Control.MOUSE_FILTER_STOP
	place()


func expand() -> void:
	_collapsed = false
	if _icon:
		_icon.visible = false
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _window:
		_window.visible = true
		_window.mouse_filter = Control.MOUSE_FILTER_STOP
	_refresh()
	place()


func place() -> void:
	if _icon == null:
		return
	var rect := icon_rect(RR.screen_size(), RR.display_insets(RR.screen_size()))
	_icon.position = rect.position
	_icon.size = rect.size
	_icon.custom_minimum_size = rect.size


static func icon_rect(screen: Vector2, insets: Vector4) -> Rect2:
	# Left edge, below the score and crown. Coins stay on the upper right,
	# and the pause controls stay in the middle.
	var x := insets.x + 8.0
	var y := insets.y + 168.0
	var min_x := insets.x + 8.0
	var min_y := insets.y + 8.0
	x = clampf(x, min_x, maxf(min_x, screen.x - insets.z - ICON_SIZE.x - 8.0))
	y = clampf(y, min_y, maxf(min_y, screen.y - insets.w - ICON_SIZE.y - 8.0))
	return Rect2(x, y, ICON_SIZE.x, ICON_SIZE.y)


func covers(point: Vector2) -> bool:
	if not visible:
		return false
	for child in get_children():
		if not (child is Control):
			continue
		var control := child as Control
		if not control.visible or control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		if control.get_global_rect().has_point(point):
			return true
	return false


func _play(kind: String) -> void:
	if _game and _game.has_method("event_lab_play"):
		_game.event_lab_play(kind)


func _set_difficulty(level: int) -> void:
	EventLab.difficulty = clampi(level, 0, 3)
	_refresh()


func _random_seed() -> void:
	EventLab.randomize_seed()
	_refresh()


func _seed(step: int) -> void:
	EventLab.seed = maxi(1, EventLab.seed + step)
	_refresh()


func _toggle_hitboxes() -> void:
	EventLab.show_hitboxes = not EventLab.show_hitboxes
	_refresh_debug()


func _toggle_perf() -> void:
	EventLab.perf = not EventLab.perf
	_refresh_debug()


func _toggle_ads() -> void:
	EventLab.preview_ads = not EventLab.preview_ads
	_refresh_debug()


func _shark_color(color: int) -> void:
	EventLab.shark_color = color
	_refresh()


func _toggle_shark_lanes() -> void:
	EventLab.shark_lanes = not EventLab.shark_lanes
	_refresh_debug()


func _toggle_shark_overlap() -> void:
	EventLab.shark_overlap = not EventLab.shark_overlap
	_refresh()


func _refresh_debug() -> void:
	if _game and _game.has_method("event_lab_refresh_debug"):
		_game.event_lab_refresh_debug()
	_refresh()


func _refresh() -> void:
	if _status == null:
		return
	var preview := ""
	if _game and _game.has_method("course_preview_text"):
		preview = str(_game.course_preview_text())
	var tuning := ""
	if EventLab.kind == "coral":
		tuning = "\n" + CoralCourse.tuning_text()
		# The road the next run will use, and its biggest climb and descent.
		var road := CoralCourse.build(maxi(EventLab.seed, 1), EventLab.difficulty, 1)
		tuning += "\n" + CoralCourse.describe(road)
		if _profile:
			_profile.show_course(road)
	elif _profile:
		_profile.show_course({})
	_status.text = "%s\n%s  %s%s\nHitboxes %s  Timing %s  Ad preview %s" % [
		preview,
		EventLab.kind,
		EventLab.DIFFICULTIES[EventLab.difficulty],
		tuning,
		"on" if EventLab.show_hitboxes else "off",
		"on" if EventLab.perf else "off",
		"on" if EventLab.preview_ads else "off",
	]
	if EventLab.kind == "shark":
		var color_name := "any"
		if EventLab.shark_color == 0:
			color_name = "purple"
		elif EventLab.shark_color == 1:
			color_name = "blue"
		elif EventLab.shark_color == 2:
			color_name = "orange"
		_status.text += "\nShark %s  lanes %s  overlap %s  pace %d us" % [
			color_name,
			"on" if EventLab.shark_lanes else "off",
			"on" if EventLab.shark_overlap else "off",
			EventLab.worst_us,
		]


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _call(method: String) -> void:
	if _game and _game.has_method(method):
		_game.call(method)
