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
# Full bubbles traced from the source sheet, including the soft rim.
const BUBBLE_IDS: PackedStringArray = [
	"bubble_full_0", "bubble_full_1", "bubble_full_2", "bubble_full_3",
]

var _bubbles: Array[Sprite2D] = []
var _bubble_art: Array[Texture2D] = []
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
var _backdrops: Array[Sprite2D] = []
var _backdrop_ids: PackedInt32Array = PackedInt32Array()
var _backdrop_tex: Array[Texture2D] = []
var _bg_scroll := 0.0
var _bg_scale := 1.0
var _bg_tile_w := 720.0
var _bg_origin_y := 0.0
var _follow_scroll := 0.0
var _tiles_consumed := 0
var _visual_rng := RandomNumberGenerator.new()
var _shark: Sprite2D
var _shark_active := false
var _shark_wait := 0.0
var _shark_speed := 0.0
var _shark_bob := 0.0
var _shark_y := 0.0
var _shark_rng := RandomNumberGenerator.new()
var _ambient_sharks := true
var _school_rng := RandomNumberGenerator.new()
var _school_wait := 0.0
var _schools: Array[Dictionary] = []
var _school_fish: Array[Sprite2D] = []
var _depth_blend := 0.0
var _dive_fall := 0.0

const BACKDROP_IDS: PackedStringArray = [
	"bg_01", "bg_02", "bg_03", "bg_04", "bg_05", "bg_06",
	"bg_07", "bg_08", "bg_09", "bg_10", "bg_11", "bg_12",
]
const BACKDROP_SPEED := 0.25
const BACKDROP_POOL := 4
const SCHOOL_POOL := 2
const SCHOOL_FISH_MAX := 7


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
	_visual_rng.randomize()
	_load_backdrops()
	for i in BACKDROP_POOL:
		var spr := Sprite2D.new()
		spr.centered = false
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		spr.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
		spr.z_index = 0
		spr.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_bg_layer.add_child(spr)
		_backdrops.append(spr)
		_backdrop_ids.append(-1)
	_bg = _backdrops[0]
	_seed_backdrop_strip()
	_build_shark()
	_build_schools()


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
	_layout_backdrops(bottom)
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
	var tint := Color(1, 1, 1).lerp(Color(0.42, 0.6, 0.86), _depth_blend)
	for spr in _backdrops:
		spr.modulate = tint
	_tint_schools()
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
	if _shark and (_depth_blend > 0.2 or not _ambient_sharks):
		_shark.visible = false
	if _depth_blend > 0.2:
		_hide_schools()


func set_dive_fall(speed: float) -> void:
	_dive_fall = maxf(speed, 0.0)


func follow(scroll: float) -> void:
	var step := scroll - _follow_scroll
	if step < -1.0:
		_bg_scroll = 0.0
		_tiles_consumed = 0
	elif step > 0.0:
		_bg_scroll += step * BACKDROP_SPEED
	_follow_scroll = scroll
	_scroll = scroll
	_place_backdrops()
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
	_tick_schools(delta)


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
	_bubble_rng.randomize()
	for id in BUBBLE_IDS:
		var art := Sprites.tex(id)
		if art == null:
			art = load("res://assets/sprites/%s.png" % id) as Texture2D
		if art:
			_bubble_art.append(art)
	if _bubble_art.is_empty():
		return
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
	var region_h := maxf(float(art.get_height()), 1.0)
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


func set_ambient_sharks(enabled: bool) -> void:
	_ambient_sharks = enabled
	if not enabled and _shark:
		_shark.visible = false
		_shark_active = false
		_shark_wait = _shark_rng.randf_range(8.0, 16.0)


func backdrop_tile_width() -> float:
	return _bg_tile_w


func backdrop_scale() -> float:
	return _bg_scale


func backdrop_scroll() -> float:
	return _bg_scroll


func backdrop_indices() -> PackedInt32Array:
	return _backdrop_ids.duplicate()


func backdrop_sprites() -> Array[Sprite2D]:
	return _backdrops


func school_count() -> int:
	var live := 0
	for school in _schools:
		if bool(school.get("live", false)):
			live += 1
	return live


func school_sprites() -> Array[Sprite2D]:
	return _school_fish


func ambient_shark() -> Sprite2D:
	return _shark


func ambient_sharks_enabled() -> bool:
	return _ambient_sharks


func force_school_spawn() -> void:
	_school_wait = 0.0
	_spawn_school()


func _load_backdrops() -> void:
	_backdrop_tex.clear()
	var sprites := get_node_or_null("/root/Sprites")
	for id in BACKDROP_IDS:
		var tex: Texture2D = null
		if sprites and sprites.has_method("tex"):
			tex = sprites.tex(id)
		if tex == null:
			tex = load("res://assets/sprites/%s.png" % id) as Texture2D
		_backdrop_tex.append(tex)


func _seed_backdrop_strip() -> void:
	var first := _visual_rng.randi_range(0, BACKDROP_IDS.size() - 1)
	_backdrop_ids[0] = first
	for i in range(1, BACKDROP_POOL):
		_backdrop_ids[i] = _next_backdrop_index(_backdrop_ids[i - 1])
	_apply_backdrop_textures()


func _next_backdrop_index(previous: int) -> int:
	if BACKDROP_IDS.size() <= 1:
		return 0
	var pick := _visual_rng.randi_range(0, BACKDROP_IDS.size() - 2)
	if pick >= previous:
		pick += 1
	return pick


func _apply_backdrop_textures() -> void:
	for i in _backdrops.size():
		var index := _backdrop_ids[i]
		if index >= 0 and index < _backdrop_tex.size():
			_backdrops[i].texture = _backdrop_tex[index]
			_backdrops[i].visible = _backdrops[i].texture != null
		else:
			_backdrops[i].visible = false


func _layout_backdrops(bottom: float) -> void:
	var tex: Texture2D = null
	for candidate in _backdrop_tex:
		if candidate:
			tex = candidate
			break
	if tex == null:
		return
	var sink := RR.BG_SINK
	_bg_scale = maxf(RR.VIEW_W / float(tex.get_width()), (bottom + sink) / float(tex.get_height()))
	_bg_tile_w = float(tex.get_width()) * _bg_scale
	var drawn_h := float(tex.get_height()) * _bg_scale
	_bg_origin_y = bottom + sink - drawn_h
	for spr in _backdrops:
		spr.scale = Vector2(_bg_scale, _bg_scale)
	if _bg_tile_w > 1.0:
		_tiles_consumed = int(floor(_bg_scroll / _bg_tile_w))
	_place_backdrops()


func _place_backdrops() -> void:
	if _backdrops.is_empty() or _bg_tile_w <= 1.0:
		return
	var consumed := int(floor(_bg_scroll / _bg_tile_w))
	while _tiles_consumed < consumed:
		_recycle_backdrop()
		_tiles_consumed += 1
	var origin := -fposmod(_bg_scroll, _bg_tile_w)
	for i in _backdrops.size():
		var spr := _backdrops[i]
		spr.position = Vector2(origin + float(i) * _bg_tile_w, _bg_origin_y)
		spr.scale = Vector2(_bg_scale, _bg_scale)


func _recycle_backdrop() -> void:
	if _backdrops.size() < 2:
		return
	var left: Sprite2D = _backdrops.pop_front()
	_backdrops.append(left)
	var previous := _backdrop_ids[_backdrop_ids.size() - 1]
	_backdrop_ids.remove_at(0)
	var next := _next_backdrop_index(previous)
	_backdrop_ids.append(next)
	if next >= 0 and next < _backdrop_tex.size():
		left.texture = _backdrop_tex[next]
	_bg = _backdrops[0]


func _tick_shark(delta: float) -> void:
	if _shark == null:
		return
	if _depth_blend > 0.2 or not _ambient_sharks:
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
	_shark_speed = _shark_rng.randf_range(22.0, 48.0)
	if not going_right:
		_shark_speed = -_shark_speed
	_shark_y = _shark_rng.randf_range(RR.PLAY_TOP + 80.0, RR.screen_bottom() - 150.0)
	_shark_bob = _shark_rng.randf() * TAU
	if going_right:
		_shark.position = Vector2(-half - 16.0, _shark_y)
	else:
		_shark.position = Vector2(RR.VIEW_W + half + 16.0, _shark_y)
	_shark.visible = true
	_shark_active = true


func _build_schools() -> void:
	_school_rng.randomize()
	_school_wait = _school_rng.randf_range(5.0, 11.0)
	var sprites := get_node_or_null("/root/Sprites")
	if sprites and sprites.has_method("tex"):
		for skin in RR.FISH_IDS:
			sprites.tex(skin)
	for s in SCHOOL_POOL:
		var members: Array[int] = []
		for i in SCHOOL_FISH_MAX:
			var spr := Sprite2D.new()
			spr.centered = true
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			spr.z_index = 2
			spr.visible = false
			spr.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			_bg_layer.add_child(spr)
			_school_fish.append(spr)
			members.append(_school_fish.size() - 1)
		_schools.append({
			"live": false,
			"members": members,
			"count": 0,
			"dir": 1.0,
			"speed": 28.0,
			"base_y": 400.0,
			"phase": 0.0,
			"bob": 0.0,
		})


func _tick_schools(delta: float) -> void:
	if _depth_blend > 0.2:
		_hide_schools()
		return
	for school in _schools:
		if not bool(school.get("live", false)):
			continue
		_advance_school(school, delta)
	_school_wait -= delta
	if _school_wait <= 0.0:
		_spawn_school()
		_school_wait = _school_rng.randf_range(8.0, 18.0)


func _spawn_school() -> void:
	var slot := -1
	for i in _schools.size():
		if not bool(_schools[i].get("live", false)):
			slot = i
			break
	if slot < 0:
		return
	var count := _school_rng.randi_range(3, 7)
	var going_right := _school_rng.randf() > 0.45
	var dir := 1.0 if going_right else -1.0
	var speed := _school_rng.randf_range(18.0, 42.0)
	var depth := _school_rng.randf_range(0.2, 0.4)
	var base_y := _school_rng.randf_range(RR.PLAY_TOP + 70.0, RR.screen_bottom() - 180.0)
	var skin := RR.FISH_IDS[_school_rng.randi_range(0, RR.FISH_IDS.size() - 1)]
	var formation := _school_rng.randi_range(0, 2)
	var sprites := get_node_or_null("/root/Sprites")
	var tex: Texture2D = null
	if sprites and sprites.has_method("tex"):
		tex = sprites.tex(skin)
	if tex == null:
		tex = load("res://assets/sprites/%s.png" % skin) as Texture2D
	if tex == null:
		return
	var player_scale := _player_draw_scale(skin, tex)
	var draw_scale := player_scale * depth
	var half_w := float(tex.get_width()) * draw_scale * 0.5
	var spacing := _school_rng.randf_range(16.0, 28.0)
	var school: Dictionary = _schools[slot]
	var members: Array = school["members"]
	var span := spacing * float(count - 1)
	var lead_x := -half_w - span - 12.0 if going_right else RR.VIEW_W + half_w + span + 12.0
	for i in count:
		var spr: Sprite2D = _school_fish[int(members[i])]
		spr.texture = tex
		spr.scale = Vector2(draw_scale, draw_scale)
		spr.flip_h = not going_right
		var alpha := _school_rng.randf_range(0.28, 0.46)
		spr.modulate = Color(0.42, 0.62, 0.86, alpha)
		var along := -dir * spacing * float(i)
		var lift := 0.0
		if formation == 1:
			lift = absf(float(i) - float(count - 1) * 0.5) * _school_rng.randf_range(5.0, 9.0)
		elif formation == 2:
			lift = sin(float(i) * 0.9) * _school_rng.randf_range(8.0, 16.0)
		else:
			lift = sin(float(i) * 1.3) * _school_rng.randf_range(3.0, 8.0)
		lift += _school_rng.randf_range(-3.0, 3.0)
		spr.position = Vector2(lead_x + along + _school_rng.randf_range(-3.0, 3.0), base_y + lift)
		spr.visible = true
		spr.set_meta("bob", _school_rng.randf() * TAU)
		spr.set_meta("lift", lift)
		spr.set_meta("along", along)
		spr.set_meta("pace", _school_rng.randf_range(0.92, 1.08))
		spr.set_meta("alpha", alpha)
	for i in range(count, SCHOOL_FISH_MAX):
		var spare: Sprite2D = _school_fish[int(members[i])]
		spare.visible = false
	school["live"] = true
	school["count"] = count
	school["dir"] = dir
	school["speed"] = speed
	school["base_y"] = base_y
	school["phase"] = 0.0
	school["half"] = half_w
	_schools[slot] = school


func _advance_school(school: Dictionary, delta: float) -> void:
	var members: Array = school["members"]
	var count := int(school["count"])
	var dir := float(school["dir"])
	var speed := float(school["speed"])
	var phase := float(school["phase"]) + delta
	school["phase"] = phase
	var half := float(school.get("half", 12.0))
	var gone := true
	for i in count:
		var spr: Sprite2D = _school_fish[int(members[i])]
		var bob := float(spr.get_meta("bob", 0.0)) + delta * 2.1
		spr.set_meta("bob", bob)
		var pace := float(spr.get_meta("pace", 1.0))
		spr.position.x += dir * speed * pace * delta
		var lift := float(spr.get_meta("lift", 0.0))
		spr.position.y = float(school["base_y"]) + lift + sin(bob) * 3.5 + sin(bob * 0.55 + float(i)) * 1.6
		if dir > 0.0:
			if spr.position.x - half < RR.VIEW_W + 8.0:
				gone = false
		elif spr.position.x + half > -8.0:
			gone = false
	if gone:
		for i in count:
			var spr: Sprite2D = _school_fish[int(members[i])]
			spr.visible = false
		school["live"] = false
		school["count"] = 0


func _hide_schools() -> void:
	for school in _schools:
		var members: Array = school["members"]
		for index in members:
			_school_fish[int(index)].visible = false
		school["live"] = false
		school["count"] = 0


func _tint_schools() -> void:
	var fade := 1.0 - _depth_blend
	var tint := Color(1, 1, 1).lerp(Color(0.42, 0.6, 0.86), _depth_blend)
	for spr in _school_fish:
		if not spr.visible:
			continue
		var alpha := float(spr.get_meta("alpha", 0.36))
		spr.modulate = Color(0.42 * tint.r, 0.62 * tint.g, 0.86 * tint.b, alpha * fade)


func _player_draw_scale(skin: String, tex: Texture2D) -> float:
	var tex_size := tex.get_size()
	var fit := 104.0 / maxf(tex_size.y, 1.0)
	if RR.FISH_IDS.find(skin) < RR.FREE_FISH:
		fit = 116.0 / maxf(tex_size.x, 1.0)
	return RR.FISH_SCALE * fit * 1.16
