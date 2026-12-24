extends SceneTree

# Quick diagnostic-menu minimize check.
# Godot --headless --path . --script res://tools/test_diag_menu.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var saved := {
		"kind": EventLab.kind,
		"difficulty": EventLab.difficulty,
		"seed": EventLab.seed,
		"hits": EventLab.show_hitboxes,
		"perf": EventLab.perf,
		"ads": EventLab.preview_ads,
		"color": EventLab.shark_color,
		"lanes": EventLab.shark_lanes,
		"overlap": EventLab.shark_overlap,
	}
	EventLab.kind = "coral"
	EventLab.difficulty = 2
	EventLab.seed = 4242
	EventLab.show_hitboxes = true
	EventLab.perf = true
	EventLab.preview_ads = true
	EventLab.shark_color = 1
	EventLab.shark_lanes = true
	EventLab.shark_overlap = true

	var panel = load("res://scripts/events/event_lab_panel.gd").new()
	root.add_child(panel)
	panel.bind(null)
	panel.visible = true
	await process_frame
	var window := panel.get_node_or_null("EventLabWindow") as Control
	var icon := panel.get_node_or_null("EventLabIcon") as Button
	var minimize := panel.find_child("EventLabMinimize", true, false) as Button
	_check("starts_minimized_for_gameplay", panel.is_collapsed() and icon != null and icon.visible and window != null and not window.visible)
	_check("collapsed_button_reads_diag", icon != null and icon.text == "DIAG (+)")
	panel.expand()
	await process_frame
	_check("expand_shows_the_full_menu", not panel.is_collapsed() and window.visible and not icon.visible)
	_check("minimize_is_a_minus_button", minimize != null and minimize.text == "−" and minimize.visible)
	if window != null and minimize != null:
		var window_rect := window.get_global_rect()
		var button_rect := minimize.get_global_rect()
		var top_right := button_rect.position.x >= window_rect.position.x + window_rect.size.x * 0.55 and button_rect.position.y <= window_rect.position.y + 28.0
		_check("minimize_sits_in_the_panel_corner", top_right, "button %s window %s" % [button_rect, window_rect])
	panel.collapse()
	await process_frame
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	var rect: Rect2 = panel.icon_rect(screen, insets)
	var hud := [
		Rect2(Vector2(screen.x * 0.5 - 17.0, insets.y + 48.0), Vector2(34, 28)),
		Rect2(Vector2(screen.x - 108.0, insets.y + 16.0), Vector2(102, 30)),
		Rect2(Vector2(screen.x * 0.5 - 80.0, insets.y + 76.0), Vector2(160, 70)),
		Rect2(Vector2(12, insets.y + 18), Vector2(200, 54)),
		Rect2(Vector2(screen.x * 0.5 - 40.0, screen.y * 0.42), Vector2(80, 80)),
	]
	var clear := rect.position.x <= insets.x + 12.0
	for zone in hud:
		if rect.intersects(zone):
			clear = false
	_check("collapsed_button_stays_off_the_hud", clear and icon.visible and not window.visible, "rect %s" % rect)
	_check("settings_survive_minimize", EventLab.kind == "coral" and EventLab.difficulty == 2 and EventLab.seed == 4242 and EventLab.show_hitboxes and EventLab.perf and EventLab.preview_ads and EventLab.shark_color == 1 and EventLab.shark_lanes and EventLab.shark_overlap)
	_check("hidden_menu_does_not_cover_gameplay", not panel.covers(screen * 0.5) and panel.covers(rect.position + rect.size * 0.5) and window.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	panel.expand()
	await process_frame
	_check("reopened_menu_keeps_the_same_settings", not panel.is_collapsed() and EventLab.seed == 4242 and EventLab.difficulty == 2 and EventLab.kind == "coral")

	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved_practice: bool = session.practice_daily
	session.match_mode = "unlimited"
	session.practice_daily = false
	EventLab.engage("coral", 2, 4242)
	var game = load("res://scenes/game/game.tscn").instantiate()
	game.debug_skip_ready = true
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.course = Node2D.new()
	game.add_child(game.course)
	game.course_draw = Node2D.new()
	game.add_child(game.course_draw)
	game.school = Node2D.new()
	game.add_child(game.school)
	game._spawn_player()
	game.started = true
	game.player.started = true
	game._mount_event_lab()
	game._event_panel.visible = true
	game._event_panel.expand()
	await process_frame
	var before: float = game.player.velocity.y
	var lab_button := game._event_panel.find_child("EventLabMinimize", true, false) as Button
	var tap := lab_button.get_global_rect().get_center() if lab_button else Vector2.ZERO
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = tap
	touch.index = 0
	game._input(touch)
	_check("diagnostic_tap_does_not_move_the_fish", is_equal_approx(game.player.velocity.y, before) and game._event_lab_input(touch), "vy %s before %s" % [game.player.velocity.y, before])
	game._event_panel.expand()
	game.started = false
	game._begin_run()
	_check("starting_a_test_minimizes_the_menu", game._event_panel.is_collapsed() and not game._event_panel.get_node("EventLabWindow").visible)
	game._event_panel.expand()
	_check("menu_reopens_during_gameplay", not game._event_panel.is_collapsed() and game._event_panel.get_node("EventLabWindow").visible and EventLab.seed == 4242)

	var game_source := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var lab_source := FileAccess.get_file_as_string("res://scripts/events/event_lab.gd")
	_check("public_release_hides_the_menu", game_source.contains("if EventLab.allowed():") and lab_source.contains("monetization_mode()") and lab_source.contains("diagnostic") and lab_source.contains("OS.has_feature(\"editor\")"))
	var menu_source := FileAccess.get_file_as_string("res://scenes/menu/main_menu.gd")
	_check("layout7_daily_test_is_diagnostic_only", menu_source.contains("LAYOUT 7 DAILY TEST") and not menu_source.contains("LAYOUT 6 DAILY TEST") and menu_source.contains("diagnostic_daily_allowed()") and menu_source.contains("begin_diagnostic_daily()"))
	var project := FileAccess.get_file_as_string("res://project.godot")
	_check("physics_unchanged", project.contains("common/physics_interpolation=true") and project.contains("common/physics_ticks_per_second=60"))

	game.queue_free()
	panel.queue_free()
	session.match_mode = saved_mode
	session.practice_daily = saved_practice
	EventLab.kind = str(saved["kind"])
	EventLab.difficulty = int(saved["difficulty"])
	EventLab.seed = int(saved["seed"])
	EventLab.show_hitboxes = bool(saved["hits"])
	EventLab.perf = bool(saved["perf"])
	EventLab.preview_ads = bool(saved["ads"])
	EventLab.shark_color = int(saved["color"])
	EventLab.shark_lanes = bool(saved["lanes"])
	EventLab.shark_overlap = bool(saved["overlap"])
	EventLab.disarm()
	print("[diag-menu] failed=%d" % _failed)
	print("[diag-menu] ok=%s" % str(_failed == 0).to_lower())
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[diag-menu] %s=pass" % name)
		return
	_failed += 1
	print("[diag-menu] %s=FAIL %s" % [name, detail])
