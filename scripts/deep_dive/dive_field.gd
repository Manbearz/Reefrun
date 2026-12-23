class_name DiveField
extends Node2D

const POOL := 8
const DECOR := 7
const Reach := preload("res://scripts/deep_dive/dive_reach.gd")

var _pool: Array[DiveObstacle] = []
var _live: Array[DiveObstacle] = []
var _specs: Array[Dictionary] = []
var _cursor := 0
var _scroll := 0.0
var _speed := 220.0
var _running := false
var _clearing := false
var _decor: Array[Sprite2D] = []
var _decor_y: PackedFloat32Array = PackedFloat32Array()
var _decor_speed: PackedFloat32Array = PackedFloat32Array()
var _wash: Polygon2D
var _prepared := false
var _decor_ready := false
var _hit := false
var _hit_obs: DiveObstacle = null
var _debug_fish := Vector2.ZERO
var _debug_lane := 0
var _prev_fish_x := -1.0
var _overlay: _DiveDebugOverlay
var freeze_text := ""


func _ready() -> void:
	z_index = 9
	# These nodes are moved by hand. Interpolation smears a pooled obstacle
	# from its old offscreen position through the playfield for a frame.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visible = false
	prepare()


func prepare() -> void:
	if _prepared:
		return
	DiveAssets.begin_preload()
	var packed := preload("res://scenes/deep_dive/dive_obstacle.tscn")
	for i in POOL:
		var obs := packed.instantiate() as DiveObstacle
		obs.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(obs)
		_pool.append(obs)
	_wash = Polygon2D.new()
	_wash.polygon = PackedVector2Array([
		Vector2(-20, -400),
		Vector2(RR.VIEW_W + 20, -400),
		Vector2(RR.VIEW_W + 20, RR.VIEW_H + 500),
		Vector2(-20, RR.VIEW_H + 500),
	])
	_wash.color = Color(0.02, 0.09, 0.2, 0.0)
	_wash.z_index = -4
	add_child(_wash)
	for i in DECOR:
		var spr := Sprite2D.new()
		spr.centered = true
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.scale = Vector2.ONE * (0.85 if i % 2 == 0 else 0.7)
		spr.modulate = Color(1, 1, 1, 0.55)
		spr.z_index = -1
		spr.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		spr.position = Vector2(36.0 if i % 2 == 0 else RR.VIEW_W - 36.0, 120.0 + float(i) * 130.0)
		spr.visible = false
		add_child(spr)
		_decor.append(spr)
		_decor_y.append(spr.position.y)
		_decor_speed.append(0.35 + float(i % 3) * 0.08)
	_overlay = _DiveDebugOverlay.new()
	_overlay.field = self
	_overlay.z_index = 60
	_overlay.visible = false
	add_child(_overlay)
	_prepared = true
	set_process(true)


func _process(_delta: float) -> void:
	_bind_decor()


func _bind_decor() -> void:
	if _decor_ready:
		set_process(false)
		return
	DiveAssets.pump()
	if not DiveAssets.idle():
		return
	for i in _decor.size():
		var spr := _decor[i]
		var tex := DiveAssets.tex(DiveAssets.decor_id(i))
		spr.texture = tex
		spr.position.x = DiveAssets.decor_anchor_x(i, tex, spr.scale.x)
	_decor_ready = true
	set_process(false)


func begin_ambient() -> void:
	prepare()
	DiveAssets.finish()
	_bind_decor()
	# The approach still shows pipes. Edge bubble columns stay hidden until
	# the dive itself starts, otherwise they sit frozen on the left and right.
	_show_decor(false)
	visible = true


func start(dive_number: int, seed: int) -> void:
	prepare()
	DiveAssets.finish()
	_bind_decor()
	_release_all()
	var prepared: Array[Dictionary] = DiveCourse.take_prepared(dive_number, seed)
	if prepared.is_empty():
		_specs = DiveCourse.generate(dive_number, seed)
	else:
		_specs = prepared
	_cursor = 0
	_scroll = 0.0
	_speed = DeepDiveConfig.DEEP_DIVE_SPEED
	_running = true
	_clearing = false
	_reset_decor()
	_show_decor(true)
	_prev_fish_x = -1.0
	_hit_obs = null
	freeze_text = ""
	visible = true


func stop_and_clear() -> void:
	_running = false
	_clearing = true
	for obs in _live:
		obs.set_lethal(false)


func halt() -> void:
	_running = false
	_clearing = false
	_hit = false
	_release_all()
	_show_decor(false)
	visible = false
	if _wash:
		_wash.color.a = 0.0


func set_blend(amount: float) -> void:
	if _wash:
		_wash.color = Color(0.02, 0.09, 0.2, clampf(amount, 0.0, 1.0) * 0.34)


func fall_speed() -> float:
	if not _running and not _clearing:
		return 0.0
	return _speed * (3.4 if _clearing else 1.0)


func take_hit() -> bool:
	if not _hit:
		return false
	_hit = false
	return true


# fish_x < 0 skips the lane test. Callers that only scroll, including the
# intro and the outro, pass the two-argument form.
func tick(delta: float, fish_y: float, fish_x: float = -1.0) -> Vector2i:
	var dodged := 0
	var mines := 0
	var step := _speed * maxf(delta, 0.0)
	if _clearing:
		step *= 3.4
	if _running or _clearing:
		_scroll += step
	var player_lane := -1
	var prev_x := _prev_fish_x
	if fish_x >= 0.0:
		player_lane = DeepDiveConfig.lane_at(fish_x)
		_debug_fish = Vector2(fish_x, fish_y)
		_debug_lane = player_lane
		if prev_x < 0.0:
			prev_x = fish_x
		var slide_speed := DeepDiveConfig.LANE_GAP / maxf(DeepDiveConfig.LANE_SLIDE, 0.01)
		var max_slide := slide_speed * maxf(delta, 0.0) * 1.25 + 12.0
		if absf(fish_x - prev_x) > max_slide:
			prev_x = fish_x
	_hit = false
	for i in range(_live.size() - 1, -1, -1):
		var obs := _live[i]
		obs.advance(step)
		obs.tick_local(delta)
		if not _running:
			pass
		elif fish_x >= 0.0 and obs.clips_body(fish_x, fish_y, prev_x, step):
			# Opaque art, not the lane index. An opening can sit between lanes.
			_hit = true
			_hit_obs = obs
		elif fish_x < 0.0 and player_lane > 0 and obs.hits_player(player_lane, fish_y):
			_hit = true
			_hit_obs = obs
		if _running and not obs.passed and obs.position.y < fish_y - 24.0:
			obs.passed = true
			dodged += 1
			if obs.kind == "mine":
				mines += 1
		if obs.position.y < -260.0:
			_release(obs)
	if fish_x >= 0.0:
		_prev_fish_x = fish_x
	if _running:
		_spawn_ready()
	if _clearing and _live.is_empty():
		_clearing = false
	_tick_decor(step)
	if DeepDiveConfig.collision_debug():
		if _overlay:
			_overlay.visible = true
			_overlay.queue_redraw()
		queue_redraw()
	elif _overlay and _overlay.visible:
		_overlay.visible = false
	return Vector2i(dodged, mines)


func _draw() -> void:
	if not DeepDiveConfig.collision_debug():
		return
	var font := ThemeDB.fallback_font
	var bounds := Color(0.45, 0.9, 1.0, 0.5)
	var top := -80.0
	var bottom := RR.screen_bottom()
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		var left := DeepDiveConfig.lane_center(lane) - DeepDiveConfig.LANE_GAP * 0.5
		draw_line(Vector2(left, top), Vector2(left, bottom), bounds, 1.0)
		if font != null:
			var center := DeepDiveConfig.lane_center(lane)
			draw_string(font, Vector2(left + 6.0, 28.0), "%d  %.0f" % [lane, center], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, bounds)
	var right_edge := DeepDiveConfig.lane_center(DeepDiveConfig.LANE_COUNT) + DeepDiveConfig.LANE_GAP * 0.5
	draw_line(Vector2(right_edge, top), Vector2(right_edge, bottom), bounds, 1.0)
	for obs in _live:
		if not obs.active:
			continue
		var band_y := obs.position.y + obs.band_center - obs.band_half
		if font != null and obs.hit_slot >= 0:
			draw_string(font, Vector2(8.0, band_y - 4.0), obs.hit_asset, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.3, 0.2, 0.95))


func paint_debug(canvas: CanvasItem) -> void:
	if not DeepDiveConfig.collision_debug():
		return
	var font := ThemeDB.fallback_font
	var fish_y := _debug_fish.y if _debug_lane > 0 else DeepDiveConfig.FISH_Y
	var fish_x := _debug_fish.x
	for obs in _live:
		if not obs.active:
			continue
		obs.paint_collision(canvas, fish_y)
		var span := obs.passage_span(fish_y)
		if font == null or span.x < 0.0:
			continue
		var center := (span.x + span.y) * 0.5
		var width := span.y - span.x + DeepDiveConfig.fish_diameter() - DiveObstacle.FORGIVE * 2.0
		var label := "%s  open %.0f  clear %.0f" % [obs.asset_label(), center, width]
		if obs.hit_slot >= 0:
			label = "HIT %s  fish (%.0f, %.0f)  open %.0f  clear %.0f" % [obs.hit_asset, obs.hit_fish.x, obs.hit_fish.y, center, width]
		var band_y := obs.position.y + obs.band_center - obs.band_half
		canvas.draw_string(font, Vector2(8.0, band_y - 6.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.95, 1.0, 0.95))
	if _debug_lane > 0:
		var radius := DeepDiveConfig.fish_half_y()
		canvas.draw_arc(Vector2(fish_x, fish_y), maxf(radius - DiveObstacle.FORGIVE, 8.0), 0.0, TAU, 28, Color(1.0, 0.92, 0.2, 0.95), 2.0)
		canvas.draw_arc(Vector2(fish_x, fish_y), radius, 0.0, TAU, 28, Color(1.0, 0.92, 0.2, 0.35), 1.0)
	if font != null and freeze_text != "":
		canvas.draw_string(font, Vector2(8.0, RR.VIEW_H - 78.0), freeze_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.85, 0.4, 1.0))


func capture_freeze(physics_pos: Vector2, rendered_pos: Vector2) -> void:
	var asset := ""
	var center := -1.0
	var width := 0.0
	var hit_at := physics_pos
	if _hit_obs != null:
		asset = _hit_obs.hit_asset
		hit_at = _hit_obs.hit_fish
		var span := _hit_obs.passage_span(physics_pos.y)
		if span.x >= 0.0:
			center = (span.x + span.y) * 0.5
			width = span.y - span.x + DeepDiveConfig.fish_diameter() - DiveObstacle.FORGIVE * 2.0
	var safe := -1
	var texel := Vector2i(-1, -1)
	var on_center := false
	if _hit_obs != null:
		safe = _hit_obs.safe_lane()
		texel = _hit_obs.hit_texel
		on_center = absf(physics_pos.x - DeepDiveConfig.lane_center(safe)) <= 1.5
	freeze_text = "physics (%.0f, %.0f)  rendered (%.0f, %.0f)  centered %s  safe %d  %s pixel %d,%d  open %.0f  clear %.0f" % [
		hit_at.x, hit_at.y, rendered_pos.x, rendered_pos.y,
		"yes" if on_center else "no", safe, asset, texel.x, texel.y, center, width,
	]
	if _overlay:
		_overlay.visible = true
		_overlay.queue_redraw()


func set_debug_fish(fish_x: float, fish_y: float) -> void:
	if fish_x < 0.0:
		return
	_debug_fish = Vector2(fish_x, fish_y)
	_debug_lane = DeepDiveConfig.lane_at(fish_x)


func refresh_debug() -> void:
	if not DeepDiveConfig.collision_debug():
		if _overlay:
			_overlay.visible = false
		return
	if _overlay:
		_overlay.visible = true
		_overlay.queue_redraw()
	queue_redraw()


func debug_readout(fish_x: float) -> String:
	if freeze_text != "":
		return freeze_text
	var best_y := 100000.0
	var line := "Next opening —"
	for obs in _live:
		if not obs.active:
			continue
		if obs.position.y + obs.band_center + obs.band_half < DeepDiveConfig.FISH_Y - 24.0:
			continue
		if obs.position.y >= best_y:
			continue
		best_y = obs.position.y
		var span := obs.passage_span(DeepDiveConfig.FISH_Y)
		if span.x < 0.0:
			line = "%s  layout %.0f" % [obs.asset_label(), obs.gap_x + obs.gap_w * 0.5]
		else:
			var center := (span.x + span.y) * 0.5
			var clear_w := span.y - span.x + DeepDiveConfig.fish_diameter() - DiveObstacle.FORGIVE * 2.0
			line = "%s  open %.0f  clear %.0f  fish %.0f" % [obs.asset_label(), center, clear_w, fish_x]
	return line


# Center of the next opening still ahead of the fish, or -1.
func upcoming_lanes() -> Vector2i:
	var rows: Array[DiveObstacle] = []
	for obs in _live:
		if not obs.active:
			continue
		if obs.position.y + obs.band_center + obs.band_half < DeepDiveConfig.FISH_Y - 24.0:
			continue
		rows.append(obs)
	rows.sort_custom(func(a: DiveObstacle, b: DiveObstacle) -> bool: return a.position.y < b.position.y)
	var first := -1
	var second := -1
	if not rows.is_empty():
		first = rows[0].safe_lane()
	if rows.size() > 1:
		second = rows[1].safe_lane()
	return Vector2i(first, second)


func next_gap_center() -> float:
	var fish_y := DeepDiveConfig.FISH_Y
	var best_y := 100000.0
	var center := -1.0
	for obs in _live:
		if not obs.active:
			continue
		if obs.position.y + obs.band_center + obs.band_half < fish_y - 24.0:
			continue
		if obs.position.y < best_y:
			best_y = obs.position.y
			center = obs.gap_x + obs.gap_w * 0.5
	return center


func course_specs() -> Array[Dictionary]:
	return _specs


func last_travel() -> float:
	if _specs.is_empty():
		return 0.0
	return float(_specs[_specs.size() - 1].get("travel", 0.0))


func final_rock_passed() -> bool:
	if _cursor < _specs.size():
		return false
	for obs in _live:
		if obs != null and obs.active and not obs.passed:
			return false
	return true


func course_scroll() -> float:
	return _scroll


func live_count() -> int:
	return _live.size()


func obstacle_nodes() -> int:
	var count := 0
	for child in get_children():
		if child is DiveObstacle:
			count += 1
	return count


func _spawn_ready() -> void:
	# The opening has to exist before its opaque top reaches the readable
	# line. Tall art extends well above the anchor, so the lookahead is
	# the phone screen plus that crown, not a short pad under the window.
	var limit := maxf(RR.screen_bottom(), Reach.SAFETY_BOTTOM) + 900.0
	while _cursor < _specs.size():
		var spec: Dictionary = _specs[_cursor]
		var screen_y := DeepDiveConfig.FISH_Y + float(spec["travel"]) - _scroll
		if screen_y > limit:
			return
		if _pool.is_empty():
			return
		var obs: DiveObstacle = _pool.pop_back() as DiveObstacle
		obs.place(screen_y)
		obs.present(spec)
		obs.reset_physics_interpolation()
		_live.append(obs)
		_cursor += 1


func _release(obs: DiveObstacle) -> void:
	var idx := _live.find(obs)
	if idx >= 0:
		_live.remove_at(idx)
	obs.deactivate()
	if not _pool.has(obs):
		_pool.append(obs)


func _release_all() -> void:
	for obs in _live.duplicate():
		_release(obs)
	_live.clear()


func editor_present(spec: Dictionary) -> void:
	if not DiveTestMode.engaged():
		return
	prepare()
	DiveAssets.finish()
	_bind_decor()
	visible = true
	_release_all()
	if str(spec.get("kind", "")) == "decor":
		_focus_decor(str(spec.get("decor", "")))
		return
	_restore_decor()
	if _pool.is_empty():
		return
	var obs: DiveObstacle = _pool.pop_back() as DiveObstacle
	obs.place(DeepDiveConfig.FISH_Y + 260.0)
	obs.present(spec)
	obs.reset_physics_interpolation()
	_live.append(obs)
	refresh_debug()


func _focus_decor(id: String) -> void:
	for i in _decor.size():
		var spr := _decor[i]
		var show := DiveAssets.decor_id(i) == id
		spr.visible = show
		if not show or spr.texture == null:
			continue
		spr.position.x = DiveAssets.decor_anchor_x(i, spr.texture, spr.scale.x)


func _restore_decor() -> void:
	_show_decor(true)


func _show_decor(show: bool) -> void:
	for i in _decor.size():
		var spr := _decor[i]
		spr.visible = show
		if not show or spr.texture == null:
			continue
		spr.position.x = DiveAssets.decor_anchor_x(i, spr.texture, spr.scale.x)


func _reset_decor() -> void:
	var span := RR.screen_bottom() + 220.0
	for i in _decor.size():
		_decor_y[i] = 120.0 + float(i) * 130.0
		if _decor_y[i] > span:
			_decor_y[i] = fmod(_decor_y[i], span)
		_decor[i].position.y = roundf(_decor_y[i])


func _tick_decor(step: float) -> void:
	var span := RR.screen_bottom() + 220.0
	for i in _decor.size():
		_decor_y[i] -= step * _decor_speed[i]
		if _decor_y[i] < -80.0:
			_decor_y[i] += span
		_decor[i].position.y = roundf(_decor_y[i])


class _DiveDebugOverlay extends Node2D:
	var field: DiveField

	func _draw() -> void:
		if field:
			field.paint_debug(self)
