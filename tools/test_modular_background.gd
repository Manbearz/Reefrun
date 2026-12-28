extends SceneTree

# Short checks for the modular underwater background, ambient schools, and
# event pause/resume. Not a full regression.
# Godot --headless --path . --script res://tools/test_modular_background.gd

const TAG := "[modular-bg]"
const DT := 1.0 / 60.0

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	var sprites := root.get_node_or_null("Sprites")
	if sprites and sprites.has_method("await_gameplay"):
		await sprites.await_gameplay()
	_check_textures()
	_check_edges()
	await _check_world()
	await _check_events()
	print("%s failed=%d" % [TAG, _failed])
	print("%s %s" % [TAG, "ok" if _failed == 0 else "failed"])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("%s pass %s" % [TAG, name])
	else:
		_failed += 1
		print("%s FAIL %s %s" % [TAG, name, detail])


func _check_textures() -> void:
	var sprites := root.get_node("Sprites")
	var loaded := 0
	for i in 12:
		var id := "bg_%02d" % (i + 1)
		var tex: Texture2D = sprites.tex(id)
		if tex and tex.get_width() == 720 and tex.get_height() == 1280:
			loaded += 1
		else:
			_check("texture_%s" % id, false, "missing or wrong size")
	_check("twelve_textures", loaded == 12, "loaded %d" % loaded)
	var ids: PackedStringArray = sprites.gameplay_ids()
	var listed := 0
	for i in 12:
		if ids.has("bg_%02d" % (i + 1)):
			listed += 1
	_check("preloaded_as_gameplay", listed == 12, "listed %d" % listed)


func _check_edges() -> void:
	var sprites := root.get_node("Sprites")
	var images: Array[Image] = []
	for i in 12:
		var tex: Texture2D = sprites.tex("bg_%02d" % (i + 1))
		if tex == null:
			_check("edge_images", false, "texture missing")
			return
		var image := tex.get_image()
		if image == null:
			_check("edge_images", false, "no image")
			return
		if image.is_compressed():
			image.decompress()
		images.append(image)
	var worst := 0
	for a in 12:
		for b in 12:
			var left: Image = images[a]
			var right: Image = images[b]
			var h := mini(left.get_height(), right.get_height())
			for y in h:
				var c0 := left.get_pixel(left.get_width() - 1, y)
				var c1 := right.get_pixel(0, y)
				var delta := int(round(absf(c0.r - c1.r) * 255.0))
				delta = maxi(delta, int(round(absf(c0.g - c1.g) * 255.0)))
				delta = maxi(delta, int(round(absf(c0.b - c1.b) * 255.0)))
				delta = maxi(delta, int(round(absf(c0.a - c1.a) * 255.0)))
				if delta > worst:
					worst = delta
	_check("edges_match", worst == 0, "worst channel delta %d" % worst)


func _check_world() -> void:
	var world_script: GDScript = load("res://scenes/game/world.gd")
	var world: Node2D = world_script.new()
	root.add_child(world)
	await process_frame
	world.apply_screen_layout()
	var sprites: Array = world.backdrop_sprites()
	_check("pool_ready", sprites.size() == 4, "pool %d" % sprites.size())
	var loaded := true
	for spr in sprites:
		if spr.texture == null or spr.texture.get_width() != 720:
			loaded = false
	_check("world_textures", loaded)
	_check_layout(world, "phone")
	var saved := root.size
	root.size = Vector2i(540, 1200)
	world.apply_screen_layout()
	_check_layout(world, "tall")
	root.size = Vector2i(820, 1180)
	world.apply_screen_layout()
	_check_layout(world, "tablet_window")
	root.size = saved
	world.apply_screen_layout()

	world.follow(0.0)
	var before: float = world.backdrop_scroll()
	world.follow(200.0)
	var moved: float = world.backdrop_scroll() - before
	_check("quarter_speed", is_equal_approx(moved, 50.0), "moved %.3f" % moved)
	world.follow(200.0)
	_check("paused_scroll_holds", is_equal_approx(world.backdrop_scroll(), before + 50.0))
	world.follow(400.0)
	_check("resume_scroll", is_equal_approx(world.backdrop_scroll(), before + 100.0))

	var seen := {}
	var repeats := 0
	var scroll := 400.0
	var seams_ok := true
	for _step in 48:
		scroll += world.backdrop_tile_width() / 0.25 + 1.0
		world.follow(scroll)
		var ids: PackedInt32Array = world.backdrop_indices()
		for index in ids:
			seen[index] = true
		for i in range(1, ids.size()):
			if ids[i] == ids[i - 1]:
				repeats += 1
		if not _seams_hold(world):
			seams_ok = false
			break
	_check("seams_during_scroll", seams_ok)
	_check("no_immediate_repeat", repeats == 0, "repeats %d" % repeats)
	_check("uses_many_backdrops", seen.size() >= 8, "seen %d" % seen.size())

	seed(4242)
	var expected := randi()
	seed(4242)
	world.follow(scroll + 80.0)
	world.tick_decor(DT)
	world.force_school_spawn()
	var after := randi()
	_check("visual_rng_isolated", after == expected, "rng changed")

	_check("school_spawned", world.school_count() >= 1, "live %d" % world.school_count())
	var school_ok := _school_rules(world)
	_check("school_rules", school_ok)
	var watched: Array[Sprite2D] = []
	for spr in world.school_sprites():
		if spr.visible:
			watched.append(spr)
	var guard := 0
	var still_visible := true
	while still_visible and guard < 2400:
		world.tick_decor(DT)
		guard += 1
		still_visible = false
		for spr in watched:
			if spr.visible:
				still_visible = true
	var left_screen := not still_visible
	for spr in watched:
		if spr.texture == null:
			left_screen = false
			continue
		var half := spr.texture.get_width() * spr.scale.x * 0.5
		if spr.position.x + half > 0.0 and spr.position.x - half < RR.VIEW_W:
			left_screen = false
	_check("school_despawns_offscreen", left_screen and guard < 2400, "frames %d" % guard)

	world.set_ambient_sharks(false)
	world.tick_decor(DT)
	var shark: Sprite2D = world.ambient_shark()
	_check("sharks_disabled", shark == null or not shark.visible)
	world.set_ambient_sharks(true)
	_check("sharks_reenabled", world.ambient_sharks_enabled())

	var nodes_before := _count_nodes(world)
	var started := Time.get_ticks_usec()
	for _frame in 180:
		scroll += RR.PIPE_SPEED * DT
		world.follow(scroll)
		world.tick_decor(DT)
	var elapsed := Time.get_ticks_usec() - started
	var nodes_after := _count_nodes(world)
	_check("pooled_nodes_stable", nodes_before == nodes_after, "%d -> %d" % [nodes_before, nodes_after])
	_check("tick_budget_60", elapsed < 180000, "usec %d" % elapsed)
	started = Time.get_ticks_usec()
	for _frame in 180:
		scroll += RR.PIPE_SPEED * (1.0 / 120.0)
		world.follow(scroll)
		world.tick_decor(1.0 / 120.0)
	elapsed = Time.get_ticks_usec() - started
	_check("tick_budget_120", elapsed < 180000, "usec %d" % elapsed)

	world.queue_free()
	await process_frame


func _check_layout(world, label: String) -> void:
	var sprites: Array = world.backdrop_sprites()
	var scale_ok := true
	var cover := true
	var first_scale: Vector2 = sprites[0].scale
	for spr in sprites:
		if spr.scale != first_scale:
			scale_ok = false
		var drawn_w: float = 720.0 * spr.scale.x
		var drawn_h: float = 1280.0 * spr.scale.y
		if drawn_w + 0.01 < RR.VIEW_W or drawn_h + 0.01 < RR.screen_bottom() + RR.BG_SINK:
			cover = false
	_check("%s_uniform_scale" % label, scale_ok and is_equal_approx(first_scale.x, first_scale.y))
	_check("%s_covers_screen" % label, cover, "scale %.4f bottom %.1f" % [first_scale.x, RR.screen_bottom()])
	_check("%s_seams" % label, _seams_hold(world))


func _seams_hold(world) -> bool:
	var sprites: Array = world.backdrop_sprites()
	var tile: float = world.backdrop_tile_width()
	if sprites.size() < 2 or tile <= 1.0:
		return false
	for i in range(sprites.size() - 1):
		var gap: float = sprites[i + 1].position.x - (sprites[i].position.x + tile)
		if absf(gap) > 0.01:
			return false
		if sprites[i].scale != sprites[i + 1].scale:
			return false
		if absf(sprites[i].position.y - sprites[i + 1].position.y) > 0.01:
			return false
	var right: float = sprites[sprites.size() - 1].position.x + tile
	return sprites[0].position.x <= 0.01 and right >= RR.VIEW_W - 0.01


func _school_rules(world) -> bool:
	var visible := 0
	var player_scale := 0.0
	var sprites := root.get_node("Sprites")
	for spr in world.school_sprites():
		if not spr.visible:
			continue
		visible += 1
		if spr.texture == null:
			return false
		var skin := ""
		for id in RR.FISH_IDS:
			if sprites.tex(id) == spr.texture:
				skin = id
				break
		if skin == "":
			return false
		var tex_size: Vector2 = spr.texture.get_size()
		var fit := 104.0 / maxf(tex_size.y, 1.0)
		if RR.FISH_IDS.find(skin) < RR.FREE_FISH:
			fit = 116.0 / maxf(tex_size.x, 1.0)
		player_scale = RR.FISH_SCALE * fit * 1.16
		var ratio: float = spr.scale.x / maxf(player_scale, 0.001)
		if ratio < 0.19 or ratio > 0.41:
			print("%s school scale ratio %.3f" % [TAG, ratio])
			return false
		if spr.modulate.a > 0.5 or spr.modulate.b <= spr.modulate.r:
			return false
		var half: float = spr.texture.get_width() * spr.scale.x * 0.5
		var onscreen: bool = spr.position.x + half > 0.0 and spr.position.x - half < RR.VIEW_W
		if onscreen:
			print("%s school spawned onscreen x=%.1f" % [TAG, spr.position.x])
			return false
		if spr.get_child_count() != 0:
			return false
	return visible >= 3 and visible <= 7


func _count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


func _check_events() -> void:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved_seed: int = session.course_seed
	session.match_mode = "unlimited"
	session.course_seed = 4242
	var game = load("res://scenes/game/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	if game.world == null or game._events == null:
		_check("game_world", false)
		session.match_mode = saved_mode
		session.course_seed = saved_seed
		return
	_check("dedicated_event_nodes", game._coral_field != null or game._events != null)
	_check("harpoon_setup", game._harpoons.size() > 0, "harpoons %d" % game._harpoons.size())

	game.started = true
	game.finished = false
	game.paused = false
	game._in_lobby = false
	game._run_ground_locked = true
	game.scroll = 120.0
	game._scroll_step = RR.PIPE_SPEED * DT
	game._present_course()
	game.paused = true
	game._process(DT)
	var scroll_before: float = game.world.backdrop_scroll()
	game._process(DT)
	_check("pause_holds_background", is_equal_approx(game.world.backdrop_scroll(), scroll_before), "scroll %.3f" % game.world.backdrop_scroll())
	game.paused = false
	for _frame in 8:
		game._physics_process(DT)
		game._process(DT)
	_check("resume_moves_background", game.world.backdrop_scroll() > scroll_before + 0.5, "scroll %.3f" % game.world.backdrop_scroll())

	game._events.debug_force_state(GameplayEvents.State.SHARK_ACTIVE)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	_check("shark_event_hides_ambient", not game.world.ambient_sharks_enabled())
	game.world.tick_decor(DT)
	var shark: Sprite2D = game.world.ambient_shark()
	_check("shark_event_sprite_hidden", shark == null or not shark.visible)

	game._events.debug_force_state(GameplayEvents.State.NORMAL)
	game._synced_state = GameplayEvents.State.SHARK_CLEANUP
	game._sync_events()
	_check("shark_event_restores_ambient", game.world.ambient_sharks_enabled())

	game._events.debug_force_state(GameplayEvents.State.HARPOON_WARNING)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	_check("harpoon_keeps_ambient_sharks", game.world.ambient_sharks_enabled())

	game._events.debug_force_state(GameplayEvents.State.CORAL_INTRO)
	game._synced_state = GameplayEvents.State.NORMAL
	game._sync_events()
	_check("coral_keeps_background_pool", game.world.backdrop_sprites().size() == 4)

	game.world.set_depth_blend(1.0)
	game.world.tick_decor(DT)
	_check("dive_hides_schools", game.world.school_count() == 0)
	var dive_shark: Sprite2D = game.world.ambient_shark()
	_check("dive_hides_ambient_shark", dive_shark == null or not dive_shark.visible)
	game.world.set_depth_blend(0.0)
	_check("dive_restores_backdrop_tint", game.world.backdrop_sprites()[0].modulate == Color(1, 1, 1))

	var course_before: float = game.scroll
	game._events.debug_force_state(GameplayEvents.State.DEEP_DIVE)
	game._physics_process(DT)
	_check("dive_holds_course_scroll", is_equal_approx(game.scroll, course_before), "scroll %.3f" % game.scroll)

	game.queue_free()
	await process_frame
	session.match_mode = saved_mode
	session.course_seed = saved_seed
