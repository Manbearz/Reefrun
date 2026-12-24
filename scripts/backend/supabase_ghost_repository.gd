extends "res://scripts/ghost_repository.gd"

const GhostRunScript := preload("res://scripts/ghost_run.gd")


func get_runs_for_seed(course_seed: int) -> Array:
	return _cached(course_seed, "")


func get_runs_for_challenge(course_seed: int, challenge_id: String) -> Array:
	return _cached(course_seed, challenge_id)


func _cached(course_seed: int, challenge_id: String) -> Array:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return []
	var backend: Node = tree.root.get_node_or_null("/root/Backend")
	if backend == null:
		return []
	var rows: Array = []
	if challenge_id != "" and backend.has_method("cached_ghost_runs_for_challenge"):
		rows = backend.cached_ghost_runs_for_challenge(challenge_id)
	elif backend.has_method("cached_ghost_runs"):
		rows = backend.cached_ghost_runs(course_seed)
	var out: Array = []
	for row in rows:
		var run = _from_row(row)
		if run == null or not run.is_valid() or run.course_seed != course_seed:
			continue
		if challenge_id != "" and run.challenge_id != challenge_id:
			continue
		# The row's own layout says which course it flew. An event recording can
		# sit under a challenge published as layout 5.
		var expect_course := RR.COURSE_VERSION
		if run.layout_version >= GhostRunScript.LAYOUT_WIDE:
			expect_course = GhostRunScript.COURSE_VERSION_WIDE
		elif run.layout_version >= GhostRunScript.LAYOUT_EVENTS:
			expect_course = GhostRunScript.COURSE_VERSION_EVENTS
		if run.course_version != expect_course or run.physics_version != RR.PHYSICS_VERSION:
			continue
		out.append(run)
	return out


func _from_row(row: Variant):
	if typeof(row) != TYPE_DICTIONARY:
		return null
	var run = GhostRunScript.new()
	# Server rows have no version column. Missing means the legacy tick numbering.
	if row.has("version"):
		run.version = int(row.get("version", GhostRunScript.VERSION_LEGACY))
	else:
		run.version = GhostRunScript.VERSION_LEGACY
	run.course_seed = int(row.get("course_seed", 0))
	run.challenge_id = str(row.get("challenge_id", ""))
	run.physics_version = int(row.get("physics_version", 1))
	run.course_version = int(row.get("course_version", 1))
	run.layout_version = int(row.get("layout_version", 0))
	# Layout 5 rows are the classic reef. Playback matches them as layout 0.
	if run.course_version == RR.COURSE_VERSION and run.layout_version == 5:
		run.layout_version = 0
	if not row.has("version") and run.layout_version >= GhostRunScript.LAYOUT_EVENTS:
		run.version = GhostRunScript.VERSION_HOLDS
	var holds: Variant = row.get("hold_spans", [])
	var packed_holds := PackedInt32Array()
	if holds is Array:
		for v in holds:
			packed_holds.append(int(v))
	elif holds is PackedInt32Array:
		packed_holds = holds
	run.hold_spans = packed_holds
	run.display_name = str(row.get("display_name", "YOU"))
	run.player_name = run.display_name
	run.fish_id = _skin(row.get("fish_id", "fish_blue"))
	run.hat_id = int(row.get("hat_id", -1))
	run.death_tick = int(row.get("death_tick", -1))
	run.score = int(row.get("score", 0))
	run.source = GhostRunScript.SOURCE_REAL
	run.run_id = str(row.get("id", row.get("run_id", "")))
	run.player_id = str(row.get("player_id", ""))
	run.created_at = _unix(row.get("created_at", 0))
	var flaps: Variant = row.get("flap_ticks", [])
	var packed := PackedInt32Array()
	if flaps is Array:
		for v in flaps:
			packed.append(int(v))
	elif flaps is PackedInt32Array:
		packed = flaps
	run.flap_ticks = packed
	return run


# The server holds the skin as its index in RR.FISH_IDS. A name the game does
# not know would give a ghost with no sprite.
func _skin(value: Variant) -> String:
	if typeof(value) == TYPE_STRING and RR.FISH_IDS.has(value):
		return value
	var index := int(value)
	return RR.FISH_IDS[index] if index >= 0 and index < RR.FISH_IDS.size() else "fish_blue"


func _unix(value: Variant) -> int:
	if typeof(value) == TYPE_INT:
		return int(value)
	var text := str(value)
	if text.is_empty():
		return 0
	return int(Time.get_unix_time_from_datetime_string(text))
