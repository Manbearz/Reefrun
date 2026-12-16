extends Node

## Cosmetic run announcements. Nothing here touches physics, collision, or scoring.

const BANNER_PB := "pb"
const BANNER_LAST := "last"
const BANNER_SEC := 2.0
const PULSE_SEC := 0.46
const SCORE_GOLD := Color(1.0, 0.84, 0.38, 1.0)
# Below the reef art (pipes at 12, harpoons at 22) so a burst or crown
# cannot cover a hazard. Empty water still shows them.
const GOLD_AMOUNT := 16
const BUBBLE_AMOUNT := 12

var _host: Node
var _player: Node2D
var _hud: CanvasLayer
var _score: Control
var _pb_line: Control
var _last_line: Control
var _crown: Sprite2D
var _gold_fx: CPUParticles2D
var _bubbles: CPUParticles2D
var _gold_tex: Texture2D
var _bubble_tex: Texture2D
var _queue: Array[String] = []
var _active := ""
var _banner_t := 0.0
var _pulse_t := -1.0
var _gold := false
var _records := false
var _prior := 0
var _pb_done := false
var _last_done := false
var _ready_fx := false


func setup(host: Node) -> void:
	_host = host
	_player = host.get("player") as Node2D
	_hud = host.get("hud") as CanvasLayer
	if _hud:
		_score = _hud.get("score_text") as Control
	_gold_tex = _soft_dot(Color(1.0, 0.8, 0.28))
	_bubble_tex = _soft_dot(Color(0.62, 0.92, 1.0))
	_crown = Sprite2D.new()
	_crown.name = "RunCrown"
	_crown.centered = true
	_crown.texture = Sprites.tex("crown_gold")
	_crown.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_crown.z_index = 11
	_crown.z_as_relative = false
	_crown.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_crown.visible = false
	add_child(_crown)
	_fit_crown()
	_gold_fx = _make_burst("GoldBurst", _gold_tex, GOLD_AMOUNT, _gold_ramp(), 14.0, 32.0, 12.0, 4)
	add_child(_gold_fx)
	_bubbles = _make_burst("BubbleBurst", _bubble_tex, BUBBLE_AMOUNT, _bubble_ramp(), 8.0, 18.0, 0.0, -1)
	if _hud:
		_hud.add_child(_bubbles)
	else:
		add_child(_bubbles)
	_warm_burst(_gold_fx)
	_warm_burst(_bubbles)
	if _hud:
		_pb_line = _make_line("PersonalBestBanner", "NEW PERSONAL BEST!")
		_last_line = _make_line("LastFishBanner", "LAST FISH STANDING!")
		_hud.add_child(_pb_line)
		_hud.add_child(_last_line)
	_ready_fx = true
	_reset_fx()


func on_run_started() -> void:
	_pb_done = false
	_last_done = false
	_records = false
	_prior = 0
	_reset_fx()
	if _host == null:
		return
	var session := _host.get_node_or_null("/root/GameSession")
	if session == null:
		return
	var mode := str(session.match_mode)
	var practice := bool(session.practice_daily)
	_records = (
		not practice
		and not DiveTestMode.engaged()
		and (mode == "daily" or mode == "unlimited")
	)
	if _records and session.has_method("personal_best_for"):
		_prior = int(session.personal_best_for(mode))


func observe(score: int, swimming: int, player_alive: bool) -> void:
	if not _ready_fx or not _records:
		return
	# A first finish establishes the record. Celebrate only a later best.
	if not _pb_done and _prior > 0 and score > _prior:
		_pb_done = true
		_enqueue(BANNER_PB)
		_gold = true
		_pulse_t = 0.0
		_emit(_bubbles, _bubble_at())
		_play("play_new_best")
	# swimming is the same counter the HUD uses. One means this fish is the last.
	if not _last_done and player_alive and swimming == 1:
		_last_done = true
		_enqueue(BANNER_LAST)
		_place_crown()
		if _player:
			_emit(_gold_fx, _player.global_position)
		_play("play_last_fish")


func showed_personal_best() -> bool:
	return _pb_done


func active_announcement() -> String:
	if _active == BANNER_PB:
		return "NEW PERSONAL BEST!"
	if _active == BANNER_LAST:
		return "LAST FISH STANDING!"
	return ""


func queued_announcements() -> int:
	return _queue.size()


func visible_banner_count() -> int:
	var n := 0
	if _pb_line != null and _pb_line.visible:
		n += 1
	if _last_line != null and _last_line.visible:
		n += 1
	return n


func banner_scale() -> float:
	var line := _active_line()
	if line == null:
		return 1.0
	return line.scale.x


func banner_alpha() -> float:
	var line := _active_line()
	if line == null:
		return 0.0
	return line.modulate.a


func mount_result(host: Node, left: float, top: float, width: float, gap: float, saved_best: bool) -> void:
	_active = ""
	_queue.clear()
	_hide_banners()
	if host == null or gap < 11.0:
		return
	if not _pb_done and not (saved_best and _prior > 0):
		return
	var line := SpriteText.new()
	line.name = "PersonalBestMark"
	line.position = Vector2(left, top)
	line.configure(
		"NEW PERSONAL BEST!",
		minf(14.0, gap - 1.0),
		Vector2(maxf(width, 1.0), gap),
		HORIZONTAL_ALIGNMENT_CENTER,
		false,
		true,
		1.02,
		true
	)
	line.modulate = Palette.GOLD
	host.add_child(line)


func _process(delta: float) -> void:
	if not _ready_fx:
		return
	var step := maxf(delta, 0.0)
	_place_lines()
	_place_crown()
	if _active != "":
		_banner_t += step
		if _banner_t >= BANNER_SEC:
			_active = ""
	if _active == "" and not _queue.is_empty():
		_active = str(_queue.pop_front())
		# Count the frame that starts the line, so it is already fading in.
		_banner_t = step
	_apply_banner()
	_tick_pulse(step)


func _enqueue(which: String) -> void:
	if which == _active or _queue.has(which):
		return
	_queue.append(which)


func _reset_fx() -> void:
	_queue.clear()
	_active = ""
	_banner_t = 0.0
	_pulse_t = -1.0
	_gold = false
	_hide_banners()
	if _crown:
		_crown.visible = false
	if _gold_fx:
		_gold_fx.emitting = false
	if _bubbles:
		_bubbles.emitting = false
	if _score:
		_score.scale = Vector2.ONE
		_score.modulate = Color.WHITE
		_score.pivot_offset = _score.size * 0.5
	_place_lines()


func _hide_banners() -> void:
	if _pb_line:
		_pb_line.visible = false
		_pb_line.scale = Vector2.ONE
	if _last_line:
		_last_line.visible = false
		_last_line.scale = Vector2.ONE


func _active_line() -> Control:
	if _active == BANNER_PB:
		return _pb_line
	if _active == BANNER_LAST:
		return _last_line
	return null


func _place_lines() -> void:
	if _score == null:
		return
	var at := Vector2(0.0, _score.position.y + _score.size.y + 10.0)
	if _pb_line:
		_pb_line.position = at
		_pb_line.pivot_offset = _pb_line.size * 0.5
	if _last_line:
		_last_line.position = at
		_last_line.pivot_offset = _last_line.size * 0.5


func _apply_banner() -> void:
	var show_pb := _active == BANNER_PB
	var show_last := _active == BANNER_LAST
	if _pb_line:
		_pb_line.visible = show_pb
	if _last_line:
		_last_line.visible = show_last
	var line := _active_line()
	if line == null:
		return
	line.scale = Vector2.ONE * _banner_scale(_banner_t)
	var alpha := _banner_alpha(_banner_t)
	line.modulate = Color(Palette.GOLD.r, Palette.GOLD.g, Palette.GOLD.b, alpha)


func _banner_scale(t: float) -> float:
	var intro := 0.34
	if t >= intro:
		return 1.0
	var u := clampf(t / intro, 0.0, 1.0)
	var ease := 1.0 - pow(1.0 - u, 3.0)
	return lerpf(0.64, 1.0, ease)


func _banner_alpha(t: float) -> float:
	if t < 0.22:
		return clampf(t / 0.22, 0.0, 1.0)
	if t > 1.45:
		return clampf(1.0 - (t - 1.45) / 0.55, 0.0, 1.0)
	return 1.0


func _tick_pulse(delta: float) -> void:
	if _score == null:
		return
	_score.pivot_offset = _score.size * 0.5
	if _pulse_t < 0.0:
		if _gold:
			_score.modulate = SCORE_GOLD
			_score.scale = Vector2.ONE
		return
	_pulse_t += delta
	var u := clampf(_pulse_t / PULSE_SEC, 0.0, 1.0)
	var scl := 1.0 + sin(u * PI) * 0.10
	if u >= 1.0:
		scl = 1.0
		_pulse_t = -1.0
	_score.scale = Vector2(scl, scl)
	_score.modulate = SCORE_GOLD


func _place_crown() -> void:
	if _crown == null:
		return
	var show := (
		_last_done
		and _player != null
		and is_instance_valid(_player)
		and bool(_player.get("alive"))
		and _player.visible
	)
	_crown.visible = show
	if not show:
		return
	_fit_crown()
	_crown.global_position = _player.global_position + _crown_offset()
	_crown.rotation = 0.0


func _bubble_at() -> Vector2:
	if _bubbles == null or _score == null:
		return Vector2.ZERO
	return _score.position + _score.size * 0.5


func _emit(burst: CPUParticles2D, at: Vector2) -> void:
	if burst == null:
		return
	if burst.get_parent() == _hud:
		burst.position = at
	else:
		burst.global_position = at
	burst.restart()
	burst.emitting = true


func _play(method: String) -> void:
	if _host == null:
		return
	var sfx := _host.get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method(method):
		sfx.call(method)


func _make_line(node_name: String, text: String) -> Control:
	var line := SpriteText.new()
	line.name = node_name
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.z_index = 1
	line.configure(text, 16.0, Vector2(RR.VIEW_W, 22.0), HORIZONTAL_ALIGNMENT_CENTER, false, false, 1.04, true)
	line.modulate = Palette.GOLD
	line.visible = false
	line.pivot_offset = line.size * 0.5
	return line


func _make_burst(node_name: String, tex: Texture2D, amount: int, ramp: Gradient, speed_min: float, speed_max: float, gravity_y: float, z: int) -> CPUParticles2D:
	var burst := CPUParticles2D.new()
	burst.name = node_name
	burst.texture = tex
	burst.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	burst.amount = amount
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.lifetime = 0.36
	burst.speed_scale = 1.0
	burst.randomness = 0.2
	burst.local_coords = true
	burst.emitting = false
	burst.direction = Vector2(0, -1)
	burst.spread = 150.0
	burst.gravity = Vector2(0, gravity_y)
	burst.initial_velocity_min = speed_min
	burst.initial_velocity_max = speed_max
	burst.scale_amount_min = 0.8
	burst.scale_amount_max = 1.6
	burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 4.0
	burst.color_ramp = ramp
	burst.z_index = z
	burst.z_as_relative = false
	return burst


func _player_sprite() -> Sprite2D:
	if _player == null:
		return null
	for child in _player.get_children():
		if child is Sprite2D:
			return child as Sprite2D
	return null


func _fish_height() -> float:
	var sprite := _player_sprite()
	if sprite == null or sprite.texture == null:
		return 72.0
	return float(sprite.texture.get_height()) * absf(sprite.scale.y)


func _fit_crown() -> void:
	if _crown == null or _crown.texture == null:
		return
	var crown_h := clampf(_fish_height() * 0.22, 14.0, 20.0)
	_crown.scale = Vector2.ONE * (crown_h / maxf(1.0, float(_crown.texture.get_height())))


func _crown_offset() -> Vector2:
	var crown_h := 16.0
	if _crown != null and _crown.texture != null:
		crown_h = float(_crown.texture.get_height()) * absf(_crown.scale.y)
	# Content pixels. Viewport stretch scales this with the fish on every device.
	return Vector2(0.0, -_fish_height() * 0.5 - crown_h * 0.35)


func _warm_burst(burst: CPUParticles2D) -> void:
	if burst == null:
		return
	burst.modulate.a = 0.0
	burst.restart()
	burst.emitting = true
	burst.emitting = false
	burst.modulate.a = 1.0


func _gold_ramp() -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.86, 0.35, 1.0))
	ramp.set_color(1, Color(1.0, 0.72, 0.2, 0.0))
	return ramp


func _bubble_ramp() -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.75, 0.95, 1.0, 1.0))
	ramp.set_color(1, Color(1.0, 0.95, 0.7, 0.0))
	ramp.add_point(0.42, Color(1.0, 0.88, 0.45, 1.0))
	return ramp


func _soft_dot(rgb: Color) -> ImageTexture:
	var n := 8
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var center := Vector2(3.5, 3.5)
	for y in n:
		for x in n:
			var dist := Vector2(float(x), float(y)).distance_to(center) / 3.5
			var alpha := clampf(1.0 - dist, 0.0, 1.0)
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, alpha * alpha))
	return ImageTexture.create_from_image(image)
