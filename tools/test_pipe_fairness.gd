extends SceneTree

## Accelerated checks that wide normal-pipe openings stay inside the shared
## playable water and that each consecutive opening can be reached.

const CourseBuilderScript := preload("res://scripts/course_builder.gd")
const FallbackScript := preload("res://scripts/fallback_ghost_factory.gd")
const SEEDS := [1, 7, 17, 42, 99, 4242, 777001, 827361, 20261223, 1357911, 24680, 112358]
const PIPES := 160
const DT := 1.0 / 60.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := _legacy_daily_unchanged()
	ok = _wide_courses() and ok
	ok = _fallback_wide() and ok
	ok = _versions() and ok
	ok = await _daily_placement() and ok
	print("[pipe-fair] ok=%s" % ok)
	quit(0 if ok else 1)


func _legacy_daily_unchanged() -> bool:
	var built: Dictionary = CourseBuilderScript.generate(4242, 8)
	var layout: Array = built["layout"]
	var expect := [549.75, 184.5, 671.5, 428.0, 184.5, 428.0, 306.25, 428.0]
	if layout.size() != expect.size():
		push_error("[pipe-fair] legacy layout size")
		return false
	for i in expect.size():
		if not is_equal_approx(float(layout[i]["gap_y"]), float(expect[i])):
			push_error("[pipe-fair] published daily openings moved at %d: %.2f" % [i, float(layout[i]["gap_y"])])
			return false
	var lanes: PackedInt32Array = built["harpoon_lanes"]
	var want := PackedInt32Array([1, 0, 3, 1, 3, 0, 1, 2, 0])
	if lanes != want:
		push_error("[pipe-fair] legacy harpoon lanes changed %s" % str(lanes))
		return false
	print("[pipe-fair] legacy daily seed 4242 openings unchanged")
	return true


func _wide_courses() -> bool:
	var ok := true
	var pipes := 0
	var clamped := 0
	var min_top := 9999.0
	var max_bot := -9999.0
	var worst_rise := 0.0
	var worst_drop := 0.0
	var flown := 0
	var flew := 0
	var ground := CourseBuilderScript.shared_ground_top()
	var window := CourseBuilderScript.reach_seconds()
	var rise_cap := CourseBuilderScript.max_rise(window) - CourseBuilderScript.REACH_MARGIN
	var drop_cap := CourseBuilderScript.max_drop(window) - CourseBuilderScript.REACH_MARGIN
	for seed in SEEDS:
		var legacy: Dictionary = CourseBuilderScript.generate(seed, RR.PIPE_COUNT)
		var wide: Dictionary = CourseBuilderScript.generate(seed, RR.PIPE_COUNT, 0, CourseBuilderScript.PLACEMENT_WIDE)
		if legacy["harpoon_lanes"] != wide["harpoon_lanes"]:
			push_error("[pipe-fair] harpoon lanes changed seed=%d" % seed)
			ok = false
		var layout := _extend(seed, wide["layout"])
		var prev_y := -1.0
		var prev_h := -1.0
		for i in layout.size():
			var spec: Dictionary = layout[i]
			var gap_h := float(spec["gap_h"])
			var gap_y := float(spec["gap_y"])
			var n := i
			var expect_h := RR.GAP - minf(float(n / 18), 18.0)
			if absf(gap_h - expect_h) > 0.01:
				push_error("[pipe-fair] gap size seed=%d pipe=%d %.2f" % [seed, i, gap_h])
				ok = false
			if i > 0:
				var dx := float(spec["x"]) - float(layout[i - 1]["x"])
				if absf(dx - RR.PIPE_SPEED * RR.PIPE_INTERVAL) > 0.01:
					push_error("[pipe-fair] spacing seed=%d pipe=%d %.2f" % [seed, i, dx])
					ok = false
			if i < RR.PIPE_COUNT and str(spec["style"]) != str((legacy["layout"] as Array)[i]["style"]):
				push_error("[pipe-fair] style seed=%d pipe=%d" % [seed, i])
				ok = false
			var top := gap_y - gap_h * 0.5
			var bot := gap_y + gap_h * 0.5
			min_top = minf(min_top, top)
			max_bot = maxf(max_bot, bot)
			if top + 0.01 < RR.PLAY_TOP or bot - 0.01 > ground:
				push_error("[pipe-fair] opening outside water seed=%d pipe=%d top=%.1f bot=%.1f ground=%.1f" % [seed, i, top, bot, ground])
				ok = false
			if gap_h < RR.FISH_HIT * 2.0 + 8.0:
				push_error("[pipe-fair] opening too short for the fish seed=%d" % seed)
				ok = false
			if prev_y >= 0.0:
				var need_rise := (prev_y + prev_h * 0.5 - RR.FISH_HIT - CourseBuilderScript.WIDE_CLEAR) - (gap_y + gap_h * 0.5 - RR.FISH_HIT - CourseBuilderScript.WIDE_CLEAR)
				var need_drop := (gap_y - gap_h * 0.5 + RR.FISH_HIT + CourseBuilderScript.WIDE_CLEAR) - (prev_y - prev_h * 0.5 + RR.FISH_HIT + CourseBuilderScript.WIDE_CLEAR)
				worst_rise = maxf(worst_rise, need_rise)
				worst_drop = maxf(worst_drop, need_drop)
				if need_rise > rise_cap + 0.5 or need_drop > drop_cap + 0.5:
					push_error("[pipe-fair] unreachable seed=%d pipe=%d rise=%.1f drop=%.1f" % [seed, i, need_rise, need_drop])
					ok = false
				var raw_limits := CourseBuilderScript.wide_center_limits(gap_h)
				var raw := lerpf(raw_limits.x, raw_limits.y, 0.0)
				if absf(gap_y - raw) > 1.0:
					clamped += 1
			prev_y = gap_y
			prev_h = gap_h
			pipes += 1
		var flight := _fly(layout)
		flown += 1
		if flight:
			flew += 1
		else:
			push_error("[pipe-fair] autopilot died seed=%d %s" % [seed, _fly_reason(layout)])
			ok = false
	print("[pipe-fair] seeds=%d pipes=%d opening_top=%.1f opening_bottom=%.1f ground=%.1f window=%.2f rise_cap=%.1f drop_cap=%.1f worst_rise=%.1f worst_drop=%.1f autopilot=%d/%d" % [
		SEEDS.size(), pipes, min_top, max_bot, ground, window, rise_cap, drop_cap, worst_rise, worst_drop, flew, flown
	])
	return ok


func _extend(seed: int, opening: Array) -> Array:
	var layout: Array = []
	for spec in opening:
		layout.append(spec)
	while layout.size() < PIPES:
		var prev: Dictionary = layout[layout.size() - 1]
		var chunk: Dictionary = CourseBuilderScript.continuation(
			seed,
			layout.size(),
			CourseBuilderScript.PLACEMENT_WIDE,
			float(prev["gap_y"]),
			float(prev["gap_h"])
		)
		var placed: Array = CourseBuilderScript.placed_specs(layout, chunk.get("layout", []))
		for spec in placed:
			layout.append(spec)
			if layout.size() >= PIPES:
				break
	return layout


func _fly_reason(layout: Array) -> String:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var scroll := 0.0
	var pipe_i := 0
	var ticks := int(ceil((float(layout[layout.size() - 1]["x"]) + 40.0) / RR.PIPE_SPEED / DT))
	for _t in ticks:
		while pipe_i < layout.size() and float(layout[pipe_i]["x"]) < scroll - 36.0:
			pipe_i += 1
		var target_i := mini(pipe_i, layout.size() - 1)
		var target := float(layout[target_i]["gap_y"])
		if y > target + 8.0:
			v = -RR.FLAP
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		scroll += RR.PIPE_SPEED * DT
		if y < RR.PLAY_TOP or y > RR.VIEW_H:
			return "bound pipe=%d y=%.1f" % [pipe_i, y]
		if pipe_i < layout.size():
			var spec: Dictionary = layout[pipe_i]
			if absf(float(spec["x"]) - scroll) <= 18.0:
				var top := float(spec["gap_y"]) - float(spec["gap_h"]) * 0.5 + RR.FISH_HIT
				var bot := float(spec["gap_y"]) + float(spec["gap_h"]) * 0.5 - RR.FISH_HIT
				if y < top or y > bot:
					return "miss pipe=%d y=%.1f gap=%.1f top=%.1f bot=%.1f" % [pipe_i, y, float(spec["gap_y"]), top, bot]
	return "unknown"


func _fly(layout: Array) -> bool:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var scroll := 0.0
	var pipe_i := 0
	var ticks := int(ceil((float(layout[layout.size() - 1]["x"]) + 40.0) / RR.PIPE_SPEED / DT))
	for _t in ticks:
		while pipe_i < layout.size() and float(layout[pipe_i]["x"]) < scroll - 36.0:
			pipe_i += 1
		var target_i := mini(pipe_i, layout.size() - 1)
		var target := float(layout[target_i]["gap_y"])
		if y > target + 8.0:
			v = -RR.FLAP
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		scroll += RR.PIPE_SPEED * DT
		if y < RR.PLAY_TOP or y > RR.VIEW_H:
			return false
		if pipe_i < layout.size():
			var spec: Dictionary = layout[pipe_i]
			if absf(float(spec["x"]) - scroll) <= 18.0:
				var top := float(spec["gap_y"]) - float(spec["gap_h"]) * 0.5 + RR.FISH_HIT
				var bot := float(spec["gap_y"]) + float(spec["gap_h"]) * 0.5 - RR.FISH_HIT
				if y < top or y > bot:
					return false
	return true


func _fallback_wide() -> bool:
	var ok := true
	var runs := 0
	var bound_hits := 0
	for seed in SEEDS:
		var layout: Array = CourseBuilderScript.generate(seed, 80, 0, CourseBuilderScript.PLACEMENT_WIDE)["layout"]
		for slot in 8:
			var run = FallbackScript.make(seed, slot, layout, "", GhostRun.LAYOUT_WIDE)
			var path := _simulate(run.flap_ticks, run.death_tick)
			runs += 1
			if int(run.course_version) != GhostRun.COURSE_VERSION_WIDE or int(run.layout_version) != GhostRun.LAYOUT_WIDE:
				ok = false
				push_error("[pipe-fair] wide fallback stamped the wrong course")
			if path.min_y < RR.PLAY_TOP or path.max_y > RR.VIEW_H:
				bound_hits += 1
				ok = false
				if bound_hits <= 6:
					push_error("[pipe-fair] fallback bounds seed=%d slot=%d min=%.1f max=%.1f" % [seed, slot, path.min_y, path.max_y])
	print("[pipe-fair] fallback runs=%d bound_hits=%d" % [runs, bound_hits])
	return ok


func _simulate(flaps: PackedInt32Array, death_tick: int) -> Dictionary:
	var y := RR.VIEW_H * 0.42
	var v := 0.0
	var fi := 0
	var min_y := y
	var max_y := y
	for t in death_tick + 1:
		if fi < flaps.size() and int(flaps[fi]) == t:
			v = -RR.FLAP
			fi += 1
		v = minf(v + RR.GRAVITY * DT, RR.TERMINAL)
		y += v * DT
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
	return {"min_y": min_y, "max_y": max_y}


func _versions() -> bool:
	var ok := RR.COURSE_VERSION == 1 and GhostRun.COURSE_VERSION_EVENTS == 25 and GhostRun.COURSE_VERSION_WIDE == 26
	var old := GhostRun.new()
	old.version = GhostRun.VERSION_HOLDS
	old.course_version = 25
	old.layout_version = GhostRun.LAYOUT_EVENTS
	old.course_seed = 4242
	old.physics_version = RR.PHYSICS_VERSION
	if not old.matches_course(4242, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION):
		push_error("[pipe-fair] layout 6 ghost version 25 no longer matches build 33")
		ok = false
	if old.matches_course(4242, GhostRun.COURSE_VERSION_WIDE, GhostRun.LAYOUT_WIDE, RR.PHYSICS_VERSION):
		push_error("[pipe-fair] version 25 ghost still matches the wide course")
		ok = false
	var live := GhostRun.new()
	live.course_seed = 4242
	if not live.matches_course(4242, RR.COURSE_VERSION, 0, RR.PHYSICS_VERSION):
		push_error("[pipe-fair] production daily ghost version changed")
		ok = false
	print("[pipe-fair] daily_course_version=%d event_course_version=%d" % [RR.COURSE_VERSION, GhostRun.COURSE_VERSION_EVENTS])
	return ok


func _daily_placement() -> bool:
	var session := root.get_node("GameSession")
	var saved_mode: String = session.match_mode
	var saved: Dictionary = session.current_challenge().duplicate(true)
	session.practice_daily = false
	session.match_mode = "daily"
	var day := "2026-12-23"
	var five := {
		"challenge_id": DailyChallenge.layout_challenge_id(day, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 5),
		"challenge_date": day,
		"course_seed": 4242,
		"course_version": RR.COURSE_VERSION,
		"physics_version": RR.PHYSICS_VERSION,
		"dive_layout_version": 5,
	}
	session.commit_match_challenge(five)
	session.course_seed = 4242
	var game = load("res://scenes/game/game.tscn").instantiate()
	game._build_layout()
	var legacy: Array = CourseBuilderScript.generate(4242)["layout"]
	var kept: bool = game.layout.size() == legacy.size() and is_equal_approx(float(game.layout[1]["gap_y"]), float(legacy[1]["gap_y"]))
	game.free()
	var six := five.duplicate(true)
	six["challenge_id"] = DailyChallenge.layout_challenge_id(day, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 6)
	six["dive_layout_version"] = 6
	session.commit_match_challenge(six)
	var six_game = load("res://scenes/game/game.tscn").instantiate()
	six_game._build_layout()
	var six_kept: bool = six_game.layout.size() == legacy.size() and is_equal_approx(float(six_game.layout[1]["gap_y"]), float(legacy[1]["gap_y"]))
	six_game.free()
	var seven := five.duplicate(true)
	seven["challenge_id"] = DailyChallenge.layout_challenge_id(day, RR.COURSE_VERSION, RR.PHYSICS_VERSION, 7)
	seven["dive_layout_version"] = 7
	session.commit_match_challenge(seven)
	var wide_game = load("res://scenes/game/game.tscn").instantiate()
	wide_game._build_layout()
	var wide: Array = CourseBuilderScript.generate(4242, RR.PIPE_COUNT, 0, CourseBuilderScript.PLACEMENT_WIDE)["layout"]
	var moved: bool = wide_game.layout.size() == wide.size() and is_equal_approx(float(wide_game.layout[1]["gap_y"]), float(wide[1]["gap_y"]))
	var changed: bool = not is_equal_approx(float(wide[1]["gap_y"]), float(legacy[1]["gap_y"]))
	wide_game.free()
	session.match_mode = saved_mode
	if not saved.is_empty():
		session.commit_match_challenge(saved)
	if not kept:
		push_error("[pipe-fair] published layout 5 daily openings changed")
	if not six_kept:
		push_error("[pipe-fair] layout 6 openings diverged from build 33")
	if not moved or not changed:
		push_error("[pipe-fair] layout 7 did not use the wide openings")
	print("[pipe-fair] layout5_kept=%s layout6_kept=%s layout7_wide=%s" % [kept, six_kept, moved and changed])
	return kept and six_kept and moved and changed
