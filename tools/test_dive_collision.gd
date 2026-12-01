extends SceneTree

const SEEDS := 20
const PIPE_LIMIT := 1000


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _fish_lock() and ok
	ok = _debug_gate() and ok
	ok = _catalog() and ok
	ok = _lane_matrix() and ok
	ok = _rates() and ok
	ok = _course() and ok
	quit(0 if ok else 1)


func _fish_lock() -> bool:
	var script: GDScript = load("res://scenes/game/fish.gd") as GDScript
	if script == null:
		push_error("[dive-collision] fish script did not load")
		return false
	var fish = script.new()
	root.add_child(fish)
	var area := Area2D.new()
	fish.hold_dive(0.0)
	var dive_safe: bool = not bool(fish._overlap_kills(area))
	var dive_still: bool = fish.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF
	fish.release_dive()
	var swim_hits: bool = bool(fish._overlap_kills(area))
	var swim_interp: bool = fish.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	area.free()
	fish.free()
	if not dive_safe or not swim_hits or not dive_still or not swim_interp:
		push_error("[dive-collision] fish lock dive=%s swim=%s interp=%s/%s" % [dive_safe, swim_hits, dive_still, swim_interp])
		return false
	return true


func _debug_gate() -> bool:
	DeepDiveConfig.show_bodies = false
	DeepDiveConfig.freeze_on_death = false
	if DeepDiveConfig.collision_debug():
		push_error("[dive-collision] hitboxes drew while hidden")
		return false
	var source := FileAccess.get_file_as_string("res://scripts/deep_dive/deep_dive_config.gd")
	var game := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	if not source.contains("not OS.has_feature(\"template\")") or not game.contains("editor_tools()"):
		push_error("[dive-collision] debug gate is missing")
		return false
	return true


func _catalog() -> bool:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var fish_y := DeepDiveConfig.FISH_Y
	var radius := DeepDiveConfig.fish_half_y()
	for item in DiveTestMode.catalog():
		var spec: Dictionary = item["spec"]
		if str(spec.get("kind", "")) == "decor":
			continue
		obs.present(spec)
		obs.place(fish_y - obs.band_center)
		var center := obs.gap_x + obs.gap_w * 0.5
		if obs.overlaps_art(center, fish_y, radius) or obs.clips_body(center, fish_y):
			push_error("[dive-collision] %s opening hits" % item["id"])
			obs.free()
			return false
		var solid := obs.solid_world()
		if solid.x < 0.0 or not obs.clips_body(solid.x, solid.y):
			push_error("[dive-collision] %s solid art missed" % item["id"])
			obs.free()
			return false
		var clear := obs.clear_world()
		if clear.x >= 0.0 and obs.clips_body(clear.x, clear.y):
			push_error("[dive-collision] %s transparent pixel killed" % item["id"])
			obs.free()
			return false
		for spr in obs._sprites:
			if spr.visible and spr.texture and spr.texture.resource_path.get_file().begins_with("bubbles"):
				push_error("[dive-collision] %s placed a bubble" % item["id"])
				obs.free()
				return false
	obs.free()
	return true


func _rates() -> bool:
	var specs := DiveCourse.generate(10, 4)
	if specs.is_empty():
		push_error("[dive-collision] empty rate course")
		return false
	var spec: Dictionary = specs[0]
	var next: Dictionary = specs[mini(1, specs.size() - 1)]
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var fish_y := DeepDiveConfig.FISH_Y
	obs.present(spec)
	var center := obs.gap_x + obs.gap_w * 0.5
	var inner := obs.gap_x + DeepDiveConfig.fish_half_y() + 2.0
	for fps in [30.0, 60.0, 120.0, 240.0]:
		if not _scroll(obs, center, fish_y, DeepDiveConfig.DEEP_DIVE_SPEED / fps):
			push_error("[dive-collision] false death at %.0f fps" % fps)
			obs.free()
			return false
		if not _scroll(obs, inner, fish_y, DeepDiveConfig.DEEP_DIVE_SPEED / fps):
			push_error("[dive-collision] inner passage died at %.0f fps" % fps)
			obs.free()
			return false
	obs.place(fish_y + 30.0)
	var hitch := DeepDiveConfig.DEEP_DIVE_SPEED * 0.10
	if obs.clips_body(center, fish_y, center, hitch):
		push_error("[dive-collision] hitch killed a centered fish")
		obs.free()
		return false
	var other: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(other)
	other.present(next)
	obs.place(fish_y - 420.0)
	other.place(fish_y + 420.0)
	var from := obs.gap_x + obs.gap_w * 0.5
	var to := other.gap_x + other.gap_w * 0.5
	for step in 9:
		var x := lerpf(from, to, float(step) / 8.0)
		if obs.clips_body(x, fish_y) or other.clips_body(x, fish_y):
			push_error("[dive-collision] distant move hit in open water")
			obs.free()
			other.free()
			return false
	obs.free()
	other.free()
	return true


func _walls_hold(obs: DiveObstacle, fish_y: float) -> bool:
	var safe := obs.safe_lane()
	for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		var survived := _scroll(obs, DeepDiveConfig.lane_center(lane), fish_y, 64.0)
		if lane == safe and not survived:
			return false
		if lane != safe and survived:
			return false
	return true


func _lane_matrix() -> bool:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var fish_y := DeepDiveConfig.FISH_Y
	var radius := DeepDiveConfig.fish_half_y() - DiveObstacle.FORGIVE
	var templates: PackedStringArray = ["rock", "net", "rock_net", "plank", "plank_mine", "mine", "mine_rock", "mine_net"]
	for template in templates:
		for lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
			var spec := {
				"kind": "net",
				"template": template,
				"lane": lane,
				"span": 1,
				"variant": lane,
				"travel": 0.0,
				"side": 0,
			}
			obs.present(spec)
			obs.place(fish_y - obs.band_center)
			if obs.safe_lane() != lane or absf((obs.gap_x + obs.gap_w * 0.5) - DeepDiveConfig.lane_center(lane)) > 0.6:
				push_error("[dive-collision] %s lane %d is not the opening" % [template, lane])
				obs.free()
				return false
			for other in range(1, DeepDiveConfig.LANE_COUNT + 1):
				var at := DeepDiveConfig.lane_center(other)
				var blocked := obs.overlaps_art(at, fish_y, radius)
				if other == lane and blocked:
					push_error("[dive-collision] %s safe lane %d is solid" % [template, lane])
					obs.free()
					return false
				if other != lane and not blocked:
					push_error("[dive-collision] %s lane %d is open" % [template, other])
					obs.free()
					return false
	var motion := DiveMotion.new()
	for start_lane in range(1, DeepDiveConfig.LANE_COUNT + 1):
		for target in range(1, DeepDiveConfig.LANE_COUNT + 1):
			motion.reset(0.0)
			var aim := -1.0 if start_lane < DeepDiveConfig.CENTER_LANE else 1.0
			var guard := 0
			while motion.lane != start_lane and guard < 8:
				guard += 1
				if motion.nudge(aim) == 0.0:
					push_error("[dive-collision] could not step toward lane %d" % start_lane)
					obs.free()
					return false
			guard = 0
			while absf(motion.x - DeepDiveConfig.lane_center(start_lane)) > 0.5 and guard < 40:
				guard += 1
				motion.tick(DeepDiveConfig.LANE_SLIDE)
			var hops := absi(target - start_lane)
			var gap := DeepDiveConfig.DEEP_DIVE_SPEED * (0.40 + float(hops) * DeepDiveConfig.LANE_SLIDE + 0.20)
			var spec := {
				"kind": "pillar",
				"template": "rock",
				"lane": target,
				"span": 1,
				"variant": start_lane,
				"travel": gap,
				"side": 0,
			}
			var result := _drive(obs, spec, motion, gap, fish_y)
			if result != "ok":
				push_error("[dive-collision] %d -> %d %s" % [start_lane, target, result])
				obs.free()
				return false
	obs.free()
	return true


func _drive(obs: DiveObstacle, spec: Dictionary, motion: DiveMotion, gap: float, fish_y: float) -> String:
	obs.present(spec)
	var target := int(spec["lane"])
	var dt := 1.0 / 60.0
	var step := DeepDiveConfig.DEEP_DIVE_SPEED * dt
	obs.place(fish_y - obs.band_center + maxf(gap, step))
	var prev_x := motion.x
	var sent := 0
	var need := absi(target - motion.lane)
	var radius := DeepDiveConfig.fish_half_y()
	for _frame in 900:
		if motion.lane != target:
			var shift := motion.nudge(-1.0 if target < motion.lane else 1.0)
			if absf(shift) < 1.0:
				return "dropped"
			sent += 1
		motion.tick(dt)
		obs.advance(step)
		var body := absf(obs.position.y + obs.band_center - fish_y) <= obs.band_half + radius
		var centered := absf(motion.x - DeepDiveConfig.lane_center(target)) <= 1.5
		if body:
			var hit := obs.clips_body(motion.x, fish_y, prev_x, step)
			if centered and hit:
				return "false"
			if not centered and not hit:
				return "bypass"
			if hit:
				return "late"
		prev_x = motion.x
		if obs.position.y + obs.band_center + obs.band_half < fish_y - 40.0:
			break
	for _settle in 40:
		motion.tick(dt)
	if motion.lane != target or absf(motion.x - DeepDiveConfig.lane_center(target)) > 1.0:
		return "short"
	if sent != need:
		return "dropped"
	return "ok"


func _scroll(obs: DiveObstacle, fish_x: float, fish_y: float, step: float) -> bool:
	obs.place(fish_y + 440.0)
	var guard := 0
	while obs.position.y > fish_y - 380.0 and guard < 90:
		guard += 1
		obs.advance(step)
		if obs.clips_body(fish_x, fish_y, fish_x, step):
			return false
	return true


func _course() -> bool:
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var fish_y := DeepDiveConfig.FISH_Y
	var radius := DeepDiveConfig.fish_half_y()
	var traversals := 0
	var false_deaths := 0
	var unreachable := 0
	var failures := 0
	var shown := 0
	for seed in range(1, SEEDS + 1):
		print("[dive-collision] seed %d" % seed)
		var dive := 1
		while DeepDiveConfig.dive_pipe(dive - 1) <= PIPE_LIMIT:
			var motion := DiveMotion.new()
			motion.reset(0.0)
			var prev_travel := 0.0
			for spec in DiveCourse.generate(dive, seed):
				shown += 1
				var travel := float(spec["travel"])
				var gap := travel - prev_travel
				prev_travel = travel
				obs.present(spec)
				obs.place(fish_y - obs.band_center)
				var center := obs.gap_x + obs.gap_w * 0.5
				var inside := obs.gap_x + radius + 1.0
				if inside > center:
					inside = center
				if absf(center - DeepDiveConfig.lane_center(int(spec["lane"]))) > 0.6 or obs.overlaps_art(center, fish_y, radius) or obs.overlaps_art(inside, fish_y, radius):
					unreachable += 1
					if unreachable <= 5:
						print("[dive-collision] unreachable dive %d seed %d %s center=%.1f" % [dive, seed, spec.get("template", ""), center])
					continue
				var result := _drive(obs, spec, motion, gap, fish_y)
				if result == "false":
					false_deaths += 1
					if false_deaths <= 5:
						print("[dive-collision] false death dive %d seed %d %s" % [dive, seed, spec.get("template", "")])
				elif result != "ok":
					unreachable += 1
					if unreachable <= 5:
						print("[dive-collision] %s dive %d seed %d %s" % [result, dive, seed, spec.get("template", "")])
				else:
					traversals += 1
				if not _walls_hold(obs, fish_y):
					failures += 1
					if failures <= 3:
						print("[dive-collision] bypass dive %d seed %d %s gap=%.1f..%.1f" % [dive, seed, spec.get("template", ""), obs.gap_x, obs.gap_x + obs.gap_w])
						for spr in obs._sprites:
							if spr.visible and spr.texture != null:
								print("  %s x=%.0f y=%.0f scale=%.2f rot=%.2f" % [spr.texture.resource_path.get_file(), spr.position.x, spr.position.y, spr.scale.x, spr.rotation])
				var solid := obs.solid_world()
				if solid.x < 0.0 or not obs.clips_body(solid.x, solid.y):
					failures += 1
			dive += 1
	obs.free()
	print("[dive-collision] formations=%d traversals=%d false_deaths=%d unreachable=%d collision_failures=%d" % [
		shown, traversals, false_deaths, unreachable, failures,
	])
	if false_deaths > 0 or unreachable > 0 or failures > 0:
		push_error("[dive-collision] false=%d unreachable=%d failures=%d" % [false_deaths, unreachable, failures])
		return false
	return shown > 1000
