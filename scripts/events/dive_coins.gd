class_name DiveCoins
extends Node2D

# Coins fixed to the dive course. They rise with the same scroll as the
# obstacles, and their places come from a coin stream that never touches
# obstacle generation.

const POOL := 16
const COLLECT_X := 28.0
const COLLECT_Y := 46.0
const COIN_SCALE := 0.58
const PARK := Vector2(-800.0, -800.0)
const COUNT_MIN := 15
const COUNT_MAX := 20
# Keep a coin off an obstacle unless its travel is clearly past that body.
const NEAR_TRAVEL := 220.0

var spawned := 0
var collected := 0

var _pool: Array[Sprite2D] = []
var _live: Array[Sprite2D] = []
var _fresh: Dictionary = {}
var _plan: Array[Vector2] = []
var _next := 0
var _half := Vector2(25.0, 28.0)
var _active := false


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


func begin(specs: Array, course_seed: int, layout_version: int, dive_number: int) -> void:
	setup()
	clear()
	_plan = _make_plan(specs, course_seed, layout_version, dive_number)
	_next = 0
	_active = true
	spawned = 0
	collected = 0


func stop_spawning() -> void:
	_active = false


func clear() -> void:
	_active = false
	_plan.clear()
	_next = 0
	for coin in _live:
		_park(coin)
		if not _pool.has(coin):
			_pool.append(coin)
	_live.clear()
	_fresh.clear()


func live_count() -> int:
	return _live.size()


func plan_count() -> int:
	return _plan.size()


func tick(delta: float, player: Node, scroll: float, collect: bool) -> int:
	var gained := 0
	_spawn_ready(scroll)
	var i := _live.size() - 1
	while i >= 0:
		var coin := _live[i]
		if coin == null or not is_instance_valid(coin):
			_live.remove_at(i)
			i -= 1
			continue
		var travel := float(coin.get_meta("travel", 0.0))
		var y := DeepDiveConfig.FISH_Y + travel - scroll
		if _fresh.has(coin):
			coin.position.y = y
			_arm(coin)
			_fresh.erase(coin)
		else:
			coin.position.y = y
		if collect and _can_collect(player, coin):
			_retire(coin, i)
			collected += 1
			gained += 1
		elif coin.position.y < -_half.y:
			_retire(coin, i)
		i -= 1
	return gained


func _spawn_ready(scroll: float) -> void:
	var limit := RR.screen_bottom() + _half.y + 8.0
	while _next < _plan.size() and not _pool.is_empty():
		var spot: Vector2 = _plan[_next]
		var y := DeepDiveConfig.FISH_Y + spot.y - scroll
		if y > limit:
			return
		_next += 1
		if y < -_half.y:
			continue
		var coin: Sprite2D = _pool.pop_back()
		coin.visible = false
		coin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		coin.position = Vector2(spot.x, y)
		coin.set_meta("travel", spot.y)
		coin.reset_physics_interpolation()
		coin.visible = true
		_fresh[coin] = true
		_live.append(coin)
		spawned += 1


func _make_plan(specs: Array, course_seed: int, layout_version: int, dive_number: int) -> Array[Vector2]:
	var rng := CourseStreams.rng(course_seed, layout_version, "coin:dive:%d" % maxi(dive_number, 1))
	var count := rng.randi_range(COUNT_MIN, COUNT_MAX)
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var start := speed * 1.1
	var finish := speed * (DeepDiveConfig.DURATION - 0.8)
	var plan: Array[Vector2] = []
	var cursor := start
	for i in count:
		var remain := count - i
		var room := maxf(finish - cursor, 1.0)
		var step := room / float(remain)
		var travel := cursor + rng.randf_range(step * 0.25, step * 0.85)
		travel = clampf(travel, start, finish)
		var x := _pick_x(rng, travel, specs)
		if x >= 0.0:
			plan.append(Vector2(x, travel))
		cursor = travel + speed * 0.35
	return plan


func _pick_x(rng: RandomNumberGenerator, travel: float, specs: Array) -> float:
	var gap := _gap_at(travel, specs)
	var lo := 28.0 + _half.x
	var hi := RR.VIEW_W - 28.0 - _half.x
	if gap.y > gap.x:
		lo = maxf(lo, gap.x + _half.x + 4.0)
		hi = minf(hi, gap.y - _half.x - 4.0)
	if hi - lo < 8.0:
		return -1.0
	return rng.randf_range(lo, hi)


func _gap_at(travel: float, specs: Array) -> Vector2:
	var lo := 0.0
	var hi := RR.VIEW_W
	var found := false
	for spec in specs:
		if absf(float(spec.get("travel", 0.0)) - travel) > NEAR_TRAVEL:
			continue
		var gap_x := float(spec.get("gap_x", 0.0))
		var gap_w := float(spec.get("gap_w", 0.0))
		if not found:
			lo = gap_x
			hi = gap_x + gap_w
			found = true
		else:
			lo = maxf(lo, gap_x)
			hi = minf(hi, gap_x + gap_w)
	if not found:
		return Vector2(0.0, RR.VIEW_W)
	return Vector2(lo, hi)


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
