extends SceneTree

# Quick visual check of the Coral Caverns and Deep Dive ring dissolve.
# Godot --path . --rendering-driver opengl3 --resolution 540x960 -s res://tools/test_ring_dissolve.gd

const OUT := "res://tools/output/ring_dissolve/"
const TAG := "[ring_dissolve]"

var _failed := 0
var _bg: Texture2D


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_bg = load("res://assets/sprites/background.png")
	await process_frame
	await _coral_pass()
	await _dive_pass()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("%s PASS %s" % [TAG, name])
	else:
		_failed += 1
		print("%s FAIL %s %s" % [TAG, name, detail])


func _coral_pass() -> void:
	var view := _view()
	var field := CoralField.new()
	view.add_child(field)
	field.setup()
	field.begin(CoralCourse.build(4242, 1, 1))
	field.set_phase("run")
	_add_fish(view, 420.0)
	field._cross_y = 420.0
	field._time = CoralCourse.blend_in_start() - 0.12
	field._distance = CoralCourse.travel(field._time)
	field._scroll_visual()
	await _shot(view, "coral_in_before")
	var rings = field._rings
	var guard := 0
	while not field._ring_in_fired and guard < 40:
		guard += 1
		field.drift(1.0 / 60.0)
	_check("coral_entrance_fires_once", field._ring_in_fired and rings.effect_started(true))
	await _shot(view, "coral_in_bright")
	var held: float = rings._in_hold_x
	for _i in 10:
		field.drift(1.0 / 60.0)
	await _shot(view, "coral_in_dissolve")
	_check("coral_entrance_stays_put", absf(rings._in_hold_x - held) < 0.1 and rings._in_art.visible)
	for _i in 24:
		field.drift(1.0 / 60.0)
	await _shot(view, "coral_in_gone")
	_check("coral_entrance_dissolves", rings.ring_gone(true) and not rings._ripple.visible)
	field._note_rings(420.0)
	_check("coral_entrance_does_not_return", rings.ring_gone(true) and field.rings_fired().x == 1)
	_check("coral_exit_still_waiting", rings._out_art.visible and not rings.effect_started(false))

	field._cross_y = rings.exit_center_y()
	field._time = CoralCourse.blend_out_start() - 0.12
	field._distance = CoralCourse.travel(field._time)
	field._scroll_visual()
	await _shot(view, "coral_out_before")
	guard = 0
	while not field._ring_out_fired and guard < 40:
		guard += 1
		field.drift(1.0 / 60.0)
	await _shot(view, "coral_out_bright")
	for _i in 10:
		field.drift(1.0 / 60.0)
	await _shot(view, "coral_out_dissolve")
	for _i in 24:
		field.drift(1.0 / 60.0)
	await _shot(view, "coral_out_gone")
	_check("coral_exit_dissolves", rings.ring_gone(false) and field.rings_fired() == Vector2i(1, 1))
	field.stop()
	field.begin(CoralCourse.build(4242, 1, 1))
	field._scroll_visual()
	_check("coral_rings_reset_for_the_next_cave", rings._in_art.visible and rings._out_art.visible and not rings.effect_started(true))
	view.queue_free()
	await process_frame


func _dive_pass() -> void:
	var view := _view()
	var rings := DiveRings.new()
	view.add_child(rings)
	rings.setup()
	_add_fish(view, 400.0)
	rings.show_entrance()
	var guard := 0
	while rings.entrance_x() > RR.PLAYER_X + 40.0 and guard < 240:
		guard += 1
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_in_before")
	while rings.entrance_x() > RR.PLAYER_X and guard < 280:
		guard += 1
		rings.advance(1.0 / 60.0)
	rings.cross(true, Vector2(RR.PLAYER_X, 400.0))
	rings.cross(true, Vector2(RR.PLAYER_X, 400.0))
	await _shot(view, "dive_in_bright")
	var held_x: float = rings.entrance_x()
	for _i in 10:
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_in_dissolve")
	_check("dive_entrance_stays_put", absf(rings.entrance_x() - held_x) < 0.1)
	for _i in 24:
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_in_gone")
	_check("dive_entrance_dissolves", rings.ring_gone(true) and not rings.dissolving())
	rings.cross(true, Vector2(RR.PLAYER_X, 400.0))
	rings.advance(1.0 / 60.0)
	_check("dive_entrance_does_not_return", rings.ring_gone(true))

	var fish_mark := view.get_child(1) as Polygon2D
	if fish_mark:
		fish_mark.position.y = DeepDiveConfig.FISH_Y
	rings.show_exit(DeepDiveConfig.FISH_Y + 220.0)
	for _i in 10:
		rings.follow_exit(rings.exit_y() - 12.0)
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_out_before")
	rings.follow_exit(DeepDiveConfig.FISH_Y)
	rings.hold_exit()
	rings.cross(false, Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y))
	await _shot(view, "dive_out_bright")
	for _i in 10:
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_out_dissolve")
	for _i in 24:
		rings.advance(1.0 / 60.0)
	await _shot(view, "dive_out_gone")
	rings.show_exit(DeepDiveConfig.FISH_Y + 180.0)
	rings.follow_exit(DeepDiveConfig.FISH_Y + 40.0)
	rings.advance(1.0 / 60.0)
	await _shot(view, "dive_out_recycled")
	_check("dive_exit_does_not_return", rings.ring_gone(false) and not rings._out_art.visible)
	rings.hide_rings()
	rings.show_entrance()
	_check("dive_entrance_resets_after_hide", rings._in_art.visible and not rings.ring_gone(true))
	view.queue_free()
	await process_frame


func _view() -> SubViewport:
	var view := SubViewport.new()
	view.size = Vector2i(540, 960)
	view.transparent_bg = false
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var sprite := Sprite2D.new()
	sprite.texture = _bg
	sprite.centered = false
	sprite.scale = Vector2(540.0 / _bg.get_width(), 960.0 / _bg.get_height())
	view.add_child(sprite)
	return view


func _add_fish(view: SubViewport, y: float) -> void:
	var body := Polygon2D.new()
	var pts := PackedVector2Array()
	for a in 24:
		var t := float(a) / 24.0 * TAU
		pts.append(Vector2(cos(t) * 28.0, sin(t) * 16.0))
	body.polygon = pts
	body.color = Color(1.0, 0.55, 0.1, 0.95)
	body.position = Vector2(RR.PLAYER_X, y)
	body.z_index = 20
	view.add_child(body)


func _shot(view: SubViewport, name: String) -> void:
	await process_frame
	await process_frame
	# Headless regression uses the dummy renderer, which has no viewport texture.
	# The dissolve checks above do not depend on these screenshots.
	if DisplayServer.get_name() == "headless":
		print("%s skip shot %s" % [TAG, name])
		return
	var texture := view.get_texture()
	if texture == null:
		print("%s skip shot %s" % [TAG, name])
		return
	var image := texture.get_image()
	if image == null:
		print("%s skip shot %s" % [TAG, name])
		return
	var path := "%s%s.png" % [OUT, name]
	image.save_png(ProjectSettings.globalize_path(path))
	print("%s wrote %s" % [TAG, name])
