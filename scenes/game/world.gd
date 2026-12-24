class_name ReefWorld
extends Node2D

var _scroll := 0.0
var _ground_a: Sprite2D
var _ground_b: Sprite2D
var _ceiling: Area2D
var _floor: Area2D
const BUBBLE_POOL := 15
const BUBBLE_FADE_IN := 0.4
const BUBBLE_FADE_OUT := 0.55
# Single bubbles cropped from the existing bubbles_small sheet.
const BUBBLE_REGIONS: Array[Rect2] = [
	Rect2(28, 1, 32, 33),
	Rect2(54, 38, 46, 44),
	Rect2(1, 53, 30, 40),
	Rect2(38, 93, 40, 40),
]

var _bubbles: Array[Sprite2D] = []
var _bubble_art: Array[AtlasTexture] = []
var _bubble_x := PackedFloat32Array()
var _bubble_y := PackedFloat32Array()
var _bubble_speed := PackedFloat32Array()
var _bubble_phase := PackedFloat32Array()
var _bubble_drift := PackedFloat32Array()
var _bubble_age := PackedFloat32Array()
var _bubble_life := PackedFloat32Array()
var _bubble_scale := PackedFloat32Array()
var _bubble_alpha := PackedFloat32Array()
var _bubble_on := PackedByteArray()
var _bubbles_live := false
var _bubble_rng := RandomNumberGenerator.new()
var _bubble_group_wait := 0.6
var _last_bubble_x := -999.0
var _last_scroll := 0.0
var _bg_layer: CanvasLayer
var _bg: Sprite2D
var _shark: Sprite2D
var _shark_active := false
var _shark_wait := 0.0
var _shark_speed := 0.0
var _shark_bob := 0.0
var _shark_y := 0.0
var _shark_rng := RandomNumberGenerator.new()
var _depth_blend := 0.0
var _dive_fall := 0.0


func _ready() -> void:
	z_index = -8
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_backdrop()
	_build_ceiling()
	_build_ground()
	_build_bubbles()
	apply_screen_layout()


func _build_backdrop() -> void:
	_bg_layer = CanvasLayer.new()
	_bg_layer.layer = -20
	add_child(_bg_layer)
	var tex := Sprites.tex("background")
	_bg = Sprite2D.new()
	_bg.texture = tex
	_bg.centered = true
	_bg.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_bg_layer.add_child(_bg)
	_build_shark()


func _build_ceiling() -> void:
	_ceiling = Area2D.new()
	_ceiling.position = Vector2(RR.VIEW_W * 0.5, RR.PLAY_TOP * 0.5 - 8.0)
	_ceiling.collision_layer = 1
	_ceiling.monitoring = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(RR.VIEW_W + 40, maxf(RR.PLAY_TOP - 16.0, 8.0))
	shape.shape = rect
	_ceiling.add_child(shape)
	add_child(_ceiling)


func _build_ground() -> void:
	var tex := Sprites.tex("ground")
	if tex == null:
		push_error("Missing ground texture")
		return
	var scale := 0.78
	_ground_a = _tile(tex, 0.0, scale, 12)
	_ground_b = _tile(tex, 0.0, scale, 12)
	_ground_b.position.x = tex.get_width() * scale
	_floor = Area2D.new()
	_floor.collision_layer = 1
	_floor.monitoring = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(RR.VIEW_W + 80, RR.FLOOR_THICK)
	shape.shape = rect
	_floor.add_child(shape)
	add_child(_floor)


func apply_screen_layout() -> void:
	var bottom := RR.screen_bottom()
	if _bg:
		var tex := _bg.texture
		if tex:
			var sink := RR.BG_SINK
			var scale := maxf(RR.VIEW_W / float(tex.get_width()), (bottom + sink) / float(tex.get_height()))
			_bg.scale = Vector2(scale, scale)
			var drawn_h := float(tex.get_height()) * scale
			_bg.position = Vector2(RR.VIEW_W * 0.5, bottom + sink - drawn_h * 0.5)
	if _ground_a and _ground_a.texture:
		var gy := bottom - _ground_a.texture.get_height() * _ground_a.scale.y + RR.GROUND_BLEED
		_ground_a.position.y = gy
		if _ground_b:
			_ground_b.position.y = gy
	if _floor:
		var floor_top := bottom + RR.FLOOR_DROP
		_floor.position = Vector2(RR.VIEW_W * 0.5, floor_top + RR.FLOOR_THICK * 0.5)


func _tile(tex: Texture2D, y: float, scale: float, z: int) -> Sprite2D:
	var spr := Sprite2D.new()
	spr.texture = tex
	spr.centered = false
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	spr.position = Vector2(0, y)
	spr.scale = Vector2.ONE * scale
	spr.z_index = z
	add_child(spr)
	return spr


func set_depth_blend(amount: float) -> void:
	_depth_blend = clampf(amount, 0.0, 1.0)
	if _bg:
		_bg.modulate = Color(1, 1, 1).lerp(Color(0.42, 0.6, 0.86), _depth_blend)
	var ground_alpha := 1.0 - _depth_blend
	if _ground_a:
		_ground_a.modulate.a = ground_alpha
	if _ground_b:
		_ground_b.modulate.a = ground_alpha
	var bounds := _depth_blend < 0.25
	# Death can call this from inside the fish's collision signal. Setting
	# monitorable directly is illegal there, so only queue a change.
	if _ceiling and _ceiling.monitorable != bounds:
		_ceiling.set_deferred("monitorable", bounds)
	if _floor and _floor.monitorable != bounds:
		_floor.set_deferred("monitorable", bounds)
	if _shark and _depth_blend > 0.2:
		_shark.visible = false


func set_dive_fall(speed: float) -> void:
	_dive_fall = maxf(speed, 0.0)


func follow(scroll: float) -> void:
	_scroll = scroll
	if _ground_a == null or _ground_a.texture == null:
		return
	var gw := _ground_a.texture.get_width() * _ground_a.scale.x
	var gx := fmod(-scroll, gw)
	if gx > 0.0:
		gx -= gw
	_ground_a.position.x = gx
	_ground_b.position.x = gx + gw


func tick_decor(delta: float) -> void:
	_last_scroll = _scroll
	var top := RR.PLAY_TOP - 28.0
	for i in _bubbles.size():
		if _bubble_on[i] == 0:
			continue
		_bubble_age[i] += delta
		_bubble_phase[i] += delta * 1.7
		_bubble_y[i] -= _bubble_speed[i] * delta
		_bubble_x[i] += _bubble_drift[i] * delta
		var fade := 1.0
		if _bubble_age[i] < BUBBLE_FADE_IN:
			fade = _bubble_age[i] / BUBBLE_FADE_IN
		var left := _bubble_life[i] - _bubble_age[i]
		if left < BUBBLE_FADE_OUT:
			fade = minf(fade, maxf(left, 0.0) / BUBBLE_FADE_OUT)
		if _bubble_y[i] < top + 70.0:
			fade = minf(fade, maxf(_bubble_y[i] - top, 0.0) / 70.0)
		var spr := _bubbles[i]
		spr.scale = Vector2.ONE * _bubble_scale[i]
		spr.modulate = Color(1, 1, 1, _bubble_alpha[i] * fade)
		var wobble := sin(_bubble_phase[i]) * 7.0
		spr.position = Vector2(_bubble_x[i] + wobble, _bubble_y[i])
		# A new bubble starts invisible. Only one past its fade-in can have faded
		# out, or a very short frame retires it the moment it appears.
		var faded_out: bool = fade <= 0.01 and _bubble_age[i] >= BUBBLE_FADE_IN
		if _bubble_age[i] >= _bubble_life[i] or _bubble_y[i] < top or faded_out:
			_retire_bubble(i)
	if _bubbles_live:
		_bubble_group_wait -= delta
		if _bubble_group_wait <= 0.0:
			_spawn_bubble_group()
			_bubble_group_wait = _bubble_rng.randf_range(0.5, 2.5)
	_tick_shark(delta)


func set_ambient_bubbles(on: bool) -> void:
	_bubbles_live = on
	if not on:
		clear_bubbles()
	else:
		_bubble_group_wait = _bubble_rng.randf_range(0.35, 0.9)


func clear_bubbles() -> void:
	for i in _bubbles.size():
		_retire_bubble(i)
	_bubble_group_wait = _bubble_rng.randf_range(0.4, 1.1)


func _build_bubbles() -> void:
	var tex := Sprites.tex("bubbles_small")
	if tex == null:
		return
	_bubble_rng.randomize()
	for region in BUBBLE_REGIONS:
		var art := AtlasTexture.new()
		art.atlas = tex
		art.region = region
		art.filter_clip = true
		_bubble_art.append(art)
	for i in BUBBLE_POOL:
		var spr := Sprite2D.new()
		spr.texture = _bubble_art[0]
		spr.centered = true
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		# World sits behind the course. Local z stays under pipes and the fish.
		spr.z_index = 2
		spr.z_as_relative = true
		spr.visible = false
		spr.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(spr)
		_bubbles.append(spr)
		_bubble_x.append(0.0)
		_bubble_y.append(0.0)
		_bubble_speed.append(0.0)
		_bubble_phase.append(0.0)
		_bubble_drift.append(0.0)
		_bubble_age.append(0.0)
		_bubble_life.append(0.0)
		_bubble_scale.append(0.4)
		_bubble_alpha.append(0.0)
		_bubble_on.append(0)
	_bubble_group_wait = _bubble_rng.randf_range(0.4, 1.0)


func _spawn_bubble_group() -> void:
	if _bubble_art.is_empty():
		return
	var count := _bubble_rng.randi_range(1, 3)
	var x := _bubble_rng.randf_range(42.0, RR.VIEW_W - 42.0)
	if absf(x - _last_bubble_x) < 64.0:
		x = fmod(x + _bubble_rng.randf_range(80.0, 170.0), RR.VIEW_W - 84.0) + 42.0
	_last_bubble_x = x
	var base_y := _bubble_rng.randf_range(RR.PLAY_TOP + 70.0, RR.screen_bottom() - 48.0)
	for _n in count:
		var slot := _free_bubble()
		if slot < 0:
			return
		_spawn_bubble(slot, x, base_y)


func _free_bubble() -> int:
	for i in _bubbles.size():
		if _bubble_on[i] == 0:
			return i
	return -1


func _spawn_bubble(i: int, group_x: float, group_y: float) -> void:
	var art := _bubble_art[_bubble_rng.randi_range(0, _bubble_art.size() - 1)]
	var draw_h := _bubble_rng.randf_range(14.0, 28.0)
	var region_h := maxf(art.region.size.y, 1.0)
	_bubble_x[i] = clampf(group_x + _bubble_rng.randf_range(-16.0, 16.0), 28.0, RR.VIEW_W - 28.0)
	_bubble_y[i] = clampf(group_y + _bubble_rng.randf_range(-18.0, 22.0), RR.PLAY_TOP + 36.0, RR.screen_bottom() - 24.0)
	_bubble_speed[i] = _bubble_rng.randf_range(28.0, 62.0)
	_bubble_phase[i] = _bubble_rng.randf() * TAU
	_bubble_drift[i] = _bubble_rng.randf_range(-10.0, 10.0)
	_bubble_age[i] = 0.0
	_bubble_life[i] = _bubble_rng.randf_range(2.0, 4.0)
	_bubble_scale[i] = draw_h / region_h
	_bubble_alpha[i] = _bubble_rng.randf_range(0.42, 0.78)
	_bubble_on[i] = 1
	var spr := _bubbles[i]
	spr.texture = art
	spr.visible = true
	spr.scale = Vector2.ONE * _bubble_scale[i]
	spr.modulate = Color(1, 1, 1, 0.0)
	spr.position = Vector2(_bubble_x[i], _bubble_y[i])


func _retire_bubble(i: int) -> void:
	_bubble_on[i] = 0
	if i < _bubbles.size():
		_bubbles[i].visible = false
		_bubbles[i].modulate.a = 0.0


func _build_shark() -> void:
	var tex := Sprites.tex("shark_far")
	if tex == null or _bg_layer == null:
		return
	_shark_rng.randomize()
	_shark = Sprite2D.new()
	_shark.texture = tex
	_shark.centered = true
	_shark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_shark.z_index = 1
	_shark.visible = false
	_shark.modulate = Color(0.58, 0.74, 0.9, 0.55)
	_bg_layer.add_child(_shark)
	_shark_wait = _shark_rng.randf_range(3.5, 9.0)


func _tick_shark(delta: float) -> void:
	if _shark == null:
		return
	if _depth_blend > 0.2:
		_shark.visible = false
		return
	if not _shark_active:
		_shark_wait -= delta
		if _shark_wait <= 0.0:
			_launch_shark()
		return
	_shark_bob += delta
	_shark.position.x += _shark_speed * delta
	_shark.position.y = _shark_y + sin(_shark_bob * 1.15) * 5.0
	var tex_w := 140.0
	if _shark.texture:
		tex_w = float(_shark.texture.get_width())
	var half: float = tex_w * absf(_shark.scale.x) * 0.5
	if _shark.position.x < -half - 20.0 or _shark.position.x > RR.VIEW_W + half + 20.0:
		_shark_active = false
		_shark.visible = false
		_shark_wait = _shark_rng.randf_range(11.0, 24.0)


func _launch_shark() -> void:
	if _shark == null or _shark.texture == null:
		_shark_wait = 12.0
		return
	var shark_scale: float = _shark_rng.randf_range(0.48, 0.72)
	var going_right := _shark_rng.randf() > 0.5
	var half: float = float(_shark.texture.get_width()) * shark_scale * 0.5
	_shark.scale = Vector2(shark_scale, shark_scale)
	_shark.flip_h = going_right
	_shark_speed = _shark_rng.randf_range(26.0, 42.0)
	if not going_right:
		_shark_speed = -_shark_speed
	_shark_y = _shark_rng.randf_range(RR.VIEW_H * 0.64, RR.VIEW_H * 0.78)
	_shark_bob = _shark_rng.randf() * TAU
	if going_right:
		_shark.position = Vector2(-half - 16.0, _shark_y)
	else:
		_shark.position = Vector2(RR.VIEW_W + half + 16.0, _shark_y)
	_shark.visible = true
	_shark_active = true
