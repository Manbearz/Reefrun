class_name SharkCoins
extends Node2D

# Screen-space coins for Shark Attack. They use their own seed, so the shark
# pattern is unchanged. Each coin crosses the visible screen in about 3 seconds.

const POOL := 12
const CROSS_SECS := 3.0
const GAP_MIN := 0.8
const GAP_MAX := 1.5
const COLLECT_X := 28.0
const COLLECT_Y := 58.0
const COIN_SCALE := 0.58
const PARK := Vector2(-800.0, -800.0)
const HARPOON_COIN_CAP := 20

var spawned := 0
var collected := 0

var _pool: Array[Sprite2D] = []
var _live: Array[Sprite2D] = []
var _fresh: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _pattern: Dictionary = {}
var _half := Vector2(25.0, 28.0)
var _speed := RR.VIEW_W / CROSS_SECS
var _clock := 0.0
var _next_spawn := 0.0
var _spawning := false
var _harpoon := false
var _harpoon_lanes := PackedInt32Array()
var _harpoon_base := 0


func setup() -> void:
	if not _pool.is_empty() or not _live.is_empty():
		return
	z_index = 7
	var tex := _coin_tex()
	if tex != null:
		_half = Vector2(float(tex.get_width()), float(tex.get_height())) * COIN_SCALE * 0.5
	for _i in POOL:
		var coin := _make_coin(tex)
		_park(coin)
		add_child(coin)
		_pool.append(coin)


func begin(pattern: Dictionary, course_seed: int, layout_version: int, event_index: int) -> void:
	setup()
	clear()
	_pattern = pattern
	_rng.seed = CourseStreams.mix(course_seed, layout_version, "coin:shark:%d" % maxi(event_index, 1))
	_clock = 0.0
	_next_spawn = _rng.randf_range(0.2, 0.55)
	_spawning = true
	_harpoon = false
	spawned = 0
	collected = 0


func begin_harpoon(course_seed: int, layout_version: int, event_index: int, lanes: PackedInt32Array, lane_base: int) -> void:
	setup()
	clear()
	_harpoon = true
	_harpoon_lanes = lanes
	_harpoon_base = maxi(lane_base, 0)
	_rng.seed = CourseStreams.mix(course_seed, layout_version, "coin:harpoon:%d" % maxi(event_index, 1))
	_clock = 0.0
	_next_spawn = _rng.randf_range(0.2, 0.55)
	_spawning = true
	spawned = 0
	collected = 0


func set_harpoon_lanes(lanes: PackedInt32Array) -> void:
	_harpoon_lanes = lanes


func stop_spawning() -> void:
	_spawning = false


func clear() -> void:
	_spawning = false
	_harpoon = false
	for coin in _live:
		_park(coin)
		if not _pool.has(coin):
			_pool.append(coin)
	_live.clear()
	_fresh.clear()


func live_count() -> int:
	return _live.size()


func tick(delta: float, player: Node, shark_clock: float, sharks: Array) -> int:
	var gained := 0
	var step := maxf(delta, 0.0)
	_clock += step
	var i := _live.size() - 1
	while i >= 0:
		var coin := _live[i]
		if coin == null or not is_instance_valid(coin):
			_live.remove_at(i)
			i -= 1
			continue
		if _fresh.has(coin):
			_arm(coin)
			_fresh.erase(coin)
		else:
			coin.position.x -= _speed * step
		if _can_collect(player, coin):
			_retire(coin, i)
			collected += 1
			gained += 1
		elif coin.position.x < -_half.x:
			_retire(coin, i)
		i -= 1
	if _spawning and not _harpoon and _clock + 0.0001 >= _next_spawn:
		_spawn_one(shark_clock, sharks)
		_next_spawn = _clock + _rng.randf_range(GAP_MIN, GAP_MAX)
	return gained


func tick_harpoon(delta: float, player: Node, harpoon_clock: float, _spears: Array = []) -> int:
	var gained := 0
	var step := maxf(delta, 0.0)
	_clock += step
	var i := _live.size() - 1
	while i >= 0:
		var coin := _live[i]
		if coin == null or not is_instance_valid(coin):
			_live.remove_at(i)
			i -= 1
			continue
		if _fresh.has(coin):
			_arm(coin)
			_fresh.erase(coin)
		else:
			coin.position.x -= _speed * step
		if _can_collect(player, coin):
			_retire(coin, i)
			collected += 1
			gained += 1
		elif coin.position.x < -_half.x:
			_retire(coin, i)
		i -= 1
	if _spawning and _harpoon and spawned < HARPOON_COIN_CAP and _clock + 0.0001 >= _next_spawn:
		var before := spawned
		_spawn_harpoon(harpoon_clock)
		if spawned > before:
			_next_spawn = _clock + _rng.randf_range(GAP_MIN, GAP_MAX)
		else:
			_next_spawn = _clock + 0.12
	return gained


func _spawn_one(shark_clock: float, sharks: Array) -> void:
	if _pool.is_empty():
		return
	var spawn_x := RR.VIEW_W + _half.x + 6.0
	# A new coin waits one tick before it is armed and another before it moves.
	var delay := 2.0 / 60.0
	var arrive := shark_clock + delay + maxf(spawn_x - RR.PLAYER_X, 1.0) / maxf(_speed, 1.0)
	var y := _pick_y(arrive, spawn_x, sharks)
	if y < 0.0:
		return
	var coin: Sprite2D = _pool.pop_back()
	coin.visible = false
	coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	coin.position = Vector2(spawn_x, y)
	coin.reset_physics_interpolation()
	coin.visible = true
	_fresh[coin] = true
	_live.append(coin)
	spawned += 1


func _spawn_harpoon(harpoon_clock: float) -> void:
	if _pool.is_empty():
		return
	var spawn_x := RR.VIEW_W + _half.x + 6.0
	var delay := 2.0 / 60.0
	var arrive := harpoon_clock + delay + maxf(spawn_x - RR.PLAYER_X, 1.0) / maxf(_speed, 1.0)
	var y := _pick_harpoon_y(arrive)
	if y < 0.0:
		return
	var coin: Sprite2D = _pool.pop_back()
	coin.visible = false
	coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	coin.position = Vector2(spawn_x, y)
	coin.reset_physics_interpolation()
	coin.visible = true
	_fresh[coin] = true
	_live.append(coin)
	spawned += 1


func _pick_harpoon_y(arrive: float) -> float:
	var reach := COLLECT_X / maxf(_speed, 1.0) + 0.08
	var lane := _harpoon_lane_at(arrive)
	if lane < 0:
		return -1.0
	if _harpoon_lane_at(arrive - reach) != lane or _harpoon_lane_at(arrive + reach) != lane:
		return -1.0
	var band := RR.harpoon_band()
	var height := RR.harpoon_lane_height()
	var top := band.x + height * float(lane) + COLLECT_Y
	var bottom := band.x + height * float(lane + 1) - COLLECT_Y
	top = maxf(top, RR.PLAY_TOP + _half.y)
	bottom = minf(bottom, RR.screen_bottom() - _half.y)
	if bottom - top < 8.0:
		return -1.0
	for _try in 8:
		var y := _rng.randf_range(top, bottom)
		if _crowded(y) and _rng.randf() < 0.7:
			continue
		return y
	return (top + bottom) * 0.5


func _harpoon_lane_at(t: float) -> int:
	var cycle := RR.HARPOON_WARN + EventRotation.HARPOON_FLIGHT
	var shot := int(floor(maxf(t, 0.0) / maxf(cycle, 0.01)))
	var index := _harpoon_base + shot
	if index < 0 or index >= _harpoon_lanes.size():
		return -1
	return int(_harpoon_lanes[index])


func _pick_y(arrive: float, spawn_x: float, sharks: Array) -> float:
	var bands := _safe_bands(arrive)
	if bands.is_empty():
		return -1.0
	for _try in 8:
		var band: Vector2 = bands[_rng.randi_range(0, bands.size() - 1)]
		if band.y - band.x < 8.0:
			continue
		var y := _rng.randf_range(band.x, band.y)
		if _crowded(y) and _rng.randf() < 0.7:
			continue
		if _inside_shark(spawn_x, y, sharks):
			continue
		return y
	var best := bands[0]
	for band in bands:
		if band.y - band.x > best.y - best.x:
			best = band
	var fallback := (best.x + best.y) * 0.5
	if _inside_shark(spawn_x, fallback, sharks):
		return -1.0
	return fallback


func _safe_bands(arrive: float) -> Array[Vector2]:
	var attacks: Array = _pattern.get("attacks", [])
	var top := RR.PLAY_TOP + _half.y
	var bottom := RR.screen_bottom() - _half.y
	var bands: Array[Vector2] = []
	# Keep the coin in a gap for the whole time it can be collected, not only
	# at the instant its center reaches the fish.
	var reach := COLLECT_X / maxf(_speed, 1.0) + 0.05
	var gaps := _openings_during(arrive - reach, arrive + reach, attacks)
	if gaps.is_empty():
		if _threatened_during(arrive - reach, arrive + reach, attacks):
			return bands
		bands.append(Vector2(top, bottom))
		return bands
	for gap in gaps:
		var lo := maxf(gap.x + 8.0, top)
		var hi := minf(gap.y - 8.0, bottom)
		if hi - lo >= 8.0:
			bands.append(Vector2(lo, hi))
	return bands


func _threatened_during(t0: float, t1: float, attacks: Array) -> bool:
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		var pass_at := SharkPattern.pass_time(launch, speed) - 0.04
		var clear_at := SharkPattern.clear_time(launch, speed) + 0.02
		if t1 >= pass_at and t0 <= clear_at:
			return true
	return false


func _openings_during(t0: float, t1: float, attacks: Array) -> Array[Vector2]:
	var clear := SharkPattern.hit_half()
	var blocked: Array[Vector2] = []
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		var pass_at := SharkPattern.pass_time(launch, speed) - 0.04
		var clear_at := SharkPattern.clear_time(launch, speed) + 0.02
		if t1 < pass_at or t0 > clear_at:
			continue
		var y := float(attack.get("y", 0.0))
		blocked.append(Vector2(y - clear, y + clear))
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var gaps: Array[Vector2] = []
	var cursor := RR.PLAY_TOP
	var bottom := RR.screen_bottom()
	for band in blocked:
		if band.x - cursor >= SharkPattern.OPEN_MIN:
			gaps.append(Vector2(cursor, band.x))
		cursor = maxf(cursor, band.y)
	if bottom - cursor >= SharkPattern.OPEN_MIN:
		gaps.append(Vector2(cursor, bottom))
	return gaps


func _inside_shark(x: float, y: float, sharks: Array) -> bool:
	for shark in sharks:
		if shark == null or not shark.visible:
			continue
		if absf(shark.position.x - x) > SharkPattern.BODY_HALF_W + _half.x:
			continue
		if absf(shark.position.y - y) <= SharkPattern.BODY_HALF_H + _half.y:
			return true
	return false


func _crowded(y: float) -> bool:
	for coin in _live:
		if coin != null and absf(coin.position.y - y) < 70.0:
			return true
	return false


func _can_collect(player: Node, coin: Sprite2D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.get("alive") != true or player.get("is_player") != true:
		return false
	if absf(coin.position.x - player.position.x) > COLLECT_X:
		return false
	return absf(coin.position.y - player.position.y) <= COLLECT_Y


func _retire(coin: Sprite2D, index: int) -> void:
	_live.remove_at(index)
	_fresh.erase(coin)
	_park(coin)
	if not _pool.has(coin):
		_pool.append(coin)


func _make_coin(tex: Texture2D) -> Sprite2D:
	var coin := Sprite2D.new()
	coin.texture = tex
	coin.centered = true
	coin.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	coin.scale = Vector2.ONE * COIN_SCALE
	coin.z_index = 7
	coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return coin


func _park(coin: Sprite2D) -> void:
	coin.visible = false
	coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	coin.position = PARK
	coin.reset_physics_interpolation()


func _arm(coin: Sprite2D) -> void:
	coin.reset_physics_interpolation()
	coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	coin.reset_physics_interpolation()


func _coin_tex() -> Texture2D:
	var sprites := get_node_or_null("/root/Sprites")
	if sprites != null and sprites.has_method("tex"):
		return sprites.tex("coin")
	return load("res://assets/sprites/coin.png") as Texture2D
