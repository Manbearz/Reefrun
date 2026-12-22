class_name CoralField
extends Node2D

const NUBS := 24
const BUBBLES := 8
# The instruction shown while the controls change over.
const HINT_TEXT := "HOLD TO RISE\nRELEASE TO DIVE"
const EXIT_HINT := "TAP TO SWIM"
const HINT_FADE_IN := 0.25
const HINT_FADE_OUT := 0.45
# How long a ring instruction stays up, including its fades.
const RING_HINT_SEC := 1.05
# The title is fully gone this long before the tunnel proper starts.
const HINT_GONE_BEFORE := 0.3
const HOLD_PROMPT := "TAP AND HOLD"
const HOLD_SLIDE_SEC := 0.8

var _course: Dictionary = {}
# Seconds of cave scrolling so far. The distance is always CoralCourse.travel
# of this, never a running sum, so a tick length cannot change where the cave
# is and every ghost sees the same cave at the same tick.
var _time := 0.0
var _distance := 0.0
var _phase := "off"
var _upper: Polygon2D
var _lower: Polygon2D
var _nubs: Array[Polygon2D] = []
var _bubbles: Array[Sprite2D] = []
var _bubble_tex: Texture2D
var _coins: Array[Sprite2D] = []
var _coin_taken: PackedByteArray = PackedByteArray()
var _banner: CanvasLayer
var _title: Label
var _hint: Label
var _hit := false
var _thrust_on := false
var debug_draw := false
var _art
var _debug_upper: Line2D
var _debug_lower: Line2D
var _rings
var _ring_in_fired := false
var _ring_out_fired := false
var _exit_missed := false
var _exit_blend_at := -1.0
var _ring_hint_until := -1.0
var _cross_y := 480.0
var _hold_prompt: Label
var _prompt_layer: CanvasLayer
var _exit_jump_played := false


func setup() -> void:
	if _upper != null:
		return
	z_index = 18
	_upper = Polygon2D.new()
	_upper.color = Color(0.16, 0.45, 0.42, 0.92)
	_lower = Polygon2D.new()
	_lower.color = Color(0.12, 0.36, 0.4, 0.92)
	add_child(_upper)
	add_child(_lower)
	for i in NUBS:
		var nub := Polygon2D.new()
		nub.color = Color(0.85, 0.35, 0.42, 0.9) if i % 2 == 0 else Color(0.95, 0.72, 0.35, 0.85)
		nub.polygon = PackedVector2Array([Vector2(-8, 0), Vector2(0, -18), Vector2(10, 0), Vector2(0, 8)])
		nub.visible = false
		add_child(nub)
		_nubs.append(nub)
	_bubble_tex = _dot()
	for i in BUBBLES:
		var bubble := Sprite2D.new()
		bubble.texture = _bubble_tex
		bubble.visible = false
		bubble.z_index = 2
		add_child(bubble)
		_bubbles.append(bubble)
	for i in 28:
		var coin := Sprite2D.new()
		coin.z_index = 3
		coin.visible = false
		add_child(coin)
		_coins.append(coin)
	_banner = CanvasLayer.new()
	_banner.layer = 28
	_banner.visible = false
	add_child(_banner)
	_title = _label(42)
	_hint = _hint_label(92)
	_banner.add_child(_title)
	_banner.add_child(_hint)
	_prompt_layer = CanvasLayer.new()
	_prompt_layer.layer = 29
	add_child(_prompt_layer)
	_hold_prompt = _hold_prompt_label()
	_prompt_layer.add_child(_hold_prompt)
	_upper.visible = false
	_lower.visible = false
	_art = load("res://scripts/events/coral_reef_art.gd").new()
	_art.preload_all()
	_rings = load("res://scripts/events/coral_rings.gd").new()
	_rings.setup(_bubble_tex)
	add_child(_rings)
	_debug_upper = Line2D.new()
	_debug_lower = Line2D.new()
	_debug_upper.width = 2.0
	_debug_lower.width = 2.0
	_debug_upper.default_color = Color(1.0, 0.92, 0.35, 0.9)
	_debug_lower.default_color = Color(1.0, 0.92, 0.35, 0.9)
	_debug_upper.z_index = 4
	_debug_lower.z_index = 4
	_debug_upper.visible = false
	_debug_lower.visible = false
	add_child(_debug_upper)
	add_child(_debug_lower)


# The cave is built a few milliseconds per frame while the event is still
# waiting for a clear corridor, so beginning it later has little left to do.
# Nothing shows until begin. A cave that is not the one begun is thrown away.
const BUILD_SLICE_USEC := 3000
var _prepared: Dictionary = {}
var _build_frame := -1


func _same_cave(left: Dictionary, right: Dictionary) -> bool:
	return not left.is_empty() and not right.is_empty() and left.get("samples", []) == right.get("samples", [])


func prepare(course: Dictionary) -> void:
	setup()
	if _phase != "off" or course.is_empty():
		return
	if _same_cave(_prepared, course) and _art != null and (_art.building() or _art.has_art()):
		advance_build()
		return
	_prepared = course
	if _art == null or not _art.has_art():
		return
	_art.reveal = false
	_art.begin_build(self, course)
	_apply_wall_visuals(false)
	set_process(true)
	advance_build()


func _process(_delta: float) -> void:
	advance_build()


func advance_build() -> void:
	if _art == null or not _art.building():
		set_process(false)
		return
	var frame := Engine.get_process_frames()
	if frame == _build_frame:
		return
	_build_frame = frame
	_art.build_step(BUILD_SLICE_USEC)
	if _art.building():
		return
	set_process(false)
	if _phase != "off":
		_art.reveal = true
		_apply_wall_visuals(true)
		_show_walls(true)


func cave_ready() -> bool:
	return _art != null and _art.has_art() and not _art.building() and not _prepared.is_empty()


func begin(course: Dictionary) -> void:
	setup()
	_course = course
	_time = 0.0
	_distance = 0.0
	var ready_early: bool = _same_cave(_prepared, course) and _art != null and _art.has_art() and not _art.reveal and not _art.building()
	_prepared = {}
	if _art != null:
		_art.reveal = ready_early
	_phase = "intro"
	_hit = false
	_thrust_on = false
	_coin_taken = PackedByteArray()
	var coins: PackedVector2Array = course.get("coins", PackedVector2Array())
	_coin_taken.resize(coins.size())
	if ready_early:
		_finish_prebuilt_walls()
	elif _art != null and _art.has_art():
		# Never lay the whole cave out on the frame the event starts.
		var job_course: Dictionary = _art._job.get("course", {}) if _art.building() else {}
		if not _same_cave(job_course, course):
			_art.reveal = false
			_art.begin_build(self, course)
		set_process(true)
		advance_build()
	else:
		_build_walls()
	_place_coins(coins)
	_show_walls(ready_early or (_art != null and not _art.building()))
	_ring_in_fired = false
	_ring_out_fired = false
	_exit_missed = false
	_exit_blend_at = -1.0
	_ring_hint_until = -1.0
	_exit_jump_played = false
	var swim_sfx := get_node_or_null("/root/Sfx")
	if swim_sfx != null and swim_sfx.has_method("prepare_swim"):
		swim_sfx.call("prepare_swim")
	if _hold_prompt:
		_hold_prompt.visible = true
		_hold_prompt.modulate.a = 1.0
		_hold_prompt.scale = Vector2.ONE
	if _rings:
		_rings.show_rings()
	_scroll_visual()
	_show_banner("CORAL CAVERNS", "")
	_fade_banner()
	_silence_cave_audio()


func set_phase(phase: String) -> void:
	_phase = phase
	var show_walls := phase == "intro" or phase == "run" or phase == "exit"
	if phase == "run" and _banner:
		_banner.visible = false
	_show_walls(show_walls)
	if phase == "exit":
		_show_banner("CLEAR", "")
		_ring_hint_until = -1.0
		_silence_cave_audio()
	elif phase == "off":
		stop()


func stop() -> void:
	_phase = "off"
	_prepared = {}
	set_process(false)
	if _art:
		_art.cancel_build()
		_art.reveal = true
	_thrust_on = false
	if _banner:
		_banner.visible = false
	if _upper:
		_upper.visible = false
	if _lower:
		_lower.visible = false
	for nub in _nubs:
		nub.visible = false
	if _art:
		_art.set_shown(self, false)
	if _debug_upper:
		_debug_upper.visible = false
		_debug_lower.visible = false
	for bubble in _bubbles:
		bubble.visible = false
	for coin in _coins:
		coin.visible = false
	_silence_cave_audio()
	_ring_in_fired = false
	_ring_out_fired = false
	_exit_missed = false
	_exit_blend_at = -1.0
	_ring_hint_until = -1.0
	_exit_jump_played = false
	if _hold_prompt:
		_hold_prompt.visible = false
	if _rings:
		_rings.hide_rings()


func drift(delta: float) -> void:
	if _phase == "off":
		return
	_advance(delta)
	_note_rings(_cross_y)
	_scroll_visual()


# The one place the cave moves.
func _advance(delta: float) -> void:
	_time += delta
	_distance = CoralCourse.travel(_time)


# How much of the cave glide is in charge of the fish right now. It follows the
# cave clock alone, so it is the same for every fish at the same moment.
func control_weight() -> float:
	if _phase == "off":
		return 0.0
	if _exit_blend_at < 0.0:
		var entered := CoralCourse.control_weight(_time)
		if _time >= CoralCourse.blend_in_end():
			return 1.0
		return entered
	var u := (_time - _exit_blend_at) / CoralCourse.EXIT_BLEND_SEC
	if u >= 1.0:
		return 0.0
	return 1.0 - smoothstep(0.0, 1.0, clampf(u, 0.0, 1.0))


func exit_tap_open() -> bool:
	return _exit_blend_at >= 0.0 and control_weight() > 0.0


func tick(delta: float, fish: Node, held: bool) -> String:
	var started := Time.get_ticks_usec()
	var outcome := ""
	if fish != null and _phase != "off":
		if _phase == "intro" or _phase == "run" or _phase == "exit":
			_advance(delta)
		# Hold-to-rise stays silent. The puff still follows the held glide.
		var thrusting := held and (_phase == "intro" or _phase == "run" or _phase == "exit") and control_weight() > 0.0
		_silence_cave_audio()
		_note_rings(fish.position.y)
		_fade_banner()
		if integrate(fish, held, delta, true):
			outcome = "hit"
		elif _phase == "run":
			outcome = _take_coins(fish.position.y)
		_puff(fish.position, thrusting, delta)
		_scroll_visual()
	EventLab.note_tick(int(Time.get_ticks_usec() - started))
	return outcome


func integrate(fish: Node, held: bool, delta: float, collide: bool) -> bool:
	if fish == null or _phase == "off":
		return false
	var weight := control_weight()
	if "coral_weight" in fish:
		fish.coral_weight = weight
	if "coral_exit_tap" in fish:
		fish.coral_exit_tap = exit_tap_open()
	var y: float = fish.position.y
	if weight > 0.0:
		var thrusting := held and (_phase == "intro" or _phase == "run" or _phase == "exit")
		var moved := CoralCourse.blend_step(y, fish.velocity.y, thrusting, delta, weight)
		y = moved.x
		var vy := moved.y
		# The fish stays inside the playfield until the funnel has narrowed enough
		# to catch it. Before that the opening is wider than anywhere it can be.
		var cage_end := float(_course.get("mouth", CoralCourse.approach())) + float(_course.get("cage", 0.0))
		if _distance < cage_end:
			var caged := CoralCourse.cage_blend(y, vy, weight)
			y = caged.x
			vy = caged.y
		elif CoralCourse.sample_at(_course, _distance).y > CoralCourse.CAGE_HALF:
			# The exit opening is wider than the playfield, and the glide stays
			# on until the exit ring and through the hand-over after it. Keep
			# the full margin until the glide lets go, so a late tap cannot
			# cross the top on the same tick normal flight comes back. The
			# tunnel opening stays narrower, so this does not touch the flight
			# inside the cave.
			var held_in := CoralCourse.cage(y, vy)
			y = held_in.x
			vy = held_in.y
		elif weight < 1.0:
			var guarded := CoralCourse.exit_guard(y, vy, delta)
			y = guarded.x
			vy = guarded.y
		fish.position.y = y
		fish.velocity.y = vy
		if "swim_lock" in fish:
			fish.swim_lock = true
		if "coral_glide" in fish:
			fish.coral_glide = true
	elif "coral_glide" in fish and fish.coral_glide:
		# The glide has handed everything back. The fish flies normally from the
		# next step with the position and the velocity it has.
		fish.coral_glide = false
		if "swim_lock" in fish:
			fish.swim_lock = false
	if not collide:
		return false
	var local: bool = fish.get("is_player") == true
	if local and _hit:
		return false
	if not CoralCourse.hits(_course, _distance, y, RR.FISH_HIT):
		return false
	if local:
		_hit = true
	return true


func _take_coins(y: float) -> String:
	var coins: PackedVector2Array = _course.get("coins", PackedVector2Array())
	for i in coins.size():
		if i < _coin_taken.size() and _coin_taken[i] != 0:
			continue
		if absf(coins[i].x - _distance) > 28.0 or absf(coins[i].y - y) > 46.0:
			continue
		if i < _coin_taken.size():
			_coin_taken[i] = 1
		if i < _coins.size():
			_coins[i].visible = false
		return "coin"
	return ""


# The cave was built ahead with prepare. Whatever is left to build is done now,
# in one go, and the result is the same as building it here.
func _finish_prebuilt_walls() -> void:
	set_process(false)
	_apply_wall_visuals(false)
	for nub in _nubs:
		nub.visible = false
	_rebuild_debug_edges()


func _build_walls() -> void:
	if _art == null:
		_art = load("res://scripts/events/coral_reef_art.gd").new()
	_art.build(self, _course)
	_apply_wall_visuals(false)
	for nub in _nubs:
		nub.visible = false
	_rebuild_debug_edges()


func _place_coins(coins: PackedVector2Array) -> void:
	var tex = null
	if Engine.has_singleton("Sprites") or get_node_or_null("/root/Sprites") != null:
		var sprites = get_node_or_null("/root/Sprites")
		if sprites and sprites.has_method("tex"):
			tex = sprites.tex("coin")
	for i in _coins.size():
		var coin := _coins[i]
		coin.texture = tex if tex != null else _bubble_tex
		coin.visible = i < coins.size()
		if coin.visible:
			coin.position = Vector2(coins[i].x, coins[i].y)
			coin.scale = Vector2.ONE * 0.5


# Each ring fires once, on the first tick its center has reached the fish.
# The distance is the cave clock's, so a ghost crosses on the same tick, and
# the fish's height is never part of the trigger. A hitch that jumps past the
# ring still fires it once. The crossing burst uses the fish height only as
# the place the ripple starts.
func _note_rings(fish_y: float = -1.0) -> void:
	if fish_y >= 0.0:
		_cross_y = fish_y
	if not _ring_in_fired and _distance >= CoralCourse.entrance_ring_x():
		_ring_in_fired = true
		_ring_hint_until = _time + RING_HINT_SEC
		_hint.text = HINT_TEXT
		if _rings:
			_rings.cross(true, _cross_y, _time)
	if _ring_out_fired or _exit_missed or _rings == null:
		return
	var half_w: float = _rings.exit_half_w()
	var ring_x: float = CoralCourse.exit_ring_x()
	var overlapping := _distance >= ring_x - half_w and _distance <= ring_x + half_w
	if overlapping and _rings.exit_contains(_cross_y):
		_ring_out_fired = true
		_exit_blend_at = _time
		_ring_hint_until = _time + RING_HINT_SEC
		_hint.text = EXIT_HINT
		_rings.cross(false, _cross_y, _time)
		_play_exit_jump()
	elif _distance > ring_x + half_w:
		# The ring passed without the fish swimming through it. Give the
		# normal controls back on the same short blend.
		_exit_missed = true
		_exit_blend_at = _time
		_ring_hint_until = _time + RING_HINT_SEC
		_hint.text = EXIT_HINT


func rings_fired() -> Vector2i:
	return Vector2i(1 if _ring_in_fired else 0, 1 if _ring_out_fired else 0)


func exit_jump_returned() -> bool:
	return _ring_out_fired or _exit_missed


func _play_exit_jump() -> void:
	if _exit_jump_played:
		return
	_exit_jump_played = true
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("play_exit_jump"):
		sfx.call("play_exit_jump")


func _scroll_visual() -> void:
	position = Vector2(RR.PLAYER_X - _distance, 0.0)
	if _rings:
		_rings.sync(_time, _distance)
	_update_hold_prompt()
	if _debug_upper:
		_debug_upper.visible = debug_draw and _phase != "off"
		_debug_lower.visible = debug_draw and _phase != "off"
	var samples: Array = _course.get("samples", [])
	if samples.is_empty():
		return
	for nub in _nubs:
		nub.visible = false


func _puff(at: Vector2, thrusting: bool, _delta: float) -> void:
	if not thrusting:
		for bubble in _bubbles:
			bubble.visible = false
		return
	for i in _bubbles.size():
		var bubble := _bubbles[i]
		bubble.visible = true
		var bob := sin(_distance * 0.08 + float(i)) * 8.0
		bubble.position = Vector2(at.x - position.x - 18.0 - float(i) * 7.0, at.y + 16.0 + bob)
		bubble.modulate.a = 0.35


func _show_walls(show: bool) -> void:
	_apply_wall_visuals(show)
	for nub in _nubs:
		nub.visible = false
	if _debug_upper:
		_debug_upper.visible = show and debug_draw
		_debug_lower.visible = show and debug_draw


func _apply_wall_visuals(show: bool) -> void:
	var use_art: bool = _art != null and _art.has_art()
	if use_art:
		if _upper:
			_upper.visible = false
		if _lower:
			_lower.visible = false
		_art.set_shown(self, show)
		return
	if _art:
		_art.set_shown(self, false)
	_fill_fallback_walls()
	if _upper:
		_upper.visible = show
	if _lower:
		_lower.visible = show


func _fill_fallback_walls() -> void:
	if _upper == null or _lower == null:
		return
	var samples: Array = _course.get("samples", [])
	if samples.is_empty():
		_upper.polygon = PackedVector2Array()
		_lower.polygon = PackedVector2Array()
		return
	var mouth := float(_course.get("mouth", CoralCourse.approach()))
	var end := mouth + float(_course.get("length", 0.0))
	var top := CoralReefArt.FILL_TOP
	var bottom := CoralReefArt.FILL_BOTTOM
	var upper_edge := PackedVector2Array()
	var lower_edge := PackedVector2Array()
	var x := mouth
	while x <= end + 0.01:
		var sample := CoralCourse.sample_at(_course, x)
		upper_edge.append(Vector2(x, sample.x - sample.y))
		lower_edge.append(Vector2(x, sample.x + sample.y))
		if x >= end:
			break
		x = minf(x + CoralCourse.SAMPLE_STEP, end)
	var upper_poly := PackedVector2Array()
	var lower_poly := PackedVector2Array()
	upper_poly.append(Vector2(mouth, top))
	lower_poly.append(Vector2(mouth, bottom))
	for point in upper_edge:
		upper_poly.append(point)
	for point in lower_edge:
		lower_poly.append(point)
	upper_poly.append(Vector2(end, top))
	lower_poly.append(Vector2(end, bottom))
	_upper.polygon = upper_poly
	_lower.polygon = lower_poly


func _rebuild_debug_edges() -> void:
	if _debug_upper == null:
		return
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	var mouth := float(_course.get("mouth", CoralCourse.approach()))
	var end := mouth + float(_course.get("length", 0.0))
	var x := mouth
	while x <= end:
		var sample := CoralCourse.sample_at(_course, x)
		upper.append(Vector2(x, sample.x - sample.y))
		lower.append(Vector2(x, sample.x + sample.y))
		x += CoralCourse.SAMPLE_STEP
	_debug_upper.points = upper
	_debug_lower.points = lower


func _show_banner(title: String, hint: String) -> void:
	if _banner == null:
		return
	_banner.visible = title != ""
	_title.text = title
	_hint.text = hint
	_title.modulate.a = 1.0
	_hint.modulate.a = 1.0


# The title fades before the tunnel proper. The instruction is separate: it
# appears only when a ring is passed, stays briefly, and fades. Time only.
func _fade_banner() -> void:
	if _banner == null:
		return
	var gone := CoralCourse.APPROACH_SEC - HINT_GONE_BEFORE
	var title_a := 1.0
	if _phase == "intro":
		title_a = 1.0 - smoothstep(gone - HINT_FADE_OUT, gone, _time)
	elif _phase != "exit":
		title_a = 0.0
	_title.modulate.a = title_a
	var hint_a := 0.0
	if _ring_hint_until > 0.0 and _time < _ring_hint_until:
		var left := _ring_hint_until - _time
		var age := RING_HINT_SEC - left
		hint_a = smoothstep(0.0, HINT_FADE_IN, age) * smoothstep(0.0, HINT_FADE_OUT, left)
	_hint.modulate.a = hint_a
	_banner.visible = title_a > 0.0 or hint_a > 0.0


func _label(y: float) -> Label:
	var label := Label.new()
	label.position = Vector2(0, y)
	label.size = Vector2(RR.VIEW_W, 36)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	label.add_theme_font_size_override("font_size", 22)
	return label


func _hold_prompt_label() -> Label:
	var label := Label.new()
	label.text = HOLD_PROMPT
	label.size = Vector2(420, 52)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 6
	label.visible = false
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 0.7
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", 36)
	label.add_theme_color_override("font_color", Color(0.82, 0.98, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.08, 0.14, 0.95))
	label.add_theme_constant_override("outline_size", 8)
	label.pivot_offset = label.size * 0.5
	return label


# Screen-space prompt. It slides in from the right, holds in the center, and
# slides off the left so it is gone when the fish enters the tunnel. The cave
# clock drives it. The ring and the scrolling field do not.
func _update_hold_prompt() -> void:
	if _hold_prompt == null:
		return
	if _phase == "off" or _phase == "exit" or _time >= CoralCourse.APPROACH_SEC:
		_hold_prompt.visible = false
		return
	var center_x := (RR.VIEW_W - _hold_prompt.size.x) * 0.5
	var exit_start := CoralCourse.APPROACH_SEC - HOLD_SLIDE_SEC
	var x := center_x
	if _time < HOLD_SLIDE_SEC:
		var enter := smoothstep(0.0, 1.0, clampf(_time / HOLD_SLIDE_SEC, 0.0, 1.0))
		x = lerpf(RR.VIEW_W, center_x, enter)
	elif _time >= exit_start:
		var leave := smoothstep(0.0, 1.0, clampf((_time - exit_start) / HOLD_SLIDE_SEC, 0.0, 1.0))
		x = lerpf(center_x, -_hold_prompt.size.x, leave)
	_hold_prompt.visible = true
	_hold_prompt.modulate.a = 1.0
	_hold_prompt.scale = Vector2.ONE
	_hold_prompt.position = Vector2(x, (RR.screen_bottom() - _hold_prompt.size.y) * 0.5)


func entrance_prompt() -> Label:
	return _hold_prompt


func _hint_label(y: float) -> Label:
	var label := _label(y)
	label.size = Vector2(RR.VIEW_W, 52)
	label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.1, 0.16, 0.85))
	label.add_theme_constant_override("outline_size", 5)
	label.modulate.a = 0.0
	return label


func _dot() -> Texture2D:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in 8:
		for x in 8:
			var d := Vector2(x - 3.5, y - 3.5).length()
			if d <= 3.2:
				image.set_pixel(x, y, Color(0.8, 0.95, 1.0, 0.55 * (1.0 - d / 3.2)))
	return ImageTexture.create_from_image(image)


func _silence_cave_audio() -> void:
	_thrust_on = false
	var sfx := get_node_or_null("/root/Sfx")
	if sfx == null:
		return
	if sfx.has_method("set_coral_thrust"):
		sfx.call("set_coral_thrust", false)
	if sfx.has_method("set_coral_ambience"):
		sfx.call("set_coral_ambience", false)
