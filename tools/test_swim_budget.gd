extends SceneTree

const Budget := preload("res://scripts/physics_step_budget.gd")
const Probe := preload("res://scripts/swim_speed_probe.gd")

# The swim itself stays at PIPE_SPEED per physics tick. A stuck catch-up cap
# makes those ticks arrive slower than the wall clock. This checks the budget
# floor and the eight-pipe report that separates those two failures.
# Godot --headless --path . --script res://tools/test_swim_budget.gd


func _init() -> void:
	var failed := 0
	failed += _check("adopt_repairs_stuck_cap", Budget.adopt(1) == 8)
	failed += _check("adopt_keeps_floor", Budget.adopt(8) == 8)
	failed += _check("adopt_keeps_higher", Budget.adopt(12) == 12)
	var project := FileAccess.get_file_as_string("res://project.godot")
	failed += _check("physics_tick_line", project.find("common/physics_ticks_per_second=60") >= 0)
	var game := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var inactive := _slice(game, "func _on_app_inactive", "func _on_app_active")
	var active := _slice(game, "func _on_app_active", "func _adopt_step_budget")
	failed += _check("inactive_holds_one_step", inactive.find("_arm_step_hold()") >= 0 and inactive.find("_physics_step_cap =") < 0)
	failed += _check("active_holds_before_restore", active.find("_arm_step_hold()") >= 0 and active.find("max_physics_steps_per_frame = _physics_step_cap") < 0)
	failed += _check("ready_adopts_floor", game.find("_adopt_step_budget()") >= 0 and game.find("PhysicsStepBudgetScript.adopt(Engine.max_physics_steps_per_frame)") >= 0)
	failed += _check("process_restores_after_hold", game.find("func _service_step_budget") >= 0 and game.find("func _note_step_hold_frame") >= 0)
	failed += _check("healthy_window", _window(16667, RR.PIPE_SPEED / 60.0, 8, "healthy"))
	failed += _check("sim_slow_keeps_tick_speed", _window(22000, RR.PIPE_SPEED / 60.0, 1, "sim_slow"))
	failed += _check("short_scroll_is_not_sim_slow", _window(16667, RR.PIPE_SPEED / 120.0, 8, "speed_short"))
	failed += _check("second_cycle_counts", _second_cycle())
	print("[swim-budget] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _window(step_usec: int, scroll_step: float, cap: int, expected: String) -> bool:
	var probe = Probe.new()
	probe.begin("after_dive", 0)
	var tick_i := 0
	for _pipe in 8:
		for _tick in 90:
			tick_i += 1
			probe.note_tick(1.0 / 60.0, scroll_step, 40.0, 1.0, cap, 0.001, tick_i * step_usec)
		probe.note_pipe()
	var report: Dictionary = probe.last_report
	var tick_speed := absf(float(report.get("scroll_tick", 0.0)) - scroll_step) < 0.001
	var full_tick := absf(float(report.get("scroll_tick", 0.0)) - RR.PIPE_SPEED / 60.0) < 0.001
	var scale_ok := absf(float(report.get("scale_min", 0.0)) - 1.0) < 0.001 and absf(float(report.get("scale_max", 0.0)) - 1.0) < 0.001
	var cap_ok := int(report.get("cap_max", 0)) == cap
	var classified := str(report.get("read", "")) == expected
	if expected == "sim_slow":
		return classified and tick_speed and full_tick and scale_ok and cap_ok and float(report.get("scroll_s", 200.0)) < RR.PIPE_SPEED * 0.9
	if expected == "speed_short":
		return classified and tick_speed and not full_tick and scale_ok
	return classified and tick_speed and full_tick and scale_ok and cap_ok and int(report.get("pipes", 0)) == 8


func _second_cycle() -> bool:
	var probe = Probe.new()
	var usec := 0
	for cycle in 2:
		probe.begin("after_harpoon", usec)
		for _pipe in 8:
			for _tick in 90:
				usec += 16667
				probe.note_tick(1.0 / 60.0, RR.PIPE_SPEED / 60.0, 10.0, 1.0, 8, 0.001, usec)
			probe.note_pipe()
		if int(probe.last_report.get("n", 0)) != cycle + 1:
			return false
		if str(probe.last_report.get("kind", "")) != "after_harpoon":
			return false
	return true


func _slice(src: String, start: String, stop: String) -> String:
	var at := src.find(start)
	if at < 0:
		return ""
	var end := src.find(stop, at + start.length())
	if end < 0:
		return src.substr(at)
	return src.substr(at, end - at)


func _check(name: String, ok: bool) -> int:
	print("[swim-budget] %s %s" % ["ok" if ok else "FAIL", name])
	return 0 if ok else 1
