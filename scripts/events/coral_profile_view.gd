extends Control

# A small side-on preview of a Coral Caverns road for the event lab. It draws
# the centerline over the height the road has available, with the biggest
# climb in green and the biggest descent in orange. It only redraws when a
# course is handed to it, so it costs nothing during play, where the lab is
# collapsed.

const HEIGHT := 56.0

var _course: Dictionary = {}


func _init() -> void:
	name = "CoralProfileView"
	custom_minimum_size = Vector2(230.0, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_course(course: Dictionary) -> void:
	_course = course
	visible = not course.is_empty()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.35))
	if _course.is_empty():
		return
	var samples: Array = _course.get("samples", [])
	var lead := float(_course.get("lead", 0.0))
	var body := maxf(float(_course.get("body", 1.0)), 1.0)
	var top := RR.PLAY_TOP
	var span := RR.PLAY_BOTTOM - RR.PLAY_TOP
	var bounds := CoralCourse.available_range()
	# The band the centerline may use.
	for edge in [bounds.x, bounds.y]:
		var y := (float(edge) - top) / span * size.y
		draw_line(Vector2(0.0, y), Vector2(size.x, y), Color(1.0, 1.0, 1.0, 0.18), 1.0)
	var line := PackedVector2Array()
	for point in samples:
		var local := (point as Vector3).x - lead
		if local < 0.0 or local > body:
			continue
		line.append(Vector2(local / body * size.x, ((point as Vector3).y - top) / span * size.y))
	if line.size() >= 2:
		draw_polyline(line, Color(0.55, 0.85, 1.0, 0.95), 2.0)
	var info := CoralCourse.analyze(_course)
	_draw_run(samples, lead, body, top, span, info["climb"], Color(0.35, 1.0, 0.45))
	_draw_run(samples, lead, body, top, span, info["drop"], Color(1.0, 0.62, 0.2))


func _draw_run(samples: Array, lead: float, body: float, top: float, span: float, run: Dictionary, color: Color) -> void:
	if run.is_empty():
		return
	var line := PackedVector2Array()
	for point in samples:
		var local := (point as Vector3).x - lead
		if local < float(run["x0"]) or local > float(run["x1"]):
			continue
		line.append(Vector2(local / body * size.x, ((point as Vector3).y - top) / span * size.y))
	if line.size() >= 2:
		draw_polyline(line, color, 4.0)
