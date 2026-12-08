extends SceneTree

const Reach := preload("res://scripts/deep_dive/dive_reach.gd")

# Developer preview only. Exported gameplay never draws these guides.
# REEFRUN_DIVE_GAP=before draws the old 760px nominal gap.
# Any other value draws the reachability-corrected gap.


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var out := OS.get_environment("REEFRUN_DIVE_OUT")
	if out == "":
		out = "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/tools/output/dive/before"
	DirAccess.make_dir_recursive_absolute(out)
	var jobs: Array[Dictionary] = [
		{"file": "right_to_left", "from": 5, "to": 1, "kind_a": "net", "kind_b": "net", "va": 0, "vb": 3},
		{"file": "left_to_right", "from": 1, "to": 5, "kind_a": "pillar", "kind_b": "pillar", "va": 1, "vb": 2},
		{"file": "reversals", "chain": [5, 1, 5], "kinds": ["net", "pillar", "wreck"], "variants": [0, 2, 1]},
		{"file": "later_dive", "generated": true, "dive": 16, "seed": 7},
		{"file": "mixed_scale", "from": 3, "to": 1, "kind_a": "mine", "kind_b": "net", "va": 0, "vb": 0, "then": 5, "kind_c": "pillar", "vc": 4},
	]
	for job in jobs:
		var image: Image = await _sheet(job)
		if image == null or image.is_empty():
			push_error("[dive-preview] empty %s" % job["file"])
			quit(1)
			return
		var path := "%s/%s.png" % [out, str(job["file"])]
		print("[dive-preview] %s %dx%d err=%s" % [path, image.get_width(), image.get_height(), image.save_png(path)])
	quit(0)


func _sheet(job: Dictionary) -> Image:
	var specs := _specs_for(job)
	var board := _Board.new()
	board.specs = specs
	board.setup()
	var overlay := _Overlay.new()
	overlay.board = board
	overlay.z_index = 40
	board.add_child(overlay)
	var zoom := 2
	var size := Vector2i(int(RR.VIEW_W * zoom), int(board.height * zoom))
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var root_draw := Node2D.new()
	root_draw.scale = Vector2(zoom, zoom)
	vp.add_child(root_draw)
	root_draw.add_child(board)
	await process_frame
	board.reveal()
	board.queue_redraw()
	overlay.queue_redraw()
	await process_frame
	await process_frame
	var image := vp.get_texture().get_image()
	vp.queue_free()
	return image


func _specs_for(job: Dictionary) -> Array[Dictionary]:
	if bool(job.get("generated", false)):
		var specs := DiveCourse.generate(int(job["dive"]), int(job["seed"]))
		var picked: Array[Dictionary] = []
		var prev := DeepDiveConfig.CENTER_LANE
		for spec in specs:
			var lane := int(spec["lane"])
			if absi(lane - prev) < 3 and picked.size() > 0:
				prev = lane
				continue
			picked.append(spec)
			prev = lane
			if picked.size() >= 3:
				break
		if picked.size() < 2:
			picked = []
			for spec in specs:
				picked.append(spec)
				if picked.size() >= 3:
					break
		return _space(picked, true)
	if job.has("chain"):
		var rows: Array[Dictionary] = []
		var lanes: Array = job["chain"]
		var kinds: Array = job["kinds"]
		var variants: Array = job["variants"]
		for i in lanes.size():
			rows.append(_manual(str(kinds[i]), int(lanes[i]), int(variants[i]), 0.0))
		return _space(rows, false)
	var rows2: Array[Dictionary] = [
		_manual(str(job["kind_a"]), int(job["from"]), int(job["va"]), 0.0),
		_manual(str(job["kind_b"]), int(job["to"]), int(job["vb"]), 0.0),
	]
	if job.has("then"):
		rows2.append(_manual(str(job["kind_c"]), int(job["then"]), int(job["vc"]), 0.0))
	return _space(rows2, false)


func _before_gap() -> bool:
	return OS.get_environment("REEFRUN_DIVE_GAP") == "before"


func _space(rows: Array[Dictionary], keep_generated: bool) -> Array[Dictionary]:
	if keep_generated and not _before_gap():
		return rows
	var prev_obs: DiveObstacle = null
	var prev_lane := DeepDiveConfig.CENTER_LANE
	var prev_travel := 0.0
	for i in rows.size():
		var spec := rows[i]
		var obs := _present(spec)
		if i == 0:
			spec["travel"] = 0.0
		elif _before_gap():
			spec["travel"] = prev_travel + 760.0
		else:
			var from_x := DeepDiveConfig.lane_center(prev_lane)
			var to_x := DeepDiveConfig.lane_center(int(spec["lane"]))
			var path := Vector2(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
			var leave := Vector2(1.0, -1.0)
			if prev_obs != null:
				leave = prev_obs.blocking_span(path.x, path.y)
			var approach: Vector2 = obs.blocking_span(path.x, path.y)
			spec["travel"] = Reach.required_travel(prev_travel, leave, approach, absi(int(spec["lane"]) - prev_lane), true)
		rows[i] = spec
		prev_travel = float(spec["travel"])
		prev_lane = int(spec["lane"])
		if prev_obs != null:
			prev_obs.free()
		prev_obs = obs
	if prev_obs != null:
		prev_obs.free()
	return rows


func _present(spec: Dictionary) -> DiveObstacle:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	obs.present(spec)
	return obs


func _manual(kind: String, lane: int, variant: int, travel: float) -> Dictionary:
	var window := DeepDiveConfig.lane_window(lane)
	return {
		"kind": kind,
		"template": DiveCourse.template_for(kind, variant),
		"lane": lane,
		"span": 1,
		"variant": variant,
		"side": 0,
		"gap_x": window.x,
		"gap_w": window.y,
		"travel": travel,
		"center": DeepDiveConfig.lane_center(lane),
		"drift": 0.0,
		"fit": 1.0,
	}


class _Board extends Node2D:
	var specs: Array[Dictionary] = []
	var height := 960.0
	var guide_y := 420.0
	var _obs: Array[DiveObstacle] = []

	func setup() -> void:
		var first := 0.0
		if not specs.is_empty():
			first = float(specs[0]["travel"])
		var fish_y := 420.0
		var scroll := first
		var min_y := 0.0
		var max_y := 900.0
		for spec in specs:
			var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
			var y := fish_y + float(spec["travel"]) - scroll
			obs.position = Vector2(0.0, y)
			add_child(obs)
			obs.present(spec)
			_obs.append(obs)
			min_y = minf(min_y, y + obs.band_center - obs.band_half - 40.0)
			max_y = maxf(max_y, y + obs.band_center + obs.band_half + 80.0)
		var shift := 30.0 - min_y
		for obs in _obs:
			obs.position.y += shift
		height = maxf(max_y + shift + 20.0, 960.0)
		position = Vector2.ZERO
		if not _obs.is_empty():
			guide_y = _obs[0].position.y + _obs[0].band_half + DeepDiveConfig.fish_half_y() + 28.0

	# _ready calls deactivate after the node enters the tree, which clears a
	# present() that ran earlier. Call this once the board is inside the viewport.
	func reveal() -> void:
		for i in _obs.size():
			var obs := _obs[i]
			obs.present(specs[i])
			obs.modulate = Color(1, 1, 1, 0.72)

	func _draw() -> void:
		draw_rect(Rect2(0, 0, RR.VIEW_W, height), Color(0.012, 0.045, 0.1), true)
		var fish_y := guide_y
		for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
			var x := DeepDiveConfig.lane_center(lane)
			draw_line(Vector2(x, 0), Vector2(x, height), Color(0.45, 0.85, 1.0, 0.45), 1.5)
			draw_string(ThemeDB.fallback_font, Vector2(x - 8.0, 28.0), str(lane), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.7, 0.95, 1.0))
		for i in range(_obs.size() - 1):
			_draw_corridor(i, fish_y)
		for obs in _obs:
			var top := obs.position.y + obs.band_center - obs.band_half
			draw_rect(Rect2(obs.gap_x, top, obs.gap_w, maxf(obs.band_half * 2.0, 8.0)), Color(0.25, 0.55, 1.0, 0.16), true)
		if _obs.is_empty():
			return
		var from_x := DeepDiveConfig.lane_center(int(specs[0]["lane"]))
		draw_arc(Vector2(from_x, fish_y), DeepDiveConfig.fish_half_y(), 0, TAU, 24, Color(1.0, 0.86, 0.2, 0.95), 3.0)

	func _draw_corridor(index: int, fish_y: float) -> void:
		var a := _obs[index]
		var b := _obs[index + 1]
		var from_x := DeepDiveConfig.lane_center(int(specs[index]["lane"]))
		var to_x := DeepDiveConfig.lane_center(int(specs[index + 1]["lane"]))
		var path := Vector2(minf(from_x, to_x) - Reach.hit_radius(), maxf(from_x, to_x) + Reach.hit_radius())
		var leave: Vector2 = a.blocking_span(path.x, path.y)
		var approach: Vector2 = b.blocking_span(path.x, path.y)
		var clear_top := a.position.y + (leave.y if leave.x <= leave.y else 0.0)
		var clear_bot := b.position.y + (approach.x if approach.x <= approach.y else 0.0)
		var gap_px := float(specs[index + 1]["travel"]) - float(specs[index]["travel"])
		var lanes := absi(int(specs[index + 1]["lane"]) - int(specs[index]["lane"]))
		var need := Reach.body_seconds(lanes)
		var color := Color(0.4, 1.0, 0.55, 0.16) if clear_bot > clear_top else Color(1.0, 0.25, 0.2, 0.2)
		var top := minf(clear_top, clear_bot)
		var bot := maxf(clear_top, clear_bot)
		draw_rect(Rect2(path.x, top, maxf(path.y - path.x, 4.0), maxf(bot - top, 4.0)), color, true)
		draw_line(Vector2(from_x, fish_y if index == 0 else clear_top), Vector2(to_x, clear_bot), Color(1.0, 0.75, 0.2, 0.95), 3.0)
		draw_string(ThemeDB.fallback_font, Vector2(12, clear_top + 22), "L%d to L%d  gap %.0fpx  move %.2fs" % [
			int(specs[index]["lane"]), int(specs[index + 1]["lane"]), gap_px, need,
		], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.9, 1.0, 0.9))


class _Overlay extends Node2D:
	var board

	func _draw() -> void:
		if board == null:
			return
		for obs in board._obs:
			obs.paint_collision(self, board.guide_y)
