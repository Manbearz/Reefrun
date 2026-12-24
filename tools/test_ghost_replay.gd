extends SceneTree

const CourseBuilderScript := preload("res://scripts/course_builder.gd")
const GhostBankScript := preload("res://scripts/ghost_bank.gd")
const GhostRunScript := preload("res://scripts/ghost_run.gd")
const GhostMatchScript := preload("res://scripts/ghost_match.gd")
const DT := 1.0 / 60.0


func _init() -> void:
	var course_ok: bool = CourseBuilderScript.validate_determinism(827361)
	course_ok = CourseBuilderScript.validate_determinism(1) and course_ok
	var store_ok := _test_store()
	var fill_ok := _test_fill()
	var flaps := PackedInt32Array()
	flaps.append(0)
	for t in range(1, 240):
		if t % 18 == 0:
			flaps.append(t)
	var a := _sim(flaps, 240)
	var b := _sim(flaps, 240)
	var path_ok := a.size() == b.size()
	for i in a.size():
		if not is_equal_approx(a[i], b[i]):
			path_ok = false
			push_error("path mismatch t=%d %s %s" % [i, a[i], b[i]])
			break
	print("[replay] identical path=%s samples=%d last_y=%.3f store=%s fill=%s" % [path_ok, a.size(), a[a.size() - 1], store_ok, fill_ok])
	var live_ok := _test_live_versus_playback()
	var hz := int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second"))
	var hz_ok := hz == 60
	print("[replay] physics_hz=%d live=%s" % [hz, live_ok])
	quit(0 if course_ok and path_ok and store_ok and fill_ok and live_ok and hz_ok else 1)


func _test_store() -> bool:
	var seed := 424242
	var run = GhostRunScript.new()
	run.course_seed = seed
	run.player_name = "TEST"
	run.display_name = "TEST"
	run.fish_id = "fish_blue"
	run.hat_id = 3
	run.flap_ticks = PackedInt32Array([0, 14, 39, 63])
	run.death_tick = 80
	run.score = 3
	run.source = GhostRunScript.SOURCE_REAL
	run.player_id = "p1"
	run.run_id = "run-1"
	var bank = GhostBankScript.new()
	bank.save_run(run)
	var loaded: Array = bank.get_runs(seed)
	var ok := loaded.size() == 1
	if ok:
		var got = loaded[0]
		ok = (
			got.label() == "TEST"
			and got.death_tick == 80
			and got.score == 3
			and got.hat_id == 3
			and got.player_id == "p1"
			and got.run_id == "run-1"
			and got.flap_ticks == run.flap_ticks
		)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ghost_runs/%d.cfg" % seed))
	print("[store] save/load=%s count=%d" % [ok, loaded.size()])
	return ok


func _test_fill() -> bool:
	var seed := 777001
	var built: Dictionary = CourseBuilderScript.generate(seed, RR.PIPE_COUNT, 0, CourseBuilderScript.PLACEMENT_WIDE)
	var layout: Array = built["layout"]
	var filler = GhostMatchScript.new()
	var empty: Array = filler.fill_competitors(seed, layout, "local_me")
	var ok := empty.size() == RR.GHOST_COUNT
	var fallbacks := 0
	var ids := {}
	for run in empty:
		if run.source == GhostRunScript.SOURCE_FALLBACK:
			fallbacks += 1
		if run.run_id != "":
			if ids.has(run.run_id):
				ok = false
			ids[run.run_id] = true
		if run.course_seed != seed or not run.is_valid():
			ok = false
	ok = ok and fallbacks == RR.GHOST_COUNT
	var mine = _real(seed, "local_me", "mine-1", "ME")
	var a = _real(seed, "other_a", "real-a", "Ada")
	var b = _real(seed, "other_b", "real-b", "Bea")
	var dup = _real(seed, "other_c", "real-a", "Cara")
	filler.bank.save_run(mine)
	filler.bank.save_run(a)
	filler.bank.save_run(b)
	filler.bank.save_run(dup)
	var mixed: Array = filler.fill_competitors(seed, layout, "local_me")
	var real_n := 0
	var saw_me := false
	var seen := {}
	for run in mixed:
		if run.source == GhostRunScript.SOURCE_REAL:
			real_n += 1
			if run.player_id == "local_me":
				saw_me = true
		if run.run_id != "":
			if seen.has(run.run_id):
				ok = false
			seen[run.run_id] = true
	ok = ok and mixed.size() == RR.GHOST_COUNT and real_n == 2 and not saw_me
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ghost_runs/%d.cfg" % seed))
	print("[fill] empty_fallback=%d mixed_real=%d size=%d ok=%s" % [fallbacks, real_n, mixed.size(), ok])
	return ok


func _real(seed: int, player_id: String, run_id: String, name: String):
	var run = GhostRunScript.new()
	run.course_seed = seed
	run.course_version = GhostRunScript.COURSE_VERSION_WIDE
	run.layout_version = GhostRunScript.LAYOUT_WIDE
	run.version = GhostRunScript.VERSION_HOLDS
	run.display_name = name
	run.player_name = name
	run.fish_id = "fish_blue"
	run.flap_ticks = PackedInt32Array([0, 12, 30])
	run.death_tick = 40
	run.score = 1
	run.source = GhostRunScript.SOURCE_REAL
	run.player_id = player_id
	run.run_id = run_id
	return run


func _test_live_versus_playback() -> bool:
	# Inputs are the match ticks on which the player pressed flap.
	# Tick 0 is the opening flap. Later presses integrate on the next step.
	var inputs := PackedInt32Array([0, 17, 35, 60])
	var live := _live(inputs, 120)
	var recorded: PackedInt32Array = live["recorded"]
	var run = GhostRunScript.new()
	run.version = GhostRunScript.VERSION
	run.source = GhostRunScript.SOURCE_REAL
	run.flap_ticks = recorded
	var played := _playback(run, 120)
	var legacy = GhostRunScript.new()
	legacy.version = GhostRunScript.VERSION_LEGACY
	legacy.source = GhostRunScript.SOURCE_REAL
	legacy.flap_ticks = run.legacy_flap_ticks()
	var legacy_played := _playback(legacy, 120)
	var repo = load("res://scripts/backend/supabase_ghost_repository.gd").new()
	var row := {
		"course_seed": 1,
		"flap_ticks": _array_of(legacy.flap_ticks),
		"death_tick": 90,
		"score": 2,
		"physics_version": RR.PHYSICS_VERSION,
		"course_version": RR.COURSE_VERSION,
	}
	var downloaded = repo._from_row(row)
	var download_ok: bool = downloaded != null and downloaded.version == GhostRunScript.VERSION_LEGACY
	var downloaded_played := _playback(downloaded, 120)
	var path: PackedFloat32Array = live["path"]
	var match := _same_path(path, played) and _same_path(path, legacy_played) and _same_path(path, downloaded_played)
	var opening_ok: bool = recorded.size() > 0 and int(recorded[0]) == 0
	var shifted_ok: bool = legacy.flap_ticks.size() == recorded.size()
	if shifted_ok:
		for i in recorded.size():
			var want := 0 if int(recorded[i]) <= 0 else int(recorded[i]) - 1
			if int(legacy.flap_ticks[i]) != want:
				shifted_ok = false
	var death_ok := true
	var fish_y := RR.VIEW_H * 0.42
	var ghost_y := fish_y
	if absf(path[path.size() - 1] - played[played.size() - 1]) > 0.001:
		death_ok = false
	print("[replay] live_vs_playback=%s opening=%s legacy=%s download=%s samples=%d fish_y=%.3f ghost_y=%.3f" % [
		match and opening_ok and shifted_ok and download_ok and death_ok,
		opening_ok,
		shifted_ok,
		download_ok,
		path.size(),
		path[path.size() - 1],
		played[played.size() - 1],
	])
	ghost_y = played[played.size() - 1]
	return match and opening_ok and shifted_ok and download_ok and death_ok and is_equal_approx(path[path.size() - 1], ghost_y)


func _live(inputs: PackedInt32Array, ticks: int) -> Dictionary:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var recorded := PackedInt32Array()
	if _contains(inputs, 0):
		v = -RR.FLAP
		recorded.append(0)
	var out := PackedFloat32Array()
	out.append(y)
	for t in range(1, ticks):
		# A press sampled when match_tick was t - 1 integrates on this step.
		if t - 1 > 0 and _contains(inputs, t - 1):
			v = -RR.FLAP
			recorded.append(t)
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		out.append(y)
	return {"path": out, "recorded": recorded}


func _playback(run, ticks: int) -> PackedFloat32Array:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var fi := 0
	var flaps: PackedInt32Array = run.flap_ticks
	if fi < flaps.size() and int(run.flap_apply_tick(int(flaps[fi]))) == 0:
		v = -RR.FLAP
		fi += 1
	var out := PackedFloat32Array()
	out.append(y)
	for t in range(1, ticks):
		if fi < flaps.size() and int(run.flap_apply_tick(int(flaps[fi]))) == t:
			v = -RR.FLAP
			fi += 1
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		out.append(y)
	return out


func _contains(values: PackedInt32Array, needle: int) -> bool:
	for value in values:
		if int(value) == needle:
			return true
	return false


func _same_path(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	for i in a.size():
		if not is_equal_approx(a[i], b[i]):
			push_error("live/playback mismatch t=%d %s %s" % [i, a[i], b[i]])
			return false
	return true


func _array_of(ticks: PackedInt32Array) -> Array:
	var out: Array = []
	for tick in ticks:
		out.append(int(tick))
	return out


func _sim(flaps: PackedInt32Array, ticks: int) -> PackedFloat32Array:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var fi := 0
	var out := PackedFloat32Array()
	if fi < flaps.size() and flaps[fi] == 0:
		v = -RR.FLAP
		fi += 1
	out.append(y)
	for t in range(1, ticks):
		if fi < flaps.size() and flaps[fi] == t:
			v = -RR.FLAP
			fi += 1
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		out.append(y)
	return out
