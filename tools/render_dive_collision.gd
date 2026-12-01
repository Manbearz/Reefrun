extends SceneTree

const OUT_DIR := "C:/Users/civis/Documents/LunarEnt/GodotGames/deep_dive_review"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var jobs: Array[Dictionary] = [
		{"file": "collision_before.png", "after": false},
		{"file": "collision_after.png", "after": true},
	]
	for job in jobs:
		var image := await _sheet(bool(job["after"]))
		if image == null or image.is_empty():
			push_error("[dive-collision] empty sheet %s" % job["file"])
			quit(1)
			return
		var path := "%s/%s" % [OUT_DIR, job["file"]]
		image.save_png(path)
		print("[dive-collision] wrote %s (%dx%d)" % [path, image.get_width(), image.get_height()])
	quit(0)


func _sheet(after: bool) -> Image:
	var zoom := 2
	var panels := _panels()
	var board := Node2D.new()
	board.scale = Vector2(zoom, zoom)
	for i in panels.size():
		_paint(board, float(i) * RR.VIEW_H, panels[i], after)
	var size := Vector2i(int(RR.VIEW_W) * zoom, int(RR.VIEW_H) * panels.size() * zoom)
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
	for child in board.get_children():
		if child is CanvasItem:
			child.queue_redraw()
	await process_frame
	await process_frame
	var image := vp.get_texture().get_image()
	vp.queue_free()
	return image


func _panels() -> Array[Dictionary]:
	var specs := DiveCourse.generate(8, 4)
	var picked: Array[Dictionary] = []
	var want := ["rock", "net", "plank_mine", "mine"]
	for spec in specs:
		var template := str(spec.get("template", ""))
		if template in want and not _have(picked, template):
			picked.append(spec)
	return picked


func _have(rows: Array[Dictionary], template: String) -> bool:
	for row in rows:
		if str(row.get("template", "")) == template:
			return true
	return false


func _paint(board: Node2D, top: float, spec: Dictionary, after: bool) -> void:
	var bg := ColorRect.new()
	bg.position = Vector2(0, top)
	bg.size = Vector2(RR.VIEW_W, RR.VIEW_H)
	bg.color = Color(0.02, 0.08, 0.16)
	board.add_child(bg)
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	obs.position = Vector2(0, top)
	obs.set_meta("spec", spec)
	obs.set_meta("top", top)
	board.add_child(obs)
	var overlay := _Overlay.new()
	overlay.obs = obs
	overlay.top = top
	overlay.after = after
	overlay.spec = spec
	overlay.z_index = 40
	board.add_child(overlay)


class _Overlay extends Node2D:
	var obs: DiveObstacle
	var top := 0.0
	var after := false
	var spec: Dictionary = {}

	func _draw() -> void:
		if obs == null or not obs.active:
			return
		var fish_y := top + DeepDiveConfig.FISH_Y
		var fish_x := obs.gap_x + obs.gap_w * 0.5
		if obs.gap_x > 90.0:
			fish_x = obs.gap_x * 0.45
		elif RR.VIEW_W - (obs.gap_x + obs.gap_w) > 90.0:
			fish_x = obs.gap_x + obs.gap_w + (RR.VIEW_W - obs.gap_x - obs.gap_w) * 0.45
		var radius := DeepDiveConfig.fish_half_y()
		var font := ThemeDB.fallback_font
		if after:
			obs.paint_collision(self, fish_y)
			draw_arc(Vector2(fish_x, fish_y), maxf(radius - DiveObstacle.FORGIVE, 8.0), 0.0, TAU, 28, Color(1.0, 0.92, 0.2, 1.0), 2.0)
		else:
			var band_top := obs.position.y + obs.band_center - obs.band_half
			var band_h := maxf(obs.band_half * 2.0, 8.0)
			draw_rect(Rect2(0, band_top, obs.gap_x, band_h), Color(1.0, 0.15, 0.1, 0.38), true)
			draw_rect(Rect2(obs.gap_x + obs.gap_w, band_top, RR.VIEW_W - obs.gap_x - obs.gap_w, band_h), Color(1.0, 0.15, 0.1, 0.38), true)
			draw_arc(Vector2(fish_x, fish_y), radius, 0.0, TAU, 28, Color(1.0, 0.92, 0.2, 1.0), 2.0)
		if font != null:
			var title := "After: opaque collision" if after else "Before: rectangle outside the gap"
			draw_string(font, Vector2(12, top + 28), "%s   %s" % [title, spec.get("template", "")], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.9, 0.95, 1, 1))
