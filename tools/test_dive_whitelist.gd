extends SceneTree

# Every dive that starts on or before pipe 500, across several seeds.
# The course may still name a jelly slot. The drawn sprite has to be one of
# the 24 approved contact-sheet variants.

const PIPE_LIMIT := 500
const SEEDS := 10

const APPROVED: Dictionary = {
	"rock_b.png": ["m"],
	"rock_c.png": ["s", "m"],
	"rock_d.png": ["s", "m"],
	"rock_e.png": ["s", "m"],
	"rock_f.png": ["s", "m"],
	"bubbles_b.png": ["s"],
	"bubbles_d.png": ["s"],
	"net_a.png": ["s", "m"],
	"net_b.png": ["s", "m"],
	"net_c.png": ["s", "m"],
	"net_d.png": ["s", "m"],
	"planks.png": ["left", "right"],
	"mine_a.png": ["s"],
	"mine_b.png": ["s"],
	"mine_c.png": ["s"],
}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := _audit()
	print("[dive-whitelist] %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _audit() -> bool:
	var seen: Dictionary = {}
	var presented := 0
	var dives := 0
	var obs: DiveObstacle = load("res://scenes/deep_dive/dive_obstacle.tscn").instantiate()
	root.add_child(obs)
	var pipe := 0
	while true:
		var next_pipe := DeepDiveConfig.dive_pipe(dives)
		if next_pipe > PIPE_LIMIT:
			break
		if next_pipe <= pipe:
			push_error("[dive-whitelist] dive pipes did not advance")
			return false
		pipe = next_pipe
		var dive_number := dives + 1
		dives += 1
		for seed in range(1, SEEDS + 1):
			var first := DiveCourse.generate(dive_number, seed)
			var again := DiveCourse.generate(dive_number, seed)
			if not _same_course(first, again):
				push_error("[dive-whitelist] dive %d seed %d is not deterministic" % [dive_number, seed])
				return false
			for spec in first:
				obs.present(spec)
				presented += 1
				if not _take_obstacle(obs, spec, seen):
					return false
	if dives < 16 or pipe < PIPE_LIMIT - DeepDiveConfig.DIVE_PIPE_STRIDE:
		push_error("[dive-whitelist] only reached pipe %d across %d dives" % [pipe, dives])
		return false
	var field: DiveField = load("res://scenes/deep_dive/dive_field.tscn").instantiate()
	root.add_child(field)
	field.start(4, 1)
	for i in field._decor.size():
		var spr: Sprite2D = field._decor[i]
		if not _take_sprite(spr, seen, "decor"):
			return false
		var half := float(spr.texture.get_width()) * spr.scale.x * 0.5
		if spr.position.x - half < -1.0 or spr.position.x + half > RR.VIEW_W + 1.0:
			push_error("[dive-whitelist] decor clipped")
			return false
	if seen.size() != APPROVED.size() and not _covers_all(seen):
		push_error("[dive-whitelist] saw %d variants, want 24" % _pose_count(seen))
		_report_missing(seen)
		return false
	if _pose_count(seen) != 24:
		push_error("[dive-whitelist] saw %d poses after %d obstacles through pipe %d" % [_pose_count(seen), presented, pipe])
		_report_missing(seen)
		return false
	print("[dive-whitelist] pipes=%d dives=%d obstacles=%d variants=%d" % [pipe, dives, presented, _pose_count(seen)])
	obs.free()
	field.free()
	return true


func _covers_all(seen: Dictionary) -> bool:
	return _pose_count(seen) == 24


func _pose_count(seen: Dictionary) -> int:
	var count := 0
	for file in seen.keys():
		count += (seen[file] as Dictionary).size()
	return count


func _report_missing(seen: Dictionary) -> void:
	for file in APPROVED.keys():
		for pose in APPROVED[file]:
			if not seen.has(file) or not (seen[file] as Dictionary).has(pose):
				push_error("[dive-whitelist] missing %s %s" % [file, pose])
	for file in seen.keys():
		for pose in (seen[file] as Dictionary).keys():
			if not APPROVED.has(file) or not (APPROVED[file] as Array).has(pose):
				push_error("[dive-whitelist] extra %s %s" % [file, pose])


func _same_course(a: Array[Dictionary], b: Array[Dictionary]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		for key in ["kind", "lane", "span", "side", "variant", "gap_x", "gap_w", "travel"]:
			if str(a[i][key]) != str(b[i][key]):
				return false
	return true


func _take_obstacle(obs: DiveObstacle, spec: Dictionary, seen: Dictionary) -> bool:
	var visible := 0
	for spr in obs._sprites:
		if not spr.visible or spr.texture == null:
			continue
		visible += 1
		if not is_equal_approx(spr.scale.x, spr.scale.y) or spr.scale.x <= 0.0:
			push_error("[dive-whitelist] stretched %s" % spr.texture.resource_path)
			return false
		if not _take_sprite(spr, seen, str(spec.get("kind", ""))):
			return false
		if not _sits_in_side(obs, spr):
			return false
	if visible == 0 and str(spec.get("kind", "")) == "net":
		push_error("[dive-whitelist] empty net")
		return false
	return true


func _take_sprite(spr: Sprite2D, seen: Dictionary, label: String) -> bool:
	var file := spr.texture.resource_path.get_file()
	var pose := _pose(spr)
	if not APPROVED.has(file) or not (APPROVED[file] as Array).has(pose):
		push_error("[dive-whitelist] %s used %s pose %s" % [label, file, pose])
		return false
	if not seen.has(file):
		seen[file] = {}
	(seen[file] as Dictionary)[pose] = true
	return true


func _pose(spr: Sprite2D) -> String:
	var file := spr.texture.resource_path.get_file()
	if file == "planks.png":
		if absf(spr.rotation - 0.22) < 0.001:
			return "left"
		if absf(spr.rotation + 0.22) < 0.001:
			return "right"
		return "rot %.3f" % spr.rotation
	if absf(spr.rotation) > 0.001:
		return "rot %.3f" % spr.rotation
	return "m" if spr.flip_h else "s"


func _sits_in_side(obs: DiveObstacle, spr: Sprite2D) -> bool:
	var tex := spr.texture
	var hx := float(tex.get_width()) * spr.scale.x * 0.5
	var hy := float(tex.get_height()) * spr.scale.y * 0.5
	var c := absf(cos(spr.rotation))
	var s := absf(sin(spr.rotation))
	var half := hx * c + hy * s
	var left_edge := spr.position.x - half
	var right_edge := spr.position.x + half
	if tex.resource_path.get_file() == "planks.png":
		var wood := obs.opaque_span()
		if wood.x < -4.0 or wood.y > RR.VIEW_W + 4.0:
			push_error("[dive-whitelist] planks.png leaves the view (%.1f..%.1f)" % [wood.x, wood.y])
			return false
		if obs.art_gap_intrusion() > 3.0:
			push_error("[dive-whitelist] planks.png enters the opening")
			return false
		return true
	if left_edge < -2.0 or right_edge > RR.VIEW_W + 2.0:
		push_error("[dive-whitelist] %s leaves the view (%.1f..%.1f)" % [tex.resource_path.get_file(), left_edge, right_edge])
		return false
	var into_gap := 0.0
	if right_edge > obs.gap_x and left_edge < obs.gap_x + obs.gap_w:
		into_gap = minf(right_edge, obs.gap_x + obs.gap_w) - maxf(left_edge, obs.gap_x)
	# Nets on a narrow side keep a small overflow so the side stays blocked.
	# Rocks and planks may lean a few pixels into the opening.
	var limit := 16.0
	if tex.resource_path.get_file().begins_with("net_"):
		limit = maxf(16.0, float(tex.get_width()) * spr.scale.x - (obs.gap_x if spr.position.x < obs.gap_x else RR.VIEW_W - (obs.gap_x + obs.gap_w)))
		limit = maxf(limit, 16.0)
	if into_gap > limit + 1.0:
		push_error("[dive-whitelist] %s crosses the opening by %.1f" % [tex.resource_path.get_file(), into_gap])
		return false
	return true
