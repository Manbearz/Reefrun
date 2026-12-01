extends SceneTree

const OUT_DIR := "C:/Users/civis/Documents/LunarEnt/GodotGames/deep_dive_review"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var five: Array[Dictionary] = []
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		five.append({
			"kind": "pillar",
			"template": "rock_net",
			"lane": lane,
			"span": 1,
			"variant": lane,
			"side": 0,
			"travel": 0.0,
			"caption": "Safe lane %d   center %.0f" % [lane, DeepDiveConfig.lane_center(lane)],
		})
	var sequence := DiveCourse.generate(8, 4)
	var rows: Array[Dictionary] = []
	var count := mini(20, sequence.size())
	for i in count:
		var spec: Dictionary = sequence[i]
		spec["caption"] = "#%02d  lane %s  step %s" % [i + 1, spec["lane"], spec["band"]]
		rows.append(spec)
	var five_image := await _sheet(five, 5)
	var run_image := await _sheet(rows, 4)
	if five_image == null or run_image == null:
		push_error("[dive-lanes] empty preview")
		quit(1)
		return
	var five_path := "%s/lanes_five.png" % OUT_DIR
	var run_path := "%s/lanes_sequence.png" % OUT_DIR
	five_image.save_png(five_path)
	run_image.save_png(run_path)
	print("[dive-lanes] wrote %s (%dx%d)" % [five_path, five_image.get_width(), five_image.get_height()])
	print("[dive-lanes] wrote %s (%dx%d)" % [run_path, run_image.get_width(), run_image.get_height()])
	quit(0)


func _sheet(specs: Array[Dictionary], columns: int) -> Image:
	var rows := int(ceil(float(specs.size()) / float(columns)))
	var board := Node2D.new()
	for i in specs.size():
		var col := i % columns
		var row := int(i / columns)
		_paint(board, Vector2(float(col) * RR.VIEW_W, float(row) * RR.VIEW_H), specs[i])
	var size := Vector2i(int(RR.VIEW_W) * columns, int(RR.VIEW_H) * rows)
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	vp.add_child(board)
	for child in board.get_children():
		if child is DiveObstacle:
			var spec: Dictionary = child.get_meta("spec")
			child.present(spec)
			child.place(float(child.get_meta("top")) + DeepDiveConfig.FISH_Y)
			child.position.x = float(child.get_meta("left"))
	for child in board.get_children():
		if child is CanvasItem:
			child.queue_redraw()
	await process_frame
	await process_frame
	var image := vp.get_texture().get_image()
	vp.queue_free()
	return image


func _paint(board: Node2D, origin: Vector2, spec: Dictionary) -> void:
	var bg := ColorRect.new()
	bg.position = origin
	bg.size = Vector2(RR.VIEW_W, RR.VIEW_H)
	bg.color = Color(0.02, 0.08, 0.16)
	board.add_child(bg)
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	obs.position = origin
	obs.set_meta("spec", spec)
	obs.set_meta("top", origin.y)
	obs.set_meta("left", origin.x)
	board.add_child(obs)
	var overlay := _Overlay.new()
	overlay.obs = obs
	overlay.origin = origin
	overlay.caption = str(spec.get("caption", ""))
	overlay.z_index = 40
	board.add_child(overlay)


class _Overlay extends Node2D:
	var obs: DiveObstacle
	var origin := Vector2.ZERO
	var caption := ""

	func _draw() -> void:
		if obs == null or not obs.active:
			return
		var fish_y := origin.y + DeepDiveConfig.FISH_Y
		var fish_x := DeepDiveConfig.lane_center(obs.safe_lane())
		var font := ThemeDB.fallback_font
		var bounds := Color(0.45, 0.9, 1.0, 0.85)
		for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
			var left := origin.x + DeepDiveConfig.lane_center(lane) - DeepDiveConfig.LANE_GAP * 0.5
			draw_line(Vector2(left, origin.y), Vector2(left, origin.y + RR.VIEW_H), bounds, 1.0)
			if font != null:
				draw_string(font, Vector2(left + 4.0, origin.y + 52.0), "%.0f" % DeepDiveConfig.lane_center(lane), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, bounds)
		var right := origin.x + DeepDiveConfig.lane_center(DeepDiveConfig.LANE_COUNT) + DeepDiveConfig.LANE_GAP * 0.5
		draw_line(Vector2(right, origin.y), Vector2(right, origin.y + RR.VIEW_H), bounds, 1.0)
		obs.paint_collision(self, fish_y)
		draw_arc(Vector2(origin.x + fish_x, fish_y), maxf(DeepDiveConfig.fish_half_y() - DiveObstacle.FORGIVE, 8.0), 0.0, TAU, 28, Color(1.0, 0.92, 0.2, 1.0), 2.0)
		if font != null:
			draw_string(font, Vector2(origin.x + 12.0, origin.y + 28.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.9, 0.95, 1, 1))
