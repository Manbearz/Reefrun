extends SceneTree

const OUT_DIR := "res://tools/output/mission_icons"


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var Overlay = load("res://scripts/daily_missions_overlay.gd")
	var ok := true
	ok = _check(_test_fill(Overlay), "fill") and ok
	ok = _check(_test_holders(Overlay), "holders") and ok
	ok = _check(await _test_render(Overlay), "render") and ok
	print("[mission-icon-size] ok=%s" % ok)
	quit(0 if ok else 1)


func _check(passed: bool, label: String) -> bool:
	print("[mission-icon-size] %s %s" % [label, "ok" if passed else "FAIL"])
	return passed


func _test_fill(Overlay) -> bool:
	var fill: float = float(Overlay.CIRCLE_ICON_FILL)
	if fill < 0.80 or fill > 0.82:
		push_error("[mission-icon-size] fill=%.2f outside 10%% reduction target" % fill)
		return false
	var files := [
		"pipes.png",
		"mine.png",
		"dodge_obstacles.png",
		"enter_deep_dive.png",
		"collect_x_coins.png",
		"high_score.png",
		"complete_runs.png",
		"survive_x_seconds.png",
	]
	var spans: Array = []
	for file in files:
		var texture: Texture2D = load("res://assets/ui/mission_icons/%s" % file)
		var icon: Control = Overlay._MissionIcon.new()
		icon.size = Vector2(124, 124)
		icon.call("show_icon", texture, true, fill)
		var drawn: Rect2 = icon.call("content_rect")
		icon.free()
		if drawn.get_center().distance_to(Vector2(62, 62)) > 0.05:
			push_error("[mission-icon-size] %s not centered" % file)
			return false
		var span := maxf(drawn.size.x, drawn.size.y)
		if absf(span / 124.0 - fill) > 0.01:
			push_error("[mission-icon-size] %s span=%.2f fill=%.2f" % [file, span / 124.0, fill])
			return false
		spans.append(span)
	return absf(float(spans.max()) - float(spans.min())) < 0.5


func _test_holders(Overlay) -> bool:
	var screen: Array = Overlay.SCREEN_ICONS
	var lobby: Array = Overlay.ICONS
	if screen.size() != 3 or lobby.size() != 3:
		return false
	for rect in screen:
		var r: Rect2 = rect
		if r.size.x < 122.0 or r.size.y < 122.0:
			push_error("[mission-icon-size] screen holder too small %s" % r)
			return false
	for rect in lobby:
		var r: Rect2 = rect
		if r.size.x < 110.0 or r.size.y < 110.0:
			push_error("[mission-icon-size] lobby holder too small %s" % r)
			return false
	# Centers must stay on the painted circles.
	var screen_centers := [Vector2(171, 756), Vector2(171, 908), Vector2(173, 1066)]
	var lobby_centers := [Vector2(258, 526), Vector2(258, 670), Vector2(258, 816)]
	for i in 3:
		var s: Rect2 = screen[i]
		if s.get_center().distance_to(screen_centers[i]) > 0.5:
			return false
		var l: Rect2 = lobby[i]
		if l.get_center().distance_to(lobby_centers[i]) > 0.5:
			return false
	return true


func _test_render(Overlay) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var board := {
		"ok": true,
		"mission_date": "2026-12-21",
		"slots": [
			{"slot": "easy", "mission_id": 91, "complete": false, "claimed": false, "goal": 4, "progress": 2, "reward": 5, "description": "Dodge 4 sharks."},
			{"slot": "medium", "mission_id": 66, "complete": false, "claimed": false, "goal": 5, "progress": 2, "reward": 10, "description": "Mine Dodger: pass 5 mines."},
			{"slot": "hard", "mission_id": 1, "complete": false, "claimed": false, "goal": 10, "progress": 4, "reward": 20, "description": "Pass 10 pipes total."},
		],
		"bonus": {"unlocked": false, "claimed": false, "reward": 25, "progress": 0, "goal": 3},
	}
	# Menu board
	var screen = Overlay.new()
	screen.use_screen_board()
	root.add_child(screen)
	screen.present("board", true)
	screen.show_board(board, "")
	await process_frame
	await process_frame
	var want_fill: float = float(Overlay.CIRCLE_ICON_FILL)
	if not await _shot_icons(screen, "menu", want_fill):
		screen.queue_free()
		await process_frame
		return false
	screen.queue_free()
	await process_frame
	# Beginning-of-run lobby card
	var lobby = Overlay.new()
	root.add_child(lobby)
	lobby.present("board", true)
	lobby.show_board(board, "")
	await process_frame
	await process_frame
	if not await _shot_icons(lobby, "lobby", want_fill):
		lobby.queue_free()
		await process_frame
		return false
	lobby.queue_free()
	await process_frame
	return true


func _shot_icons(overlay: CanvasLayer, tag: String, want_fill: float) -> bool:
	var holders: Array = overlay.get("_icon_holders")
	if holders.size() != 3:
		return false
	for i in holders.size():
		var holder: Control = holders[i]
		if holder.get_child_count() != 1:
			return false
		var icon: Control = holder.get_child(0)
		icon.queue_redraw()
		await process_frame
		var fill: float = float(icon.get("_fill"))
		if not is_equal_approx(fill, want_fill):
			push_error("[mission-icon-size] %s row %d fill=%s" % [tag, i, fill])
			return false
		var drawn: Rect2 = icon.call("content_rect")
		var span := maxf(drawn.size.x, drawn.size.y) / maxf(icon.size.x, 1.0)
		if span < 0.80 or span > 0.82:
			push_error("[mission-icon-size] %s row %d span=%.2f" % [tag, i, span])
			return false
		# Rasterize the masked circle for a quick visual pass.
		var tex: Texture2D = icon.call("_circle_texture") if icon.has_method("_circle_texture") else null
		if tex == null and icon.get("_masked") != null:
			tex = icon.get("_masked")
		if tex == null:
			# Force a draw path that builds the mask.
			icon.queue_redraw()
			await process_frame
			tex = icon.get("_masked")
		if tex == null:
			push_error("[mission-icon-size] %s row %d missing mask" % [tag, i])
			return false
		var image: Image = tex.get_image()
		if image == null:
			return false
		var path := "%s/%s_row%d.png" % [OUT_DIR, tag, i]
		if image.save_png(path) != OK:
			return false
		# Corners of the holder must stay transparent after circular masking.
		if image.get_pixel(0, 0).a > 0.05 or image.get_pixel(image.get_width() - 1, image.get_height() - 1).a > 0.05:
			push_error("[mission-icon-size] %s row %d escapes the circle" % [tag, i])
			return false
	return true
