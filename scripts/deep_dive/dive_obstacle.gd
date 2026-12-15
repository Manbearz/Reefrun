class_name DiveObstacle
extends Node2D

const SPRITE_SLOTS := 12
const HIT_SLOTS := 2

var kind := ""
var gap_x := 0.0
var gap_w := 0.0
var travel := 0.0
var passed := false
var active := false
# Lanes this obstacle can kill, and the vertical window of the solid body.
# The opening from the course is never included. Physics shapes stay off so
# a wide sprite cannot reach a neighboring lane.
var occupied := PackedInt32Array()
var band_center := 0.0
var band_half := 0.0
var crown_y := 0.0
var crown_ready := false
var lethal := false

var _sprites: Array[Sprite2D] = []
var _hits: Array[Area2D] = []
var _shapes: Array[CollisionShape2D] = []
var _rects: Array[RectangleShape2D] = []
var _circles: Array[CircleShape2D] = []
var _rest: Array[Vector2] = []
var _drift_t := 0.0
var _drift_amp := 0.0
var _built := false
var _y := 0.0
var _hit_token: Array[int] = []
var _slot_armed: Array[bool] = []
var _safe_lane := DeepDiveConfig.CENTER_LANE
var _safe_span := 1
var _fit := 1.0
var _has_band := false
var _drift_slot := -1
var _gap_guard := 18.0
var hit_slot := -1
var hit_asset := ""
var hit_fish := Vector2(-1.0, -1.0)
var hit_texel := Vector2i(-1, -1)
var _note_texel := false
var _passage := Vector2(-1.0, -1.0)
var _passage_key := -99999.0
var _passage_runs := 0

const ART_ALPHA := 0.12
const FORGIVE := 4.0
const SWEEP_STEP := 8.0
const SWEEP_CAP := 24

static var _masks: Dictionary = {}
# Solid approved art. Bubbles are not masks. One entry is built per loading
# frame, then every dive reuses this cache.
const MASK_IDS: PackedStringArray = [
	"rock_b", "rock_c", "rock_d", "rock_e", "rock_f",
	"net_a", "net_b", "net_c", "net_d",
	"planks",
	"mine_a", "mine_b", "mine_c",
]
static var _warm_ids: PackedStringArray = PackedStringArray()
static var _warm_tries: Dictionary = {}
static var _warm_started := false
static var _test_holds: PackedStringArray = PackedStringArray()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_alloc()
	deactivate()


func place(y: float) -> void:
	_y = y
	position = Vector2(0.0, roundf(_y))


func advance(step: float) -> void:
	_y -= step
	position.y = roundf(_y)


func present(spec: Dictionary) -> void:
	_alloc()
	kind = str(spec.get("kind", "net"))
	gap_x = float(spec.get("gap_x", 180.0))
	gap_w = float(spec.get("gap_w", 180.0))
	travel = float(spec.get("travel", 0.0))
	passed = false
	active = true
	visible = true
	lethal = true
	occupied = PackedInt32Array()
	band_center = 0.0
	band_half = 0.0
	_has_band = false
	_safe_lane = clampi(int(spec.get("lane", DeepDiveConfig.CENTER_LANE)), 1, DeepDiveConfig.LANE_COUNT)
	_safe_span = clampi(int(spec.get("span", 1)), 1, DeepDiveConfig.LANE_COUNT)
	_drift_t = 0.0
	_drift_amp = float(spec.get("drift", 0.0))
	_drift_slot = -1
	_gap_guard = 18.0
	_drift_amp = 0.0
	hit_slot = -1
	hit_asset = ""
	hit_fish = Vector2(-1.0, -1.0)
	hit_texel = Vector2i(-1, -1)
	_safe_span = 1
	_fit = clampf(float(spec.get("fit", 1.0)), 0.55, 1.0)
	var window := DeepDiveConfig.lane_window(_safe_lane)
	gap_x = window.x
	gap_w = window.y
	_passage = Vector2(-1.0, -1.0)
	_passage_key = -99999.0
	_passage_runs = 0
	crown_ready = false
	_hide_all()
	# The course still schedules a jelly slot so later dives keep the same
	# random stream. The picture and the hit are a mine.
	if kind == "jelly":
		kind = "mine"
	var template := str(spec.get("template", ""))
	if template == "":
		match kind:
			"pillar":
				template = "rock"
			"mine":
				template = "mine"
			"wreck":
				template = "plank"
			_:
				template = "net"
	_paint_lanes(template, int(spec.get("variant", 0)))
	_seal()


func crown_local() -> float:
	if not crown_ready:
		column_profile()
	return crown_y


func safe_lane() -> int:
	return _safe_lane


func deactivate() -> void:
	active = false
	lethal = false
	visible = false
	passed = true
	occupied = PackedInt32Array()
	_has_band = false
	crown_ready = false
	hit_slot = -1
	hit_asset = ""
	_passage = Vector2(-1.0, -1.0)
	_passage_key = -99999.0
	_passage_runs = 0
	_hide_all()


func hits_player(player_lane: int, fish_y: float) -> bool:
	if not active or not lethal or not _has_band:
		return false
	if player_lane < 1 or player_lane > DeepDiveConfig.LANE_COUNT:
		return false
	if not occupied.has(player_lane):
		return false
	var reach := band_half + DeepDiveConfig.fish_half_y()
	return absf(position.y + band_center - fish_y) <= reach


# Death is the fish circle overlapping opaque pixels. The opening rectangle is
# only the layout gap; transparent corners, net holes, and plank arches are
# not solid. prev_x and scroll sweep the move so a hitch cannot tunnel a rope
# or skip a rock. A few pixels of the circle are ignored so a graze on a
# single texel does not kill.
func clips_body(fish_x: float, fish_y: float, prev_x: float = -1.0, scroll: float = 0.0) -> bool:
	hit_slot = -1
	hit_asset = ""
	hit_texel = Vector2i(-1, -1)
	_note_texel = true
	if not active or not lethal or fish_x < 0.0:
		_note_texel = false
		return false
	var from_x := fish_x if prev_x < 0.0 else prev_x
	var travel := maxf(absf(fish_x - from_x), absf(scroll))
	var steps := 1
	if travel > SWEEP_STEP:
		steps = mini(int(ceil(travel / SWEEP_STEP)), SWEEP_CAP)
	var radius := _hit_radius()
	for i in steps + 1:
		var u := float(i) / float(steps)
		var x := lerpf(from_x, fish_x, u)
		var y := fish_y - scroll * (1.0 - u)
		if _circle_hits(x, y, radius, true):
			hit_fish = Vector2(x, y)
			_note_texel = false
			return true
	_note_texel = false
	return false


func overlaps_art(fish_x: float, fish_y: float, radius: float) -> bool:
	return _circle_hits(fish_x, fish_y, radius)


func _hit_radius() -> float:
	return maxf(DeepDiveConfig.fish_half_y() - FORGIVE, 8.0)


func solid_world() -> Vector2:
	for i in _sprites.size():
		var spr := _sprites[i]
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		var w := int(mask["w"])
		var h := int(mask["h"])
		var bytes: PackedByteArray = mask["px"]
		var step := 3
		for y in range(0, h, step):
			var row := y * w
			for x in range(0, w, step):
				if bytes[row + x] == 0:
					continue
				return _pixel_world(spr, float(x) + 0.5, float(y) + 0.5)
	return Vector2(-1.0, -1.0)


func clear_world() -> Vector2:
	var radius := _hit_radius()
	for i in _sprites.size():
		var spr := _sprites[i]
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		var w := int(mask["w"])
		var h := int(mask["h"])
		var bytes: PackedByteArray = mask["px"]
		var step := 4
		for y in range(0, h, step):
			var row := y * w
			for x in range(0, w, step):
				if bytes[row + x] != 0:
					continue
				var world := _pixel_world(spr, float(x) + 0.5, float(y) + 0.5)
				if not _circle_hits(world.x, world.y, radius):
					return world
	return Vector2(-1.0, -1.0)


func passage_span(fish_y: float) -> Vector2:
	_measure_passage(fish_y)
	return _passage


func passage_count(fish_y: float) -> int:
	_measure_passage(fish_y)
	return _passage_runs


func _measure_passage(fish_y: float) -> void:
	var key := roundf(fish_y - position.y)
	if is_equal_approx(key, _passage_key):
		return
	var radius := _hit_radius()
	var run_start := -1.0
	var best := Vector2(-1.0, -1.0)
	var best_w := -1.0
	var runs := 0
	var center := gap_x + gap_w * 0.5
	var x := radius
	var limit := RR.VIEW_W - radius
	var step := 8.0
	while x <= limit:
		if _circle_hits(x, fish_y, radius):
			if run_start >= 0.0:
				var span := Vector2(run_start, x - step)
				var width := span.y - span.x
				runs += 1
				if center >= span.x - step and center <= span.y + step and width > best_w:
					best = span
					best_w = width
				run_start = -1.0
		elif run_start < 0.0:
			run_start = x
		x += step
	if run_start >= 0.0:
		var tail := Vector2(run_start, x - step)
		runs += 1
		if center >= tail.x - step and center <= tail.y + step:
			best = tail
	_passage = best
	_passage_runs = runs
	_passage_key = key


func asset_label() -> String:
	var names: PackedStringArray = PackedStringArray()
	for spr in _sprites:
		if not spr.visible or spr.texture == null:
			continue
		var file := spr.texture.resource_path.get_file().get_basename()
		if names.has(file):
			continue
		names.append(file)
	return ", ".join(names)


func paint_collision(canvas: CanvasItem, fish_y: float) -> void:
	var origin := position
	for i in _sprites.size():
		var spr := _sprites[i]
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		var cells: PackedVector2Array = mask["outline"]
		var cell := float(mask["cell"])
		var color := Color(1.0, 0.16, 0.12, 0.95) if i == hit_slot else Color(0.25, 0.95, 0.35, 0.9)
		var width := 2.4 if i == hit_slot else 1.4
		for px in cells:
			var world := origin + _pixel_local(spr, px.x, px.y)
			var half := cell * absf(spr.scale.x) * 0.5
			canvas.draw_rect(Rect2(world.x - half, world.y - half, half * 2.0, half * 2.0), color, false, width)
	var span := passage_span(fish_y)
	if span.x >= 0.0:
		var top := origin.y + band_center - band_half
		var height := maxf(band_half * 2.0, 8.0)
		canvas.draw_rect(Rect2(origin.x + span.x, top, maxf(span.y - span.x, 2.0), height), Color(0.25, 0.55, 1.0, 0.28), true)
	if hit_slot >= 0:
		canvas.draw_arc(hit_fish, 10.0, 0.0, TAU, 16, Color(1.0, 0.1, 0.08, 0.95), 2.5)


func _solid_sprite(spr: Sprite2D) -> bool:
	if spr == null or not spr.visible or spr.texture == null:
		return false
	return not spr.texture.resource_path.get_file().begins_with("bubbles")


func _circle_hits(world_x: float, world_y: float, radius: float, record := false) -> bool:
	var local := Vector2(world_x, world_y - position.y)
	for i in _sprites.size():
		var spr := _sprites[i]
		if not _solid_sprite(spr):
			continue
		if not _sprite_reaches(spr, local, radius):
			continue
		if _sprite_circle(spr, local, radius):
			if record:
				hit_slot = i
				hit_asset = spr.texture.resource_path.get_file().get_basename()
			return true
	return false


func _sprite_reaches(spr: Sprite2D, local: Vector2, radius: float) -> bool:
	var scale := absf(spr.scale.x)
	var half := Vector2(float(spr.texture.get_width()) * scale * 0.5, float(spr.texture.get_height()) * scale * 0.5)
	return local.distance_to(spr.position) <= half.length() + radius


func _sprite_circle(spr: Sprite2D, local: Vector2, radius: float) -> bool:
	var scale := maxf(absf(spr.scale.x), 0.001)
	var delta := local - spr.position
	delta = delta.rotated(-spr.rotation)
	delta /= scale
	if spr.flip_h:
		delta.x = -delta.x
	var mask: Dictionary = _mask(spr.texture)
	var w := int(mask["w"])
	var h := int(mask["h"])
	var bytes: PackedByteArray = mask["px"]
	if not _coarse_hit(mask, delta, radius / scale):
		return false
	var cx := delta.x + float(w) * 0.5
	var cy := delta.y + float(h) * 0.5
	var rad := radius / scale
	var rad2 := rad * rad
	var x0 := int(floor(cx - rad))
	var x1 := int(ceil(cx + rad))
	var y0 := int(floor(cy - rad))
	var y1 := int(ceil(cy + rad))
	var step := 1
	for y in range(y0, y1 + 1, step):
		for x in range(x0, x1 + 1, step):
			var dx := float(x) + 0.5 - cx
			var dy := float(y) + 0.5 - cy
			if dx * dx + dy * dy > rad2:
				continue
			if _byte_solid(bytes, w, h, x, y) or _byte_solid(bytes, w, h, x + 1, y) or _byte_solid(bytes, w, h, x, y + 1) or _byte_solid(bytes, w, h, x + 1, y + 1):
				if _note_texel and hit_texel.x < 0:
					hit_texel = Vector2i(x, y)
				return true
	return false


func _coarse_hit(mask: Dictionary, delta: Vector2, rad: float) -> bool:
	var coarse: PackedByteArray = mask["coarse"]
	var cw := int(mask["cw"])
	var ch := int(mask["ch"])
	var cell := float(mask["cell"])
	var cx := delta.x + float(mask["w"]) * 0.5
	var cy := delta.y + float(mask["h"]) * 0.5
	var x0 := int(floor((cx - rad) / cell))
	var x1 := int(floor((cx + rad) / cell))
	var y0 := int(floor((cy - rad) / cell))
	var y1 := int(floor((cy + rad) / cell))
	var rad2 := (rad + cell) * (rad + cell)
	for y in range(y0, y1 + 1):
		if y < 0 or y >= ch:
			continue
		var row := y * cw
		for x in range(x0, x1 + 1):
			if x < 0 or x >= cw or coarse[row + x] == 0:
				continue
			var dx := (float(x) + 0.5) * cell - cx
			var dy := (float(y) + 0.5) * cell - cy
			if dx * dx + dy * dy <= rad2:
				return true
	return false


func _byte_solid(bytes: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	return bytes[y * w + x] != 0


func _pixel_world(spr: Sprite2D, px: float, py: float) -> Vector2:
	return position + _pixel_local(spr, px, py)


func _pixel_local(spr: Sprite2D, px: float, py: float) -> Vector2:
	var local := Vector2(px - float(spr.texture.get_width()) * 0.5, py - float(spr.texture.get_height()) * 0.5)
	if spr.flip_h:
		local.x = -local.x
	local *= spr.scale
	local = local.rotated(spr.rotation)
	return spr.position + local


static func test_hold_mask(id: String) -> void:
	if not _mask_hooks() or id == "":
		return
	if not _test_holds.has(id):
		_test_holds.append(id)


static func test_release_masks() -> void:
	if not _mask_hooks():
		return
	_test_holds = PackedStringArray()


static func test_reset_warm() -> void:
	if not _mask_hooks():
		return
	_warm_started = false
	_warm_ids = PackedStringArray()
	_warm_tries = {}
	_test_holds = PackedStringArray()


static func test_forget_mask(id: String) -> void:
	if not _mask_hooks() or id == "":
		return
	_masks.erase("res://assets/deep_dive/%s.png" % id)


static func _mask_hooks() -> bool:
	return OS.has_feature("editor") and not OS.has_feature("template")


static func _mask_held(id: String) -> bool:
	return _mask_hooks() and _test_holds.has(id)


static func start_mask_warm() -> void:
	if _warm_started:
		return
	_warm_started = true
	for id in MASK_IDS:
		var path := "res://assets/deep_dive/%s.png" % id
		if not ResourceLoader.exists(path):
			continue
		_warm_ids.append(id)


static func masks_ready() -> bool:
	return _warm_started and _warm_ids.is_empty()


static func mask_cache_count() -> int:
	return _masks.size()


# One texture per call so the loading bar can keep moving. Uses the same
# load() path as gameplay. An unreadable image is not stored.
static func warm_one_mask() -> bool:
	start_mask_warm()
	if _warm_ids.is_empty():
		return true
	var id := str(_warm_ids[0])
	if _mask_held(id):
		_warm_ids.remove_at(0)
		_warm_ids.append(id)
		return false
	var tex := DiveAssets.tex(id)
	if tex != null:
		_mask(tex)
	if tex == null or not _masks.has(tex.resource_path):
		var tries := int(_warm_tries.get(id, 0)) + 1
		_warm_tries[id] = tries
		if tries < 3:
			return false
	_warm_ids.remove_at(0)
	return _warm_ids.is_empty()


# Direct scene launches skip the loading screen. This finishes the same cache
# before the first dive. The loading screen leaves the queue empty, so a
# normal boot does not build anything again.
static func finish_mask_warm() -> void:
	start_mask_warm()
	var spins := 0
	while not _warm_ids.is_empty() and spins < 80:
		spins += 1
		var before := _warm_ids.size()
		warm_one_mask()
		if _warm_ids.size() == before:
			OS.delay_msec(1)


static func _mask(tex: Texture2D) -> Dictionary:
	var path := tex.resource_path
	if _masks.has(path):
		return _masks[path]
	var image := tex.get_image()
	if image == null:
		return {"w": 1, "h": 1, "px": PackedByteArray([0]), "outline": PackedVector2Array(), "cell": 4, "cw": 1, "ch": 1, "coarse": PackedByteArray([0]), "complete": false}
	if image.is_compressed():
		image.decompress()
	var w := maxi(image.get_width(), 1)
	var h := maxi(image.get_height(), 1)
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	var col_top := PackedFloat32Array()
	var col_bot := PackedFloat32Array()
	col_top.resize(w)
	col_bot.resize(w)
	for x in w:
		col_top[x] = 1.0
		col_bot[x] = -1.0
	if image != null:
		for y in h:
			var row := y * w
			var py := float(y)
			for x in w:
				var solid := image.get_pixel(x, y).a > ART_ALPHA
				bytes[row + x] = 1 if solid else 0
				if not solid:
					continue
				if col_top[x] > col_bot[x]:
					col_top[x] = py
					col_bot[x] = py
				else:
					col_top[x] = minf(col_top[x], py)
					col_bot[x] = maxf(col_bot[x], py)
	var cell := 4
	var cw := maxi(int(ceil(float(w) / float(cell))), 1)
	var ch := maxi(int(ceil(float(h) / float(cell))), 1)
	var coarse := PackedByteArray()
	coarse.resize(cw * ch)
	var outline := PackedVector2Array()
	for y in range(0, h, cell):
		for x in range(0, w, cell):
			var solid := false
			for yy in range(y, mini(y + cell, h)):
				var row := yy * w
				for xx in range(x, mini(x + cell, w)):
					if bytes[row + xx] != 0:
						solid = true
						break
				if solid:
					break
			if solid:
				coarse[(y / cell) * cw + (x / cell)] = 1
			if bytes[y * w + x] == 0:
				continue
			var edge := x == 0 or y == 0 or x + cell >= w or y + cell >= h
			if not edge:
				edge = bytes[y * w + maxi(x - cell, 0)] == 0 or bytes[y * w + mini(x + cell, w - 1)] == 0
				edge = edge or bytes[maxi(y - cell, 0) * w + x] == 0 or bytes[mini(y + cell, h - 1) * w + x] == 0
			if edge:
				outline.append(Vector2(float(x) + float(cell) * 0.5, float(y) + float(cell) * 0.5))
	var packed := {
		"w": w,
		"h": h,
		"px": bytes,
		"outline": outline,
		"cell": cell,
		"cw": cw,
		"ch": ch,
		"coarse": coarse,
		"col_top": col_top,
		"col_bot": col_bot,
		"complete": true,
	}
	_masks[path] = packed
	return packed


func visual_covers(x: float) -> bool:
	for spr in _sprites:
		if not spr.visible or spr.texture == null:
			continue
		var rect := _sprite_rect(spr)
		if x >= rect.position.x - 2.0 and x <= rect.position.x + rect.size.x + 2.0:
			return true
	return false


func set_lethal(on: bool) -> void:
	lethal = on and active
	if on:
		return
	for i in _hits.size():
		_arm_slot(i, false)
		# The outro calls this before the fish checks overlaps again on this
		# same frame, so the disarm has to land now, not on the next idle.
		_commit_slot(i, _hit_token[i], false)


func tick_local(delta: float) -> void:
	if not active:
		return
	_drift_t += delta
	if _drift_slot < 0 or _drift_slot >= _sprites.size():
		return
	var spr := _sprites[_drift_slot]
	if not spr.visible:
		return
	var rest := _rest[_drift_slot]
	var sway := sin(_drift_t * 1.15) * _drift_amp
	var nx := _keep_out_of_gap(rest.x + sway, rest.x)
	spr.position = Vector2(roundf(nx), roundf(rest.y))
	_passage = Vector2(-1.0, -1.0)
	_passage_key = -99999.0
	_passage_runs = 0


func _alloc() -> void:
	if _built:
		return
	z_index = 12
	for i in SPRITE_SLOTS:
		var spr := Sprite2D.new()
		spr.centered = true
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.visible = false
		add_child(spr)
		_sprites.append(spr)
		_rest.append(Vector2.ZERO)
	for i in HIT_SLOTS:
		var hit := Area2D.new()
		hit.collision_layer = 1
		hit.collision_mask = 0
		hit.monitoring = false
		hit.monitorable = false
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		var circle := CircleShape2D.new()
		shape.shape = rect
		shape.disabled = true
		hit.add_child(shape)
		add_child(hit)
		_hits.append(hit)
		_shapes.append(shape)
		_rects.append(rect)
		_circles.append(circle)
		_hit_token.append(0)
		_slot_armed.append(false)
	_built = true


func _hide_all() -> void:
	for spr in _sprites:
		spr.visible = false
		spr.rotation = 0.0
		spr.flip_h = false
	for i in _hits.size():
		_arm_slot(i, false)


# One approved sprite centered on each blocked lane. A second piece covers
# holes in nets, plank arches, and mines. Nothing is placed in the open lane,
# and nothing is an invisible wall.
func _paint_lanes(template: String, variant: int) -> void:
	var safe := _safe_lane
	var slot := 0
	var mine_lane := _mine_lane(template, safe)
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		if lane == safe:
			continue
		for id in _lane_pieces(template, lane, safe, variant, lane == mine_lane):
			if slot >= SPRITE_SLOTS:
				break
			_seat_lane(slot, id, lane, safe)
			slot += 1
	_hold_lanes(template, variant, slot)


func _lane_pieces(template: String, lane: int, safe: int, variant: int, with_mine: bool) -> PackedStringArray:
	var left := lane < safe
	var rock := DiveAssets.rock_id(variant + lane, left)
	var net := DiveAssets.net_id(variant + lane)
	var mine := DiveAssets.mine_id(variant + lane)
	var pieces := PackedStringArray()
	match template:
		"rock", "mine_rock":
			pieces.append(rock)
		"plank", "plank_mine":
			pieces.append("planks")
			pieces.append(rock)
		"mine":
			pieces.append(mine)
		_:
			pieces.append(net)
			pieces.append(rock)
	if with_mine and template != "mine":
		pieces.append(mine)
	return pieces


func _mine_lane(template: String, safe: int) -> int:
	if template != "mine" and template != "mine_rock" and template != "mine_net" and template != "plank_mine":
		return -1
	if safe != 1:
		return 1
	return DeepDiveConfig.LANE_COUNT


func _seat_lane(slot: int, id: String, lane: int, safe: int) -> void:
	var tex := DiveAssets.tex(id)
	if tex == null:
		return
	var left := lane < safe
	var rot := 0.0
	var flip := false
	if id == "planks":
		rot = 0.22 if left else -0.22
	elif not id.begins_with("mine"):
		flip = not left
	var half := _lane_half_room(lane, safe)
	var wide := _bounds_width(tex, 1.0, rot)
	# Fill the lane column. Scale stays uniform, so the picture is not stretched.
	var scale := clampf((half * 2.0) / maxf(wide, 1.0), 0.28, 2.4) * _fit
	_show(slot, tex, Vector2(DeepDiveConfig.lane_center(lane), 0.0), Vector2.ONE * scale, flip, rot)


func _lane_half_room(lane: int, safe: int) -> float:
	var center := DeepDiveConfig.lane_center(lane)
	var safe_center := DeepDiveConfig.lane_center(safe)
	var boundary := safe_center - DeepDiveConfig.LANE_GAP * 0.5
	if lane > safe:
		boundary = safe_center + DeepDiveConfig.LANE_GAP * 0.5
	var toward := absf(center - boundary) - 6.0
	var screen := minf(center - 2.0, RR.VIEW_W - 2.0 - center)
	return maxf(18.0, minf(toward, screen))


func _hold_lanes(template: String, variant: int, slot: int) -> void:
	var safe := _safe_lane
	var radius := _hit_radius()
	var y := global_position.y
	for _pass in 4:
		if overlaps_art(DeepDiveConfig.lane_center(safe), y, radius):
			_shrink_beside(safe, 0.86)
		var open := false
		for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
			if lane == safe:
				continue
			if overlaps_art(DeepDiveConfig.lane_center(lane), y, radius):
				continue
			open = true
			if slot >= 10:
				continue
			var filler := DiveAssets.rock_id(variant + lane + 2, lane > safe)
			if template == "mine":
				filler = DiveAssets.mine_id(variant + lane + 1)
			_seat_lane(slot, filler, lane, safe)
			slot += 1
		if not open and not overlaps_art(DeepDiveConfig.lane_center(safe), y, radius):
			return


func _shrink_beside(safe: int, factor: float) -> void:
	var boundary_left := DeepDiveConfig.lane_center(safe) - DeepDiveConfig.LANE_GAP * 0.5
	var boundary_right := DeepDiveConfig.lane_center(safe) + DeepDiveConfig.LANE_GAP * 0.5
	for spr in _sprites:
		if not spr.visible:
			continue
		var beside := spr.position.x <= boundary_left or spr.position.x >= boundary_right
		if not beside:
			continue
		if absf(spr.position.x - DeepDiveConfig.lane_center(safe)) > DeepDiveConfig.LANE_GAP * 1.6:
			continue
		spr.scale *= factor


func _show(slot: int, texture: Texture2D, at: Vector2, scale: Vector2, flip := false, rot := 0.0) -> void:
	if slot < 0 or slot >= _sprites.size() or texture == null:
		return
	var spr := _sprites[slot]
	var snapped := Vector2(roundf(at.x), roundf(at.y))
	spr.texture = texture
	spr.position = snapped
	spr.scale = scale
	spr.flip_h = flip
	spr.rotation = rot
	spr.visible = true
	_rest[slot] = snapped


func _rect(slot: int, center: Vector2, size: Vector2) -> void:
	if slot < 0 or slot >= _hits.size():
		return
	var rect := _rects[slot]
	rect.size = Vector2(maxf(size.x, 8.0), maxf(size.y, 8.0))
	_shapes[slot].shape = rect
	_hits[slot].position = center
	_arm_slot(slot, true)


func _circle(slot: int, center: Vector2, radius: float) -> void:
	if slot < 0 or slot >= _hits.size():
		return
	var circle := _circles[slot]
	circle.radius = maxf(radius, 8.0)
	_shapes[slot].shape = circle
	_hits[slot].position = center
	_arm_slot(slot, true)


# Death runs inside the fish area signal, while the physics server is flushing
# queries. monitorable and shape.disabled are changed on the next idle frame,
# which is outside that flush. The token drops a deferred disarm if the pool
# armed this obstacle again before the deferred call runs.
func _arm_slot(slot: int, armed: bool) -> void:
	if slot < 0 or slot >= _hits.size():
		return
	_slot_armed[slot] = armed
	_hit_token[slot] += 1
	var token := _hit_token[slot]
	_commit_slot.call_deferred(slot, token, armed)


func _commit_slot(slot: int, token: int, armed: bool) -> void:
	if slot < 0 or slot >= _hit_token.size() or token != _hit_token[slot]:
		return
	if not is_instance_valid(_hits[slot]) or not is_instance_valid(_shapes[slot]):
		return
	_hits[slot].monitorable = armed
	_shapes[slot].disabled = not armed


# The solid body, not the texture rectangle. Safe opening lanes are dropped
# inside lanes_under, so a shape that leans across the gap cannot kill there.
func _cover(x0: float, x1: float, y_center: float, half_h: float) -> void:
	var lanes := DeepDiveConfig.lanes_under(x0, x1, _safe_lane, _safe_span)
	for lane in lanes:
		var blocked := int(lane)
		if not occupied.has(blocked):
			occupied.append(blocked)
	var half := maxf(half_h, 1.0)
	if not _has_band:
		band_center = y_center
		band_half = half
		_has_band = true
		return
	var top := minf(band_center - band_half, y_center - half)
	var bot := maxf(band_center + band_half, y_center + half)
	band_center = (top + bot) * 0.5
	band_half = (bot - top) * 0.5


func _keep_out_of_gap(x: float, rest_x: float) -> float:
	var guard := maxf(_gap_guard, 8.0)
	if rest_x <= gap_x + gap_w * 0.5:
		return minf(x, gap_x - guard)
	return maxf(x, gap_x + gap_w + guard)


func _seal() -> void:
	occupied = PackedInt32Array()
	var top := 0.0
	var bot := 0.0
	var any := false
	for spr in _sprites:
		if not spr.visible or spr.texture == null:
			continue
		var rect := _sprite_rect(spr)
		if not any:
			top = rect.position.y
			bot = rect.position.y + rect.size.y
			any = true
		else:
			top = minf(top, rect.position.y)
			bot = maxf(bot, rect.position.y + rect.size.y)
	if not any:
		_has_band = false
		return
	# A lane is blocked when a fish resting on its center does not fit in the
	# one opening. The opening itself can sit between the lane marks.
	var radius := DeepDiveConfig.fish_half_y()
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		var center := DeepDiveConfig.lane_center(lane)
		var fits := center - radius >= gap_x - 0.01 and center + radius <= gap_x + gap_w + 0.01
		if not fits:
			occupied.append(lane)
	band_center = (top + bot) * 0.5
	band_half = maxf((bot - top) * 0.5, 24.0)
	_has_band = true


func _walls_rock(spec: Dictionary) -> void:
	var variant := int(spec.get("variant", 0))
	_paint_side(0.0, gap_x, 0, 5, _rock_names(variant, true), false, 0.0, 1.0, false)
	_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, _rock_names(variant, false), true, 0.0, 1.0, false)


func _walls_net(spec: Dictionary) -> void:
	var id := DiveAssets.net_id(int(spec.get("variant", 0)))
	_paint_side(0.0, gap_x, 0, 5, [id], false, 0.0, 1.0, false)
	_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, [id], true, 0.0, 1.0, false)


func _walls_mixed(spec: Dictionary) -> void:
	var variant := int(spec.get("variant", 0))
	var id := DiveAssets.net_id(variant)
	if int(spec.get("side", 0)) == 1:
		_paint_side(0.0, gap_x, 0, 5, [id], false, 0.0, 1.0, false)
		_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, _rock_names(variant, false), true, 0.0, 1.0, false)
	else:
		_paint_side(0.0, gap_x, 0, 5, _rock_names(variant, true), false, 0.0, 1.0, false)
		_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, [id], true, 0.0, 1.0, false)


func _walls_plank(spec: Dictionary) -> void:
	var left_first := int(spec.get("side", 0)) != 1
	if left_first:
		_paint_side(0.0, gap_x, 0, 5, ["planks"], false, 0.22, 0.92, false)
		_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, ["planks"], false, -0.22, 0.92, false)
	else:
		_paint_side(gap_x + gap_w, RR.VIEW_W, 0, 5, ["planks"], false, -0.22, 0.92, false)
		_paint_side(0.0, gap_x, 5, 5, ["planks"], false, 0.22, 0.92, false)


func _walls_mine(spec: Dictionary) -> void:
	var names: Array = []
	var variant := int(spec.get("variant", 0))
	for i in 5:
		names.append(DiveAssets.mine_id(variant + i))
	_paint_side(0.0, gap_x, 0, 5, names, false, 0.0, 1.0, true)
	_paint_side(gap_x + gap_w, RR.VIEW_W, 5, 5, names, false, 0.0, 1.0, true)


func _rock_names(variant: int, left: bool) -> Array:
	var names: Array = []
	for i in 5:
		names.append(DiveAssets.rock_id(variant + i, left))
	return names


# Fill [x0, x1] with whole sprites at one uniform scale. lock_scale keeps
# mines at their native size and overlaps them instead of shrinking a row.
func _paint_side(x0: float, x1: float, slot0: int, slot_count: int, ids: Array, flip: bool, rot: float, base_scale: float, lock_scale: bool) -> void:
	var span := x1 - x0
	if span < 8.0 or slot_count < 1 or ids.is_empty():
		return
	var textures: Array[Texture2D] = []
	var widths: Array[float] = []
	var unit := 0.0
	var count := 0
	while count < slot_count:
		var tex := DiveAssets.tex(str(ids[count % ids.size()]))
		if tex == null:
			break
		var piece := _bounds_width(tex, base_scale, rot)
		if piece < 1.0:
			break
		# A rotated plank's box is mostly empty corner. Pack on the wood so
		# neighbors overlap and the arch does not leave a second passage.
		var pack := piece * (0.70 if absf(rot) > 0.05 else 1.0)
		if count > 0 and unit >= span:
			break
		textures.append(tex)
		widths.append(pack)
		unit += pack
		count += 1
	if count == 0 or unit < 1.0:
		return
	var scale_mul := 1.0
	if lock_scale:
		if unit < span - 1.0 or (count == 1 and unit > span):
			scale_mul = span / unit
	else:
		scale_mul = span / unit
		if scale_mul > 1.6:
			scale_mul = 1.6
	var drawn_sum := 0.0
	var drawn: Array[float] = []
	for w in widths:
		var dw := float(w) * scale_mul
		drawn.append(dw)
		drawn_sum += dw
	var overlap := 0.0
	if count > 1 and drawn_sum > span:
		overlap = (drawn_sum - span) / float(count - 1)
	var x := x0
	for i in count:
		var dw: float = drawn[i]
		var center := x + dw * 0.5
		var sc := base_scale * scale_mul
		_show(slot0 + i, textures[i], Vector2(center, 0.0), Vector2.ONE * sc, flip, rot)
		x += dw - overlap
	var last := slot0 + count - 1
	if last < 0 or last >= _sprites.size() or not _sprites[last].visible:
		return
	var half := _sprite_half_width(_sprites[last])
	var shift := x1 - (_sprites[last].position.x + half)
	if absf(shift) > 0.01 and absf(shift) <= 3.0 and absf(rot) <= 0.05:
		var nx := _sprites[last].position.x + shift
		_sprites[last].position.x = roundf(nx)
		_rest[last].x = _sprites[last].position.x
	if absf(rot) > 0.05:
		_seat_wood(slot0, count, x0, x1)


func _seat_wood(slot0: int, count: int, x0: float, x1: float) -> void:
	var facing_right := x1 <= gap_x + 1.0
	var left_limit := (x0 + 2.0) if facing_right else (x0 + 6.0)
	var right_limit := (x1 - 6.0) if facing_right else (x1 - 2.0)
	var span := _side_wood(slot0, count)
	if span.y <= span.x:
		return
	var room := right_limit - left_limit
	var wood_w := span.y - span.x
	if wood_w > room and wood_w > 8.0:
		var mul := room / wood_w
		var pivot := (span.x + span.y) * 0.5
		for i in count:
			var spr := _sprites[slot0 + i]
			if not spr.visible:
				continue
			spr.scale *= mul
			spr.position.x = pivot + (spr.position.x - pivot) * mul
			_rest[slot0 + i].x = spr.position.x
		span = _side_wood(slot0, count)
	var nudge := 0.0
	if span.x < left_limit:
		nudge = left_limit - span.x
	elif span.y > right_limit:
		nudge = right_limit - span.y
	if absf(nudge) < 0.5:
		return
	for i in count:
		var spr := _sprites[slot0 + i]
		if not spr.visible:
			continue
		spr.position.x = roundf(spr.position.x + nudge)
		_rest[slot0 + i].x = spr.position.x


func _side_wood(slot0: int, count: int) -> Vector2:
	var left := 100000.0
	var right := -100000.0
	var any := false
	for i in count:
		var spr := _sprites[slot0 + i]
		if not _solid_sprite(spr):
			continue
		any = true
		left = minf(left, _wood_edge(spr, false))
		right = maxf(right, _wood_edge(spr, true))
	if not any:
		return Vector2.ZERO
	return Vector2(left, right)


func _wood_edge(spr: Sprite2D, right: bool) -> float:
	var mask: Dictionary = _mask(spr.texture)
	var w := int(mask["w"])
	var h := int(mask["h"])
	var bytes: PackedByteArray = mask["px"]
	var edge := -100000.0 if right else 100000.0
	var step := 2
	for y in range(0, h, step):
		var row := y * w
		for x in range(0, w, step):
			if bytes[row + x] == 0:
				continue
			var wx := _pixel_local(spr, float(x), float(y)).x
			edge = maxf(edge, wx) if right else minf(edge, wx)
	return edge


# Local y of opaque pixels whose x falls inside [x0, x1]. y grows downward.
# Empty when nothing solid sits in that column. Used to time a lane change
# against the art the fish actually has to cross.
func opaque_column(x0: float, x1: float) -> Vector2:
	var top := 100000.0
	var bot := -100000.0
	var any := false
	var left := minf(x0, x1)
	var right := maxf(x0, x1)
	for spr in _sprites:
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		var w := int(mask["w"])
		var h := int(mask["h"])
		var bytes: PackedByteArray = mask["px"]
		var step := 2
		for y in range(0, h, step):
			var row := y * w
			for x in range(0, w, step):
				if bytes[row + x] == 0:
					continue
				var local := _pixel_local(spr, float(x) + 0.5, float(y) + 0.5)
				if local.x < left or local.x > right:
					continue
				any = true
				top = minf(top, local.y)
				bot = maxf(bot, local.y)
	if not any:
		return Vector2(1.0, -1.0)
	return Vector2(top, bot)


# World columns for generation. Every opaque texel is included: each texture
# column's full pixel rectangle is transformed, so scale, rotation, and
# mirroring can only enlarge the bound. Gameplay collision still tests pixels.
func column_profile() -> Dictionary:
	var bucket := 4.0
	var origin := 8
	var count := int(ceil(RR.VIEW_W / bucket)) + origin + 8
	var top := PackedFloat32Array()
	var bot := PackedFloat32Array()
	top.resize(count)
	bot.resize(count)
	for i in count:
		top[i] = 1.0
		bot[i] = -1.0
	var complete := true
	for spr in _sprites:
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		if not bool(mask.get("complete", false)):
			complete = false
			continue
		var tops: PackedFloat32Array = mask["col_top"]
		var bots: PackedFloat32Array = mask["col_bot"]
		var w := mini(int(mask["w"]), tops.size())
		for x in w:
			if tops[x] > bots[x]:
				continue
			var x0 := float(x)
			var y0 := tops[x]
			var x1 := x0 + 1.0
			var y1 := bots[x] + 1.0
			var c0 := _pixel_local(spr, x0, y0)
			var c1 := _pixel_local(spr, x1, y0)
			var c2 := _pixel_local(spr, x0, y1)
			var c3 := _pixel_local(spr, x1, y1)
			var min_x := minf(minf(c0.x, c1.x), minf(c2.x, c3.x))
			var max_x := maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x))
			var min_y := minf(minf(c0.y, c1.y), minf(c2.y, c3.y))
			var max_y := maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))
			var i0 := clampi(int(floor(min_x / bucket)) + origin, 0, count - 1)
			var i1 := clampi(int(floor(max_x / bucket)) + origin, 0, count - 1)
			for i in range(mini(i0, i1), maxi(i0, i1) + 1):
				if top[i] > bot[i]:
					top[i] = min_y
					bot[i] = max_y
				else:
					top[i] = minf(top[i], min_y)
					bot[i] = maxf(bot[i], max_y)
	if not complete:
		var half := maxf(band_half, 8.0)
		for i in count:
			top[i] = band_center - half
			bot[i] = band_center + half
	var crown := 1.0
	var saw := false
	for i in count:
		if top[i] > bot[i]:
			continue
		if not saw or top[i] < crown:
			crown = top[i]
			saw = true
	crown_y = crown if saw else band_center - band_half
	crown_ready = true
	return {"top": top, "bot": bot, "bucket": bucket, "origin": origin, "complete": complete}


# Every opaque texel center outside the painted opening. Tests use this to
# prove the cached column bound does not sit inside the real pixels.
func exact_column_span(x0: float, x1: float) -> Vector2:
	var top := 1.0
	var bot := -1.0
	var left := minf(x0, x1)
	var right := maxf(x0, x1)
	var any := false
	for spr in _sprites:
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		if not bool(mask.get("complete", false)):
			return Vector2(band_center - band_half, band_center + band_half)
		var w := int(mask["w"])
		var h := int(mask["h"])
		var bytes: PackedByteArray = mask["px"]
		for y in h:
			var row := y * w
			for x in w:
				if bytes[row + x] == 0:
					continue
				var local := _pixel_local(spr, float(x) + 0.5, float(y) + 0.5)
				if local.x < left or local.x > right:
					continue
				if local.x >= gap_x and local.x <= gap_x + gap_w:
					continue
				if not any:
					top = local.y
					bot = local.y
					any = true
				else:
					top = minf(top, local.y)
					bot = maxf(bot, local.y)
	return Vector2(top, bot)


static func profile_span(profile: Dictionary, x0: float, x1: float, open_x: float, open_w: float) -> Vector2:
	var top_a: PackedFloat32Array = profile["top"]
	var bot_a: PackedFloat32Array = profile["bot"]
	var bucket := float(profile["bucket"])
	var origin := int(profile["origin"])
	var left := minf(x0, x1)
	var right := maxf(x0, x1)
	# The fish circle reaches this far into the painted opening. Columns the
	# body can touch stay in the blocking span.
	var pad := maxf(DeepDiveConfig.fish_half_y() - FORGIVE, 8.0)
	var open_l := open_x + pad
	var open_r := open_x + open_w - pad
	var i0 := clampi(int(floor(left / bucket)) + origin, 0, top_a.size() - 1)
	var i1 := clampi(int(floor(right / bucket)) + origin, 0, top_a.size() - 1)
	var top := 1.0
	var bot := -1.0
	var any := false
	for i in range(mini(i0, i1), maxi(i0, i1) + 1):
		var b_left := float(i - origin) * bucket
		var b_right := b_left + bucket
		if b_right < left or b_left > right:
			continue
		if open_r > open_l and b_left >= open_l and b_right <= open_r:
			continue
		if top_a[i] > bot_a[i]:
			continue
		if not any:
			top = top_a[i]
			bot = bot_a[i]
			any = true
		else:
			top = minf(top, top_a[i])
			bot = maxf(bot, bot_a[i])
	if not any:
		return Vector2(1.0, -1.0)
	return Vector2(top, bot)


# Opaque pixels the fish must cross between x0 and x1, ignoring the open gap.
# top > bot when that part of the path is empty water.
func blocking_span(x0: float, x1: float) -> Vector2:
	return profile_span(column_profile(), x0, x1, gap_x, gap_w)


func _union_span(a: Vector2, b: Vector2) -> Vector2:
	var top := 0.0
	var bot := 0.0
	var any := false
	for span in [a, b]:
		if span.x > span.y:
			continue
		if not any:
			top = span.x
			bot = span.y
			any = true
		else:
			top = minf(top, span.x)
			bot = maxf(bot, span.y)
	if not any:
		return Vector2(1.0, -1.0)
	return Vector2(top, bot)


func opaque_span() -> Vector2:
	var left := 100000.0
	var right := -100000.0
	var any := false
	for spr in _sprites:
		if not _solid_sprite(spr):
			continue
		any = true
		left = minf(left, _wood_edge(spr, false))
		right = maxf(right, _wood_edge(spr, true))
	if not any:
		return Vector2.ZERO
	return Vector2(left, right)


func art_gap_intrusion() -> float:
	var deepest := 0.0
	for spr in _sprites:
		if not _solid_sprite(spr):
			continue
		var mask: Dictionary = _mask(spr.texture)
		var w := int(mask["w"])
		var h := int(mask["h"])
		var bytes: PackedByteArray = mask["px"]
		var step := 4
		for y in range(0, h, step):
			var row := y * w
			for x in range(0, w, step):
				if bytes[row + x] == 0:
					continue
				var wx := _pixel_local(spr, float(x), float(y)).x
				if wx > gap_x and wx < gap_x + gap_w:
					var into := minf(wx - gap_x, gap_x + gap_w - wx)
					deepest = maxf(deepest, into)
	return deepest


func _place_mine(spec: Dictionary) -> void:
	var tex := DiveAssets.tex(DiveAssets.mine_id(int(spec.get("variant", 0))))
	if tex == null:
		return
	var half := float(tex.get_width()) * 0.5
	var drift := maxf(_drift_amp, 0.0)
	var left_room := gap_x
	var right_room := RR.VIEW_W - (gap_x + gap_w)
	var on_left := left_room >= right_room
	var inner := (gap_x - half - drift) if on_left else (gap_x + gap_w + half + drift)
	var outer := (half + 4.0) if on_left else (RR.VIEW_W - half - 4.0)
	if on_left and inner < outer:
		return
	if not on_left and inner > outer:
		return
	_show(10, tex, Vector2(inner, 0.0), Vector2.ONE, false, 0.0)
	_drift_slot = 10
	_gap_guard = half


func _bounds_width(tex: Texture2D, scale: float, rot: float) -> float:
	var w := float(tex.get_width()) * scale
	var h := float(tex.get_height()) * scale
	return w * absf(cos(rot)) + h * absf(sin(rot))


func _sprite_half_width(spr: Sprite2D) -> float:
	if spr.texture == null:
		return 0.0
	return _bounds_width(spr.texture, absf(spr.scale.x), spr.rotation) * 0.5


func _sprite_rect(spr: Sprite2D) -> Rect2:
	var hw := _sprite_half_width(spr)
	var w := float(spr.texture.get_width()) * absf(spr.scale.x)
	var h := float(spr.texture.get_height()) * absf(spr.scale.y)
	var c := absf(cos(spr.rotation))
	var s := absf(sin(spr.rotation))
	var hh := (w * s + h * c) * 0.5
	return Rect2(spr.position.x - hw, spr.position.y - hh, hw * 2.0, hh * 2.0)
