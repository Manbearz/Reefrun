class_name DiveRings
extends Node2D

# Entrance and exit rings for Deep Dive. The art, bubbles, ripple, and
# crossing burst are the Coral Caverns rings. The entrance stays upright
# and swims in from the right. The exit is turned to match the dive.
# Crossing collects the ring instead of letting it keep scrolling.

const ART := "res://assets/coral_caverns/movement_transition.png"
const BUBBLES := 8
const DROPS := 32
const MIST := 12
const FX_LIFE := 0.42
const BRIGHT_SEC := 0.07
const RING_GONE := 0.22
const AQUA := Color(1.15, 1.55, 1.7, 1.0)

var _tex: Texture2D
var _drop_tex: Texture2D
var _ripple_tex: Texture2D
var _in_art: Sprite2D
var _out_art: Sprite2D
var _in_bubbles: Array[Sprite2D] = []
var _out_bubbles: Array[Sprite2D] = []
var _drops: Array[Sprite2D] = []
var _mist: Array[Sprite2D] = []
var _ripple: Sprite2D
var _shown_in := false
var _shown_out := false
var _in_spent := false
var _out_spent := false
var _clock := 0.0
var _fx_at := -1.0
var _fx_x := 0.0
var _fx_y := 0.0
var _fx_in := false
var _in_x := 0.0
var _out_y := 0.0
var _height := 960.0


func setup() -> void:
	if _in_art != null:
		return
	_tex = load(ART)
	_drop_tex = _make_drop()
	_ripple_tex = _make_ripple()
	z_index = 12
	_in_art = _art_sprite(Color.WHITE)
	_out_art = _art_sprite(Color(0.62, 1.0, 0.9, 1.0))
	add_child(_in_art)
	add_child(_out_art)
	for _i in BUBBLES:
		_in_bubbles.append(_sprite(_drop_tex))
		_out_bubbles.append(_sprite(_drop_tex))
	for _i in DROPS:
		_drops.append(_sprite(_drop_tex))
	for _i in MIST:
		_mist.append(_sprite(_drop_tex))
	_ripple = _sprite(_ripple_tex)
	visible = false


func show_entrance() -> void:
	setup()
	visible = true
	_shown_in = true
	_shown_out = false
	_in_spent = false
	_out_spent = false
	_clock = 0.0
	_fx_at = -1.0
	_height = RR.screen_bottom()
	_in_x = RR.VIEW_W + half_width()
	_hide_fx()
	_place()


func show_exit(y: float) -> void:
	if _out_spent:
		return
	setup()
	visible = true
	_shown_in = false
	_shown_out = true
	_out_y = y
	_place()


func follow_exit(y: float) -> void:
	if not _shown_out or _out_spent:
		return
	_out_y = y
	_place()


func hold_exit() -> void:
	if _out_spent:
		return
	_shown_in = false
	_shown_out = true
	visible = true
	_place()


func hide_rings() -> void:
	_shown_in = false
	_shown_out = false
	_in_spent = false
	_out_spent = false
	_fx_at = -1.0
	visible = false
	_hide_fx()
	if _in_art:
		_in_art.visible = false
	if _out_art:
		_out_art.visible = false
	for bubble in _in_bubbles:
		bubble.visible = false
	for bubble in _out_bubbles:
		bubble.visible = false


func advance(delta: float) -> void:
	_clock += maxf(delta, 0.0)
	if _shown_in and not _in_spent:
		_in_x -= RR.PIPE_SPEED * maxf(delta, 0.0)
	_place()
	_draw_fx()


func entrance_x() -> float:
	return _in_x


func exit_y() -> float:
	return _out_y


func half_width() -> float:
	if _tex == null or _height <= 0.0:
		return 72.0
	return _tex.get_width() * (_height / float(_tex.get_height())) * 0.5


func cross(entrance: bool, at: Vector2) -> void:
	if entrance:
		if _in_spent:
			return
		_in_spent = true
		_shown_in = true
		_fx_in = true
	else:
		if _out_spent:
			return
		_out_spent = true
		_shown_out = true
		_fx_in = false
	_fx_at = _clock
	_fx_x = at.x
	_fx_y = at.y
	_place()
	_draw_fx()


func ring_gone(entrance: bool) -> bool:
	var art := _in_art if entrance else _out_art
	var spent := _in_spent if entrance else _out_spent
	return spent and art != null and not art.visible


func dissolving() -> bool:
	return _fx_at >= 0.0 and _clock - _fx_at <= FX_LIFE


func _place() -> void:
	if _in_art == null or _tex == null:
		return
	var scale := _height / float(_tex.get_height())
	_paint_art(_in_art, _shown_in, _in_spent, Color.WHITE, Vector2(_in_x, _height * 0.5), 0.0, scale)
	_spin(_in_bubbles, Vector2(_in_x, _height * 0.5), false, _shown_in and not _in_spent)
	# The dive runs upward on screen, so the exit ring lies across that path.
	var out_scale := RR.VIEW_W / float(_tex.get_height())
	_paint_art(_out_art, _shown_out, _out_spent, Color(0.62, 1.0, 0.9, 1.0), Vector2(RR.VIEW_W * 0.5, _out_y), PI * 0.5, out_scale)
	_spin(_out_bubbles, Vector2(RR.VIEW_W * 0.5, _out_y), true, _shown_out and not _out_spent)


func _paint_art(sprite: Sprite2D, shown: bool, spent: bool, base: Color, at: Vector2, rot: float, scale: float) -> void:
	sprite.rotation = rot
	sprite.scale = Vector2(scale, scale)
	sprite.position = at
	if not shown:
		sprite.visible = false
		return
	if not spent:
		sprite.visible = true
		sprite.modulate = base
		return
	var age := _clock - _fx_at
	if _fx_at < 0.0 or age >= RING_GONE:
		sprite.visible = false
		return
	sprite.visible = true
	var glow := 1.0 if age <= BRIGHT_SEC else 1.0 - (age - BRIGHT_SEC) / (RING_GONE - BRIGHT_SEC)
	sprite.modulate = base.lerp(AQUA, 0.85)
	sprite.modulate.a = clampf(glow, 0.0, 1.0)


func _spin(bubbles: Array[Sprite2D], center: Vector2, sideways: bool, shown: bool) -> void:
	for i in bubbles.size():
		var bubble := bubbles[i]
		bubble.visible = shown
		if not shown:
			continue
		var a := _clock * 0.85 + TAU * float(i) / float(bubbles.size())
		if sideways:
			bubble.position = center + Vector2(cos(a) * (RR.VIEW_W * 0.42), sin(a) * 28.0)
		else:
			bubble.position = center + Vector2(cos(a) * half_width() * 0.92, sin(a) * (_height * 0.5 - 6.0))
		bubble.scale = Vector2(1.15, 1.15)
		bubble.modulate = Color(0.9, 0.98, 1.0, 0.55)


func _draw_fx() -> void:
	if _fx_at < 0.0:
		_hide_fx()
		return
	var age := _clock - _fx_at
	if age < 0.0 or age > FX_LIFE:
		_hide_fx()
		return
	var u := clampf(age / FX_LIFE, 0.0, 1.0)
	_ripple.visible = true
	_ripple.position = Vector2(_fx_x, _fx_y)
	_ripple.scale = Vector2.ONE * (0.55 + u * 1.45)
	_ripple.modulate = Color(0.78, 0.98, 1.0, (1.0 - u) * 0.9)
	var sideways := not _fx_in
	var center := Vector2(_in_x, _height * 0.5) if _fx_in else Vector2(RR.VIEW_W * 0.5, _out_y)
	var half_w := half_width() * 0.92 if _fx_in else RR.VIEW_W * 0.42
	var half_h := (_height * 0.5 - 6.0) if _fx_in else 46.0
	for i in _drops.size():
		var drop := _drops[i]
		var ang := TAU * float(i) / float(_drops.size()) + 0.35
		var rim := center + Vector2(cos(ang) * half_w, sin(ang) * half_h)
		var outward := Vector2(cos(ang), sin(ang))
		if sideways:
			outward = Vector2(cos(ang), sin(ang) * 0.45)
		drop.visible = true
		drop.position = rim + outward * (4.0 + age * 70.0) + Vector2(0.0, -age * 34.0)
		drop.scale = Vector2.ONE * (3.4 - u * 1.1)
		drop.modulate = Color(0.86, 0.98, 1.0, (1.0 - u) * 0.95)
	for i in _mist.size():
		var bit := _mist[i]
		var ang := TAU * (float(i) + 0.5) / float(_mist.size())
		var rim := center + Vector2(cos(ang) * half_w * 0.72, sin(ang) * half_h * 0.72)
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


func _art_sprite(tint: Color) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = _tex
	sprite.centered = true
	sprite.modulate = tint
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return sprite


func _sprite(tex: Texture2D) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.z_index = 1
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
