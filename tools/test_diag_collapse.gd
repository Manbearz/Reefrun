extends SceneTree

# Visual check of the main-menu diagnostic collapse.
# Godot --path . --script res://tools/test_diag_collapse.gd --rendering-driver opengl3 --resolution 540x960

const OUT := "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/tools/diag_collapse_shots"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	DirAccess.make_dir_recursive_absolute(OUT)
	await process_frame
	var saved_seed := EventLab.seed
	var saved_difficulty := EventLab.difficulty
	var saved_kind := EventLab.kind
	EventLab.seed = 4242
	EventLab.difficulty = 3
	EventLab.kind = "coral"
	var menu = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(menu)
	for _i in 12:
		await process_frame
	var daily := menu.get_node_or_null("EditorDailyTest") as Control
	var events := menu.get_node_or_null("EventDiagnostics") as Control
	var collapse := menu.find_child("DiagCollapse", true, false) as Button
	var bar := menu.get_node_or_null("DiagnosticsCollapsed") as Control
	_check("daily_panel_present", daily != null and daily.visible)
	_check("event_panel_present", events != null and events.visible)
	_check("up_chevron_is_large", collapse != null and collapse.size.x >= 52.0 and collapse.size.y >= 52.0, "size %s" % (collapse.size if collapse else Vector2.ZERO))
	if daily != null and collapse != null:
		var panel_rect := daily.get_global_rect()
		var arrow := collapse.get_global_rect()
		var corner := arrow.position.x >= panel_rect.position.x + panel_rect.size.x * 0.7 and arrow.position.y <= panel_rect.position.y + 16.0
		_check("up_chevron_in_daily_corner", corner, "arrow %s panel %s" % [arrow, panel_rect])
	await _shot("expanded")
	if collapse != null:
		collapse.pressed.emit()
	for _i in 4:
		await process_frame
	bar = menu.get_node_or_null("DiagnosticsCollapsed") as Control
	var expand := menu.find_child("DiagExpand", true, false) as Button
	_check("collapse_hides_both_sections", daily != null and not daily.visible and events != null and not events.visible)
	_check("collapsed_header_only", bar != null and bar.visible and bar.size.y <= 72.0 and bar.size.x <= 260.0, "bar %s" % (bar.get_global_rect() if bar else Rect2()))
	_check("down_chevron_is_large", expand != null and expand.size.x >= 52.0 and expand.size.y >= 52.0)
	_check("settings_kept_while_collapsed", EventLab.seed == 4242 and EventLab.difficulty == 3 and EventLab.kind == "coral")
	var play := _play_rect(menu)
	var blocked := bar != null and play.size.x > 0.0 and bar.get_global_rect().intersects(play)
	_check("collapsed_bar_clears_play", not blocked, "play %s bar %s" % [play, bar.get_global_rect() if bar else Rect2()])
	_check("hidden_panels_ignore_input", daily.mouse_filter == Control.MOUSE_FILTER_IGNORE and events.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	await _shot("collapsed")
	if expand != null:
		expand.pressed.emit()
	for _i in 4:
		await process_frame
	_check("expand_restores_both_sections", daily.visible and events.visible and bar != null and not bar.visible)
	_check("settings_kept_after_expand", EventLab.seed == 4242 and EventLab.difficulty == 3 and EventLab.kind == "coral")
	await _shot("restored")
	var source := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	_check("diagnostic_gate_unchanged", source.contains("func _editor_daily_debug_allowed") and source.contains("EventLab.allowed()"))
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_unchanged", project.contains("common/physics_interpolation=true") and project.contains("common/physics_ticks_per_second=60"))
	EventLab.seed = saved_seed
	EventLab.difficulty = saved_difficulty
	EventLab.kind = saved_kind
	print("[diag-collapse] failed=%d" % _failed)
	print("[diag-collapse] ok=%s" % str(_failed == 0).to_lower())
	quit(0 if _failed == 0 else 1)


func _play_rect(menu: Node) -> Rect2:
	var card_pos: Vector2 = menu._card_pos
	var scale: float = menu._card_scale
	var box := Rect2(250, 900, 640, 185)
	return Rect2(card_pos + box.position * scale, box.size * scale)


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("[diag-collapse] shot_%s=skip headless" % name)
		return
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	if image == null:
		_check("shot_" + name, false, "no image")
		return
	var path := OUT + "/" + name + ".png"
	var err := image.save_png(path)
	_check("shot_" + name, err == OK and image.get_width() > 8, path)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[diag-collapse] %s=pass" % name)
		return
	_failed += 1
	print("[diag-collapse] %s=FAIL %s" % [name, detail])
