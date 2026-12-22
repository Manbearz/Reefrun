extends SceneTree

# Quick visual check of the Coral Caverns TAP AND HOLD prompt.
# Godot --headless --path . --script res://tools/test_coral_prompt.gd

const TAG := "[coral_prompt]"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var course := CoralCourse.build(4242, 2, 1)
	var field := CoralField.new()
	root.add_child(field)
	field.begin(course)
	var prompt: Label = field.entrance_prompt()
	var fish = load("res://scenes/game/fish.gd").new()
	fish.setup("fish_blue", true, Vector2(RR.PLAYER_X, 420.0), "T")
	root.add_child(fish)
	fish.started = true
	var dt := 1.0 / 60.0
	var center_x := (RR.VIEW_W - prompt.size.x) * 0.5
	_check("prompt_reads_tap_and_hold", prompt.text == "TAP AND HOLD" and prompt.get_theme_font_size("font_size") >= 32)
	_check("prompt_starts_off_the_right", prompt.position.x >= RR.VIEW_W - 1.0, "x %.1f" % prompt.position.x)
	_check("prompt_is_screen_space", prompt.get_parent() is CanvasLayer)

	var mid_slide := false
	var centered := false
	var stayed_after_ring := false
	var left_before_tunnel := false
	var guard := 0
	while field._time < CoralCourse.APPROACH_SEC + 0.05 and guard < 500:
		guard += 1
		field.tick(dt, fish, true)
		fish.tick(dt)
		if field._time >= 0.35 and field._time <= 0.45:
			mid_slide = prompt.visible and prompt.position.x < RR.VIEW_W - 20.0 and prompt.position.x > center_x + 20.0
		if field._time >= CoralField.HOLD_SLIDE_SEC and field._time < CoralCourse.APPROACH_SEC - CoralField.HOLD_SLIDE_SEC:
			centered = prompt.visible and absf(prompt.position.x - center_x) < 1.5 and absf(prompt.position.y - (RR.screen_bottom() - prompt.size.y) * 0.5) < 1.5
		if field._ring_in_fired and field._time < CoralCourse.mouth_sec():
			stayed_after_ring = prompt.visible and absf(prompt.position.x - center_x) < 1.5
		if field._time >= CoralCourse.APPROACH_SEC - 0.2 and field._time < CoralCourse.APPROACH_SEC:
			left_before_tunnel = prompt.position.x < center_x - 20.0
	_check("prompt_slides_in_from_the_right", mid_slide)
	_check("prompt_stops_in_the_center", centered, "x %.1f center %.1f" % [prompt.position.x, center_x])
	_check("prompt_stays_after_the_entrance_ring", stayed_after_ring and field._ring_in_fired)
	_check("prompt_slides_left_before_the_tunnel", left_before_tunnel, "x %.1f" % prompt.position.x)
	_check("prompt_is_gone_when_the_tunnel_starts", not prompt.visible or prompt.position.x + prompt.size.x <= 0.0, "x %.1f vis %s" % [prompt.position.x, prompt.visible])
	_check("slide_lasts_about_eight_tenths", is_equal_approx(CoralField.HOLD_SLIDE_SEC, 0.8) and CoralCourse.APPROACH_SEC > CoralField.HOLD_SLIDE_SEC * 2.0, "approach %.2f" % CoralCourse.APPROACH_SEC)
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	fish.queue_free()
	field.queue_free()
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
		return
	_failed += 1
	print("%s FAIL %s %s" % [TAG, name, detail])
