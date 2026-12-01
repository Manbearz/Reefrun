extends SceneTree

const EXCLUDED := [
	"spears.png", "arch.png", "rock_a.png", "rock_g.png", "rock_h.png",
	"mine_d.png", "mine_chain_a.png", "mine_chain_b.png",
	"jelly_purple.png", "jelly_blue.png", "jelly_orange.png", "jelly_small.png",
	"seaweed_a.png", "seaweed_b.png", "seaweed_c.png", "seaweed_d.png", "seaweed_e.png",
	"coral_a.png", "coral_b.png", "coral_c.png", "coral_d.png",
	"bubbles_a.png", "bubbles_c.png",
]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _check("editor gate", _test_gate()) and ok
	ok = _check("sandbox", _test_sandbox()) and ok
	ok = _check("catalog", _test_catalog()) and ok
	ok = _check("passages", _test_passages()) and ok
	ok = _check("launch", await _test_launch()) and ok
	DiveTestMode.disarm()
	DeepDiveConfig.show_bodies = false
	print("[dive-lab] %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _check(name: String, passed: bool) -> bool:
	if not passed:
		push_error("[dive-lab] FAIL %s" % name)
	return passed


func _test_gate() -> bool:
	if not (OS.has_feature("editor") and not OS.has_feature("template")):
		push_error("[dive-lab] this runner is not an editor binary")
		return false
	if not DiveTestMode.allowed():
		return false
	DiveTestMode.disarm()
	var events := GameplayEvents.new()
	if events.editor_arm_dive(3):
		push_error("[dive-lab] dive arm worked while the test was off")
		return false
	if not DiveTestMode.arm(1, 4):
		return false
	if not DiveTestMode.engaged() or DiveTestMode.pipe_for_level(1) != 30:
		return false
	if DiveTestMode.pipe_for_level(17) != DeepDiveConfig.dive_pipe(16):
		return false
	if not events.editor_arm_dive(17) or events.dive_number != 16 or events.pipes_passed != DiveTestMode.pipe_for_level(17):
		push_error("[dive-lab] arm did not sit on dive 17")
		return false
	DeepDiveConfig.show_bodies = true
	if not DeepDiveConfig.collision_debug():
		return false
	DeepDiveConfig.show_bodies = false
	if DeepDiveConfig.collision_debug():
		return false
	DiveTestMode.disarm()
	if DiveTestMode.engaged() or events.editor_arm_dive(1):
		return false
	return true


func _test_sandbox() -> bool:
	var session := root.get_node("GameSession")
	var coins := int(session.coins)
	var best := int(session.best_score)
	var games := int(session.games_played)
	if not DiveTestMode.arm(4, 99):
		return false
	session.prepare_dive_test(99)
	session.add_coins(7)
	session.record_run(400, 1, 1)
	var held := (
		int(session.coins) == coins
		and int(session.best_score) == best
		and int(session.games_played) == games
		and int(session.course_seed) == 99
		and str(session.match_mode) == "unlimited"
	)
	DiveTestMode.disarm()
	if not held:
		push_error("[dive-lab] sandbox wrote player data")
	return held


func _test_catalog() -> bool:
	var items := DiveTestMode.catalog()
	if items.size() != 24:
		push_error("[dive-lab] catalog %d" % items.size())
		return false
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var seen: Dictionary = {}
	for item in items:
		var spec: Dictionary = item["spec"]
		if str(spec.get("kind", "")) == "decor":
			var decor := str(spec.get("decor", ""))
			if decor != "bubbles_b" and decor != "bubbles_d":
				return false
			seen[decor] = true
			continue
		obs.present(spec)
		if not _obstacle_ok(obs, spec, true):
			push_error("[dive-lab] bad catalog %s" % item["id"])
			obs.free()
			return false
		for spr in obs._sprites:
			if spr.visible and spr.texture:
				seen[spr.texture.resource_path.get_file()] = true
	obs.free()
	for file in ["net_a.png", "net_b.png", "net_c.png", "net_d.png", "rock_b.png", "rock_c.png", "rock_d.png", "rock_e.png", "rock_f.png", "planks.png", "mine_a.png", "mine_b.png", "mine_c.png", "bubbles_b", "bubbles_d"]:
		if not seen.has(file):
			push_error("[dive-lab] catalog missed %s" % file)
			return false
	return true


func _test_launch() -> bool:
	var session := root.get_node("GameSession")
	var coins := int(session.coins)
	var games := int(session.games_played)
	var seed := int(session.course_seed)
	var mode := str(session.match_mode)
	if not DiveTestMode.arm(2, 42):
		return false
	var game: Node = load("res://scenes/game/game.tscn").instantiate()
	root.add_child(game)
	for _i in 8:
		await process_frame
	var events: GameplayEvents = game.get("_events")
	var score := int(game.get("score"))
	var started := bool(game.get("started"))
	var panel: Node = game.get("_dive_panel")
	var ok := (
		started
		and events != null
		and score == DiveTestMode.pipe_for_level(2)
		and events.dive_number >= 1
		and panel != null
		and int(session.coins) == coins
		and int(session.games_played) == games
	)
	if not ok:
		push_error("[dive-lab] launch started=%s score=%d dive=%s panel=%s" % [started, score, events.dive_number if events else -1, panel != null])
	game.free()
	DiveTestMode.disarm()
	session.course_seed = seed
	session.match_mode = mode
	return ok


func _test_passages() -> bool:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var checked := 0
	for level in range(1, 18):
		for seed in range(1, 4):
			for spec in DiveCourse.generate(level, seed):
				obs.present(spec)
				checked += 1
				if not _obstacle_ok(obs, spec, false):
					push_error("[dive-lab] blocked dive %d seed %d %s" % [level, seed, spec.get("kind", "")])
					obs.free()
					return false
				if str(spec.get("kind", "")) == "jelly" and not _named(obs, ["mine_a.png", "mine_b.png", "mine_c.png"]):
					push_error("[dive-lab] jelly was not a mine")
					obs.free()
					return false
	obs.free()
	print("[dive-lab] passages=%d" % checked)
	return checked > 500


func _obstacle_ok(obs: DiveObstacle, spec: Dictionary, strict_edge: bool) -> bool:
	obs.place(DeepDiveConfig.FISH_Y - obs.band_center)
	var gap_center := obs.gap_x + obs.gap_w * 0.5
	var radius := DeepDiveConfig.fish_half_y()
	if obs.overlaps_art(gap_center, DeepDiveConfig.FISH_Y, radius):
		push_error("[dive-lab] opening blocked")
		return false
	var solid := obs.solid_world()
	if solid.x < 0.0 or not obs.clips_body(solid.x, solid.y):
		push_error("[dive-lab] solid miss")
		return false
	var wood := obs.opaque_span()
	if wood.y > wood.x and (wood.x < -4.0 or wood.y > RR.VIEW_W + 4.0):
		push_error("[dive-lab] wood %.1f..%.1f" % [wood.x, wood.y])
		return false
	var left_edge := 9999.0
	var right_edge := -1.0
	var saw_left_rock := false
	var saw_right_rock := false
	for spr in obs._sprites:
		if not spr.visible or spr.texture == null:
			continue
		var file := spr.texture.resource_path.get_file()
		if file in EXCLUDED:
			return false
		if not is_equal_approx(spr.scale.x, spr.scale.y) or spr.scale.x <= 0.0:
			return false
		if spr.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
			return false
		var half := _half_width(spr)
		var left := spr.position.x - half
		var right := spr.position.x + half
		if file != "planks.png" and (left < -2.0 or right > RR.VIEW_W + 2.0):
			return false
		if file.begins_with("rock_"):
			if not spr.flip_h:
				saw_left_rock = true
				left_edge = minf(left_edge, left)
			else:
				saw_right_rock = true
				right_edge = maxf(right_edge, right)
		if file == "planks.png" and obs.art_gap_intrusion() > 3.0:
			push_error("[dive-lab] plank intrusion %.1f" % obs.art_gap_intrusion())
			return false
		if file.begins_with("mine_") and spr.position.x > obs.gap_x and spr.position.x < obs.gap_x + obs.gap_w:
			return false
	if strict_edge and saw_left_rock and left_edge > 8.0:
		return false
	if strict_edge and saw_right_rock and right_edge < RR.VIEW_W - 8.0:
		return false
	return true


func _half_width(spr: Sprite2D) -> float:
	var hx := float(spr.texture.get_width()) * spr.scale.x * 0.5
	var hy := float(spr.texture.get_height()) * spr.scale.y * 0.5
	return hx * absf(cos(spr.rotation)) + hy * absf(sin(spr.rotation))


func _gap_overlap(obs: DiveObstacle, left: float, right: float) -> float:
	if right <= obs.gap_x or left >= obs.gap_x + obs.gap_w:
		return 0.0
	return minf(right, obs.gap_x + obs.gap_w) - maxf(left, obs.gap_x)


func _named(obs: DiveObstacle, files: Array) -> bool:
	for spr in obs._sprites:
		if spr.visible and spr.texture and spr.texture.resource_path.get_file() in files:
			return true
	return false
