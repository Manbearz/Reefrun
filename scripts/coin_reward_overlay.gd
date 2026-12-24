extends CanvasLayer

## Visual count of coins already awarded for this run.
## It never calls add_coins or the standing-bonus payout.

const SpriteTextScript := preload("res://scripts/sprite_text.gd")

const KIND_NONE := 0
const KIND_SILVER := 1
const KIND_GOLD := 2

const FADE_IN := 0
const COUNT := 1
const BONUS_IN := 2
const CROWN_DOWN := 3
const COUNT_BONUS := 4
const TOTAL := 5
const HOLD := 6
const FADE_OUT := 7

const FLYERS := 10
const RAYS := 16
const MOTES := 6
const SHOWER := 8
const HOLD_LOCK := 0.28

var glyph_writes := 0
var coin_blips := 0

var _host: Node
var _open := false
var _handed := false
var _warm := false
var _draw_warm := false
var _skip_hold := false
var _kind := KIND_NONE
var _phase := FADE_IN
var _phase_t := 0.0
var _collected := 0
var _bonus := 0
var _total := 0
var _shown := -1
var _blip_at := -1.0
var _clock := 0.0
var _on_done := Callable()
var _pulse := 0.0
var _pulse_strength := 0.0
var _burst_sent := false
var _final_sent := false
var _shake := 0.0
var _shake_amp := 0.0
var _amount_pop := -1.0
var _title_pop := -1.0
var _shock_t := -1.0
var _shock_end := 2.4
var _shock_alpha := 0.65
var _ray_spin := 0.0
var _fx_held := false
var _hold_lock_until := 0.0
var _idle_spark := 0.0
var _idle_shine := 0.0
var _shine_pass := -1.0
var _shock_b_t := -1.0
var _shock_b_wait := -1.0
var _landed := false

var _root: Control
var _stage: Control
var _dim: ColorRect
var _title: SpriteText
var _glow: TextureRect
var _coin: TextureRect
var _count: SpriteText
var _bonus_title: SpriteText
var _bonus_amount: SpriteText
var _tap: SpriteText
var _crown: TextureRect
var _swirl_back: TextureRect
var _swirl_front: TextureRect
var _swirl_pulse: TextureRect
var _swirl_orbit := 0.0
var _swirl_orbit_b := 0.0
var _swirl_orbit_c := 0.0
var _swirl_shader: Shader
var _swirl_pulse_t := -1.0
var _crown_sparks: Array[TextureRect] = []
var _crown_spark_life: Array[float] = []
var _crown_spark_max: Array[float] = []
var _crown_spark_ang: Array[float] = []
var _crown_spark_spin: Array[float] = []
var _crown_spark_rad: Array[float] = []
var _crown_spark_drift: Array[float] = []
var _crown_spark_star: Array[bool] = []
var _crown_spark_wait := 0.0
var _crown_star_wait := 0.0
var _crown_burst_wait := 0.0
var _star_tex: Texture2D
var _spark_dot: Texture2D
var _shine: TextureRect
var _shock: TextureRect
var _shock_b: TextureRect
var _rays: Control
var _ray_rects: Array[ColorRect] = []
var _flyers: Array[TextureRect] = []
var _fly_on: Array[bool] = []
var _fly_delay: Array[float] = []
var _fly_dur: Array[float] = []
var _fly_from: Array[Vector2] = []
var _fly_ctrl: Array[Vector2] = []
var _fly_to: Array[Vector2] = []
var _fly_spin: Array[float] = []
var _fly_rot: Array[float] = []
var _fly_value: Array[int] = []
var _fly_bonus: Array[bool] = []
var _motes: Array[TextureRect] = []
var _shower: Array[TextureRect] = []
var _shower_on: Array[bool] = []
var _shower_t: Array[float] = []
var _shower_from: Array[Vector2] = []
var _shower_vel: Array[Vector2] = []
var _sparkle: CPUParticles2D
var _burst: CPUParticles2D
var _shimmer: CPUParticles2D
var _bubbles: CPUParticles2D
var _coin_tex: Texture2D
var _silver_tex: Texture2D
var _gold_tex: Texture2D
var _silver_swirl: Texture2D
var _gold_swirl: Texture2D
var _gold_sheet: Texture2D
var _silver_sheet: Texture2D
var _gold_frames: Array[Texture2D] = []
var _silver_frames: Array[Texture2D] = []
var _sheet_t := 0.0
var _sheet_frame := 0
var _sheet_live := false
var _idle_dir := 1
var _bonus_text_shown := false
var _bonus_wave_started := false
var _crown_gone := false
var _boom_sent := false
var _boom_t := -1.0
var _boom_coin_wait := -1.0
var _boom_at := Vector2.ZERO
var _flash: TextureRect
var _aura: TextureRect
var _dissipate_gold: CPUParticles2D
var _dissipate_silver: CPUParticles2D
var _bursts: Array[CPUParticles2D] = []


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func bind_host(host: Node) -> void:
	_host = host


func prewarm() -> void:
	if _warm:
		return
	_warm = true
	_coin_tex = Sprites.tex("coin")
	_silver_tex = Sprites.tex("crown_silver")
	_gold_tex = Sprites.tex("crown_gold")
	_silver_swirl = Sprites.tex("crown_swirl_silver")
	_gold_swirl = Sprites.tex("crown_swirl_gold")
	_gold_sheet = Sprites.tex("crown_gold_anim")
	_silver_sheet = Sprites.tex("crown_silver_anim")
	_build_sheet_frames()
	_bind_swirl_textures()
	if _coin:
		_coin.texture = _coin_tex
		_glow.texture = _coin_tex
	_ensure_textures()
	for flyer in _flyers:
		flyer.texture = _coin_tex
	for digit in 10:
		Sprites.digit(str(digit))
	if _count:
		_count.set_value("0")
	if _title:
		_title.set_value("COINS COLLECTED")
		_title.set_value("TOTAL COINS EARNED")
	if _bonus_title:
		_bonus_title.set_value("SILVER FINISH!")
		_bonus_title.set_value("LAST FISH STANDING!")
	if _bonus_amount:
		_bonus_amount.set_value("+10")
		_bonus_amount.set_value("+5")
	if _tap:
		_tap.set_value("TAP TO CONTINUE")
	for burst in _bursts:
		_warm_burst(burst)
	# One offscreen draw compiles the celebration before the lobby is shown.
	# Nothing is left over the countdown.
	_draw_warm = true
	visible = true
	if _dim:
		_dim.color.a = 0.0
	if _root:
		_root.modulate.a = 0.04
	if _rays:
		_rays.position = Vector2(-800, -800)
		_rays.visible = true
		_rays.modulate.a = 0.04
	if _shock:
		_shock.position = Vector2(-800, -800)
		_shock.visible = true
		_shock.modulate.a = 0.04
	if _shock_b:
		_shock_b.position = Vector2(-800, -800)
		_shock_b.visible = true
		_shock_b.modulate.a = 0.04
	if _flash:
		_flash.position = Vector2(-800, -800)
		_flash.visible = true
		_flash.modulate.a = 0.04
	if _aura:
		_aura.position = Vector2(-800, -800)
		_aura.visible = true
		_aura.modulate.a = 0.04
	if _tap:
		_tap.position = Vector2(-800, -800)
		_tap.visible = true
		_tap.modulate.a = 0.04
	if _crown:
		_crown.position = Vector2(-800, -800)
		_crown.visible = true
		_crown.modulate.a = 0.04
	if _swirl_back:
		_swirl_back.position = Vector2(-800, -800)
		_swirl_back.visible = true
		_swirl_back.modulate.a = 0.04
	if _swirl_front:
		_swirl_front.texture = _silver_swirl if _silver_swirl != null else _gold_swirl
		_swirl_front.position = Vector2(-800, -800)
		_swirl_front.visible = true
		_swirl_front.modulate.a = 0.04
	if _swirl_pulse:
		_swirl_pulse.texture = _gold_swirl
		_swirl_pulse.position = Vector2(-800, -800)
		_swirl_pulse.visible = true
		_swirl_pulse.modulate.a = 0.04
	if not _crown_sparks.is_empty():
		_crown_sparks[0].texture = _star_tex if _star_tex != null else _spark_dot
		_crown_sparks[0].position = Vector2(-800, -800)
		_crown_sparks[0].visible = true
		_crown_sparks[0].modulate.a = 0.04
	if _shine:
		_shine.position = Vector2(-800, -800)
		_shine.visible = true
		_shine.modulate.a = 0.04
	for flyer in _flyers:
		flyer.position = Vector2(-800, -800)
		flyer.visible = true
		flyer.modulate.a = 0.04
	for mote in _motes:
		mote.position = Vector2(-800, -800)
		mote.visible = true
		mote.modulate.a = 0.04
	for coin in _shower:
		coin.texture = _coin_tex
		coin.position = Vector2(-800, -800)
		coin.visible = true
		coin.modulate.a = 0.04


func is_open() -> bool:
	return _open


func displayed() -> int:
	return maxi(_shown, 0)


func handed_off() -> bool:
	return _handed


func planned_seconds() -> float:
	var total := 0.0
	for phase in TOTAL + 1:
		total += _span(phase, false)
	return total


func awaiting_continue() -> bool:
	return _open and _phase == HOLD and not _handed


func reset() -> void:
	_open = false
	_handed = false
	_on_done = Callable()
	visible = false
	if _root:
		_root.modulate.a = 0.0
	_stop_motion()


func open_reward(collected: int, bonus: int, total: int, on_done: Callable) -> void:
	if _open:
		return
	prewarm()
	_draw_warm = false
	_stop_motion()
	_collected = maxi(collected, 0)
	_bonus = maxi(bonus, 0)
	_total = maxi(total, 0)
	if _collected + _bonus != _total:
		_collected = maxi(_total - _bonus, 0)
	_on_done = on_done
	_handed = false
	_open = true
	_skip_hold = false
	_burst_sent = false
	_final_sent = false
	_landed = false
	_hold_lock_until = 0.0
	_idle_spark = 0.0
	_idle_shine = 0.0
	_shock_b_t = -1.0
	_shock_b_wait = -1.0
	glyph_writes = 0
	coin_blips = 0
	_blip_at = -1.0
	_clock = 0.0
	_sheet_t = 0.0
	_sheet_frame = 0
	_sheet_live = false
	_idle_dir = 1
	_bonus_text_shown = false
	_bonus_wave_started = false
	_crown_gone = false
	_boom_sent = false
	_boom_t = -1.0
	_boom_coin_wait = -1.0
	_hide_boom()
	_swirl_orbit = 0.0
	_swirl_orbit_b = 1.7
	_swirl_orbit_c = 3.4
	_swirl_pulse_t = -1.0
	_crown_spark_wait = 0.12
	_crown_star_wait = 0.45
	_crown_burst_wait = 0.9
	_clear_crown_sparks()
	_shown = -1
	_pulse = 0.0
	_shake = 0.0
	_amount_pop = -1.0
	_title_pop = -1.0
	_shock_t = -1.0
	_kind = KIND_NONE
	if _bonus >= 10:
		_kind = KIND_GOLD
	elif _bonus > 0:
		_kind = KIND_SILVER
	_phase = FADE_IN
	_phase_t = 0.0
	layout()
	visible = true
	_root.modulate.a = 0.0
	_dim.color = Palette.SHADOW
	_enter_phase()


func skip() -> void:
	if not _open or _handed:
		return
	if _phase == HOLD:
		if _clock < _hold_lock_until:
			return
		_hand_off()
		_hide()
		return
	_reveal_final()
	_phase = HOLD
	_phase_t = 0.0
	_skip_hold = true
	_hold_lock_until = _clock + HOLD_LOCK


func advance(delta: float) -> void:
	if not _open:
		return
	if _frozen():
		return
	var step := clampf(delta, 0.0, 0.05)
	if step <= 0.0:
		return
	_clock += step
	_phase_t += step
	_tick_motion(step)
	_apply_phase()
	if _phase == HOLD:
		return
	var span := _span(_phase, _skip_hold)
	if _phase_t < span:
		return
	if _phase == COUNT:
		_finish_count()
	elif _phase == COUNT_BONUS:
		_set_shown(_collected + _bonus)
	_phase += 1
	while _phase < HOLD and _span(_phase, _skip_hold) <= 0.0:
		_phase += 1
	if _phase > HOLD:
		_phase = HOLD
	_phase_t = 0.0
	_enter_phase()


func layout() -> void:
	if _dim == null:
		return
	var screen := RR.screen_size()
	_dim.position = Vector2.ZERO
	_dim.size = screen
	var view := screen
	_root.position = Vector2.ZERO
	_root.size = view
	if _shake <= 0.0:
		_stage.position = Vector2.ZERO
	_stage.size = view
	var coin_size := Vector2(112, 112)
	var middle := _screen_center()
	var crowned := _kind != KIND_NONE
	# The counter stays in the same upper place, about a fifth of the way down.
	var coin_top := view.y * 0.20
	var counter_bottom := coin_top + coin_size.y + 10.0 + 72.0
	if crowned:
		var glow_top := middle.y - _crown_glow_half()
		if counter_bottom + 18.0 > glow_top:
			coin_top = maxf(view.y * 0.12, glow_top - 18.0 - (coin_size.y + 82.0))
	var coin_pos := Vector2((view.x - coin_size.x) * 0.5, coin_top)
	_place_coin(coin_pos, coin_size)
	_title.position = Vector2(16, maxf(8.0, coin_pos.y - 44.0))
	_title.size = Vector2(view.x - 32.0, 36.0)
	_title.pivot_offset = _title.size * 0.5
	_count.position = Vector2(16, coin_pos.y + coin_size.y + 10.0)
	_count.size = Vector2(view.x - 32.0, 72.0)
	_count.pivot_offset = _count.size * 0.5
	_bonus_title.size = Vector2(view.x - 32.0, 32.0)
	_bonus_title.pivot_offset = _bonus_title.size * 0.5
	_bonus_amount.size = Vector2(view.x - 32.0, 36.0)
	_bonus_amount.pivot_offset = _bonus_amount.size * 0.5
	if crowned:
		# +5 or +10 sits under the centered crown, clear of the counter above.
		_bonus_amount.position = Vector2(16, middle.y + _crown_art_half() + 10.0)
		_bonus_title.position = Vector2(16, _bonus_amount.position.y + 38.0)
	else:
		_bonus_title.position = Vector2(16, _count.position.y + 74.0)
		_bonus_amount.position = Vector2(16, _bonus_title.position.y + 30.0)
	if _tap:
		_tap.position = Vector2(16, view.y * 0.82)
		_tap.size = Vector2(view.x - 32.0, 28.0)
		_tap.pivot_offset = _tap.size * 0.5
	var center := coin_pos + coin_size * 0.5
	_rays.position = center
	for burst in _bursts:
		burst.position = center
	if _bonus_amount:
		_bonus_amount.z_index = 8
	if _bonus_title:
		_bonus_title.z_index = 8


func _process(delta: float) -> void:
	if _draw_warm and not _open:
		_draw_warm = false
		_stop_motion()
		if _root:
			_root.modulate.a = 0.0
		visible = false
		return
	if _open and _frozen():
		_hold_fx()
		return
	_release_fx()
	advance(delta)


func _build() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.size = Vector2(RR.VIEW_W, RR.VIEW_H)
	add_child(_root)
	_dim = ColorRect.new()
	_dim.color = Palette.SHADOW
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dim)
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.size = _root.size
	_root.add_child(_stage)
	_rays = Control.new()
	_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rays.visible = false
	_stage.add_child(_rays)
	for i in RAYS:
		var ray := ColorRect.new()
		ray.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ray.color = Color(1, 0.86, 0.42, 0.45)
		_fit_ray(ray, 180.0, 8.0)
		ray.rotation = TAU * float(i) / float(RAYS)
		_rays.add_child(ray)
		_ray_rects.append(ray)
	_title = _line("COINS COLLECTED", 20.0, 36.0)
	_glow = _picture()
	_glow.modulate = Color(1, 0.84, 0.38, 0.0)
	_coin = _picture()
	_count = _line("0", 56.0, 72.0, true)
	_bonus_title = _line("SILVER FINISH!", 18.0, 32.0)
	_bonus_amount = _line("+5 COINS", 16.0, 28.0)
	_tap = _line("TAP TO CONTINUE", 14.0, 28.0)
	_tap.visible = false
	_swirl_shader = load("res://scripts/crown_swirl.gdshader")
	_swirl_back = _swirl_layer(false)
	_crown = _picture()
	_crown.visible = false
	_crown.z_index = 4
	_swirl_front = _swirl_layer(true)
	_swirl_pulse = _swirl_layer(true)
	_swirl_pulse.z_index = 5
	for i in 8:
		var spark := _picture()
		spark.visible = false
		spark.z_index = 6
		spark.size = Vector2(12, 12)
		spark.pivot_offset = spark.size * 0.5
		_crown_sparks.append(spark)
		_crown_spark_life.append(0.0)
		_crown_spark_max.append(0.6)
		_crown_spark_ang.append(0.0)
		_crown_spark_spin.append(0.0)
		_crown_spark_rad.append(1.0)
		_crown_spark_drift.append(0.0)
		_crown_spark_star.append(false)
	_shine = _picture()
	_shine.visible = false
	_shine.z_index = 6
	_shock = _picture()
	_shock.visible = false
	_shock.z_index = 5
	_shock_b = _picture()
	_shock_b.visible = false
	_shock_b.z_index = 5
	_aura = _picture()
	_aura.visible = false
	_aura.z_index = 5
	_flash = _picture()
	_flash.visible = false
	_flash.z_index = 6
	for i in MOTES:
		var mote := _picture()
		mote.visible = false
		mote.z_index = 3
		_motes.append(mote)
	for i in FLYERS:
		var flyer := _picture()
		flyer.visible = false
		flyer.z_index = 3
		_flyers.append(flyer)
		_fly_on.append(false)
		_fly_delay.append(0.0)
		_fly_dur.append(0.2)
		_fly_from.append(Vector2.ZERO)
		_fly_ctrl.append(Vector2.ZERO)
		_fly_to.append(Vector2.ZERO)
		_fly_spin.append(0.0)
		_fly_rot.append(0.0)
		_fly_value.append(0)
		_fly_bonus.append(false)
	for i in SHOWER:
		var drop := _picture()
		drop.visible = false
		drop.z_index = 3
		_shower.append(drop)
		_shower_on.append(false)
		_shower_t.append(0.0)
		_shower_from.append(Vector2.ZERO)
		_shower_vel.append(Vector2.ZERO)
	_shimmer = _make_burst("GoldShimmer", 10, _ramp(Color(1.0, 0.9, 0.45), Color(1, 1, 0.8, 0.0)), 18.0, 42.0, 20.0, 0.28)
	_sparkle = _make_burst("SilverSparkle", 18, _ramp(Color(0.9, 0.95, 1.0), Color(1, 1, 1, 0.0)), 36.0, 88.0, 30.0, 0.42)
	_burst = _make_burst("GoldBurst", 32, _ramp(Color(1.0, 0.84, 0.32), Color(1.0, 0.96, 0.7, 0.0)), 58.0, 128.0, 36.0, 0.52)
	_bubbles = _make_burst("GoldBubbles", 14, _ramp(Color(0.7, 0.9, 1.0), Color(0.85, 0.95, 1.0, 0.0)), 28.0, 72.0, -36.0, 0.68)
	_bubbles.direction = Vector2(0, -1)
	_bubbles.spread = 58.0
	_bubbles.explosiveness = 0.35
	_dissipate_gold = _make_burst("GoldDissipate", 54, _ramp(Color(1.0, 0.9, 0.42), Color(1.0, 0.98, 0.82, 0.0)), 110.0, 230.0, 10.0, 0.78)
	_dissipate_gold.z_index = 6
	_dissipate_gold.scale_amount_min = 0.7
	_dissipate_gold.scale_amount_max = 1.8
	_dissipate_silver = _make_burst("SilverDissipate", 28, _ramp(Color(0.9, 0.96, 1.0), Color(1, 1, 1, 0.0)), 64.0, 132.0, 8.0, 0.56)
	_dissipate_silver.z_index = 6
	_dissipate_silver.scale_amount_min = 0.55
	_dissipate_silver.scale_amount_max = 1.25
	for burst in _bursts:
		burst.z_index = 3
		_stage.add_child(burst)
	for burst in [_burst, _sparkle, _bubbles, _dissipate_gold, _dissipate_silver]:
		if burst:
			burst.z_index = 6
	layout()


func _line(text: String, height: float, box_h: float, gold_digits := false) -> SpriteText:
	var line := SpriteTextScript.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.configure(text, height, Vector2(RR.VIEW_W - 32.0, box_h), HORIZONTAL_ALIGNMENT_CENTER, gold_digits, false, 1.04, true)
	line.modulate = Palette.GOLD if not gold_digits else Color.WHITE
	line.z_index = 7
	_stage.add_child(line)
	return line


func _swirl_layer(front: bool) -> TextureRect:
	var rect := _picture()
	rect.visible = false
	rect.z_index = 5 if front else 3
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var mat := ShaderMaterial.new()
	mat.shader = _swirl_shader
	mat.set_shader_parameter("front_half", 1.0 if front else 0.0)
	rect.material = mat
	return rect


func _bind_swirl_textures() -> void:
	var tex := _gold_swirl if _gold_swirl != null else _silver_swirl
	if _swirl_back:
		_swirl_back.texture = tex
	if _swirl_front:
		_swirl_front.texture = tex


func _swirl_hole() -> Vector2:
	if _kind == KIND_SILVER:
		return Vector2(763.0 / 1536.0, 511.0 / 1024.0)
	return Vector2(757.0 / 1536.0, 513.5 / 1024.0)


func _show_swirl() -> void:
	_sync_swirl()


func _hide_swirl() -> void:
	if _swirl_back:
		_swirl_back.visible = false
	if _swirl_front:
		_swirl_front.visible = false
	if _swirl_pulse:
		_swirl_pulse.visible = false
	_clear_crown_sparks()


func _clear_crown_sparks() -> void:
	for i in _crown_sparks.size():
		_crown_spark_life[i] = 0.0
		_crown_sparks[i].visible = false


func _sync_swirl() -> void:
	if _swirl_back == null or _swirl_front == null or _crown == null:
		return
	if _kind == KIND_NONE or not _crown.visible or _crown.modulate.a <= 0.01:
		_hide_swirl()
		return
	var gold := _kind == KIND_GOLD
	var tex := _gold_swirl if gold else _silver_swirl
	if tex == null:
		_hide_swirl()
		return
	var base := Vector2(318.0, 212.0) if gold else Vector2(258.0, 172.0)
	var breath := 0.5 + 0.5 * sin(_clock * (3.4 if gold else 2.3))
	var thick := 1.0 + (0.045 if gold else 0.028) * sin(_clock * (4.1 if gold else 2.6))
	var size := base * _crown.scale * (0.985 + 0.03 * breath)
	var crown_center := _crown.position + _crown.size * 0.5
	var hole := _swirl_hole()
	var pos := crown_center - size * hole
	var energy := (1.58 if gold else 1.22) * (0.88 + 0.12 * breath)
	if gold and _phase == BONUS_IN:
		energy *= 1.0 + 0.55 * (1.0 - clampf(_phase_t / 0.42, 0.0, 1.0))
	_place_swirl(_swirl_back, tex, size, pos, hole, energy * 0.9, _crown.modulate.a, false, thick, gold)
	_place_swirl(_swirl_front, tex, size, pos, hole, energy * 1.08, _crown.modulate.a, true, thick, gold)
	_sync_swirl_pulse(tex, size, crown_center, hole, energy, thick, gold)


func _sync_swirl_pulse(tex: Texture2D, size: Vector2, crown_center: Vector2, hole: Vector2, energy: float, thick: float, gold: bool) -> void:
	if _swirl_pulse == null:
		return
	if _swirl_pulse_t < 0.0:
		_swirl_pulse.visible = false
		return
	var span := 0.62 if gold else 0.46
	var u := clampf(_swirl_pulse_t / span, 0.0, 1.0)
	var grow := lerpf(0.72, 1.55 if gold else 1.28, 1.0 - pow(1.0 - u, 2.0))
	var pulse_size := size * grow
	var pulse_pos := crown_center - pulse_size * hole
	var fade := (1.0 - u) * (0.85 if gold else 0.48) * _crown.modulate.a
	_place_swirl(_swirl_pulse, tex, pulse_size, pulse_pos, hole, energy * (1.15 if gold else 0.8), fade, true, thick, gold)
	var pulse_mat := _swirl_pulse.material as ShaderMaterial
	if pulse_mat:
		pulse_mat.set_shader_parameter("front_half", -1.0)
	_swirl_pulse.z_index = 5


func _place_swirl(layer: TextureRect, tex: Texture2D, size: Vector2, pos: Vector2, hole: Vector2, energy: float, fade: float, front: bool, thick: float, gold: bool) -> void:
	layer.texture = tex
	layer.visible = fade > 0.01
	layer.rotation = 0.0
	layer.scale = Vector2.ONE
	layer.size = size
	layer.pivot_offset = size * 0.5
	layer.position = pos
	layer.modulate = Color.WHITE
	var mat := layer.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("orbit", _swirl_orbit)
	mat.set_shader_parameter("orbit_b", _swirl_orbit_b)
	mat.set_shader_parameter("orbit_c", _swirl_orbit_c)
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("fade", fade)
	mat.set_shader_parameter("front_half", 1.0 if front else 0.0)
	mat.set_shader_parameter("streams", 3.0 if gold else 1.0)
	mat.set_shader_parameter("thickness", thick)
	mat.set_shader_parameter("hole", hole)


func _tick_crown_spark(delta: float) -> void:
	if _crown_sparks.is_empty() or _crown == null or not _crown.visible:
		return
	var gold := _kind == KIND_GOLD
	_crown_spark_wait -= delta
	_crown_star_wait -= delta
	_crown_burst_wait -= delta
	if _crown_spark_wait <= 0.0:
		_crown_spark_wait = 0.2 if gold else 0.42
		_spawn_orbit_bit(false, false)
	if _crown_star_wait <= 0.0:
		_crown_star_wait = 0.85 if gold else 1.35
		_spawn_orbit_bit(true, false)
	if gold and _crown_burst_wait <= 0.0:
		_crown_burst_wait = 1.55
		for _i in 3:
			_spawn_orbit_bit(false, true)
	var crown_center := _crown.position + _crown.size * 0.5
	for i in _crown_sparks.size():
		var spark := _crown_sparks[i]
		if _crown_spark_life[i] <= 0.0:
			spark.visible = false
			continue
		_crown_spark_life[i] -= delta
		var age := 1.0 - clampf(_crown_spark_life[i] / maxf(_crown_spark_max[i], 0.05), 0.0, 1.0)
		if _crown_spark_drift[i] <= 0.0 and age > 0.55 and not _crown_spark_star[i]:
			_crown_spark_drift[i] = 0.55 if gold else 0.38
		_crown_spark_ang[i] = fposmod(_crown_spark_ang[i] + _crown_spark_spin[i] * delta, TAU)
		if _crown_spark_drift[i] > 0.0:
			_crown_spark_rad[i] += _crown_spark_drift[i] * delta
		var life := clampf(_crown_spark_life[i] / maxf(_crown_spark_max[i], 0.05), 0.0, 1.0)
		var point := crown_center + _ring_point(_crown_spark_ang[i], _crown_spark_rad[i])
		spark.visible = life > 0.0
		spark.z_index = 6 if sin(_crown_spark_ang[i]) > 0.0 else 3
		spark.position = point - spark.size * 0.5
		var twinkle := 0.65 + 0.35 * sin(_clock * 14.0 + float(i))
		spark.modulate.a = life * twinkle * (0.95 if gold else 0.62)
		var grow := 1.15 if _crown_spark_star[i] else 0.85
		spark.scale = Vector2.ONE * lerpf(0.35, grow, life)


func _ring_point(ang: float, rad_scale: float) -> Vector2:
	var gold := _kind == KIND_GOLD
	var reach := Vector2(132.0, 66.0) if gold else Vector2(104.0, 52.0)
	reach *= _crown.scale * rad_scale
	return Vector2(cos(ang), sin(ang)) * reach


func _spawn_orbit_bit(star: bool, burst: bool) -> void:
	var slot := -1
	for i in _crown_spark_life.size():
		if _crown_spark_life[i] <= 0.0:
			slot = i
			break
	if slot < 0:
		return
	var gold := _kind == KIND_GOLD
	var limit := 8 if gold else 4
	var live := 0
	for life in _crown_spark_life:
		if life > 0.0:
			live += 1
	if live >= limit:
		return
	_crown_spark_ang[slot] = _swirl_orbit + randf_range(-0.4, 0.4)
	_crown_spark_spin[slot] = (2.55 if gold else 1.22) * randf_range(0.92, 1.08)
	_crown_spark_rad[slot] = 1.0
	_crown_spark_drift[slot] = 0.7 if burst else 0.0
	_crown_spark_star[slot] = star
	_crown_spark_max[slot] = 0.34 if star else (0.55 if burst else 0.72)
	_crown_spark_life[slot] = _crown_spark_max[slot]
	var spark := _crown_sparks[slot]
	spark.texture = _star_tex if star and _star_tex != null else _spark_dot
	spark.size = Vector2(16, 16) if star else Vector2(10, 10)
	spark.pivot_offset = spark.size * 0.5
	spark.visible = true
	spark.modulate = Color(1.0, 0.88, 0.42, 0.95) if gold else Color(0.88, 0.94, 1.0, 0.7)


func _sheet_holds() -> Array[float]:
	if _kind == KIND_GOLD:
		return [0.085, 0.085, 0.085, 0.085, 0.085, 0.08, 0.08, 0.08, 0.08, 0.08, 0.12, 0.14, 0.085, 0.085, 0.085, 0.09, 0.09, 0.09, 0.09, 0.09]
	return [0.072, 0.072, 0.072, 0.072, 0.072, 0.07, 0.07, 0.07, 0.07, 0.07, 0.10, 0.12, 0.075, 0.075, 0.075, 0.08, 0.08, 0.08, 0.08, 0.08]


func _sheet_span(from_frame: int, to_frame: int) -> float:
	var holds := _sheet_holds()
	var total := 0.0
	for i in range(from_frame, to_frame):
		total += holds[i]
	return total


func _sheet_intro_seconds() -> float:
	return _sheet_span(0, 20)


func _build_sheet_frames() -> void:
	_gold_frames = _slice_sheet(_gold_sheet, 417, 214)
	_silver_frames = _slice_sheet(_silver_sheet, 386, 207)


func _slice_sheet(sheet: Texture2D, frame_w: int, frame_h: int) -> Array[Texture2D]:
	var frames: Array[Texture2D] = []
	if sheet == null:
		return frames
	for i in 20:
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.filter_clip = true
		atlas.region = Rect2(float((i % 5) * frame_w), float(int(i / 5) * frame_h), float(frame_w), float(frame_h))
		frames.append(atlas)
	return frames


func _tick_sheet(delta: float) -> void:
	if _crown_gone or _phase < BONUS_IN or _phase > COUNT_BONUS:
		return
	_sheet_t += delta
	var holds := _sheet_holds()
	var cursor := 0.0
	var frame := 11
	for i in 12:
		cursor += holds[i]
		if _sheet_t < cursor:
			frame = i
			break
	_sheet_frame = frame
	if _sheet_frame >= 11:
		_begin_peak()


func _begin_peak() -> void:
	if _boom_sent or _kind == KIND_NONE:
		return
	_boom_sent = true
	_crown_gone = true
	_sheet_live = false
	_sheet_frame = 11
	_boom_at = _crown_point()
	_hide_crown_sheet()
	_start_boom()
	_bonus_text_shown = true
	_bonus_amount.visible = true
	_bonus_amount.modulate.a = 1.0
	_amount_pop = 0.0
	_bonus_amount.scale = Vector2.ONE * 1.18
	_amount_pop = 0.09
	_boom_coin_wait = -1.0
	_bonus_wave_started = true
	_launch_wave(_bonus, true)
	if _kind == KIND_GOLD:
		_title_pop = 0.0
		_kick(0.24)
		_start_shake(9.5, 0.26)
		_glow.modulate = Color(1.0, 0.78, 0.28, 0.82)
		_play_victory()
		_blip(true, 1.18, -10.0)
		_blip(true, 1.46, -12.0)
	else:
		_kick(0.14)
		_start_shake(4.2, 0.16)
		_glow.modulate = Color(0.9, 0.96, 1.0, 0.55)
		_play_silver()
	_haptic()


func _screen_center() -> Vector2:
	# Tall phones add height below the 960 design, so this is not VIEW_H * 0.5.
	return RR.screen_size() * 0.5


# The middle of the crown itself inside a sheet frame, without its ring.
func _crown_art_center() -> Vector2:
	return Vector2(204.0, 101.0) if _kind == KIND_GOLD else Vector2(196.0, 85.0)


func _crown_art_half() -> float:
	var draw_w := 322.0 if _kind == KIND_GOLD else 262.0
	var frame_h := 214.0 if _kind == KIND_GOLD else 207.0
	var frame_w := 417.0 if _kind == KIND_GOLD else 386.0
	return draw_w * frame_h / frame_w * 0.5


func _crown_glow_half() -> float:
	# Gold keeps the larger swirl. Both stay clear of the upper coin counter.
	return 118.0 if _kind == KIND_GOLD else 92.0


func _crown_point() -> Vector2:
	return _screen_center()


func _hide_crown_sheet() -> void:
	if _crown == null:
		return
	_crown.visible = false
	_crown.modulate.a = 0.0
	_sheet_live = false
	_hide_swirl()


func _start_boom() -> void:
	var gold := _kind == KIND_GOLD
	_boom_t = 0.0
	if _flash:
		_flash.texture = _flash.texture if _flash.texture != null else _glow_tex()
		_flash.visible = true
		_flash.modulate = Color(1.0, 0.94, 0.62, 1.0) if gold else Color(0.92, 0.97, 1.0, 0.92)
	if _aura:
		_aura.texture = _flash.texture if _flash != null and _flash.texture != null else _glow_tex()
		_aura.visible = true
		_aura.modulate = Color(1.0, 0.78, 0.28, 0.85) if gold else Color(0.78, 0.9, 1.0, 0.55)
	_place_boom(0.0)
	if _shock:
		_shock.position = _boom_at - _shock.size * 0.5
	if _shock_b:
		_shock_b.position = _boom_at - _shock_b.size * 0.5
	if gold:
		_start_shock(Color(1.0, 0.9, 0.45, 0.95), 6.4)
		_shock.scale = Vector2.ONE * 0.7
		_shock_b_wait = 0.08
		_emit_boom(_burst)
		_emit_boom(_bubbles)
		_emit_boom(_dissipate_gold)
	else:
		_start_shock(Color(0.88, 0.95, 1.0, 0.78), 3.5)
		_shock.scale = Vector2.ONE * 0.55
		_emit_boom(_sparkle)
		_emit_boom(_dissipate_silver)


func _emit_boom(burst: CPUParticles2D) -> void:
	if burst == null:
		return
	burst.position = _boom_at
	_emit(burst)


func _place_boom(u: float) -> void:
	var gold := _kind == KIND_GOLD
	var flash_size := Vector2(340, 340) if gold else Vector2(210, 210)
	var aura_size := Vector2(460, 420) if gold else Vector2(280, 250)
	if _flash and _flash.visible:
		var grow := lerpf(1.0, 1.7 if gold else 1.4, 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 2.0))
		_flash.size = flash_size * grow
		_flash.pivot_offset = _flash.size * 0.5
		_flash.position = _boom_at - _flash.size * 0.5
		_flash.scale = Vector2.ONE
	if _aura and _aura.visible:
		var spread := lerpf(0.72, 1.85 if gold else 1.45, 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 1.6))
		_aura.size = aura_size * spread
		_aura.pivot_offset = _aura.size * 0.5
		_aura.position = _boom_at - _aura.size * 0.5
		_aura.scale = Vector2.ONE


func _tick_boom(delta: float) -> void:
	if _boom_coin_wait >= 0.0:
		_boom_coin_wait -= delta
		if _boom_coin_wait <= 0.0 and not _bonus_wave_started:
			_boom_coin_wait = -1.0
			_bonus_wave_started = true
			_launch_wave(_bonus, true)
	if _boom_t < 0.0:
		return
	_boom_t += delta
	var gold := _kind == KIND_GOLD
	var flash_hold := 0.07 if gold else 0.05
	var flash_span := 0.36 if gold else 0.26
	var aura_span := 0.78 if gold else 0.5
	var flash_u := clampf(maxf(_boom_t - flash_hold, 0.0) / flash_span, 0.0, 1.0)
	var aura_u := clampf(_boom_t / aura_span, 0.0, 1.0)
	_place_boom(aura_u)
	if _flash:
		_flash.modulate.a = (1.0 if gold else 0.92) * pow(1.0 - flash_u, 1.15)
		if flash_u >= 1.0:
			_flash.visible = false
	if _aura:
		_aura.modulate.a = (0.8 if gold else 0.5) * pow(1.0 - aura_u, 1.2)
		if aura_u >= 1.0:
			_aura.visible = false
			_boom_t = -1.0


func _hide_boom() -> void:
	_boom_t = -1.0
	_boom_coin_wait = -1.0
	if _flash:
		_flash.visible = false
	if _aura:
		_aura.visible = false


func _sync_bonus_beat() -> void:
	if _phase != COUNT_BONUS or _kind == KIND_NONE or _crown_gone:
		return
	if _sheet_frame >= 11:
		_begin_peak()


func _place_sheet_crown(bob := 0.0) -> void:
	if _crown == null or _kind == KIND_NONE or _crown_gone:
		_hide_crown_sheet()
		return
	var frames := _gold_frames if _kind == KIND_GOLD else _silver_frames
	if frames.is_empty():
		return
	var index := clampi(_sheet_frame, 0, frames.size() - 1)
	_crown.texture = frames[index]
	_crown.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_crown.stretch_mode = TextureRect.STRETCH_SCALE
	var gold := _kind == KIND_GOLD
	var frame_w := 417.0 if gold else 386.0
	var frame_h := 214.0 if gold else 207.0
	var anchor := _crown_art_center()
	var draw_w := 322.0 if gold else 262.0
	var draw_h := draw_w * frame_h / frame_w
	_crown.size = Vector2(draw_w, draw_h)
	_crown.pivot_offset = _crown.size * 0.5
	var crown_point := _screen_center() + Vector2(0.0, bob)
	_crown.position = crown_point - Vector2(draw_w * anchor.x / frame_w, draw_h * anchor.y / frame_h)
	_crown.scale = Vector2.ONE
	_crown.rotation = 0.0
	_crown.visible = true
	_crown.modulate.a = 1.0
	if _phase == HOLD:
		_crown.modulate = Color(1.0, 1.0, 1.0, 0.94 + 0.06 * (0.5 + 0.5 * sin(_clock * 2.6)))


func _lift_title_for_sheet() -> void:
	if _title == null or _crown == null or not _crown.visible:
		return
	var limit := _crown.position.y - _title.size.y - 8.0
	_title.position.y = minf(maxf(8.0, _coin.position.y - 44.0), maxf(12.0, limit))


func _restore_title_pos() -> void:
	if _title == null or _coin == null:
		return
	_title.position.y = maxf(8.0, _coin.position.y - 44.0)


func _lift_title_for_swirl() -> void:
	if _title == null or _swirl_back == null or not _swirl_back.visible:
		return
	var limit := _swirl_back.position.y - _title.size.y - 10.0
	_title.position.y = minf(maxf(8.0, _coin.position.y - 44.0), maxf(12.0, limit))


func _picture() -> TextureRect:
	var rect := TextureRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_stage.add_child(rect)
	return rect


func _place_coin(coin_pos: Vector2, coin_size: Vector2) -> void:
	_coin.position = coin_pos
	_coin.size = coin_size
	_coin.pivot_offset = coin_size * 0.5
	_coin.z_index = 2
	var glow_size := coin_size + Vector2(36, 36)
	_glow.position = coin_pos - Vector2(18, 18)
	_glow.size = glow_size
	_glow.pivot_offset = glow_size * 0.5
	_glow.z_index = 1
	var crown_size := Vector2(124, 102) if _kind == KIND_GOLD else Vector2(108, 90)
	_crown.size = crown_size
	_crown.pivot_offset = crown_size * 0.5
	var center := coin_pos + coin_size * 0.5
	_shock.size = Vector2(96, 96)
	_shock.pivot_offset = _shock.size * 0.5
	_shock.position = center - _shock.size * 0.5
	if _shock_b:
		_shock_b.size = Vector2(96, 96)
		_shock_b.pivot_offset = _shock_b.size * 0.5
		_shock_b.position = center - _shock_b.size * 0.5
	for mote in _motes:
		mote.size = Vector2(14, 14)
		mote.pivot_offset = mote.size * 0.5


func _enter_phase() -> void:
	if _phase == FADE_IN:
		_title.set_value("COINS COLLECTED")
		_title.scale = Vector2.ONE
		_bonus_title.visible = false
		_bonus_amount.visible = false
		_crown.visible = false
		_rays.visible = false
		_hide_swirl()
		_shine.visible = false
		if _tap:
			_tap.visible = false
		_glow.modulate.a = 0.0
		_set_shown(0)
	elif _phase == COUNT:
		_launch_wave(_collected, false)
	elif _phase == BONUS_IN:
		_show_bonus_copy()
		_style_rays()
		_crown.visible = true
		_crown.modulate = Color.WHITE
		_crown.scale = Vector2.ONE
		_crown.rotation = 0.0
		_rays.visible = false
		_hide_swirl()
		_sheet_live = true
		_sheet_t = 0.0
		_sheet_frame = 0
		_apply_crown_in(0.0)
	elif _phase == CROWN_DOWN:
		_landed = true
	elif _phase == COUNT_BONUS:
		_land_bonus()
		if _sheet_frame >= 11:
			_begin_peak()
	elif _phase == TOTAL:
		_title.set_value("TOTAL COINS EARNED")
		_restore_title_pos()
		_title_pop = 0.0
		_bonus_title.visible = false
		_bonus_amount.visible = false
		_hide_crown_sheet()
		_hide_motes()
		_set_shown(_total)
		_kick(0.08)
	elif _phase == HOLD:
		_enter_hold()
	_apply_phase()


func _apply_phase() -> void:
	var span := maxf(_span(_phase, _skip_hold), 0.0001)
	var u := clampf(_phase_t / span, 0.0, 1.0)
	if _phase == FADE_IN:
		_root.modulate.a = u
	elif _phase == COUNT:
		_root.modulate.a = 1.0
		_glow.modulate = Color(1.0, 0.84, 0.38, 0.16 + 0.1 * sin(_clock * 7.0))
		_paint_motes(0.55)
	elif _phase == BONUS_IN:
		_root.modulate.a = 1.0
		_apply_crown_in(u)
		_paint_motes(0.8)
	elif _phase == CROWN_DOWN:
		_root.modulate.a = 1.0
		_apply_crown_down(u)
		_paint_motes(0.7)
	elif _phase == COUNT_BONUS:
		_root.modulate.a = 1.0
		_paint_motes(1.0)
		_hold_crown_pose()
	elif _phase == TOTAL:
		_root.modulate.a = 1.0
		_set_shown(_total)
		_apply_total(u)
		_hide_crown_sheet()
		if _kind == KIND_GOLD:
			_sweep_shine(_count, u, 0.05, 0.9)
	elif _phase == HOLD:
		_root.modulate.a = 1.0
		_set_shown(_total)
		_dim.color.a = Palette.SHADOW.a
		_apply_hold()
	if _crown != null and _crown.visible and not _crown_gone:
		_hide_swirl()
		_place_sheet_crown()
		_lift_title_for_sheet()
	elif _phase == TOTAL or _phase == HOLD or _phase == FADE_IN or _phase == COUNT or _crown_gone:
		_restore_title_pos()


func _show_bonus_copy() -> void:
	if _kind == KIND_GOLD:
		_bonus_title.set_value("LAST FISH STANDING!")
	else:
		_bonus_title.set_value("SILVER FINISH!")
	_bonus_amount.set_value("+%d" % _bonus)
	_bonus_title.visible = true
	_bonus_title.modulate.a = 0.0
	_bonus_title.scale = Vector2.ONE * (0.62 if _kind == KIND_GOLD else 0.74)
	_bonus_amount.visible = true
	_bonus_amount.modulate.a = 1.0
	_bonus_amount.scale = Vector2.ONE
	_bonus_text_shown = true


func _apply_crown_in(u: float) -> void:
	_crown.modulate = Color.WHITE
	_crown.scale = Vector2.ONE
	_crown.rotation = 0.0
	var title_u := clampf((u - (0.28 if _kind == KIND_GOLD else 0.12)) / 0.55, 0.0, 1.0)
	_bonus_title.modulate.a = title_u
	_bonus_title.scale = Vector2.ONE * lerpf(0.62 if _kind == KIND_GOLD else 0.74, 1.0, _ease_out_back(title_u))
	if title_u > 0.92:
		_bonus_title.scale = Vector2.ONE * _spring(title_u * 0.2)
	var glow := 0.42 if _kind == KIND_GOLD else 0.28
	var tint := Color(1.0, 0.78, 0.28, glow) if _kind == KIND_GOLD else Color(0.9, 0.96, 1.0, glow)
	_glow.modulate = tint
	_rays.visible = false
	_hide_swirl()
	_place_sheet_crown()
	_dim_toward(u)


func _apply_crown_down(_u: float) -> void:
	_bonus_title.modulate.a = 1.0
	_bonus_title.scale = Vector2.ONE
	_rays.visible = false
	_crown.modulate = Color.WHITE
	_crown.scale = Vector2.ONE
	_crown.rotation = 0.0
	_hide_swirl()
	_place_sheet_crown()
	_dim.color.a = 0.9 if _kind == KIND_GOLD else 0.84


func _crown_landed() -> void:
	_kick(0.16 if _kind == KIND_GOLD else 0.12)
	_start_shake(8.0 if _kind == KIND_GOLD else 4.2, 0.2 if _kind == KIND_GOLD else 0.16)
	if _kind == KIND_GOLD:
		_glow.modulate = Color(1.0, 0.8, 0.3, 0.82)
		_start_shock(Color(1.0, 0.84, 0.36, 0.7), 3.4)
		_shock_b_wait = 0.12
		_emit_at_crown(_burst)
		_emit_at_crown(_bubbles)
		_launch_shower()
	else:
		_glow.modulate = Color(0.9, 0.96, 1.0, 0.62)
		_start_shock(Color(0.88, 0.95, 1.0, 0.66), 2.7)
		_emit_at_crown(_sparkle)
	_haptic()


func _land_bonus() -> void:
	if _burst_sent:
		return
	_burst_sent = true
	_crown.visible = _kind != KIND_NONE and not _crown_gone
	_rays.visible = false
	_hide_swirl()
	if not _bonus_text_shown:
		_bonus_amount.visible = false


func _finish_count() -> void:
	_hide_flyers()
	_set_shown(_collected)
	if _final_sent:
		return
	_final_sent = true
	if _collected <= 0:
		_kick(0.05)
		return
	_kick(0.14)
	_start_shake(2.4, 0.12)
	_glow.modulate = Color(1.0, 0.86, 0.4, 0.7)
	_emit(_shimmer)
	_blip(true, 1.46, -9.0)


func _reveal_final() -> void:
	_hide_flyers()
	_hide_shower()
	_title.set_value("TOTAL COINS EARNED")
	_title.scale = Vector2.ONE
	_bonus_title.visible = false
	_bonus_amount.visible = false
	_shock.visible = false
	if _shock_b:
		_shock_b.visible = false
	_hide_boom()
	_hide_crown_sheet()
	_coin.scale = Vector2.ONE
	_count.scale = Vector2.ONE
	_glow.scale = Vector2.ONE
	_root.modulate.a = 1.0
	_dim.color = Palette.SHADOW
	if _stage:
		_stage.position = Vector2.ZERO
	_set_shown(_total)
	_enter_hold()


func _enter_hold() -> void:
	_title.set_value("TOTAL COINS EARNED")
	_restore_title_pos()
	_title.scale = Vector2.ONE
	_bonus_title.visible = false
	_bonus_amount.visible = false
	_set_shown(_total)
	_hold_lock_until = maxf(_hold_lock_until, _clock + HOLD_LOCK)
	_idle_spark = 0.35
	_idle_shine = 0.15
	if _tap:
		_tap.visible = true
		_tap.modulate.a = 0.7
	_crown_gone = _kind != KIND_NONE or _crown_gone
	_hide_crown_sheet()
	_hide_motes()
	_rays.visible = false
	_hide_swirl()
	_apply_hold()


func _apply_hold() -> void:
	var pulse := 0.5 + 0.5 * sin(_clock * 3.2)
	if _tap:
		_tap.visible = true
		_tap.modulate = Color(1.0, 0.92, 0.62, 0.42 + 0.5 * pulse)
	var glow := 0.34 if _kind == KIND_GOLD else (0.24 if _kind == KIND_SILVER else 0.14)
	_glow.modulate = Color(1.0, 0.88, 0.5, glow + 0.06 * pulse) if _kind != KIND_SILVER else Color(0.9, 0.96, 1.0, glow + 0.05 * pulse)
	_hide_crown_sheet()
	_rays.visible = false
	_hide_swirl()


func _apply_total(u: float) -> void:
	var back := lerpf(Palette.SHADOW.a, _dim.color.a, 1.0 - u)
	if _kind == KIND_NONE:
		back = Palette.SHADOW.a
	else:
		var from := 0.9 if _kind == KIND_GOLD else 0.84
		back = lerpf(from, Palette.SHADOW.a, clampf(u / 0.45, 0.0, 1.0))
	_dim.color.a = back
	if u < 0.62:
		_sweep_shine(_count, u / 0.62, 0.0, 1.0)
	else:
		_shine.visible = false
	var glow := 0.42 if _kind == KIND_GOLD else (0.28 if _kind == KIND_SILVER else 0.16)
	_glow.modulate = Color(1.0, 0.86, 0.42, glow * (1.0 - u * 0.35))


func _set_shown(value: int, audible := false) -> void:
	var next := clampi(value, 0, maxi(_total, 0))
	if next == _shown:
		return
	var previous := _shown
	_shown = next
	if _count:
		_count.set_value(str(next))
	glyph_writes += 1
	if audible and previous >= 0 and next > previous:
		_kick(0.055 if _phase == COUNT else 0.09)
		var u := 0.0
		if _phase == COUNT and _collected > 0:
			u = float(next) / float(_collected)
		elif _bonus > 0:
			u = float(next - _collected) / float(_bonus)
		_blip(false, lerpf(0.94, 1.36, clampf(u, 0.0, 1.0)), -15.0)


func _blip(force: bool, pitch: float, volume_db: float) -> void:
	if not _sfx_open():
		return
	if not force and _clock - _blip_at < 0.028:
		return
	if not force and coin_blips >= 22:
		return
	_blip_at = _clock
	coin_blips += 1
	var sfx := _sfx()
	if sfx and sfx.has_method("play"):
		sfx.call("play", "coin", volume_db, pitch)


func _play_victory() -> void:
	var sfx := _sfx()
	if sfx and sfx.has_method("play_gold_reward"):
		sfx.call("play_gold_reward")
	elif sfx and sfx.has_method("play_last_fish"):
		sfx.call("play_last_fish")


func _play_silver() -> void:
	var sfx := _sfx()
	if sfx and sfx.has_method("play_silver_reward"):
		sfx.call("play_silver_reward")


func _haptic() -> void:
	var sfx := _sfx()
	if sfx and sfx.has_method("nudge_celebration"):
		sfx.call("nudge_celebration")


func _kick(strength: float) -> void:
	_pulse = 0.001
	_pulse_strength = strength


func _start_shake(amplitude: float, seconds: float) -> void:
	_shake_amp = amplitude
	_shake = seconds


func _tick_motion(delta: float) -> void:
	_tick_pulse(delta)
	_tick_flyers(delta)
	_tick_shower(delta)
	_tick_shock(delta)
	_tick_pops(delta)
	_tick_shake(delta)
	_tick_idle(delta)
	_tick_boom(delta)
	if _kind != KIND_NONE and _sheet_live and not _crown_gone:
		_tick_sheet(delta)
		_hide_swirl()
		if not _crown_gone:
			_place_sheet_crown()
		_sync_bonus_beat()


func _tick_pulse(delta: float) -> void:
	if _coin == null:
		return
	if _pulse <= 0.0:
		var idle := 1.0
		if _phase == COUNT or _phase == COUNT_BONUS:
			idle = 1.0 + sin(_clock * 6.5) * 0.018
		_coin.scale = Vector2.ONE * idle
		_glow.scale = Vector2.ONE * idle
		_count.scale = Vector2.ONE
		return
	_pulse += delta
	var u := clampf(_pulse / 0.26, 0.0, 1.0)
	var scl := 1.0 + sin(u * PI) * _pulse_strength
	_coin.scale = Vector2.ONE * scl
	_glow.scale = Vector2.ONE * (1.0 + (scl - 1.0) * 1.45)
	_count.scale = Vector2.ONE * (1.0 + (scl - 1.0) * 0.72)
	if u >= 1.0:
		_pulse = 0.0


func _tick_flyers(delta: float) -> void:
	for i in _flyers.size():
		if not _fly_on[i]:
			continue
		_fly_delay[i] -= delta
		if _fly_delay[i] > 0.0:
			_flyers[i].visible = false
			continue
		var dur := maxf(_fly_dur[i], 0.05)
		var t := clampf(-_fly_delay[i] / dur, 0.0, 1.0)
		_fly_delay[i] -= 0.0
		var travel := _ease_out(t)
		var pos := _quad(_fly_from[i], _fly_ctrl[i], _fly_to[i], travel)
		_fly_rot[i] += _fly_spin[i] * delta
		var flyer := _flyers[i]
		flyer.visible = true
		flyer.modulate.a = 1.0
		var bonus_flight := _fly_bonus[i]
		flyer.size = Vector2(28, 28) if bonus_flight else Vector2(34, 34)
		flyer.pivot_offset = flyer.size * 0.5
		flyer.position = pos - flyer.size * 0.5
		flyer.rotation = _fly_rot[i]
		flyer.scale = Vector2.ONE * (lerpf(0.85, 0.55, travel) if bonus_flight else lerpf(0.55, 0.28, travel))
		if t >= 1.0:
			_fly_on[i] = false
			flyer.visible = false
			_set_shown(_shown + _fly_value[i], true)


func _tick_shock(delta: float) -> void:
	if _shock_b_wait >= 0.0:
		_shock_b_wait -= delta
		if _shock_b_wait <= 0.0:
			_shock_b_wait = -1.0
			_shock_b_t = 0.0
			if _shock_b:
				_shock_b.modulate = Color(1.0, 0.86, 0.4, 0.55)
				_shock_b.visible = true
				_shock_b.scale = Vector2.ONE * 0.25
	if _shock_b != null and _shock_b_t >= 0.0:
		_shock_b_t += delta
		var b := clampf(_shock_b_t / 0.42, 0.0, 1.0)
		_shock_b.visible = true
		_shock_b.scale = Vector2.ONE * lerpf(0.25, 4.1, 1.0 - pow(1.0 - b, 2.0))
		_shock_b.modulate.a = 0.55 * (1.0 - b)
		if b >= 1.0:
			_shock_b_t = -1.0
			_shock_b.visible = false
	if _shock == null or _shock_t < 0.0:
		return
	_shock_t += delta
	var u := clampf(_shock_t / 0.38, 0.0, 1.0)
	_shock.visible = true
	_shock.scale = Vector2.ONE * lerpf(0.2, _shock_end, 1.0 - pow(1.0 - u, 2.0))
	_shock.modulate.a = _shock_alpha * (1.0 - u)
	if u >= 1.0:
		_shock_t = -1.0
		_shock.visible = false


func _tick_pops(delta: float) -> void:
	if _amount_pop >= 0.0:
		_amount_pop += delta
		_bonus_amount.scale = Vector2.ONE * _spring(_amount_pop)
		if _amount_pop >= 0.45:
			_amount_pop = -1.0
			_bonus_amount.scale = Vector2.ONE
	if _title_pop >= 0.0:
		_title_pop += delta
		_title.scale = Vector2.ONE * _spring(_title_pop)
		if _title_pop >= 0.42:
			_title_pop = -1.0
			_title.scale = Vector2.ONE


func _tick_shake(delta: float) -> void:
	if _stage == null:
		return
	if _shake <= 0.0:
		_stage.position = Vector2.ZERO
		return
	_shake = maxf(_shake - delta, 0.0)
	var amp := _shake_amp * clampf(_shake / 0.22, 0.0, 1.0)
	_stage.position = Vector2(sin(_clock * 54.0), cos(_clock * 46.0)) * amp


func _launch_wave(amount: int, bonus: bool) -> void:
	_hide_flyers()
	if amount <= 0:
		return
	var count := mini(amount, FLYERS)
	var base := amount / count
	var extra := amount - base * count
	var span := _span(COUNT_BONUS if bonus else COUNT, false)
	var window := span * 0.62
	var travel := span * 0.3
	if bonus:
		window = 0.5 if _kind == KIND_GOLD else 0.36
		travel = 0.46 if _kind == KIND_GOLD else 0.38
	var center := _coin.position + _coin.size * 0.5
	var dest := center
	if bonus and _count != null:
		dest = _count.position + Vector2(_count.size.x * 0.5, _count.size.y * 0.42)
	var screen := RR.screen_size()
	for i in count:
		var ang := float(i) / float(count) * TAU + (0.7 if bonus else 0.35)
		var reach := (36.0 if _kind == KIND_GOLD else 24.0) if bonus else 230.0
		var origin := center
		if bonus:
			origin = _boom_at if _boom_at != Vector2.ZERO else _crown_point()
		var start := origin + Vector2(cos(ang), sin(ang) * 0.45) * reach
		if not bonus:
			start.x = clampf(start.x, 28.0, screen.x - 28.0)
			start.y = clampf(start.y, 96.0, screen.y * 0.78)
		var side := Vector2(-sin(ang), cos(ang)) * (70.0 if bonus else 120.0)
		# Bonus coins leave the explosion and rise into the upper counter.
		var ctrl := start.lerp(dest, 0.42) + side + Vector2(0, -48.0 if bonus else -20.0)
		_fly_on[i] = true
		_fly_bonus[i] = bonus
		_fly_delay[i] = 0.0 if count == 1 else window * float(i) / float(count - 1)
		_fly_dur[i] = travel
		_fly_from[i] = start
		_fly_ctrl[i] = ctrl
		_fly_to[i] = dest
		_fly_spin[i] = 7.5 if i % 2 == 0 else -6.4
		_fly_rot[i] = ang
		_fly_value[i] = base + (1 if i < extra else 0)
		_flyers[i].visible = false
		_flyers[i].texture = _coin_tex
		_flyers[i].z_index = 6 if bonus else 3


func _hold_crown_pose() -> void:
	if _kind == KIND_NONE or _crown == null or _crown_gone or not _crown.visible:
		_hide_crown_sheet()
		return
	_crown.scale = Vector2.ONE
	_crown.modulate = Color.WHITE
	_crown.rotation = 0.0
	_rays.visible = false
	_hide_swirl()
	_place_sheet_crown()


func _tick_idle(delta: float) -> void:
	if _phase != HOLD or not _open:
		return
	_idle_spark -= delta
	_idle_shine -= delta
	if _idle_spark <= 0.0:
		_idle_spark = 1.15 if _kind == KIND_GOLD else 1.45
		if _kind == KIND_GOLD:
			_emit(_shimmer)
		elif _kind == KIND_SILVER:
			_emit(_sparkle)
		else:
			_emit(_shimmer)
	if _shine_pass >= 0.0:
		_shine_pass += delta
		var host: Control = _count if _count != null else _coin
		_sweep_shine(host, clampf(_shine_pass / 0.55, 0.0, 1.0), 0.0, 1.0)
		if _shine_pass >= 0.55:
			_shine_pass = -1.0
			_shine.visible = false
	elif _idle_shine <= 0.0:
		_idle_shine = 1.8
		_shine_pass = 0.0


func _launch_shower() -> void:
	var center := _coin.position + _coin.size * 0.5
	for i in _shower.size():
		var ang := -PI * 0.15 - float(i) / float(maxi(_shower.size() - 1, 1)) * PI * 0.7
		_shower_on[i] = true
		_shower_t[i] = 0.0
		_shower_from[i] = center + Vector2(randf_range(-36.0, 36.0), -70.0)
		_shower_vel[i] = Vector2(cos(ang), sin(ang)) * randf_range(90.0, 150.0) + Vector2(0, 40.0)
		_shower[i].texture = _coin_tex
		_shower[i].visible = false


func _tick_shower(delta: float) -> void:
	for i in _shower.size():
		if not _shower_on[i]:
			continue
		_shower_t[i] += delta
		var t := _shower_t[i]
		var drop := _shower[i]
		if t < 0.04:
			drop.visible = false
			continue
		var pos := _shower_from[i] + _shower_vel[i] * t + Vector2(0, 180.0 * t * t)
		drop.visible = true
		drop.size = Vector2(22, 22)
		drop.pivot_offset = drop.size * 0.5
		drop.position = pos - drop.size * 0.5
		drop.rotation += delta * 8.0
		drop.modulate = Color(1.0, 0.86, 0.4, clampf(1.15 - t, 0.0, 1.0))
		if t >= 0.85:
			_shower_on[i] = false
			drop.visible = false


func _hide_shower() -> void:
	for i in _shower.size():
		_shower_on[i] = false
		if i < _shower.size():
			_shower[i].visible = false


func _hide_motes() -> void:
	for mote in _motes:
		mote.visible = false


func _hide_flyers() -> void:
	for i in _flyers.size():
		_fly_on[i] = false
		_flyers[i].visible = false
	_hide_motes()


func _paint_motes(strength: float) -> void:
	var center := _coin.position + _coin.size * 0.5
	for i in _motes.size():
		var mote := _motes[i]
		var ang := _clock * (1.7 + float(i) * 0.15) + float(i) * TAU / float(MOTES)
		var radius := 58.0 + float(i) * 8.0
		var pos := center + Vector2(cos(ang), sin(ang) * 0.62) * radius
		mote.visible = true
		mote.position = pos - mote.size * 0.5
		var twinkle := 0.35 + 0.65 * (0.5 + 0.5 * sin(_clock * 9.0 + float(i)))
		var tint := Color(1.0, 0.86, 0.42, 0.75 * strength * twinkle)
		if _kind == KIND_SILVER and _phase != COUNT:
			tint = Color(0.8, 0.92, 1.0, 0.7 * strength * twinkle)
		mote.modulate = tint


func _style_rays() -> void:
	var gold := _kind == KIND_GOLD
	var length := 292.0 if gold else 176.0
	var width := 16.0 if gold else 8.0
	var color := Color(1.0, 0.78, 0.28, 0.42) if gold else Color(0.86, 0.94, 1.0, 0.3)
	var used := RAYS if gold else 10
	for i in _ray_rects.size():
		var ray := _ray_rects[i]
		ray.visible = i < used
		ray.color = color
		_fit_ray(ray, length, width)
		ray.rotation = TAU * float(i) / float(used)


func _fit_ray(ray: ColorRect, length: float, width: float) -> void:
	ray.size = Vector2(width, length)
	ray.pivot_offset = Vector2(width * 0.5, length)
	ray.position = -ray.pivot_offset


func _sweep_shine(host: Control, u: float, start: float, finish: float) -> void:
	if _shine == null or host == null:
		return
	var t := clampf((u - start) / maxf(finish - start, 0.001), 0.0, 1.0)
	if u < start or u > finish:
		_shine.visible = false
		return
	var band := Vector2(host.size.x * 0.42, 16.0)
	_shine.visible = true
	_shine.size = band
	_shine.pivot_offset = band * 0.5
	var x := lerpf(host.position.x + 8.0, host.position.x + host.size.x - band.x - 8.0, t)
	var y := host.position.y + host.size.y * 0.42
	_shine.position = Vector2(x, y)
	_shine.modulate = Color(1.0, 0.96, 0.82, sin(t * PI) * 0.72)
	_shine.rotation = -0.18


func _start_shock(color: Color, end_scale: float) -> void:
	_shock.modulate = color
	_shock_alpha = color.a
	_shock_end = end_scale
	_shock_t = 0.0
	_shock.visible = true
	_shock.scale = Vector2.ONE * 0.2


func _dim_toward(u: float) -> void:
	var target := 0.9 if _kind == KIND_GOLD else 0.84
	_dim.color.a = lerpf(Palette.SHADOW.a, target, clampf(u, 0.0, 1.0))


func _span(phase: int, _skipped: bool) -> float:
	if phase == BONUS_IN or phase == CROWN_DOWN or phase == COUNT_BONUS:
		if _kind == KIND_NONE:
			return 0.0
	match phase:
		FADE_IN:
			return 0.16
		COUNT:
			return 0.52 if _kind == KIND_GOLD else (0.54 if _kind == KIND_SILVER else 0.78)
		BONUS_IN:
			return _sheet_span(0, 5)
		CROWN_DOWN:
			return _sheet_span(5, 10)
		COUNT_BONUS:
			return 1.42 if _kind == KIND_GOLD else 1.12
		TOTAL:
			return 0.5 if _kind == KIND_GOLD else 0.4
		HOLD:
			return 0.0
		FADE_OUT:
			return 0.0
	return 0.0


func _hand_off() -> void:
	if _handed:
		return
	_handed = true
	var done := _on_done
	_on_done = Callable()
	if done.is_valid():
		done.call()


func _hide() -> void:
	_open = false
	visible = false
	if _root:
		_root.modulate.a = 0.0
	_stop_motion()
	_hand_off()


func _stop_motion() -> void:
	_hide_flyers()
	_hide_shower()
	_hide_boom()
	_hide_crown_sheet()
	_shock_t = -1.0
	_shock_b_t = -1.0
	_shock_b_wait = -1.0
	_shake = 0.0
	if _shock:
		_shock.visible = false
	if _shock_b:
		_shock_b.visible = false
	if _shine:
		_shine.visible = false
	if _tap:
		_tap.visible = false
	if _rays:
		_rays.visible = false
		_rays.scale = Vector2.ONE
	_hide_swirl()
	if _stage:
		_stage.position = Vector2.ZERO
	for burst in _bursts:
		burst.emitting = false
		burst.speed_scale = 1.0
		burst.modulate.a = 1.0
	_fx_held = false


func _hold_fx() -> void:
	if _fx_held:
		return
	_fx_held = true
	for burst in _bursts:
		burst.speed_scale = 0.0


func _release_fx() -> void:
	if not _fx_held:
		return
	_fx_held = false
	for burst in _bursts:
		burst.speed_scale = 1.0


func _frozen() -> bool:
	if _host == null:
		return false
	var paused := false
	var inactive := false
	if "paused" in _host:
		paused = bool(_host.paused)
	if "_app_inactive" in _host:
		inactive = bool(_host._app_inactive)
	return paused or inactive


func _sfx_open() -> bool:
	var bus := AudioServer.get_bus_index("Master")
	return bus < 0 or not AudioServer.is_bus_mute(bus)


func _sfx() -> Node:
	if _host == null:
		return null
	return _host.get_node_or_null("/root/Sfx")


func _emit_at_crown(burst: CPUParticles2D) -> void:
	if burst == null:
		return
	if _crown != null and _crown.visible:
		burst.position = _crown.position + _crown.size * 0.5
	elif _coin != null:
		burst.position = _coin.position + _coin.size * 0.5
	_emit(burst)


func _emit(burst: CPUParticles2D) -> void:
	if burst == null:
		return
	burst.speed_scale = 1.0
	burst.modulate.a = 1.0
	burst.restart()
	burst.emitting = true


func _warm_burst(burst: CPUParticles2D) -> void:
	if burst == null:
		return
	burst.modulate.a = 0.04
	burst.position = Vector2(-800, -800)
	burst.restart()
	burst.emitting = true


func _ensure_textures() -> void:
	if _shine != null and _shine.texture != null:
		if _spark_dot == null:
			_spark_dot = _soft_dot(Color(1.0, 0.94, 0.7))
		if _star_tex == null:
			_star_tex = _star_spark()
		if _dissipate_gold and _dissipate_gold.texture == null:
			_dissipate_gold.texture = _spark_burst_tex(Color(1.0, 0.92, 0.45))
		if _dissipate_silver and _dissipate_silver.texture == null:
			_dissipate_silver.texture = _spark_burst_tex(Color(0.9, 0.96, 1.0))
		if _flash and _flash.texture == null:
			_flash.texture = _glow_tex()
		if _aura and _aura.texture == null:
			_aura.texture = _flash.texture if _flash != null else _glow_tex()
		return
	var gold_dot := _soft_dot(Color(1.0, 0.9, 0.5))
	var silver_dot := _soft_dot(Color(0.86, 0.93, 1.0))
	var bubble_dot := _soft_dot(Color(0.75, 0.92, 1.0))
	if _shimmer:
		_shimmer.texture = gold_dot
	if _burst:
		_burst.texture = gold_dot
	if _sparkle:
		_sparkle.texture = silver_dot
	if _bubbles:
		_bubbles.texture = bubble_dot
	if _dissipate_gold:
		_dissipate_gold.texture = _spark_burst_tex(Color(1.0, 0.92, 0.45))
	if _dissipate_silver:
		_dissipate_silver.texture = _spark_burst_tex(Color(0.9, 0.96, 1.0))
	if _flash:
		_flash.texture = _glow_tex()
	if _aura:
		_aura.texture = _flash.texture
	if _shine:
		_shine.texture = _shine_tex()
	_spark_dot = gold_dot
	_star_tex = _star_spark()
	if _dissipate_gold and _dissipate_gold.texture == null:
		_dissipate_gold.texture = _spark_burst_tex(Color(1.0, 0.92, 0.45))
	for spark in _crown_sparks:
		spark.texture = gold_dot
	if _shock:
		_shock.texture = _ring_tex()
	if _shock_b:
		_shock_b.texture = _ring_tex()
	for mote in _motes:
		mote.texture = gold_dot


func _make_burst(node_name: String, amount: int, ramp: Gradient, speed_min: float, speed_max: float, gravity_y: float, life: float) -> CPUParticles2D:
	var burst := CPUParticles2D.new()
	burst.name = node_name
	burst.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	burst.amount = amount
	burst.one_shot = true
	burst.explosiveness = 0.92
	burst.lifetime = life
	burst.randomness = 0.22
	burst.local_coords = true
	burst.emitting = false
	burst.direction = Vector2(0, -1)
	burst.spread = 180.0
	burst.gravity = Vector2(0, gravity_y)
	burst.initial_velocity_min = speed_min
	burst.initial_velocity_max = speed_max
	burst.scale_amount_min = 0.65
	burst.scale_amount_max = 1.8
	burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 8.0
	burst.color_ramp = ramp
	_bursts.append(burst)
	return burst


func _ramp(core: Color, edge: Color) -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(core.r, core.g, core.b, 1.0))
	ramp.set_color(1, edge)
	return ramp


func _star_spark() -> ImageTexture:
	var n := 17
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var mid := 8.0
	for y in n:
		for x in n:
			var dx := absf(float(x) - mid)
			var dy := absf(float(y) - mid)
			var arm := maxf(0.0, 1.0 - (dx * 0.22 + dy)) * maxf(0.0, 1.0 - (dy * 0.22 + dx))
			var core := clampf(1.0 - Vector2(dx, dy).length() / 2.4, 0.0, 1.0)
			var alpha := clampf(maxf(arm, core * core), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 0.97, 0.86, alpha))
	return ImageTexture.create_from_image(image)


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


func _shine_tex() -> ImageTexture:
	var w := 64
	var h := 16
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var across := sin(float(x) / float(w - 1) * PI)
			var down := 1.0 - absf(float(y) / float(h - 1) - 0.5) * 2.0
			var alpha := across * down
			image.set_pixel(x, y, Color(1.0, 0.97, 0.86, alpha * alpha))
	return ImageTexture.create_from_image(image)


func _spark_burst_tex(rgb: Color) -> ImageTexture:
	var n := 22
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var mid := 10.5
	for y in n:
		for x in n:
			var dx := absf(float(x) - mid)
			var dy := absf(float(y) - mid)
			var arm := maxf(0.0, 1.0 - (dx * 0.18 + dy * 0.72)) * maxf(0.0, 1.0 - (dy * 0.18 + dx * 0.72))
			var core := clampf(1.0 - Vector2(dx, dy).length() / 4.2, 0.0, 1.0)
			var alpha := clampf(maxf(arm, core), 0.0, 1.0)
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, alpha))
	return ImageTexture.create_from_image(image)


func _glow_tex() -> ImageTexture:
	var n := 64
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var center := Vector2(31.5, 31.5)
	for y in n:
		for x in n:
			var dist := Vector2(float(x), float(y)).distance_to(center) / 31.5
			var core := clampf(1.0 - dist / 0.62, 0.0, 1.0)
			var halo := clampf(1.0 - dist, 0.0, 1.0)
			var alpha := clampf(core * core * 1.15 + halo * halo * 0.7, 0.0, 1.0)
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	return ImageTexture.create_from_image(image)


func _ring_tex() -> ImageTexture:
	var n := 48
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var center := Vector2(23.5, 23.5)
	for y in n:
		for x in n:
			var dist := Vector2(float(x), float(y)).distance_to(center) / 23.5
			var band := clampf(1.0 - absf(dist - 0.72) / 0.16, 0.0, 1.0)
			image.set_pixel(x, y, Color(1, 1, 1, band * band))
	return ImageTexture.create_from_image(image)


func _quad(a: Vector2, b: Vector2, c: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return a * u * u + b * 2.0 * u * t + c * t * t


func _ease_out(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


func _ease_out_back(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	var c1 := 1.4
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(u - 1.0, 3.0) + c1 * pow(u - 1.0, 2.0)


func _spring(t: float) -> float:
	if t < 0.09:
		return lerpf(0.35, 1.22, t / 0.09)
	return 1.0 + sin((t - 0.09) * 17.0) * exp(-(t - 0.09) * 8.0) * 0.16
