extends SceneTree

const TICK := 1.0 / 60.0
const MAX_STEPS := 8


func _init() -> void:
	var failed := 0
	failed += _check("fraction_one_matches", _fraction_one())
	failed += _check("fraction_zero_is_one_step", _fraction_zero())
	failed += _check("paused_snaps", _paused_snaps())
	failed += _check("normal_60", _frame(1000.0 / 60.0))
	failed += _check("render_120", _frame(1000.0 / 120.0))
	failed += _check("uneven", _uneven())
	for ms in [50.0, 100.0, 150.0, 250.0]:
		failed += _check("hitch_%d" % int(ms), _hitch(ms))
	var hz := int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second"))
	failed += _check("physics_60", hz == 60)
	print("[scroll] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _fraction_one() -> bool:
	var step := RR.PIPE_SPEED * TICK
	var shown := RR.presented_course_scroll(80.0, step, 1.0, true)
	return is_equal_approx(shown, 80.0)


func _fraction_zero() -> bool:
	var step := RR.PIPE_SPEED * TICK
	var shown := RR.presented_course_scroll(80.0, step, 0.0, true)
	return is_equal_approx(shown, 80.0 - step)


func _paused_snaps() -> bool:
	var shown := RR.presented_course_scroll(40.0, 12.0, 0.0, false)
	return is_equal_approx(shown, 40.0)


func _frame(ms: float) -> bool:
	var clock := _clock(ms)
	var error := absf(float(clock["shown1"]) - float(clock["scroll"]))
	var behind := absf(float(clock["shown0"]) - (float(clock["scroll"]) - float(clock["last"])))
	return error < 0.001 and behind < 0.001 and absf(float(clock["shown0"]) - float(clock["scroll"])) <= float(clock["last"]) + 0.001


func _hitch(ms: float) -> bool:
	var clock := _clock(ms)
	var shown1 := float(clock["shown1"])
	var shown0 := float(clock["shown0"])
	var scroll := float(clock["scroll"])
	var last := float(clock["last"])
	var old_visual := float(clock["old_visual"])
	var residual := absf(shown1 - scroll)
	var span := absf(shown0 - scroll)
	var old_ahead := old_visual - scroll
	var stayed := _old_error_after_normal_frames(scroll, old_visual, last)
	var over_cap := ms > float(MAX_STEPS) * TICK * 1000.0 + 1.0
	print("[scroll] hitch_ms=%d steps=%d scroll=%.3f collision_gap=%.3f visual_old=%.3f shown=%.3f old_ahead=%.3f old_stays=%.3f" % [
		int(ms), int(clock["steps"]), scroll, span, old_visual, shown1, old_ahead, stayed,
	])
	if residual > 0.001 or span > last + 0.001:
		return false
	if over_cap:
		return old_ahead >= last - 0.001 and stayed >= last - 0.001
	return absf(old_ahead) < 0.05


func _old_error_after_normal_frames(scroll: float, visual: float, last: float) -> float:
	for _i in 60:
		visual += last
		scroll += last
	return absf(visual - scroll)


func _uneven() -> bool:
	var scroll := 0.0
	var visual := 0.0
	var last := 0.0
	var acc := 0.0
	var worst := 0.0
	for delta in [0.002, 0.02, 0.005, 0.011, 0.004, 0.03]:
		visual += RR.PIPE_SPEED * delta
		acc += delta
		var steps := 0
		while acc + 0.0000001 >= TICK and steps < MAX_STEPS:
			acc -= TICK
			last = RR.PIPE_SPEED * TICK
			scroll += last
			steps += 1
		var shown := RR.presented_course_scroll(scroll, last, 1.0, true)
		worst = maxf(worst, absf(visual - scroll))
		if absf(shown - scroll) > 0.001:
			return false
	print("[scroll] uneven old_error=%.3f new_error=0" % worst)
	return worst > 1.0


func _clock(ms: float) -> Dictionary:
	var steps := mini(MAX_STEPS, int(floor(ms / 1000.0 / TICK + 0.0001)))
	var scroll := 0.0
	var last := 0.0
	for _i in steps:
		last = RR.PIPE_SPEED * TICK
		scroll += last
	return {
		"steps": steps,
		"scroll": scroll,
		"last": last,
		"shown1": RR.presented_course_scroll(scroll, last, 1.0, true),
		"shown0": RR.presented_course_scroll(scroll, last, 0.0, true),
		"old_visual": RR.PIPE_SPEED * (ms / 1000.0),
	}


func _check(name: String, ok: bool) -> int:
	print("[scroll] %s %s" % ["OK" if ok else "FAIL", name])
	return 0 if ok else 1
