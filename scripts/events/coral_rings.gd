extends Node2D

# Entrance and exit water rings for Coral Caverns. The artwork is the cropped
# movement transition, scaled from the top of the phone to the bottom. The
# center stays transparent. Idle motion is a few pooled sprites stepped from
# the cave clock. Crossing collects the ring: it brightens, breaks into drops,
# and is gone before it can scroll past the fish.

const ART := "res://assets/coral_caverns/movement_transition.png"
const BUBBLES := 8
const HIGHLIGHTS := 4
const DROPS := 32
const MIST := 12
const FX_LIFE := 0.42
const BRIGHT_SEC := 0.07
const RING_GONE := 0.22
const AQUA := Color(1.15, 1.55, 1.7, 1.0)
# The exit ring matches the smaller entrance: 40% of the old full-screen ring.
const EXIT_SCALE := 0.4
const EXIT_CENTER := 0.25

var _tex: Texture2D
var _drop_tex: Texture2D
var _ripple_tex: Texture2D
var _in_art: Sprite2D
var _out_art: Sprite2D
var _in_bubbles: Array[Sprite2D] = []
var _out_bubbles: Array[Sprite2D] = []
var _in_glints: Array[Sprite2D] = []
var _out_glints: Array[Sprite2D] = []
var _drops: Array[Sprite2D] = []
var _mist: Array[Sprite2D] = []
var _ripple: Sprite2D
var _height := -1.0
var _shown := false
var _fx_in_at := -1.0
var _fx_out_at := -1.0
var _fx_y := 0.0
var _fx_x := 0.0
var _fx_which := 0
var _in_spent := false
var _out_spent := false
var _in_hold_x := 0.0
var _out_hold_x := 0.0
var _now := 0.0


func setup(_bubble_tex: Texture2D) -> void:
	if _in_art != null:
		return
	_tex = load(ART)
	_drop_tex = _make_drop()
	_ripple_tex = _make_ripple()
	z_index = 2
	_in_art = _art_sprite(Color.WHITE)
	_out_art = _art_sprite(Color(0.62, 1.0, 0.9, 1.0))
	add_child(_in_art)
	add_child(_out_art)
	for i in BUBBLES:
		_in_bubbles.append(_sprite(_drop_tex, 1))
		_out_bubbles.append(_sprite(_drop_tex, 1))
	for i in HIGHLIGHTS:
		_in_glints.append(_sprite(_drop_tex, 2))
		_out_glints.append(_sprite(_drop_tex, 2))
	for i in DROPS:
		_drops.append(_sprite(_drop_tex, 3))
	for i in MIST:
		_mist.append(_sprite(_drop_tex, 3))
	_ripple = _sprite(_ripple_tex, 3)
	visible = false
	_fit(RR.screen_bottom())
	_warm()


func show_rings() -> void:
	_shown = true
	visible = true
	_fx_in_at = -1.0
	_fx_out_at = -1.0
	_fx_which = 0
	_in_spent = false
	_out_spent = false
	_hide_fx()
	_fit(RR.screen_bottom())


func hide_rings() -> void:
	_shown = false
	visible = false
	_in_spent = false
	_out_spent = false
	_fx_which = 0
	_hide_fx()
	if _in_art:
		_in_art.visible = false
	if _out_art:
		_out_art.visible = false
	for bubble in _in_bubbles:
		bubble.visible = false
	for bubble in _out_bubbles:
		bubble.visible = false


# Start the crossing once. y is the fish height, so the ripple leaves from
# the place the fish actually passed through.
func cross(entrance: bool, y: float, cave_time: float) -> void:
	if entrance:
		if _fx_in_at >= 0.0 or _in_spent:
			return
		_fx_in_at = cave_time
		_fx_which = 1
		_in_spent = true
		_in_hold_x = _screen_x(_entrance_x(cave_time))
	else:
		if _fx_out_at >= 0.0 or _out_spent:
			return
		_fx_out_at = cave_time
		_fx_which = 2
		_out_spent = true
		_out_hold_x = _screen_x(CoralCourse.exit_ring_x())
	_fx_y = y
	_fx_x = RR.PLAYER_X
	_now = cave_time


func crossing_y() -> float:
	return _fx_y


func effect_started(entrance: bool) -> bool:
	return _fx_in_at >= 0.0 if entrance else _fx_out_at >= 0.0


func ring_top() -> float:
	return 0.0


func ring_bottom() -> float:
	return _height


func exit_half_w() -> float:
	return _half_w() * EXIT_SCALE


func exit_center_y() -> float:
	return _height * EXIT_CENTER


func exit_contains(y: float) -> bool:
	var open := _height * EXIT_SCALE * 0.36
	return y >= exit_center_y() - open and y <= exit_center_y() + open


func entrance_center_x(cave_time: float) -> float:
	return _entrance_x(cave_time)


func entrance_right(cave_time: float) -> float:
	return _entrance_x(cave_time) + _half_w()


func entrance_half_w() -> float:
	return _half_w()


func entrance_top() -> float:
	return _in_art.position.y - _height * 0.5


func entrance_bottom() -> float:
	return _in_art.position.y + _height * 0.5


func center_is_open() -> bool:
	if _tex == null:
		return false
	var image := _tex.get_image()
	if image == null:
		return false
	var pixel := image.get_pixel(image.get_width() / 2, image.get_height() / 2)
	return pixel.a < 0.05


func sync(cave_time: float, _distance: float) -> void:
	if not _shown:
		return
	_now = cave_time
	var height := RR.screen_bottom()
	if absf(height - _height) > 0.5:
		_fit(height)
	var entrance := _held_x(_in_spent, _in_hold_x, _entrance_x(cave_time))
	var exit_x := _held_x(_out_spent, _out_hold_x, CoralCourse.exit_ring_x())
	_place_art(_in_art, entrance, _height * 0.5, 1.0, cave_time, _fx_in_at, _in_spent, Color.WHITE)
	_place_art(_out_art, exit_x, exit_center_y(), EXIT_SCALE, cave_time, _fx_out_at, _out_spent, Color(0.62, 1.0, 0.9, 1.0))
	_spin(_in_bubbles, entrance, _height * 0.5, _height, 1.0, cave_time, 1.0, not _in_spent)
	_spin(_out_bubbles, exit_x, exit_center_y(), _height * EXIT_SCALE, -1.0, cave_time, -1.0, not _out_spent)
	_glint(_in_glints, entrance, _height * 0.5, _height, 1.0, cave_time, 1.0, not _in_spent)
	_glint(_out_glints, exit_x, exit_center_y(), _height * EXIT_SCALE, -1.0, cave_time, -1.0, not _out_spent)
	_draw_fx(cave_time)


func ring_gone(entrance: bool) -> bool:
	var spent := _in_spent if entrance else _out_spent
	var art := _in_art if entrance else _out_art
	return spent and art != null and not art.visible


func _entrance_x(cave_time: float) -> float:
	var meet := CoralCourse.entrance_ring_x()
	var arrive := CoralCourse.blend_in_start()
	if cave_time >= arrive or arrive <= 0.0:
		return meet
	var off := RR.VIEW_W + _half_w() - RR.PLAYER_X
	var u := clampf(cave_time / arrive, 0.0, 1.0)
	return lerpf(off, meet, u)


func _half_w() -> float:
	if _tex == null or _height <= 0.0:
		return CoralCourse.RING_HALF_W
	return _tex.get_width() * (_height / float(_tex.get_height())) * 0.5


func _fit(height: float) -> void:
	_height = height
	if _tex == null:
		return
	var scale := height / float(_tex.get_height())
	_in_art.scale = Vector2(scale, scale)
	_out_art.scale = Vector2(scale * EXIT_SCALE, scale * EXIT_SCALE)


func _held_x(spent: bool, hold_screen: float, course_x: float) -> float:
	if not spent:
		return course_x
	return _local_x(hold_screen)


func _screen_x(local_x: float) -> float:
	var host := get_parent() as Node2D
	if host == null:
		return local_x
	return host.position.x + local_x


func _local_x(screen_x: float) -> float:
	var host := get_parent() as Node2D
	if host == null:
		return screen_x
	return screen_x - host.position.x


func _place_art(sprite: Sprite2D, cx: float, cy: float, size_scale: float, cave_time: float, fx_at: float, spent: bool, base: Color) -> void:
	sprite.position = Vector2(cx, cy)
	sprite.scale = Vector2.ONE * (_height / float(_tex.get_height())) * size_scale
	if not spent or fx_at < 0.0:
		sprite.visible = true
		sprite.modulate = base
		return
	var age := cave_time - fx_at
	if age < 0.0 or age >= RING_GONE:
		sprite.visible = false
		return
	sprite.visible = true
	var glow := 1.0 if age <= BRIGHT_SEC else 1.0 - (age - BRIGHT_SEC) / (RING_GONE - BRIGHT_SEC)
	sprite.modulate = base.lerp(AQUA, 0.85)
	sprite.modulate.a = clampf(glow, 0.0, 1.0)


func _spin(bubbles: Array[Sprite2D], cx: float, mid: float, ring_h: float, _side: float, cave_time: float, dir: float, shown: bool) -> void:
	var half_h := ring_h * 0.5 - 6.0 * (ring_h / maxf(_height, 1.0))
	var half_w := _half_w() * 0.92 * (ring_h / maxf(_height, 1.0))
	for i in bubbles.size():
		var bubble := bubbles[i]
		bubble.visible = shown
		if not shown:
			continue
		var a := dir * cave_time * 0.85 + TAU * float(i) / float(bubbles.size())
		bubble.position = Vector2(cx + cos(a) * half_w, mid + sin(a) * half_h)
		bubble.scale = Vector2(1.15, 1.15)
		bubble.modulate = Color(0.9, 0.98, 1.0, 0.55)


func _glint(glints: Array[Sprite2D], cx: float, mid: float, ring_h: float, _side: float, cave_time: float, dir: float, shown: bool) -> void:
	var half_h := ring_h * 0.42
	var half_w := _half_w() * (ring_h / maxf(_height, 1.0))
	for i in glints.size():
		var glint := glints[i]
		glint.visible = shown
		if not shown:
			continue
		var travel := fposmod(cave_time * 0.22 * dir + float(i) / float(glints.size()), 1.0)
		var y := mid - half_h + travel * half_h * 2.0
		var side := -1.0 if i % 2 == 0 else 1.0
		var edge := sin(cave_time * 1.6 + float(i)) * 2.0
		glint.position = Vector2(cx + side * (half_w * 0.78 + edge), y)
		glint.scale = Vector2(1.6, 0.7)
		glint.modulate = Color(0.85, 0.97, 1.0, 0.28)


func _draw_fx(cave_time: float) -> void:
	var start := _fx_in_at if _fx_which == 1 else _fx_out_at
	if _fx_which == 0 or start < 0.0:
		_hide_fx()
		return
	var age := cave_time - start
	if age < 0.0 or age > FX_LIFE:
		_hide_fx()
		return
	var u := clampf(age / FX_LIFE, 0.0, 1.0)
	var fish := Vector2(_local_x(_fx_x), _fx_y)
	var exit_fx := _fx_which == 2
	var ring_h := _height * (EXIT_SCALE if exit_fx else 1.0)
	var ring := Vector2(_local_x(_in_hold_x if _fx_which == 1 else _out_hold_x), exit_center_y() if exit_fx else _height * 0.5)
	_ripple.visible = true
	_ripple.position = fish
	var ripple_scale := 0.55 + u * 1.45
	_ripple.scale = Vector2(ripple_scale, ripple_scale)
	_ripple.modulate = Color(0.78, 0.98, 1.0, (1.0 - u) * 0.9)
	var half_w := _half_w() * 0.92 * (ring_h / maxf(_height, 1.0))
	var half_h := ring_h * 0.5 - 6.0 * (ring_h / maxf(_height, 1.0))
	for i in _drops.size():
		var drop := _drops[i]
		var ang := TAU * float(i) / float(_drops.size()) + 0.35
		var rim := ring + Vector2(cos(ang) * half_w, sin(ang) * half_h)
		var outward := Vector2(cos(ang), sin(ang))
		drop.visible = true
		drop.position = rim + outward * (4.0 + age * 70.0) + Vector2(0.0, -age * 34.0)
		drop.scale = Vector2.ONE * (3.4 - u * 1.1)
		drop.modulate = Color(0.86, 0.98, 1.0, (1.0 - u) * 0.95)
	for i in _mist.size():
		var bit := _mist[i]
		var ang := TAU * (float(i) + 0.5) / float(_mist.size())
		var rim := ring + Vector2(cos(ang) * half_w * 0.72, sin(ang) * half_h * 0.72)
		bit.visible = true
		bit.position = rim + Vector2(cos(ang) * age * 28.0, -age * 40.0)
		bit.scale = Vector2.ONE * (2.2 + u * 0.8)
		bit.modulate = Color(0.8, 0.96, 1.0, (1.0 - u) * 0.7)


func _hide_fx() -> void:
	if _ripple:
		_ripple.visible = false
	for drop in _drops:
		drop.visible = false
	for bit in _mist:
		bit.visible = false


func _warm() -> void:
	# Touch every pooled sprite once so the first crossing does not allocate.
	_ripple.visible = true
	_ripple.visible = false
	for drop in _drops:
		drop.texture = _drop_tex
	for bit in _mist:
		bit.texture = _drop_tex


func _art_sprite(tint: Color) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = _tex
	sprite.centered = true
	sprite.modulate = tint
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return sprite


func _sprite(tex: Texture2D, z: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.z_index = z
	sprite.visible = false
	sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(sprite)
	return sprite


func _make_drop() -> Texture2D:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in 16:
		for x in 16:
			var d := Vector2(x - 7.5, y - 7.5).length()
			if d <= 7.0:
				image.set_pixel(x, y, Color(0.86, 0.97, 1.0, 0.9 * (1.0 - d / 7.0)))
	return ImageTexture.create_from_image(image)


func _make_ripple() -> Texture2D:
	var image := Image.create(48, 48, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in 48:
		for x in 48:
			var d := Vector2(x - 23.5, y - 23.5).length()
			if d > 16.0 and d < 22.0:
				var edge := 1.0 - absf(d - 19.0) / 3.0
				image.set_pixel(x, y, Color(0.82, 0.97, 1.0, 0.8 * edge))
	return ImageTexture.create_from_image(image)
