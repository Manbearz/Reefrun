class_name ReefFish
extends Node2D

signal died

const CTRL_PLAYER := 0
const CTRL_PLAYBACK := 1
const CTRL_AI := 2

var is_player := false
var control := CTRL_PLAYER
var skin := "fish_blue"
var display_name := "You"
var alive := true
var started := false
var velocity := Vector2.ZERO
var survive_pipes := 9999
var pipes_cleared := 0
var look_ahead := 0.0
var skill := 0.55
var flap_cd := 0.0 # AI anti-spam only. Local player input never checks this.
var bob_t := 0.0
var rest_y := 0.0
var x_jitter := 0.0
var start_origin := Vector2.ZERO
var rng := RandomNumberGenerator.new()
var ghost_run
var next_flap_index := 0

var _sprite: Sprite2D
var _hat: Sprite2D
var _hit_area: Area2D
var _hit_shape: CollisionShape2D
var motion_lock := false
var swim_lock := false
var coral_glide := false
# How much of the Coral Caverns glide is in charge: 0 is normal swimming and 1
# is the cave. The cave sets it every step. Everything else only reads it.
var coral_weight := 0.0
var coral_exit_tap := false
var dive_face := 0.0
var dive_pose := 0.0
var dive_tilt := 0.0


func setup(p_skin: String, p_player: bool, origin: Vector2, p_name: String) -> void:
	skin = p_skin
	is_player = p_player
	display_name = p_name
	position = origin
	start_origin = origin
	rest_y = origin.y
	x_jitter = origin.x - RR.PLAYER_X
	bob_t = 0.0
	control = CTRL_PLAYER if p_player else CTRL_AI


func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_sprite = Sprite2D.new()
	_sprite.texture = _tex(skin)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var tex_size := Vector2(116.0, 104.0)
	if _sprite.texture:
		tex_size = _sprite.texture.get_size()
	# Classic fish stay on their tuned width. Every other fish matches their height.
	var fit := 104.0 / maxf(tex_size.y, 1.0)
	if RR.FISH_IDS.find(skin) < RR.FREE_FISH:
		fit = 116.0 / maxf(tex_size.x, 1.0)
	var s := RR.FISH_SCALE * fit * (1.16 if is_player else 0.92)
	_sprite.scale = Vector2.ONE * s
	_sprite.z_index = 20 if is_player else 8
	add_child(_sprite)
	_hat = Sprite2D.new()
	_hat.centered = true
	_hat.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_hat.z_index = 1
	_sprite.add_child(_hat)
	if is_player:
		apply_hat(GameSession.hat_index)
	else:
		apply_hat(-1)
	if not is_player:
		modulate = Color(1, 1, 1, RR.GHOST_ALPHA)
		return
	_hit_area = Area2D.new()
	_hit_area.monitoring = true
	_hit_area.monitorable = false
	_hit_area.collision_layer = 2
	_hit_area.collision_mask = 1
	var capsule := CapsuleShape2D.new()
	capsule.radius = RR.FISH_HIT * 1.12
	capsule.height = RR.FISH_BODY * 1.12
	var shape := CollisionShape2D.new()
	shape.shape = capsule
	shape.rotation = PI * 0.5
	_hit_shape = shape
	_hit_area.add_child(shape)
	_hit_area.area_entered.connect(_on_hit)
	add_child(_hit_area)


func apply_hat(index: int) -> void:
	if _hat == null:
		return
	if index < 0 or index >= RR.HAT_COUNT:
		_hat.visible = false
		return
	_hat.texture = _tex(RR.hat_id(index))
	_hat.visible = _hat.texture != null
	_hat.centered = true
	var tex_size := Vector2.ZERO
	if _sprite and _sprite.texture:
		tex_size = _sprite.texture.get_size()
	_hat.position = RR.hat_anchor(skin, tex_size)
	_hat.offset = RR.hat_brim_offset(_hat.texture)
	_hat.scale = Vector2.ONE * RR.hat_local_scale(_sprite.scale.x)


func reset_for_match() -> void:
	position = start_origin
	velocity = Vector2.ZERO
	coral_glide = false
	coral_weight = 0.0
	coral_exit_tap = false
	next_flap_index = 0
	bob_t = 0.0
	if _sprite:
		_sprite.rotation = 0.0
		_sprite.position = Vector2.ZERO
	if is_player:
		apply_hat(GameSession.hat_index)


func simulate_vertical(delta: float) -> void:
	velocity.y = minf(velocity.y + RR.GRAVITY * delta, RR.TERMINAL)
	position.y += velocity.y * delta


func hold_dive(face: float) -> void:
	motion_lock = true
	dive_face = clampf(face, 0.0, 1.0)
	velocity = Vector2.ZERO
	# Dive obstacles are not interpolated. Match them so the drawn fish is the
	# pose the dive hit test uses. Swimming restores inheritance below.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func set_dive_facing(pose: float, tilt: float) -> void:
	dive_pose = clampf(pose, 0.0, 1.0)
	dive_tilt = clampf(tilt, -0.2, 0.2)


func release_dive() -> void:
	motion_lock = false
	swim_lock = false
	coral_glide = false
	coral_weight = 0.0
	coral_exit_tap = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	dive_face = 0.0
	dive_pose = 0.0
	dive_tilt = 0.0
	if alive:
		velocity = Vector2.ZERO
	if _sprite:
		_sprite.rotation = 0.0
		_sprite.position = Vector2.ZERO
	if _hit_shape:
		_hit_shape.rotation = PI * 0.5


func tick(delta: float) -> void:
	if motion_lock and alive:
		_apply_dive_facing(delta)
		if is_player and _fatal_overlap():
			kill()
		return
	if swim_lock and alive:
		if coral_glide:
			_face_coral(delta)
		else:
			_face_velocity()
		if is_player:
			position.x = RR.PLAYER_X
		return
	if not alive:
		simulate_vertical(delta)
		_sprite.rotation = lerp_angle(_sprite.rotation, PI * 0.45, 0.18)
		return
	if not started:
		bob_t += delta * 3.2
		position.y = rest_y + sin(bob_t) * 7.0
		_sprite.rotation = -0.22 + sin(bob_t) * 0.10
		return
	if control == CTRL_AI:
		_ghost_think()
		flap_cd = maxf(flap_cd - delta, 0.0)
		simulate_vertical(delta)
		return
	if control == CTRL_PLAYBACK:
		simulate_vertical(delta)
		_face_velocity()
		return
	simulate_vertical(delta)
	_face_velocity()
	position.x = RR.PLAYER_X
	if position.y < RR.PLAY_TOP or position.y > RR.screen_bottom():
		kill()
		return
	if _fatal_overlap():
		kill()


func _apply_dive_facing(delta: float) -> void:
	if _sprite == null:
		return
	# The sprite faces right at rotation 0. Half a turn clockwise points it down.
	var target := PI * 0.5 * dive_pose + dive_tilt
	var follow := 1.0 - exp(-maxf(delta, 0.0) * 9.0)
	_sprite.rotation = lerp_angle(_sprite.rotation, target, follow)
	if _hit_shape:
		_hit_shape.rotation = lerpf(PI * 0.5, 0.0, dive_pose)


func _face_coral(delta: float) -> void:
	if _sprite == null:
		return
	var glide := CoralCourse.smooth_tilt(_sprite.rotation, velocity.y, delta)
	if coral_weight >= 1.0:
		_sprite.rotation = glide
		return
	# While the controls are handed over the pose is handed over too, from the
	# normal tilt to the glide tilt and back, so the fish never snaps between them.
	_sprite.rotation = lerp_angle(velocity_tilt(velocity.y), glide, coral_weight)


static func velocity_tilt(vy: float) -> float:
	return clampf(remap(vy, -RR.FLAP, 420.0, -0.45, 1.15), -0.5, 1.2)


func _face_velocity() -> void:
	_sprite.rotation = velocity_tilt(velocity.y)


func flap(play_sound := false) -> void:
	if motion_lock or not alive:
		return
	# The cave glide takes the tap away only once it is fully in charge. Before
	# that a tap is a smaller push the more of the glide has taken over. A fish
	# locked by anything else, like the shark dive, still ignores it.
	var handing_over := swim_lock and coral_glide and coral_weight < 1.0
	if swim_lock and not handing_over and not coral_exit_tap:
		return
	started = true
	if coral_exit_tap:
		# A new tap during the exit blend is a full flap. A finger that was
		# already held never reaches here, so the hold cannot become a jump.
		velocity.y = -RR.FLAP
	elif handing_over and coral_weight > 0.0:
		velocity.y = CoralCourse.tap_velocity(velocity.y, coral_weight)
	else:
		velocity.y = -RR.FLAP
	if is_player:
		flap_cd = 0.0
	else:
		flap_cd = 0.08
	if _sprite and not handing_over:
		_face_velocity()
	if play_sound:
		var sfx := get_node_or_null("/root/Sfx")
		if sfx:
			sfx.play("swim")


func _ghost_think() -> void:
	if flap_cd > 0.0:
		return
	var target := look_ahead
	if pipes_cleared >= survive_pipes:
		target += 90.0 * (1.0 if rng.randf() > 0.5 else -1.0)
	elif position.y < RR.PLAY_TOP + 36.0:
		return
	var bias := (0.5 - skill) * 28.0
	if position.y > target + 10.0 + bias:
		flap()
		flap_cd = lerpf(0.16, 0.08, skill) + rng.randf() * 0.05
	elif velocity.y > 360.0:
		flap()
		flap_cd = 0.12


func kill() -> void:
	if not alive:
		return
	motion_lock = false
	swim_lock = false
	coral_glide = false
	coral_weight = 0.0
	coral_exit_tap = false
	dive_pose = 0.0
	dive_tilt = 0.0
	if _hit_shape:
		_hit_shape.rotation = PI * 0.5
	alive = false
	if velocity.y < 80.0:
		velocity.y = 120.0
	died.emit()
	if is_player:
		var puff := Sprite2D.new()
		puff.texture = _tex("splash_b")
		puff.scale = Vector2.ONE * 0.45
		puff.z_index = 24
		add_child(puff)


func _on_hit(area: Area2D) -> void:
	if is_player and _overlap_kills(area):
		kill()


func _fatal_overlap() -> bool:
	if _hit_area == null:
		return false
	for area in _hit_area.get_overlapping_areas():
		if _overlap_kills(area):
			return true
	return false


func _overlap_kills(area: Area2D) -> bool:
	if area == null or motion_lock:
		return false
	var spear := area.get_parent()
	if spear is ReefHarpoon:
		var host: Node = self
		while host:
			if host.has_method("harpoon_area_kills"):
				return bool(host.harpoon_area_kills(position.y, int(spear.lane)))
			host = host.get_parent()
		return true
	return true


func _tex(id: String) -> Texture2D:
	var sprites := get_node_or_null("/root/Sprites")
	if sprites == null:
		return null
	return sprites.tex(id)
