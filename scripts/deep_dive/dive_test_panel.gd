class_name DiveTestPanel
extends CanvasLayer

var _game: Node = null
var _level: Label
var _seed: Label
var _asset: Label
var _opening: Label
var _pause: Button
var _boxes: Button
var _freeze: Button
var _swoosh_right := true


func _init() -> void:
	layer = 80
	process_mode = Node.PROCESS_MODE_ALWAYS


func bind(game: Node) -> void:
	_game = game
	_build()
	_refresh()


func covers(point: Vector2) -> bool:
	if not visible:
		return false
	for child in get_children():
		if child is Control and (child as Control).get_global_rect().has_point(point):
			return true
	return false


func _build() -> void:
	var panel := PanelContainer.new()
	panel.name = "DiveTestPanel"
	panel.position = Vector2(8, 8)
	panel.custom_minimum_size = Vector2(248, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.08, 0.14, 0.92)
	box.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", box)
	add_child(panel)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var title := Label.new()
	title.text = "DIVE TEST  ·  editor only"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(title)
	_level = Label.new()
	_level.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_level)
	var level_row := HBoxContainer.new()
	level_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(level_row)
	_step_button(level_row, "Level −", func() -> void: _nudge_level(-1))
	_step_button(level_row, "Level +", func() -> void: _nudge_level(1))
	_seed = Label.new()
	_seed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_seed)
	var seed_row := HBoxContainer.new()
	seed_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(seed_row)
	_step_button(seed_row, "Seed −", func() -> void: _nudge_seed(-1))
	_step_button(seed_row, "Seed +", func() -> void: _nudge_seed(1))
	_step_button(seed_row, "Random", func() -> void: _random_seed())
	var play_row := HBoxContainer.new()
	play_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(play_row)
	_step_button(play_row, "Restart", func() -> void: _call("dive_test_restart"))
	_pause = _step_button(play_row, "Pause", func() -> void: _call("dive_test_pause"))
	_boxes = _step_button(play_row, "Hitboxes", func() -> void: _toggle_boxes())
	_freeze = _step_button(play_row, "Freeze death", func() -> void: _toggle_freeze())
	_asset = Label.new()
	_asset.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_asset.custom_minimum_size = Vector2(230, 36)
	_asset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_asset)
	var asset_row := HBoxContainer.new()
	asset_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(asset_row)
	_step_button(asset_row, "Prev asset", func() -> void: _cycle(-1))
	_step_button(asset_row, "Next asset", func() -> void: _cycle(1))
	_opening = Label.new()
	_opening.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_opening.custom_minimum_size = Vector2(250, 96)
	_opening.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opening.text = "Next opening —"
	column.add_child(_opening)
	_step_button(column, "Preview swoosh", func() -> void: _preview_swoosh())
	_step_button(column, "Back to menu", func() -> void: _call("dive_test_leave"))


func _process(_delta: float) -> void:
	if _opening == null or _game == null:
		return
	var field: Node = _game.get("_dive_field")
	var motion: DiveMotion = _game.get("_motion")
	if field == null or not field.has_method("next_gap_center"):
		_opening.text = "Next opening —"
		return
	var fish_x := motion.x if motion != null else 0.0
	var fish_lane := DeepDiveConfig.lane_at(fish_x) if motion != null else 0
	var target := motion.lane if motion != null else 0
	var upcoming := Vector2i(-1, -1)
	if field.has_method("upcoming_lanes"):
		upcoming = field.call("upcoming_lanes")
	var taps := absi(upcoming.x - target) if upcoming.x > 0 else 0
	var marks := PackedStringArray()
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		marks.append("%.0f" % DeepDiveConfig.lane_center(lane))
	var line := "lanes %s\nfish %d -> %d  x %.1f\nsafe %d  next %d  taps %d" % [
		" ".join(marks), fish_lane, target, fish_x, upcoming.x, upcoming.y, taps,
	]
	if DeepDiveConfig.show_bodies and field.has_method("set_debug_fish"):
		field.call("set_debug_fish", fish_x, DeepDiveConfig.FISH_Y)
		if field.has_method("refresh_debug"):
			field.call("refresh_debug")
	if DeepDiveConfig.collision_debug() and field.has_method("debug_readout"):
		_opening.text = line + "\n" + str(field.call("debug_readout", fish_x))
		return
	_opening.text = line


func _step_button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.process_mode = Node.PROCESS_MODE_ALWAYS
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _nudge_level(delta: int) -> void:
	if not DiveTestMode.arm(DiveTestMode.level + delta, DiveTestMode.seed):
		return
	_refresh()


func _nudge_seed(delta: int) -> void:
	if not DiveTestMode.arm(DiveTestMode.level, DiveTestMode.seed + delta):
		return
	_refresh()


func _random_seed() -> void:
	var next := randi() % 900000 + 1
	if not DiveTestMode.arm(DiveTestMode.level, next):
		return
	_refresh()


func _preview_swoosh() -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx == null or not sfx.has_method("play_dive_slide"):
		return
	var direction := 1.0 if _swoosh_right else -1.0
	_swoosh_right = not _swoosh_right
	sfx.play_dive_slide(direction, 100.0)


func _toggle_freeze() -> void:
	if not DiveTestMode.engaged():
		return
	DeepDiveConfig.freeze_on_death = not DeepDiveConfig.freeze_on_death
	_refresh()


func _toggle_boxes() -> void:
	if not DiveTestMode.engaged():
		return
	DeepDiveConfig.show_bodies = not DeepDiveConfig.show_bodies
	_refresh()
	_call("dive_test_redraw")


func _cycle(delta: int) -> void:
	if not DiveTestMode.engaged():
		return
	var item := DiveTestMode.step_asset(delta)
	_refresh()
	if _game and _game.has_method("dive_test_show"):
		_game.dive_test_show(item)


func _call(method: String) -> void:
	if _game and _game.has_method(method):
		_game.call(method)


func _refresh() -> void:
	if _level:
		_level.text = "Dive %d   pipe %d" % [DiveTestMode.level, DiveTestMode.pipe_for_level(DiveTestMode.level)]
	if _seed:
		_seed.text = "Seed %d   Restart applies level and seed" % DiveTestMode.seed
	if _pause:
		var paused := false
		if _game:
			paused = bool(_game.get("paused"))
		_pause.text = "Resume" if paused else "Pause"
	if _boxes:
		_boxes.text = "Hitboxes on" if DeepDiveConfig.show_bodies else "Hitboxes"
	if _freeze:
		_freeze.text = "Freeze on" if DeepDiveConfig.freeze_on_death else "Freeze death"
	if _asset:
		var item := DiveTestMode.current_asset()
		var count := DiveTestMode.catalog().size()
		_asset.text = "Asset %d/%d   %s  %s" % [DiveTestMode.asset_index + 1, count, item.get("id", ""), item.get("label", "")]
