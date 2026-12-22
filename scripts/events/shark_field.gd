class_name SharkField
extends Node2D

signal local_eaten

const POOL := SharkPattern.POOL
const TEX_PATHS: PackedStringArray = [
	"res://assets/shark_attack/shark_purple.png",
	"res://assets/shark_attack/shark_blue.png",
	"res://assets/shark_attack/shark_orange.png",
]
const WARN_PATH := "res://assets/shark_attack/warning.png"

var _sharks: Array[SharkBody] = []
var _warnings: Array[WarnMark] = []
var _textures: Array[Texture2D] = []
var _warn_tex: Texture2D
var _pattern: Dictionary = {}
var _clock := 0.0
var _running := false
var _ate := false
var _eat_left := 0.0
var _eat_fish: Node = null
var _eat_shark: SharkBody = null
var _eat_from := Vector2.ZERO
var _eat_scale := Vector2.ONE
var _warned: Dictionary = {}
var _passed: Dictionary = {}
var _passes_taken := 0
var _pass_due := false
var _prev_x: PackedFloat32Array = PackedFloat32Array()
var _spent: Dictionary = {}
var debug_draw := false
var show_lanes := false
var _banner: CanvasLayer
var _title: Label
var _warmed := false


func setup() -> void:
	if not _sharks.is_empty():
		return
	z_index = 24
	_load_art()
	for i in POOL:
		var shark := SharkBody.new()
		shark.park()
		add_child(shark)
		_sharks.append(shark)
		_prev_x.append(-800.0)
		var warn := WarnMark.new()
		warn.texture = _warn_tex
		warn.park()
		add_child(warn)
		_warnings.append(warn)
	_banner = CanvasLayer.new()
	_banner.layer = 28
	_banner.visible = false
	add_child(_banner)
	_title = Label.new()
	_title.position = Vector2(0, 42)
	_title.size = Vector2(RR.VIEW_W, 36)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	_title.add_theme_font_size_override("font_size", 22)
	_title.text = "SHARK ATTACK"
	_banner.add_child(_title)
	_prewarm()


func show_title() -> void:
	setup()
	if _banner:
		_banner.visible = true


func begin(pattern: Dictionary) -> void:
	setup()
	_pattern = pattern
	_clock = 0.0
	_running = true
	if _banner:
		_banner.visible = false
	_ate = false
	_eat_left = 0.0
	_restore_eaten()
	_eat_fish = null
	_eat_shark = null
	_warned = {}
	_passed = {}
	_passes_taken = 0
	_pass_due = false
	_spent = {}
	for i in _sharks.size():
		_park_shark(i)
		_park_warning(i)


func stop() -> void:
	_running = false
	_eat_left = 0.0
	_restore_eaten()
	if _banner:
		_banner.visible = false
	for i in _sharks.size():
		_park_shark(i)
		_park_warning(i)


func preview_eat(fish: Node) -> void:
	setup()
	if _sharks.is_empty() or fish == null:
		return
	var shark := _sharks[0]
	shark.place_hidden(Vector2(RR.PLAYER_X + 36.0, fish.position.y), _textures[0], 0.0, debug_draw, 1.0)
	shark.reveal()
	_on_hit(fish, shark)


func tick(delta: float, fish: Array) -> void:
	var started := Time.get_ticks_usec()
	if _eat_left > 0.0:
		_advance_eat(delta)
		_note(started)
		return
	if not _running:
		_note(started)
		return
	_clock += delta
	_pass_due = false
	var attacks: Array = _pattern.get("attacks", [])
	var fish_x := _fish_x(fish)
	for i in attacks.size():
		_present_attack(i, attacks[i], fish, fish_x)
	if _pass_due:
		_sfx("play_shark_pass")
	for i in _sharks.size():
		if i >= attacks.size():
			_park_shark(i)
			_park_warning(i)
	if show_lanes or debug_draw:
		queue_redraw()
	_note(started)


func finished() -> bool:
	if not _running or _ate:
		return false
	return _clock >= float(_pattern.get("duration", 0.0))


# Sharks that have crossed the fish since the last call. A later death does
# not rewind passes already taken, and the same shark is never returned twice.
func take_new_passes() -> int:
	var gained := _passed.size() - _passes_taken
	if gained < 0:
		gained = 0
	_passes_taken = _passed.size()
	return gained


func _draw() -> void:
	if not show_lanes and not debug_draw:
		return
	var lanes: PackedFloat32Array = _pattern.get("lanes", SharkPattern.attack_ys())
	for lane_y in lanes:
		draw_line(Vector2(0.0, lane_y), Vector2(RR.VIEW_W, lane_y), Color(0.4, 0.85, 1.0, 0.28), 1.0)
	var attacks: Array = _pattern.get("attacks", [])
	for attack in attacks:
		var y := float(attack.get("y", 0.0))
		draw_line(Vector2(RR.VIEW_W - 18.0, y), Vector2(RR.VIEW_W, y), Color(1.0, 0.85, 0.3, 0.8), 2.0)
	if debug_draw:
		_draw_openings(attacks)


func _draw_openings(attacks: Array) -> void:
	# Collision bands and the openings a fish can still use at this moment.
	var clear := SharkPattern.hit_half()
	for attack in attacks:
		var launch := float(attack.get("launch", 0.0))
		var speed := float(attack.get("speed", 1.0))
		if _clock + 0.001 < launch or _clock > SharkPattern.clear_time(launch, speed):
			continue
		var y := float(attack.get("y", 0.0))
		draw_rect(
			Rect2(RR.PLAYER_X - SharkPattern.BODY_HALF_W, y - SharkPattern.BODY_HALF_H, SharkPattern.BODY_HALF_W * 2.0, SharkPattern.BODY_HALF_H * 2.0),
			Color(1.0, 0.35, 0.28, 0.35),
			false,
			2.0
		)
		draw_rect(
			Rect2(8.0, y - clear, RR.VIEW_W - 16.0, clear * 2.0),
			Color(1.0, 0.45, 0.2, 0.12),
			true
		)
	for gap in SharkPattern.openings_at(_clock, attacks):
		draw_rect(Rect2(0.0, gap.x, RR.VIEW_W, gap.y - gap.x), Color(0.35, 1.0, 0.55, 0.16), true)
		draw_rect(Rect2(RR.PLAYER_X - 28.0, gap.x, 56.0, gap.y - gap.x), Color(0.35, 1.0, 0.55, 0.28), true)


func _present_attack(index: int, attack: Dictionary, fish: Array, fish_x: float) -> void:
	var launch := float(attack.get("launch", 0.0))
	var warn_at := float(attack.get("warn_at", launch))
	var speed := float(attack.get("speed", 400.0))
	var y := float(attack.get("y", 0.0))
	var color := clampi(int(attack.get("color", 0)), 0, _textures.size() - 1)
	if index >= _sharks.size():
		return
	var shark := _sharks[index]
	var warn := _warnings[index]
	if _spent.has(index):
		_park_shark(index)
		_park_warning(index)
		return
	if _clock < warn_at:
		_park_shark(index)
		_park_warning(index)
		return
	var flown := 0.0
	var x := SharkPattern.SPAWN_X
	if _clock >= launch:
		flown = (_clock - launch) * speed
		x = SharkPattern.SPAWN_X - flown
	# Keep the warning up until the shark's nose reaches the visible edge.
	var nose := x - SharkPattern.DRAWN_HALF_W
	if _clock < launch or nose > RR.VIEW_W + 6.0:
		_show_warning(warn, y)
		if not _warned.has(index):
			_warned[index] = true
			_sfx("play_shark_warn")
	else:
		_hide_warning(index)
	if _clock < launch:
		_park_shark(index)
		_prev_x[index] = SharkPattern.SPAWN_X
		return
	var prev := _prev_x[index]
	if x < SharkPattern.DESPAWN_X:
		_spent[index] = true
		_park_shark(index)
		_prev_x[index] = x
		return
	if not shark.visible:
		# Hidden placement, then one drawn frame with interpolation off.
		# The next tick turns interpolation on from this pose, so the pooled
		# shark never blends out of the parking spot across the top-left.
		shark.place_hidden(Vector2(x, y), _textures[color], _clock, debug_draw, 1.0)
		shark.reveal()
	else:
		shark.position = Vector2(x, y)
		shark.show_shark(_textures[color], _clock, debug_draw, 1.0)
		shark.arm_interp()
	if not _passed.has(index) and prev > fish_x and x <= fish_x:
		_passed[index] = true
		_pass_due = true
	for body in fish:
		if body == null or not _alive(body):
			continue
		if not SharkPattern.body_hits(prev, x, y, body.position.x, body.position.y):
			continue
		_on_hit(body, shark)
		break
	_prev_x[index] = x


func _on_hit(body: Node, shark: SharkBody) -> void:
	var local: bool = body.get("is_player") == true
	if not local:
		if body.has_method("kill"):
			body.kill()
		return
	if _ate:
		return
	_ate = true
	_eat_fish = body
	_eat_shark = shark
	_eat_left = 0.34
	_eat_from = body.position
	_eat_scale = body.scale
	if body.get("swim_lock") != null:
		body.swim_lock = true
	_sfx("play_shark_gulp")


func _advance_eat(delta: float) -> void:
	_eat_left = maxf(_eat_left - delta, 0.0)
	var portion := 1.0 - _eat_left / 0.34
	if _eat_fish != null and is_instance_valid(_eat_fish):
		var mouth := _eat_from
		if _eat_shark != null:
			mouth = _eat_shark.position + Vector2(-SharkPattern.BODY_HALF_W * 0.45, 8.0)
			_eat_shark.show_shark(_eat_shark.texture_now(), _clock + portion, debug_draw, 1.0 + sin(portion * PI) * 0.06)
		_eat_fish.position = _eat_from.lerp(mouth, portion)
		_eat_fish.scale = _eat_scale * lerpf(1.0, 0.15, portion)
		_eat_fish.modulate.a = lerpf(1.0, 0.2, portion)
	if _eat_left > 0.0:
		return
	if _eat_fish != null and _alive(_eat_fish):
		_eat_fish.modulate.a = 0.0
		if _eat_fish.has_method("kill"):
			_eat_fish.kill()
		local_eaten.emit()
	_eat_fish = null


func _restore_eaten() -> void:
	if _eat_fish == null or not is_instance_valid(_eat_fish):
		return
	_eat_fish.scale = _eat_scale
	_eat_fish.modulate.a = 1.0


func _fish_x(fish: Array) -> float:
	for body in fish:
		if body != null and body.get("is_player") == true:
			return body.position.x
	return RR.PLAYER_X


func _alive(body: Node) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if "alive" in body:
		return body.alive == true
	return true


func _sfx(method: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method(method):
		sfx.call(method)


func _note(started: int) -> void:
	EventLab.note_tick(int(Time.get_ticks_usec() - started))


func _load_art() -> void:
	_textures.clear()
	for path in TEX_PATHS:
		var tex := load(path) as Texture2D
		_textures.append(tex)
	_warn_tex = load(WARN_PATH) as Texture2D


func _park_shark(index: int) -> void:
	_sharks[index].park()
	_prev_x[index] = -800.0


func _show_warning(warn: WarnMark, y: float) -> void:
	var at := Vector2(RR.VIEW_W - 58.0, y)
	if not warn.visible:
		warn.place_hidden(at)
		warn.reveal()
	else:
		if warn.position != at:
			warn.position = at
		warn.arm_interp()
	warn.pulse(_clock)


func _hide_warning(index: int) -> void:
	var warn := _warnings[index]
	if not warn.visible and warn.position.x < -100.0:
		return
	warn.park()


func _park_warning(index: int) -> void:
	_hide_warning(index)


func visible_near_origin() -> bool:
	for shark in _sharks:
		if shark.visible and absf(shark.position.x) < 24.0 and absf(shark.position.y) < 24.0:
			return true
	for warn in _warnings:
		if warn.visible and absf(warn.position.x) < 24.0 and absf(warn.position.y) < 24.0:
			return true
	return false


func _prewarm() -> void:
	if _warmed:
		return
	_warmed = true
	for i in _textures.size():
		var shark := _sharks[i]
		shark.place_hidden(Vector2(-900.0, -900.0), _textures[i], 0.0, true, 1.0)
	var warn := _warnings[0]
	warn.place_hidden(Vector2(-900.0, -900.0))
	warn.pulse(0.0)
	for i in _sharks.size():
		_park_shark(i)
		_park_warning(i)


class WarnMark extends Sprite2D:
	func _init() -> void:
		centered = true
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		z_index = 2
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	func park() -> void:
		visible = false
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		hold_still()
		position = Vector2(-800.0, -800.0)
		reset_physics_interpolation()

	func place_hidden(at: Vector2) -> void:
		visible = false
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		position = at
		hold_still()
		reset_physics_interpolation()

	func reveal() -> void:
		reset_physics_interpolation()
		visible = true

	func arm_interp() -> void:
		if physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_ON:
			return
		reset_physics_interpolation()
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
		reset_physics_interpolation()

	func hold_still() -> void:
		if texture == null:
			return
		var drawn := SharkPattern.WARN_H / maxf(float(texture.get_height()), 1.0)
		scale = Vector2.ONE * drawn
		modulate = Color(1.0, 1.0, 1.0, 1.0)
		rotation = 0.0

	func pulse(clock: float) -> void:
		hold_still()
		# Opacity only. Scale stays fixed so the mark does not grow or shrink.
		modulate.a = 0.78 + 0.22 * (0.5 + 0.5 * sin(clock * 6.0))


class SharkBody extends Node2D:
	var _sprite: Sprite2D
	var _wake: Node2D
	var _debug := false
	var _clock := 0.0
	var _tex: Texture2D

	func _init() -> void:
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_wake = Node2D.new()
		_wake.z_index = -1
		_wake.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_wake)
		_sprite = Sprite2D.new()
		_sprite.centered = true
		_sprite.flip_h = true
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_sprite)

	func texture_now() -> Texture2D:
		return _tex

	func set_interp(on: bool) -> void:
		var mode := Node.PHYSICS_INTERPOLATION_MODE_ON if on else Node.PHYSICS_INTERPOLATION_MODE_OFF
		physics_interpolation_mode = mode
		if _sprite:
			_sprite.physics_interpolation_mode = mode
		if _wake:
			_wake.physics_interpolation_mode = mode

	func park() -> void:
		# Hide every drawn part before the pooled node moves.
		visible = false
		hide_drawn()
		set_interp(false)
		if _sprite:
			_sprite.position = Vector2.ZERO
			_sprite.rotation = 0.0
			_sprite.scale = Vector2.ONE
		position = Vector2(-800.0, -800.0)
		reset_physics_interpolation()
		if _sprite:
			_sprite.reset_physics_interpolation()
		if _wake:
			_wake.reset_physics_interpolation()

	func place_hidden(at: Vector2, tex: Texture2D, clock: float, draw_debug: bool, gulp: float) -> void:
		visible = false
		hide_drawn()
		set_interp(false)
		position = at
		show_shark(tex, clock, draw_debug, gulp)
		reset_physics_interpolation()
		if _sprite:
			_sprite.reset_physics_interpolation()
		if _wake:
			_wake.reset_physics_interpolation()

	func reveal() -> void:
		reset_physics_interpolation()
		if _sprite:
			_sprite.reset_physics_interpolation()
		visible = true

	func arm_interp() -> void:
		if physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_ON:
			return
		reset_physics_interpolation()
		if _sprite:
			_sprite.reset_physics_interpolation()
		set_interp(true)
		reset_physics_interpolation()
		if _sprite:
			_sprite.reset_physics_interpolation()

	func hide_drawn() -> void:
		if _sprite:
			_sprite.visible = false
		if _wake:
			_wake.visible = false

	func show_shark(tex: Texture2D, clock: float, draw_debug: bool, gulp: float) -> void:
		_tex = tex
		_clock = clock
		_debug = draw_debug
		_sprite.visible = true
		_wake.visible = true
		if _sprite.texture != tex:
			_sprite.texture = tex
		var tall := 1.0
		if tex != null:
			tall = SharkPattern.DRAW_H / maxf(float(tex.get_height()), 1.0)
		_sprite.scale = Vector2(tall * gulp, tall * gulp)
		_sprite.rotation = sin(clock * 7.0) * 0.035
		_sprite.position = Vector2(0.0, sin(clock * 7.0) * 2.0)
		queue_redraw()
		_wake.queue_redraw()

	func _draw() -> void:
		# A light wake sits behind the tail. It is not part of the hit box.
		var sway := sin(_clock * 7.0)
		draw_circle(Vector2(78.0, 6.0 + sway * 3.0), 7.0, Color(0.75, 0.92, 1.0, 0.22))
		draw_circle(Vector2(98.0, -4.0 - sway * 2.0), 5.0, Color(0.7, 0.9, 1.0, 0.16))
		draw_circle(Vector2(116.0, 5.0 + sway * 2.0), 3.5, Color(0.8, 0.95, 1.0, 0.12))
		if _debug:
			draw_rect(
				Rect2(-SharkPattern.BODY_HALF_W, -SharkPattern.BODY_HALF_H, SharkPattern.BODY_HALF_W * 2.0, SharkPattern.BODY_HALF_H * 2.0),
				Color(1, 0.4, 0.3, 0.7),
				false,
				1.5
			)
