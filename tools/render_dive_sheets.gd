extends SceneTree

const OUT_DIR := "C:/Users/civis/Documents/LunarEnt/GodotGames/deep_dive_review"
const CELL := Vector2(560, 620)
const COLS := 3
const MARGIN := 40.0
const HEADER_H := 58.0
const TITLE_H := 72.0

var _items: Array[Dictionary] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if OS.get_environment("DIVE_TEMPLATE_ONLY") == "1":
		for job in _template_jobs():
			var sheet := await _render_gameplay(job["panels"])
			if sheet == null or sheet.is_empty():
				push_error("[dive-sheets] %s was empty" % job["file"])
				quit(1)
				return
			var out_path := "%s/%s" % [OUT_DIR, job["file"]]
			sheet.save_png(out_path)
			print("[dive-sheets] wrote %s (%dx%d)" % [out_path, sheet.get_width(), sheet.get_height()])
		quit(0)
		return
	if OS.get_environment("DIVE_PREVIEW_ONLY") == "1":
		var jobs: Array[Dictionary] = [
			{"file": "deep_dive_gameplay.png", "panels": _gameplay_panels()},
			{"file": "deep_dive_gameplay_02.png", "panels": _gameplay_variant_panels()},
		]
		for job in jobs:
			var play := await _render_gameplay(job["panels"])
			if play == null or play.is_empty():
				push_error("[dive-sheets] %s was empty" % job["file"])
				quit(1)
				return
			var play_path := "%s/%s" % [OUT_DIR, job["file"]]
			play.save_png(play_path)
			print("[dive-sheets] wrote %s (%dx%d)" % [play_path, play.get_width(), play.get_height()])
		quit(0)
		return
	_build_catalog()
	var pages := _pack_pages()
	var paths: PackedStringArray = PackedStringArray()
	for i in pages.size():
		var path := "%s/deep_dive_contact_%02d.png" % [OUT_DIR, i + 1]
		var image := await _render_page(pages[i], i + 1, pages.size())
		if image == null or image.is_empty():
			push_error("[dive-sheets] contact page %d was empty" % (i + 1))
			quit(1)
			return
		image.save_png(path)
		paths.append(path)
		print("[dive-sheets] wrote %s (%dx%d)" % [path, image.get_width(), image.get_height()])
	var play_path := "%s/deep_dive_gameplay.png" % OUT_DIR
	var play := await _render_gameplay()
	if play == null or play.is_empty():
		push_error("[dive-sheets] gameplay sheet was empty")
		quit(1)
		return
	play.save_png(play_path)
	print("[dive-sheets] wrote %s (%dx%d)" % [play_path, play.get_width(), play.get_height()])
	_write_index(paths, play_path)
	quit(0)


func _build_catalog() -> void:
	_add("Spears", "spears", false, 0.0, "Wreck, odd variant, right of the opening. Scale 0.84. Tips point left, into the lane. Source texture, same facing as the harpoon frames.")
	_add("Spears", "spears", true, 0.0, "Wreck, odd variant, left of the opening. Scale 0.84. Mirrored so the tips point right, into the lane.")
	for rock in ["rock_a", "rock_b", "rock_c", "rock_d", "rock_e", "rock_f", "rock_g", "rock_h"]:
		_add("Rocks and formations", rock, false, 0.0, "Pillar, left of the opening. Scale 1. No rotation. Source facing.")
		_add("Rocks and formations", rock, true, 0.0, "Pillar, right of the opening. Scale 1. Horizontal mirror.")
	_add("Rocks and formations", "arch", false, 0.0, "Replaces a both-sides pillar when the opening is 150 to 250 px wide and the variant is divisible by 3. Scale 0.8 to 1.45. No flip or rotation.")
	_add("Coral and plants", "coral_a", false, 0.0, "Background decor slot 3. Scale 0.7. Alpha 0.55. No flip or rotation.")
	_add("Coral and plants", "coral_c", false, 0.0, "Background decor slot 4. Scale 0.85. Alpha 0.55. No flip or rotation.")
	_add("Coral and plants", "coral_b", false, 0.0, "Listed by decor_id after the seven bound slots, so the field does not show it. No flip or rotation.")
	_add("Coral and plants", "seaweed_a", false, 0.0, "Background decor slot 0. Scale 0.85. Alpha 0.55. No flip or rotation.")
	_add("Coral and plants", "seaweed_c", false, 0.0, "Background decor slot 1. Scale 0.7. Alpha 0.55. No flip or rotation.")
	_add("Coral and plants", "seaweed_e", false, 0.0, "Background decor slot 2. Scale 0.85. Alpha 0.55. No flip or rotation.")
	_add("Background decorations", "bubbles_b", false, 0.0, "Background decor slot 5. Scale 0.7. Alpha 0.55. No flip or rotation.")
	_add("Background decorations", "bubbles_d", false, 0.0, "Background decor slot 6. Scale 0.85. Alpha 0.55. No flip or rotation.")
	for net in ["net_a", "net_b", "net_c", "net_d"]:
		_add("Nets", net, false, 0.0, "Net, left of the opening. Width scale 0.55 to 1.3. Height scale follows width and is clamped from 0.7 to 1.05. Source facing.")
		_add("Nets", net, true, 0.0, "Net, right of the opening. Same scale range. Horizontal mirror.")
	_add("Structures", "planks", false, 0.22, "Wreck, even variant, left of the opening. Scale 0.92. Rotated +0.22 rad. Not mirrored.")
	_add("Structures", "planks", false, -0.22, "Wreck, even variant, right of the opening. Scale 0.92. Rotated -0.22 rad. Not mirrored.")
	for mine in ["mine_a", "mine_b", "mine_c", "mine_d"]:
		_add("Mines and jellyfish", mine, false, 0.0, "Mine obstacle. Scale 1. No flip or rotation. Drift 12 to 28 px.")
	for chain in ["mine_chain_a", "mine_chain_b"]:
		_add("Mines and jellyfish", chain, false, 0.0, "Mine obstacle. Scale 0.92. No flip or rotation. Drift 12 to 28 px.")
	for jelly in ["jelly_purple", "jelly_blue", "jelly_orange", "jelly_small"]:
		_add("Mines and jellyfish", jelly, false, 0.0, "Jelly obstacle. Scale 1. No flip or rotation. Drift 12 to 28 px, plus a bob.")
	for unused in ["bubbles_a", "bubbles_c", "seaweed_b", "seaweed_d", "coral_d"]:
		_add("Not selected", unused, false, 0.0, "Preloaded with the dive set. No generator selects it, so it does not spawn.")


func _add(category: String, file_id: String, flip: bool, rot: float, settings: String) -> void:
	_items.append({
		"id": "DD%02d" % (_items.size() + 1),
		"category": category,
		"file": "res://assets/deep_dive/%s.png" % file_id,
		"name": "%s.png" % file_id,
		"flip": flip,
		"rot": rot,
		"settings": settings,
	})


func _pack_pages() -> Array:
	var pages: Array = []
	var current: Array = []
	var used_rows := 0
	var open_category := ""
	var row_fill := 0
	for item in _items:
		var category: String = item["category"]
		if category != open_category:
			if row_fill > 0:
				used_rows += 1
				row_fill = 0
			if used_rows + 2 > 4 and not current.is_empty():
				pages.append(current)
				current = []
				used_rows = 0
			current.append({"header": category})
			used_rows += 1
			open_category = category
		if row_fill == 0 and used_rows + 1 > 4:
			pages.append(current)
			current = [{"header": category}]
			used_rows = 1
		current.append(item)
		row_fill += 1
		if row_fill == COLS:
			used_rows += 1
			row_fill = 0
	if not current.is_empty():
		pages.append(current)
	return pages


func _render_page(entries: Array, page_no: int, page_count: int) -> Image:
	var width := int(MARGIN * 2.0 + CELL.x * COLS)
	var height := int(_page_height(entries))
	var sheet := ContactSheet.new()
	sheet.page_size = Vector2(width, height)
	sheet.title = "Deep Dive assets  %d / %d" % [page_no, page_count]
	sheet.entries = entries
	sheet.cell = CELL
	sheet.cols = COLS
	sheet.margin = MARGIN
	sheet.header_h = HEADER_H
	sheet.title_h = TITLE_H
	sheet.build()
	return await _capture(sheet, Vector2i(width, height))


func _page_height(entries: Array) -> float:
	var y := MARGIN + TITLE_H
	var col := 0
	for entry in entries:
		if entry.has("header"):
			if col > 0:
				y += CELL.y
				col = 0
			y += HEADER_H
			continue
		col += 1
		if col == COLS:
			y += CELL.y
			col = 0
	if col > 0:
		y += CELL.y
	return y + MARGIN


func _render_gameplay(panels: Array = []) -> Image:
	var zoom := 2
	if panels.is_empty():
		panels = _gameplay_panels()
	var board := Node2D.new()
	board.scale = Vector2(zoom, zoom)
	var bg_tex: Texture2D = root.get_node("Sprites").tex("background")
	for i in panels.size():
		_paint_panel(board, bg_tex, float(i) * RR.VIEW_H, panels[i])
	var size := Vector2i(int(RR.VIEW_W) * zoom, int(RR.VIEW_H) * panels.size() * zoom)
	return await _capture(board, size, func() -> void:
		for child in board.get_children():
			if child is DiveObstacle:
				var spec: Dictionary = child.get_meta("spec")
				child.present(spec)
	)


func _gameplay_panels() -> Array:
	return [
		{"caption": "DD28-29  net_a  both sides", "kind": "net", "variant": 0, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD07 rock_c left   DD06 rock_b mirrored right", "kind": "pillar", "variant": 0, "side": 2, "lane": 3, "span": 1},
		{"caption": "Wide opening   approved rocks, no arch", "kind": "pillar", "variant": 0, "side": 2, "lane": 3, "span": 2},
		{"caption": "DD38  mine_a", "kind": "mine", "variant": 0, "side": 0, "lane": 3, "span": 1},
		{"caption": "Former jelly slot   drawn as mine_a", "kind": "jelly", "variant": 0, "side": 1, "lane": 3, "span": 1},
		{"caption": "DD36  planks left  +0.22", "kind": "wreck", "variant": 0, "side": 0, "lane": 3, "span": 1},
		{"caption": "DD37  planks right  -0.22", "kind": "wreck", "variant": 1, "side": 1, "lane": 3, "span": 1},
		{"caption": "DD34-35  net_d  both sides", "kind": "net", "variant": 3, "side": 2, "lane": 3, "span": 1},
	]


func _gameplay_variant_panels() -> Array:
	return [
		{"caption": "DD30-31  net_b  both sides", "kind": "net", "variant": 1, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD32-33  net_c  both sides", "kind": "net", "variant": 2, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD09 rock_d left   DD08 rock_c mirrored", "kind": "pillar", "variant": 1, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD11 rock_e left   DD10 rock_d mirrored", "kind": "pillar", "variant": 2, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD13 rock_f left   DD12 rock_e mirrored", "kind": "pillar", "variant": 3, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD07 rock_c left   DD14 rock_f mirrored", "kind": "pillar", "variant": 4, "side": 2, "lane": 3, "span": 1},
		{"caption": "DD39  mine_b", "kind": "mine", "variant": 1, "side": 1, "lane": 3, "span": 1},
		{"caption": "DD40  mine_c", "kind": "mine", "variant": 2, "side": 0, "lane": 4, "span": 1},
	]


func _paint_panel(board: Node2D, bg_tex: Texture2D, top: float, panel: Dictionary) -> void:
	var bottom := top + RR.VIEW_H
	if bg_tex:
		var bg := Sprite2D.new()
		bg.texture = bg_tex
		bg.centered = true
		bg.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var fit := maxf(RR.VIEW_W / float(bg_tex.get_width()), (RR.VIEW_H + RR.BG_SINK) / float(bg_tex.get_height()))
		bg.scale = Vector2(fit, fit)
		var drawn_h := float(bg_tex.get_height()) * fit
		bg.position = Vector2(RR.VIEW_W * 0.5, bottom + RR.BG_SINK - drawn_h * 0.5)
		bg.modulate = Color(0.42, 0.6, 0.86)
		board.add_child(bg)
	var wash := Polygon2D.new()
	wash.polygon = PackedVector2Array([
		Vector2(0, top), Vector2(RR.VIEW_W, top), Vector2(RR.VIEW_W, bottom), Vector2(0, bottom),
	])
	wash.color = Color(0.02, 0.09, 0.2, 0.34)
	board.add_child(wash)
	for i in 7:
		var decor := Sprite2D.new()
		decor.centered = true
		decor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		decor.texture = DiveAssets.tex(DiveAssets.decor_id(i))
		decor.scale = Vector2.ONE * (0.85 if i % 2 == 0 else 0.7)
		decor.modulate = Color(1, 1, 1, 0.55)
		decor.position = Vector2(DiveAssets.decor_anchor_x(i, decor.texture, decor.scale.x), top + 120.0 + float(i) * 130.0)
		board.add_child(decor)
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	obs.set_meta("spec", _spec(panel))
	board.add_child(obs)
	obs.place(top + RR.VIEW_H * 0.48)
	if bool(panel.get("mark", false)):
		var marker := Polygon2D.new()
		var center := Vector2(obs.gap_x + obs.gap_w * 0.5, top + RR.VIEW_H * 0.48)
		var radius := DeepDiveConfig.fish_half_y()
		marker.polygon = PackedVector2Array([
			center + Vector2(-radius, 0.0),
			center + Vector2(0.0, -radius),
			center + Vector2(radius, 0.0),
			center + Vector2(0.0, radius),
		])
		marker.color = Color(1.0, 0.82, 0.2, 0.9)
		marker.z_index = 20
		board.add_child(marker)
	var caption := Label.new()
	caption.text = str(panel["caption"])
	caption.position = Vector2(16, top + 12)
	caption.size = Vector2(RR.VIEW_W - 32, 32)
	caption.add_theme_font_size_override("font_size", 18)
	caption.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
	board.add_child(caption)


func _spec(panel: Dictionary) -> Dictionary:
	var lane := int(panel.get("lane", 3))
	var span := int(panel.get("span", 1))
	var gap_x := DeepDiveConfig.lane_center(lane) - DeepDiveConfig.LANE_CLEAR
	var gap_w := DeepDiveConfig.lane_center(lane + span - 1) + DeepDiveConfig.LANE_CLEAR - gap_x
	if panel.has("gap_x"):
		gap_x = float(panel["gap_x"])
		gap_w = float(panel["gap_w"])
		span = 1
	elif panel.has("dive"):
		var gap := DeepDiveConfig.passage_gap(lane, int(panel["dive"]))
		gap_x = gap.x
		gap_w = gap.y
		span = 1
	var spec := {
		"kind": panel["kind"],
		"gap_x": gap_x,
		"gap_w": gap_w,
		"lane": lane,
		"span": span,
		"variant": panel.get("variant", 0),
		"side": panel.get("side", 2),
		"drift": float(panel.get("drift", 0.0)),
		"travel": 0.0,
	}
	if panel.has("template"):
		spec["template"] = str(panel["template"])
	return spec


func _template_jobs() -> Array:
	var jobs: Array = [
		{"file": "deep_dive_passages.png", "panels": _template_panels()},
		{"file": "deep_dive_passages_02.png", "panels": _progression_panels()},
	]
	var sequence := _sequence_panels()
	var chunk := 0
	while chunk * 8 < sequence.size():
		var slice: Array = sequence.slice(chunk * 8, mini((chunk + 1) * 8, sequence.size()))
		jobs.append({
			"file": "deep_dive_sequence_%02d.png" % (chunk + 1),
			"panels": slice,
		})
		chunk += 1
	return jobs


func _template_panels() -> Array:
	return [
		_formation("Rocks, one opening", "pillar", "rock", 2, 4, 0, 0),
		_formation("Rocks, opening moved", "pillar", "rock", 4, 4, 1, 2),
		_formation("Nets, one opening", "net", "net", 3, 4, 0, 2),
		_formation("Nets, opening on the edge lane", "net", "net", 5, 6, 2, 2),
		_formation("Wreck planks, one opening", "wreck", "plank", 2, 6, 0, 0),
		_formation("Mines, one opening", "mine", "mine", 3, 6, 0, 0),
		_formation("Rocks and nets", "pillar", "rock_net", 4, 8, 3, 0),
		_formation("Planks and a mine", "wreck", "plank_mine", 2, 8, 1, 1),
	]


func _progression_panels() -> Array:
	var panels: Array = [
		_formation("Dive 1  3.0x", "pillar", "rock", 3, 1, 0, 2),
		_formation("Dive 4  2.6x", "net", "net", 2, 4, 1, 2),
		_formation("Dive 7  2.3x", "wreck", "plank", 4, 7, 0, 0),
		_formation("Dive 10  2.0x", "mine", "mine", 3, 10, 2, 0),
		_formation("Dive 13  1.8x", "pillar", "rock_net", 2, 13, 0, 0),
		_formation("Dive 16  1.6x", "wreck", "plank_mine", 4, 16, 1, 1),
	]
	var specs := DiveCourse.generate(9, 11)
	var shown := 0
	var prev := DeepDiveConfig.CENTER_LANE
	for spec in specs:
		if shown >= 2:
			break
		if int(spec["lane"]) == prev:
			continue
		prev = int(spec["lane"])
		panels.append({
			"caption": "Dive 9  x=%.0f  %s" % [float(spec["center"]), spec["template"]],
			"kind": spec["kind"],
			"template": spec["template"],
			"lane": maxi(int(spec["lane"]), 1),
			"gap_x": float(spec["gap_x"]),
			"gap_w": float(spec["gap_w"]),
			"variant": int(spec["variant"]),
			"side": int(spec["side"]),
			"span": 1,
			"mark": true,
			"drift": 0.0,
		})
		shown += 1
	return panels


func _sequence_panels() -> Array:
	var panels: Array = []
	var prev := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
	var index := 0
	for dive in [10, 11, 12]:
		var start := DeepDiveConfig.lane_center(DeepDiveConfig.CENTER_LANE)
		prev = start
		for spec in DiveCourse.generate(dive, 4):
			if panels.size() >= 20:
				return panels
			index += 1
			var center := float(spec["center"])
			panels.append({
				"caption": "#%02d dive %d  x=%.0f  d=%+.0f  %s" % [index, dive, center, center - prev, spec.get("band", "")],
				"kind": spec["kind"],
				"template": spec["template"],
				"lane": maxi(int(spec["lane"]), 1),
				"gap_x": float(spec["gap_x"]),
				"gap_w": float(spec["gap_w"]),
				"variant": int(spec["variant"]),
				"side": int(spec["side"]),
				"span": 1,
				"mark": true,
				"drift": float(spec.get("drift", 0.0)),
			})
			prev = center
	return panels


func _formation(caption: String, kind: String, template: String, lane: int, dive: int, variant: int, side: int) -> Dictionary:
	var multiple := DeepDiveConfig.opening_multiplier(dive)
	return {
		"caption": "%s  %.1fx  lane %d" % [caption, multiple, lane],
		"kind": kind,
		"template": template,
		"lane": lane,
		"dive": dive,
		"variant": variant,
		"side": side,
		"span": 1,
		"mark": true,
		"drift": 18.0 if template == "mine" or template == "plank_mine" else 0.0,
	}


func _capture(node: Node, size: Vector2i, after_enter: Callable = Callable()) -> Image:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(vp)
	vp.add_child(node)
	if after_enter.is_valid():
		after_enter.call()
	if node is CanvasItem:
		(node as CanvasItem).queue_redraw()
	await process_frame
	await process_frame
	var image := vp.get_texture().get_image()
	vp.queue_free()
	return image


func _write_index(sheets: PackedStringArray, gameplay: String) -> void:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Deep Dive asset index")
	lines.append("Backward-facing decorative spears are no longer generated.")
	lines.append("spears.png is one texture and points left. There is no second spear file.")
	lines.append("A right rack keeps that facing. A left rack is mirrored so the tips still enter the lane.")
	lines.append("The old generator flipped only the right rack, so both racks pointed out of the opening.")
	lines.append("The functional harpoon frames are unchanged.")
	lines.append("Wrecks, including spears, join the course at dive 4, pipe %d." % DeepDiveConfig.dive_pipe(3))
	lines.append("")
	for path in sheets:
		lines.append(path)
	lines.append(gameplay)
	lines.append("")
	var category := ""
	for item in _items:
		if str(item["category"]) != category:
			category = str(item["category"])
			lines.append("")
			lines.append(category)
		var facing := "source"
		if bool(item["flip"]):
			facing = "mirrored"
		if not is_zero_approx(float(item["rot"])):
			facing += ", rotation %.2f rad" % float(item["rot"])
		lines.append("%s\t%s\t%s\t%s\t%s" % [item["id"], item["file"], facing, item["name"], item["settings"]])
	var path := "%s/deep_dive_asset_index.txt" % OUT_DIR
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("\n".join(lines) + "\n")
	file.close()
	print("[dive-sheets] wrote %s" % path)


class ContactSheet extends Node2D:
	var page_size := Vector2.ZERO
	var title := ""
	var entries: Array = []
	var cell := Vector2(560, 620)
	var cols := 3
	var margin := 40.0
	var header_h := 58.0
	var title_h := 72.0

	func build() -> void:
		var backdrop := ColorRect.new()
		backdrop.color = Color(0.05, 0.16, 0.24)
		backdrop.size = page_size
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(backdrop)
		_label(title, Vector2(margin, 18), 28, Color(0.86, 0.95, 1.0), page_size.x)
		var y := margin + title_h
		var col := 0
		for entry in entries:
			if entry.has("header"):
				if col > 0:
					y += cell.y
					col = 0
				_label(str(entry["header"]), Vector2(margin, y + 8), 26, Color(0.98, 0.9, 0.55), page_size.x)
				y += header_h
				continue
			var origin := Vector2(margin + col * cell.x, y)
			var plate := ColorRect.new()
			plate.color = Color(0.15, 0.36, 0.44)
			plate.position = origin + Vector2(8, 8)
			plate.size = cell - Vector2(16, 16)
			plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(plate)
			var tex := load(str(entry["file"])) as Texture2D
			if tex:
				var box := Vector2(cell.x - 48.0, cell.y - 128.0)
				var fit := minf(box.x / float(tex.get_width()), box.y / float(tex.get_height()))
				var spr := Sprite2D.new()
				spr.texture = tex
				spr.centered = true
				spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				spr.flip_h = bool(entry["flip"])
				spr.rotation = float(entry["rot"])
				spr.scale = Vector2(fit, fit)
				spr.position = origin + Vector2(cell.x * 0.5, 56.0 + box.y * 0.5)
				spr.z_index = 2
				add_child(spr)
			_label(str(entry["id"]), origin + Vector2(18, 14), 28, Color.WHITE, cell.x - 32.0)
			_label(str(entry["name"]), origin + Vector2(18, cell.y - 72), 18, Color(0.92, 0.97, 1.0), cell.x - 32.0)
			var pose := "source facing"
			if bool(entry["flip"]):
				pose = "mirrored"
			if not is_zero_approx(float(entry["rot"])):
				pose = "rotated %.2f rad" % float(entry["rot"])
			_label(pose, origin + Vector2(18, cell.y - 44), 16, Color(0.78, 0.91, 0.96), cell.x - 32.0)
			col += 1
			if col == cols:
				col = 0
				y += cell.y

	func _label(text: String, at: Vector2, font_size: int, color: Color, width: float) -> void:
		var label := Label.new()
		label.text = text
		label.position = at
		label.size = Vector2(width, font_size + 10)
		label.z_index = 3
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", color)
		add_child(label)
