class_name SwimSpeedProbe
extends RefCounted

# One summary per eight-pipe window. Diagnostic iOS builds and an explicit
# env flag arm it. It keeps running totals and prints a single line when the
# window closes. It does not write to disk and it does not print per frame.

const PIPES := 8
const JOURNAL_CAP := 40

static var journal: Array = []

var last_report: Dictionary = {}

var _open := false
var _kind := ""
var _index := 0
var _counts := {}
var _pipes := 0
var _wall0 := 0
var _wall1 := 0
var _ticks := 0
var _sim := 0.0
var _scroll := 0.0
var _fish := 0.0
var _scale_min := 1.0
var _scale_max := 1.0
var _cap_min := 0
var _cap_max := 0
var _phys_sum := 0.0
var _proc_sum := 0.0
var _frame_n := 0
var _frame_sum := 0.0
var _frame_max := 0.0
var _interp_sum := 0.0
var _nodes0 := 0
var _saves0 := 0
var _masks0 := 0
var _warm0 := 0
var _cache0 := 0


static func wanted() -> bool:
	if OS.get_environment("REEFRUN_SWIM_DIAG") == "1":
		return true
	return OS.has_feature("ios") and AdConfig.monetization_mode() == "diagnostic"


func is_open() -> bool:
	return _open


func begin(kind: String, wall_usec: int = -1) -> void:
	if _open and (_pipes > 0 or _ticks > 0):
		_finish("cut")
	_open = true
	_kind = kind
	_counts[kind] = int(_counts.get(kind, 0)) + 1
	_index = int(_counts[kind])
	_pipes = 0
	_ticks = 0
	_sim = 0.0
	_scroll = 0.0
	_fish = 0.0
	_scale_min = 1000.0
	_scale_max = 0.0
	_cap_min = 1000000
	_cap_max = 0
	_phys_sum = 0.0
	_proc_sum = 0.0
	_frame_n = 0
	_frame_sum = 0.0
	_frame_max = 0.0
	_interp_sum = 0.0
	var now := wall_usec if wall_usec >= 0 else Time.get_ticks_usec()
	_wall0 = now
	_wall1 = now
	var stamp := _stamp()
	_nodes0 = int(stamp["nodes"])
	_saves0 = int(stamp["saves"])
	_masks0 = int(stamp["masks"])
	_warm0 = int(stamp["warm"])
	_cache0 = int(stamp["cache"])


func note_tick(delta: float, scroll_step: float, fish_speed: float, time_scale: float, step_cap: int, physics_sec: float, wall_usec: int = -1) -> void:
	if not _open:
		return
	_ticks += 1
	_sim += delta
	_scroll += scroll_step
	_fish += fish_speed
	_scale_min = minf(_scale_min, time_scale)
	_scale_max = maxf(_scale_max, time_scale)
	_cap_min = mini(_cap_min, step_cap)
	_cap_max = maxi(_cap_max, step_cap)
	_phys_sum += physics_sec
	_wall1 = wall_usec if wall_usec >= 0 else Time.get_ticks_usec()


func note_frame(delta: float, fraction: float, process_sec: float) -> void:
	if not _open:
		return
	_frame_n += 1
	_frame_sum += delta
	_frame_max = maxf(_frame_max, delta)
	_interp_sum += fraction
	_proc_sum += process_sec


func note_pipe() -> void:
	if not _open:
		return
	_pipes += 1
	if _pipes >= PIPES:
		_finish("full")


func close_if_open(reason: String) -> void:
	if not _open:
		return
	_finish(reason)


func _finish(reason: String) -> void:
	var report := _report(reason)
	last_report = report
	_open = false
	if int(report.get("pipes", 0)) <= 0 and int(report.get("ticks", 0)) <= 0:
		return
	var line := _line(report)
	journal.append(line)
	if journal.size() > JOURNAL_CAP:
		journal.remove_at(0)
	print("[swim-speed] %s" % line)


static func summary_text() -> String:
	var header := "ReefRun swim speed. Latest windows. healthy=on time. sim_slow=ticks late, scroll per tick still full. speed_short=scroll per tick was not restored. frame_spike=hitch, sim kept up. interp_stuck=rendered pose lag."
	if journal.is_empty():
		return header + "\nNo swim windows yet. Finish eight pipes, or eight pipes after a Deep Dive or spear gun."
	return header + "\n" + "\n".join(journal)


func _report(reason: String) -> Dictionary:
	var wall_s := maxf(float(_wall1 - _wall0) / 1000000.0, 0.0)
	var physics_hz := float(Engine.physics_ticks_per_second)
	var tick_hz := float(_ticks) / wall_s if wall_s > 0.0 else 0.0
	var scroll_s := _scroll / wall_s if wall_s > 0.0 else 0.0
	var scroll_tick := _scroll / float(_ticks) if _ticks > 0 else 0.0
	var expected_tick := RR.PIPE_SPEED / maxf(physics_hz, 1.0)
	var fish := _fish / float(_ticks) if _ticks > 0 else 0.0
	var frame_avg := _frame_sum / float(_frame_n) if _frame_n > 0 else 0.0
	var interp := _interp_sum / float(_frame_n) if _frame_n > 0 else 0.0
	var sim_s := _sim
	var stamp := _stamp()
	var read := "mixed"
	if _ticks > 0 and scroll_tick < expected_tick * 0.9:
		read = "speed_short"
	elif wall_s > 0.0 and (tick_hz < physics_hz * 0.92 or (sim_s / wall_s) < 0.92):
		read = "sim_slow"
	elif _frame_n >= 8 and frame_avg > 0.0 and _frame_max > frame_avg * 2.5 and tick_hz >= physics_hz * 0.92:
		read = "frame_spike"
	elif _frame_n >= 8 and interp < 0.05 and tick_hz >= physics_hz * 0.92:
		read = "interp_stuck"
	elif wall_s > 0.0 and absf(scroll_s - RR.PIPE_SPEED) <= RR.PIPE_SPEED * 0.08 and absf(tick_hz - physics_hz) <= physics_hz * 0.08 and absf(_scale_min - 1.0) < 0.001 and absf(_scale_max - 1.0) < 0.001:
		read = "healthy"
	return {
		"kind": _kind,
		"n": _index,
		"pipes": _pipes,
		"reason": reason,
		"read": read,
		"wall_ms": wall_s * 1000.0,
		"sim_ms": sim_s * 1000.0,
		"ticks": _ticks,
		"tick_hz": tick_hz,
		"physics_hz": physics_hz,
		"scale_min": _scale_min if _ticks > 0 else 0.0,
		"scale_max": _scale_max if _ticks > 0 else 0.0,
		"cap_min": _cap_min if _ticks > 0 else 0,
		"cap_max": _cap_max if _ticks > 0 else 0,
		"scroll_s": scroll_s,
		"scroll_tick": scroll_tick,
		"fish": fish,
		"frame_ms": frame_avg * 1000.0,
		"frame_max_ms": _frame_max * 1000.0,
		"phys_ms": (_phys_sum / float(_ticks) * 1000.0) if _ticks > 0 else 0.0,
		"proc_ms": (_proc_sum / float(_frame_n) * 1000.0) if _frame_n > 0 else 0.0,
		"interp": interp,
		"nodes": int(stamp["nodes"]) - _nodes0,
		"saves": int(stamp["saves"]) - _saves0,
		"masks": int(stamp["masks"]),
		"warm": int(stamp["warm"]),
		"cache": int(stamp["cache"]),
	}


func _line(report: Dictionary) -> String:
	return "kind=%s n=%d pipes=%d reason=%s read=%s wall_ms=%.0f sim_ms=%.0f ticks=%d hz=%.1f phys_hz=%.0f scale=%.3f/%.3f cap=%d/%d scroll_s=%.1f scroll_tick=%.3f fish=%.1f frame_ms=%.1f/%.1f phys_ms=%.2f proc_ms=%.2f interp=%.2f nodes=%d saves=%d masks=%d warm=%d cache=%d" % [
		str(report["kind"]),
		int(report["n"]),
		int(report["pipes"]),
		str(report["reason"]),
		str(report["read"]),
		float(report["wall_ms"]),
		float(report["sim_ms"]),
		int(report["ticks"]),
		float(report["tick_hz"]),
		float(report["physics_hz"]),
		float(report["scale_min"]),
		float(report["scale_max"]),
		int(report["cap_min"]),
		int(report["cap_max"]),
		float(report["scroll_s"]),
		float(report["scroll_tick"]),
		float(report["fish"]),
		float(report["frame_ms"]),
		float(report["frame_max_ms"]),
		float(report["phys_ms"]),
		float(report["proc_ms"]),
		float(report["interp"]),
		int(report["nodes"]),
		int(report["saves"]),
		int(report["masks"]),
		int(report["warm"]),
		int(report["cache"]),
	]


func _stamp() -> Dictionary:
	var nodes := 0
	var saves := 0
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		nodes = tree.get_node_count()
		if tree.root:
			var session := tree.root.get_node_or_null("GameSession")
			if session != null:
				saves = int(session.get("save_writes"))
	var masks := 0
	var warm := 0
	var cache := 0
	if Engine.get_main_loop() != null:
		masks = DiveObstacle.mask_cache_count()
		warm = DiveCourse.warm_remaining()
		cache = DiveCourse.profile_cache_count()
	return {"nodes": nodes, "saves": saves, "masks": masks, "warm": warm, "cache": cache}
