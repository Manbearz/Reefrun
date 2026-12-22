extends SceneTree

# Coral Caverns modular artwork: extraction, placement, joins and fill.
# Godot --headless --path . --script res://tools/test_coral_art.gd

const Pieces := preload("res://scripts/events/coral_cave_pieces.gd")
const SHEET := "res://assets/source/coral_cave_new.png"
const SEEDS := 300

var _failed := 0
var _art: CoralReefArt


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	await process_frame
	_art = CoralReefArt.new()
	_art.preload_all()
	_check_assets()
	_check_pieces_match_sheet()
	_check_fill_hides_behind_rock()
	_check_width()
	_check_path_golden()
	_check_speed_profile()
	_check_player_margins()
	_check_elevation()
	_check_funnels()
	_check_event_timeline()
	_check_entrance_is_fair()
	_check_synthetic_runs()
	_check_survey_plans()
	_check_fill_covers_every_screen()
	_check_build_cost()
	_check_sliced_build()
	_check_missing_art()
	print("[coral-art] failed=%d" % _failed)
	print("[coral-art] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[coral-art] PASS %s %s" % [name, detail])
		return
	_failed += 1
	print("[coral-art] FAIL %s %s" % [name, detail])


func _read(path: String) -> Image:
	var image := Image.new()
	if image.load(ProjectSettings.globalize_path(path)) != OK:
		return null
	return image


func _check_assets() -> void:
	var listed := {}
	var tops := 0
	var bottoms := 0
	var sized := true
	for entry in Pieces.PIECES:
		listed[str(entry["file"]).get_file()] = true
		if str(entry["side"]) == "top":
			tops += 1
		else:
			bottoms += 1
		var image := _read(str(entry["file"]))
		if image == null:
			sized = false
			continue
		if image.get_width() != int(entry["width"]) or image.get_height() != int(entry["height"]):
			sized = false
	_check("art_pieces_load", _art.has_art(), "top=%d bottom=%d" % [tops, bottoms])
	_check("art_piece_sizes_match_manifest", sized)
	var dir := DirAccess.open("res://assets/coral_caverns")
	var stray: Array[String] = []
	if dir != null:
		for file in dir.get_files():
			# The movement ring is not a cave piece. It lives here with the cave art.
			if file.ends_with(".png") and not listed.has(file) and file != "movement_transition.png":
				stray.append(file)
	_check("art_folder_holds_only_new_pieces", stray.is_empty(), str(stray))
	var has_ceiling := false
	var has_floor := false
	var kinds := {}
	for entry in Pieces.PIECES:
		kinds[str(entry["kind"])] = true
		has_ceiling = has_ceiling or str(entry["side"]) == "top"
		has_floor = has_floor or str(entry["side"]) == "bottom"
	_check("art_has_ceiling_and_floor", has_ceiling and has_floor, str(kinds.keys()))


# Pieces must be untouched crops of the new sheet: same size, colors,
# sharpness and transparency.
func _check_pieces_match_sheet() -> void:
	var sheet := _read(SHEET)
	if sheet == null:
		_check("art_sheet_loads", false)
		return
	sheet.convert(Image.FORMAT_RGBA8)
	var bad: Array[String] = []
	for entry in Pieces.PIECES:
		var piece := _read(str(entry["file"]))
		piece.convert(Image.FORMAT_RGBA8)
		var rect := Rect2i(int(entry["src_x"]), int(entry["src_y"]), piece.get_width(), piece.get_height())
		var region := sheet.get_region(rect)
		if region.get_data() != piece.get_data():
			bad.append(str(entry["id"]))
	_check("art_pieces_are_pixel_exact_crops", bad.is_empty(), str(bad))
	var transparent := true
	for entry in Pieces.PIECES:
		var piece := _read(str(entry["file"]))
		if piece.detect_alpha() == Image.ALPHA_NONE:
			transparent = false
	_check("art_pieces_keep_transparency", transparent)


# The fill starts FILL_INSET inside the rock; the thinnest rock under it has to
# be deeper than that, or background could show between art and fill.
func _check_fill_hides_behind_rock() -> void:
	var thinnest := 9999.0
	for entry in Pieces.PIECES:
		thinnest = minf(thinnest, float(entry["thick_min"]) * CoralReefArt.ART_SCALE)
	_check("art_fill_starts_inside_rock", thinnest > CoralReefArt.FILL_INSET + 4.0, "thinnest=%.1f inset=%.1f" % [thinnest, CoralReefArt.FILL_INSET])


# The road is 20% wider at every level, and the steps between levels keep the
# same proportions, so the difficulty progression is the old one, scaled.
func _check_width() -> void:
	var height := CoralCourse.collision_height()
	var ratios_ok := true
	var detail := ""
	var previous := 1.0e9
	var progression_ok := true
	for level in 4:
		var old_width: float = height * float(CoralCourse.PATH_SCALES[level])
		var ratio := CoralCourse.tunnel_width(level) / old_width
		detail += "%.3f " % ratio
		if absf(ratio - 1.2) > 0.0001:
			ratios_ok = false
		if CoralCourse.tunnel_width(level) >= previous:
			progression_ok = false
		previous = CoralCourse.tunnel_width(level)
	var entrance := CoralCourse.entrance_half() * 2.0 / (height * CoralCourse.PATH_ENTRANCE)
	_check("tunnel_is_twenty_percent_wider", ratios_ok and absf(entrance - 1.2) < 0.0001, detail + "entrance %.3f" % entrance)
	_check("difficulty_still_narrows_each_level", progression_ok)
	var built_ok := true
	for level in 4:
		var course: Dictionary = CoralCourse.build(500 + level, level, 1)
		var at: Vector2 = CoralCourse.sample_at(course, float(course["mouth"]) + float(course["lead"]) + 1000.0)
		if absf(at.y - CoralCourse.tunnel_half(level)) > 0.001:
			built_ok = false
	_check("built_roads_use_the_wider_opening", built_ok)


# Centerline values recorded from the course version 12 generator, along the
# whole 5750 px tunnel. The same seed
# and level must keep laying the same road, on every machine, so a change that
# moves one of these has changed every saved ghost's course.
func _check_path_golden() -> void:
	var golden := [
		[4242, 1, [519.456, 246.594, 555.302, 584.112, 407.620, 244.686]],
		[91, 0, [577.782, 309.483, 318.564, 592.443, 563.932, 286.627]],
		[7, 3, [497.145, 577.014, 289.017, 274.907, 459.088, 470.520]],
		[3000, 2, [328.419, 309.518, 503.069, 447.891, 627.260, 449.908]],
	]
	var xs := [600.0, 1500.0, 2400.0, 3300.0, 4200.0, 5100.0]
	var worst := 0.0
	for entry in golden:
		var course: Dictionary = CoralCourse.build(int(entry[0]), int(entry[1]), 1)
		for i in xs.size():
			var d: float = float(course["mouth"]) + float(course["lead"]) + float(xs[i])
			worst = maxf(worst, absf(CoralCourse.sample_at(course, d).x - float((entry[2] as Array)[i])))
	_check("path_matches_version_12_golden", worst < 0.01, "worst %.4f px" % worst)

# Funnels: collision samples shaped like a cave mouth at both ends.
func _check_funnels() -> void:
	var closes := true
	var opens := true
	var smooth := true
	var centered := true
	var meets_road := true
	var caged_clear := true
	var beyond_screen := true
	var worst_bend := 0.0
	var count := 0
	for level in 4:
		for n in 40:
			var course: Dictionary = CoralCourse.build(31000 + n * 11 + level, level, 1)
			count += 1
			var samples: Array = course["samples"]
			var mouth := float(course["mouth"])
			var lead := float(course["lead"])
			var body := float(course["body"])
			var steps_in := int(round(lead / CoralCourse.SAMPLE_STEP))
			var steps_body := int(round(body / CoralCourse.SAMPLE_STEP))
			for i in range(1, steps_in + 1):
				if (samples[i] as Vector3).z > (samples[i - 1] as Vector3).z + 0.001:
					closes = false
				if absf((samples[i] as Vector3).y - (samples[0] as Vector3).y) > 0.001:
					centered = false
			for i in range(steps_in + steps_body + 1, samples.size()):
				if (samples[i] as Vector3).z < (samples[i - 1] as Vector3).z - 0.001:
					opens = false
			for i in range(1, samples.size() - 1):
				var bend := absf((samples[i + 1] as Vector3).z - 2.0 * (samples[i] as Vector3).z + (samples[i - 1] as Vector3).z)
				# Only the funnels; the road keeps its own width easing.
				if i <= steps_in or i >= steps_in + steps_body:
					worst_bend = maxf(worst_bend, bend)
					# The widest bend is the exit run-out, off screen, at 2.3 px.
					if bend > 2.6:
						smooth = false
			# The run-in keeps widening the same curve before the funnel proper.
			var road_open: float = (samples[steps_in] as Vector3).z
			if absf((samples[0] as Vector3).z - CoralCourse.funnel_half(-CoralCourse.RUNIN_PX / CoralCourse.FUNNEL_PX, road_open)) > 0.01 or (samples[0] as Vector3).z < 1000.0:
				closes = false
			if absf(CoralCourse.sample_at(course, mouth + lead).y - CoralCourse.entrance_half()) > 0.01:
				meets_road = false
			if absf(CoralCourse.sample_at(course, mouth + lead + body).y - CoralCourse.tunnel_half(level)) > 0.01:
				meets_road = false
			# A fish kept in the playfield cannot touch the funnel before the cage ends.
			var cage := float(course["cage"])
			if cage <= 0.0 or cage >= lead:
				caged_clear = false
			var y := RR.PLAY_TOP + 36.0
			while y <= RR.PLAY_BOTTOM - 48.0:
				var x := 0.0
				while x < cage:
					if CoralCourse.hits(course, mouth + x, y, RR.FISH_HIT):
						caged_clear = false
					x += 8.0
				y += 25.0
			# Both outer ends are past the top and bottom of any phone, 540x1400 included,
			# so neither end of the cave can show as a vertical edge.
			for local in [0.0, float(course["length"])]:
				var at: Vector2 = CoralCourse.sample_at(course, mouth + local)
				if at.x - at.y > -150.0 or at.x + at.y < CoralReefArt.DRAW_BOTTOM:
					beyond_screen = false
	_check("funnel_entrance_closes_in", closes, "courses %d" % count)
	_check("funnel_exit_opens_out", opens)
	_check("funnel_has_no_kinks", smooth, "worst bend %.2f px" % worst_bend)
	_check("funnel_entrance_stays_centered", centered)
	_check("funnel_meets_the_road", meets_road)
	_check("funnel_cannot_touch_the_caged_fish", caged_clear)
	_check("cave_ends_are_beyond_the_screen", beyond_screen)


# A fish can reach the funnel anywhere in the playfield. One that steers for
# the road, even a tenth of a second late, must get through the entrance and
# the exit at both physics rates.
func _check_entrance_is_fair() -> void:
	var starts: Array[float] = [RR.PLAY_TOP + 36.0, 250.0, RR.VIEW_H * 0.42, 600.0, RR.PLAY_BOTTOM - 48.0]
	var crashes := 0
	var runs := 0
	for level in 4:
		for n in 12:
			var course: Dictionary = CoralCourse.build(6100 + n * 9 + level, level, 1)
			for start_y in starts:
				for delta in [1.0 / 60.0, 1.0 / 120.0]:
					for late in [0, int(round(CoralCourse.INPUT_SLACK_SEC / delta))]:
						runs += 1
						if not _flies_through(course, start_y, delta, late):
							crashes += 1
	_check("fish_steering_for_the_road_clears_the_funnels", crashes == 0, "runs %d crashes %d" % [runs, crashes])


# Same steering rule the generator trusts, started from any height at the
# first sample, with the same cage the field applies before the funnel bites.
func _flies_through(course: Dictionary, start_y: float, delta: float, delay: int) -> bool:
	var mouth := float(course["mouth"])
	var end := mouth + float(course["length"])
	var cage_end := mouth + float(course["cage"])
	var y := start_y
	var vy := 0.0
	var clock := CoralCourse.mouth_sec()
	var distance := CoralCourse.travel(clock)
	var holds := PackedByteArray()
	holds.resize(maxi(delay, 1))
	var cursor := 0
	var filled := 0
	while distance < end - CoralCourse.SAMPLE_STEP:
		var decided: bool = CoralCourse._should_hold(course, distance, y, vy)
		var held := decided
		if delay > 0:
			held = filled >= delay and holds[cursor] == 1
			holds[cursor] = 1 if decided else 0
			cursor = (cursor + 1) % delay
			filled += 1
		var moved := CoralCourse.step(y, vy, held, delta)
		y = moved.x
		vy = moved.y
		if distance < cage_end:
			var caged := CoralCourse.cage(y, vy)
			y = caged.x
			vy = caged.y
		clock += delta
		distance = CoralCourse.travel(clock)
		if CoralCourse.hits(course, distance, y, RR.FISH_HIT):
			return false
	return true


# The glide covers the entrance and exit funnels, and the walls stay up until
# the last of the cave has scrolled away.
func _check_event_timeline() -> void:
	var mouth := CoralCourse.MOUTH_PX
	var reached := CoralCourse.travel(GameplayEvents.CORAL_INTRO_SECS)
	_check("intro_runs_through_the_entrance_funnel", absf(CoralCourse.approach() - reached) < 0.01 and mouth + RR.PLAYER_X > RR.VIEW_W, "reached %.2f of %.2f, mouth %.0f screen %.0f" % [reached, CoralCourse.approach(), mouth, mouth + RR.PLAYER_X])
	# Cave speed stays up through the exit funnel and run-out. The slow-down
	# starts only after the last cave wall has passed the fish.
	var out_start := CoralCourse.ramp_out_start()
	var clear_at := CoralCourse.exit_speed_blend_start()
	var funnel := CoralCourse.travel(clear_at) - CoralCourse.travel(out_start)
	var cave_tail := CoralCourse.cave_end_x() - CoralCourse.travel(out_start)
	_check("glide_covers_the_exit_funnel", absf(funnel - cave_tail) < 0.05 and funnel + 0.05 >= CoralCourse.FUNNEL_PX + CoralCourse.RUNOUT_PX and is_equal_approx(CoralCourse.speed_at(out_start), CoralCourse.CAVE_SPEED) and is_equal_approx(CoralCourse.speed_at(clear_at), CoralCourse.CAVE_SPEED), "funnel and run-out %.3f px" % funnel)
	# The walls stay until the run-out has scrolled off the left of the screen.
	var cave_gone := CoralCourse.FUNNEL_PX + CoralCourse.RUNOUT_PX + RR.PLAYER_X
	var exit_px := CoralCourse.travel(out_start + GameplayEvents.coral_exit_secs()) - CoralCourse.travel(out_start)
	_check("walls_stay_until_the_exit_scrolls_away", exit_px >= cave_gone, "exit %.0f px needs %.0f" % [exit_px, cave_gone])


# Course version 12 swims at 287.5 px/s in the cave, 25% above version 10. It eases in
# while the cave mouth approaches and across the entrance funnel, and eases out
# across the exit funnel and run-out. The distance has to be the exact integral
# of the speed, hit every landmark exactly, and never jump in speed.
func _check_speed_profile() -> void:
	var ratio := CoralCourse.CAVE_SPEED / CoralCourse.SPEED
	var over_previous := CoralCourse.CAVE_SPEED / CoralCourse.CAVE_PREVIOUS
	_check("cave_swims_twenty_five_percent_faster_than_version_10", is_equal_approx(CoralCourse.CAVE_PREVIOUS, 230.0) and is_equal_approx(CoralCourse.CAVE_SPEED, 287.5) and absf(over_previous - 1.25) < 0.0001 and is_equal_approx(CoralCourse.speed_at(CoralCourse.APPROACH_SEC + 3.0), 287.5), "%.4fx of 230, %.4fx open water" % [over_previous, ratio])
	_check("tunnel_is_twenty_seconds_and_5750_px", is_equal_approx(CoralCourse.active_sec(), 20.0) and absf(CoralCourse.CAVE_SPEED * CoralCourse.active_sec() - 5750.0) < 0.001, "%.1f s, %.1f px" % [CoralCourse.active_sec(), CoralCourse.CAVE_SPEED * CoralCourse.active_sec()])
	_check("open_water_speed_is_unchanged", is_equal_approx(CoralCourse.speed_at(0.0), 200.0) and is_equal_approx(CoralCourse.speed_at(CoralCourse.RAMP_START_SEC * 0.5), 200.0) and is_equal_approx(CoralCourse.speed_at(CoralCourse.RAMP_START_SEC), 200.0) and CoralCourse.speed_at(CoralCourse.RAMP_START_SEC + 0.5) > 200.0 and is_equal_approx(CoralCourse.speed_at(CoralCourse.exit_speed_blend_start() + CoralCourse.EXIT_SPEED_BLEND_SEC + 0.05), 200.0))
	var out_start := CoralCourse.ramp_out_start()
	var clear_at := CoralCourse.exit_speed_blend_start()
	var out_end := clear_at + CoralCourse.EXIT_SPEED_BLEND_SEC
	var body := CoralCourse.CAVE_SPEED * CoralCourse.active_sec()
	var landmarks_ok := absf(CoralCourse.travel(CoralCourse.RAMP_START_SEC) - CoralCourse.RAMP_START_PX) < 0.001 and absf(CoralCourse.travel(CoralCourse.mouth_sec()) - CoralCourse.MOUTH_PX) < 0.001
	landmarks_ok = landmarks_ok and absf(CoralCourse.travel(CoralCourse.APPROACH_SEC) - CoralCourse.approach()) < 0.001
	landmarks_ok = landmarks_ok and absf(CoralCourse.travel(out_start) - (CoralCourse.approach() + body)) < 0.001
	landmarks_ok = landmarks_ok and absf(CoralCourse.travel(clear_at) - CoralCourse.cave_end_x()) < 0.05
	landmarks_ok = landmarks_ok and is_equal_approx(CoralCourse.speed_at(clear_at), CoralCourse.CAVE_SPEED) and is_equal_approx(CoralCourse.speed_at(out_end), CoralCourse.SPEED)
	_check("ramps_land_exactly_on_the_funnels", landmarks_ok, "approach %.3f body %.1f out %.3f" % [CoralCourse.travel(CoralCourse.APPROACH_SEC), body, CoralCourse.travel(clear_at)])
	# travel() is the integral of speed_at(), checked by brute force at 1 kHz.
	var integral := 0.0
	var worst := 0.0
	var worst_jump := 0.0
	var worst_accel := 0.0
	var previous := CoralCourse.speed_at(0.0)
	var t := 0.0
	var dt := 0.001
	while t < out_end + 2.0:
		var speed := CoralCourse.speed_at(t + dt * 0.5)
		integral += speed * dt
		t += dt
		worst = maxf(worst, absf(integral - CoralCourse.travel(t)))
		var now := CoralCourse.speed_at(t)
		worst_jump = maxf(worst_jump, absf(now - previous))
		worst_accel = maxf(worst_accel, absf(now - previous) / dt)
		previous = now
	_check("travel_is_the_integral_of_speed", worst < 0.05, "worst %.4f px" % worst)
	# 1 ms steps: a jump would show as far more than the smooth maximum
	# acceleration of the 1 second exit blend, 1.5 x 87.5 / 1.0 = 131.3 px/s^2.
	_check("speed_changes_smoothly", worst_accel < 140.0 and worst_jump < 0.16, "max accel %.2f px/s^2 step %.4f" % [worst_accel, worst_jump])
	var monotone := true
	var last := CoralCourse.speed_at(CoralCourse.RAMP_START_SEC)
	t = CoralCourse.RAMP_START_SEC
	while t < CoralCourse.APPROACH_SEC:
		t += 0.01
		var now := CoralCourse.speed_at(t)
		if now < last - 0.0001:
			monotone = false
		last = now
	last = CoralCourse.speed_at(out_start)
	t = out_start
	while t < out_end:
		t += 0.01
		var now := CoralCourse.speed_at(t)
		if now > last + 0.0001:
			monotone = false
		last = now
	_check("ramps_only_go_one_way", monotone)
	# The same clock gives the same distance however it is stepped.
	var spread := 0.0
	for rate in [60.0, 120.0, 144.0, 240.0]:
		var clock := 0.0
		var ticks := int(round(9.0 * rate))
		for _i in ticks:
			clock += 1.0 / rate
		spread = maxf(spread, absf(CoralCourse.travel(clock) - CoralCourse.travel(9.0)))
	_check("distance_is_the_same_at_every_tick_rate", spread < 0.05, "spread %.4f px" % spread)


# The path against what the fish can do. At the new speed a given climb takes
# less time, so the vertical speed and the turns the path asks for are
# checked against the fish's real limits, not against the old road.
func _check_player_margins() -> void:
	var worst_vy := 0.0
	var worst_accel := 0.0
	var slack_air := 1.0e9
	var worst_ratio_vy := 0.0
	var worst_ratio_accel := 0.0
	for level in 4:
		var profile: Dictionary = CoralCourse._profile(level)
		var peak_vy := float(profile["max_slope"]) * CoralCourse.CAVE_SPEED
		var accel := float(profile["max_curve"]) * CoralCourse.CAVE_SPEED * CoralCourse.CAVE_SPEED
		worst_ratio_vy = maxf(worst_ratio_vy, peak_vy / minf(CoralCourse.MAX_UP, CoralCourse.MAX_DOWN))
		worst_ratio_accel = maxf(worst_ratio_accel, accel / minf(CoralCourse.net_up(), CoralCourse.GRAVITY))
		worst_vy = maxf(worst_vy, peak_vy)
		worst_accel = maxf(worst_accel, accel)
		# A late release lets the fish drift on at the path's vertical speed
		# for the slack. That must stay inside half the air around the fish.
		var drift := peak_vy * CoralCourse.INPUT_SLACK_SEC + 0.5 * CoralCourse.GRAVITY * CoralCourse.INPUT_SLACK_SEC * CoralCourse.INPUT_SLACK_SEC
		var air := CoralCourse.tunnel_half(level) - RR.FISH_HIT
		slack_air = minf(slack_air, air - drift)
	_check("path_asks_less_than_the_fish_can_climb", worst_ratio_vy < 0.5, "peak %.0f px/s = %.0f%% of the fish's best" % [worst_vy, worst_ratio_vy * 100.0])
	_check("path_turns_inside_the_fish_braking", worst_ratio_accel < 0.45, "peak %.0f px/s^2 = %.0f%% of braking" % [worst_accel, worst_ratio_accel * 100.0])
	_check("late_input_still_has_air_at_the_new_speed", slack_air > 10.0, "spare air %.1f px after a 100 ms late release" % slack_air)


# Version 10 centerlines: a winding road that uses 75 to 85% of the height
# available to it, with sustained climbs, long descents and three-piece
# stairs, and the same seed always lays the same road.
func _check_elevation() -> void:
	# Mean height covered and mean vertical distance of the version 9 road.
	var old_range: Array[float] = [268.0, 227.0, 194.0, 160.0]
	var old_total: Array[float] = [705.0, 611.0, 508.0, 428.0]
	var bounds := CoralCourse.available_range()
	var avail := bounds.y - bounds.x
	var detail := ""
	var window_ok := true
	var floor_ok := true
	var gain_ok := true
	var total_ok := true
	var slope_ok := true
	var curve_ok := true
	var plans := {}
	var courses := 0
	var stairs := 0
	var sustained := 0
	var deep := 0
	var high := 0
	var steps := {}
	var largest_climb := 0.0
	var largest_drop := 0.0
	var highest_at: Array[float] = []
	for level in 4:
		var sum_range := 0.0
		var sum_total := 0.0
		var inside := 0
		var profile: Dictionary = CoralCourse._profile(level)
		for n in SEEDS:
			var course: Dictionary = CoralCourse.build(12000 + n * 17 + level, level, 1)
			courses += 1
			var lead := float(course["lead"])
			var body := float(course["body"])
			var samples: Array = course["samples"]
			var lo := 1.0e9
			var hi := -1.0e9
			var total := 0.0
			var prev_slope := 0.0
			var dir := 0
			var start := 0.0
			var longest := 0.0
			var high_x := 0.0
			var climb_from := 0.0
			var climb := 0.0
			var drop := 0.0
			var prev := (samples[0] as Vector3).y
			for i in range(1, samples.size()):
				var point: Vector3 = samples[i]
				var local := point.x - lead
				var slope := (point.y - (samples[i - 1] as Vector3).y) / CoralCourse.SAMPLE_STEP
				if local < 0.0 or local > body:
					continue
				if absf(slope) > float(profile["max_slope"]) * 1.001:
					slope_ok = false
				if i > 1 and absf(slope - prev_slope) / CoralCourse.SAMPLE_STEP > float(profile["max_curve"]) * 1.001:
					# The funnel joins and the road's first sample are not
					# the road's own curve.
					if local > CoralCourse.STRAIGHT_PX:
						curve_ok = false
				prev_slope = slope
				if local >= CoralCourse.STRAIGHT_PX:
					if point.y < lo:
						lo = point.y
						high_x = local
					hi = maxf(hi, point.y)
					total += absf(point.y - prev)
				prev = point.y
				var d := 0
				if slope > 0.06:
					d = 1
				elif slope < -0.06:
					d = -1
				if d != 0 and d != dir:
					if dir != 0:
						longest = maxf(longest, local - start)
						var rose := point.y - climb_from
						if dir < 0:
							climb = maxf(climb, -rose)
						else:
							drop = maxf(drop, rose)
					dir = d
					start = local
					climb_from = point.y
			var covered := hi - lo
			sum_range += covered
			sum_total += total
			if covered >= avail * 0.74 and covered <= avail * 0.89:
				inside += 1
			if covered < avail * 0.60 or covered > avail * 0.92:
				floor_ok = false
			if lo <= bounds.x + avail * 0.26:
				high += 1
			if hi >= bounds.y - avail * 0.26:
				deep += 1
			if longest >= 850.0:
				sustained += 1
			largest_climb = maxf(largest_climb, climb)
			largest_drop = maxf(largest_drop, drop)
			highest_at.append(high_x / body)
			var shape := ""
			for at in [700.0, 1400.0, 2100.0, 2800.0, 3500.0, 4200.0, 4900.0, 5500.0]:
				shape += "%d," % int(round(CoralCourse.sample_at(course, float(course["mouth"]) + lead + at).x / 40.0))
			plans[shape] = true
			for label in course["plan"]:
				if str(label).ends_with("x3"):
					stairs += 1
					break
			for label in course["plan"]:
				var word := str(label).split(" ")[0] + " " + str(label).split(" ")[1]
				steps[word] = int(steps.get(word, 0)) + 1
		var mean_range := sum_range / float(SEEDS)
		var mean_total := sum_total / float(SEEDS)
		detail += "L%d range %.0f (%.0f%%, x%.2f) travel %.0f (x%.2f) in-window %d%%  " % [level, mean_range, mean_range / avail * 100.0, mean_range / old_range[level], mean_total, mean_total / old_total[level], inside * 100 / SEEDS]
		if mean_range / avail < 0.77 or mean_range / avail > 0.86 or inside * 100 < SEEDS * 97:
			window_ok = false
		if mean_range / old_range[level] < 1.6:
			gain_ok = false
		if mean_total / old_total[level] < 1.3:
			total_ok = false
	_check("road_uses_three_quarters_of_the_height", window_ok and floor_ok, detail)
	_check("road_travels_far_more_than_version_9", gain_ok and total_ok)
	_check("every_road_reaches_a_high_peak_and_a_deep_valley", high == courses and deep == courses, "high %d deep %d of %d" % [high, deep, courses])
	_check("road_obeys_the_slope_and_curve_caps", slope_ok and curve_ok)
	_check("roads_have_sustained_climbs_and_descents", sustained * 100 >= courses * 60, "%d%% of roads have a climb or descent over 850 px" % (sustained * 100 / courses))
	_check("roads_have_three_in_a_row", stairs * 100 >= courses * 12, "%d%% of roads have three pieces in a row" % (stairs * 100 / courses))
	_check("roads_do_not_repeat_one_wave", plans.size() >= courses * 95 / 100, "%d distinct road shapes of %d" % [plans.size(), courses])
	var mean_at := 0.0
	for at in highest_at:
		mean_at += at
	mean_at /= float(highest_at.size())
	var spread := 0.0
	for at in highest_at:
		spread += (at - mean_at) * (at - mean_at)
	spread = sqrt(spread / float(highest_at.size()))
	_check("high_peaks_land_at_different_places", spread > 0.18, "highest point at %.0f%% of the road, spread %.2f" % [mean_at * 100.0, spread])
	_check("largest_climb_and_drop_are_big", largest_climb >= avail * 0.7 and largest_drop >= avail * 0.7, "largest climb %.0f px, drop %.0f px" % [largest_climb, largest_drop])
	_check("plan_uses_every_kind_of_piece", steps.size() >= 6, str(steps))
	_check_flight_clearance()
	_check_reaction_time()
	_check_tunnel_length()
	var same := true
	for level in 4:
		var a: Dictionary = CoralCourse.build(424242 + level, level, 2)
		var b: Dictionary = CoralCourse.build(424242 + level, level, 2)
		if a["samples"] != b["samples"] or a["plan"] != b["plan"] or a["coins"] != b["coins"]:
			same = false
	_check("same_seed_builds_the_same_cave", same)
	var other := CoralCourse.build(424242, 1, 3)
	var again := CoralCourse.build(424242, 1, 2)
	_check("different_events_build_different_caves", other["samples"] != again["samples"])


# The tunnel proper is 20 seconds of swimming at cave speed, 5750 px, on the
# 8 px sample grid. The approach and the exit are not counted in it. The coins
# pay the same however long it is, so they are spread over the whole tunnel.
func _check_tunnel_length() -> void:
	var length_ok := true
	var coin_cap_ok := true
	var spread_ok := true
	var on_road := true
	var swims := true
	var worst_body := 0.0
	var fewest := 99
	var most := 0
	var sparse_gap := 0.0
	for level in 4:
		for n in 60:
			var course: Dictionary = CoralCourse.build(71000 + n * 31 + level, level, 1)
			var body := float(course["body"])
			worst_body = maxf(worst_body, body)
			if body < 5750.0 or body >= 5750.0 + CoralCourse.SAMPLE_STEP:
				length_ok = false
			# What is swum between the end of the approach and the start of the
			# exit ramp is exactly the 20 seconds, 5750 px.
			var swum := CoralCourse.travel(CoralCourse.ramp_out_start()) - CoralCourse.travel(CoralCourse.APPROACH_SEC)
			if absf(swum - 5750.0) > 0.001:
				swims = false
			var coins: PackedVector2Array = course["coins"]
			fewest = mini(fewest, coins.size())
			most = maxi(most, coins.size())
			if coins.size() > CoralCourse.COIN_MAX:
				coin_cap_ok = false
			var first_x := float(course["mouth"]) + float(course["lead"])
			for i in coins.size():
				var at := CoralCourse.sample_at(course, coins[i].x)
				if absf(at.x - coins[i].y) > 0.01:
					on_road = false
				if i > 0:
					sparse_gap = maxf(sparse_gap, coins[i].x - coins[i - 1].x)
			# They reach most of the way along the tunnel, not just the start.
			if coins.is_empty() or coins[coins.size() - 1].x - first_x < body * 0.8:
				spread_ok = false
	_check("tunnel_proper_is_5750_px", length_ok, "body up to %.0f px on the %.0f px grid" % [worst_body, CoralCourse.SAMPLE_STEP])
	_check("twenty_seconds_are_swum_inside_the_tunnel", swims, "approach and exit ramps are outside it")
	_check("coin_payout_stays_capped_and_spread_out", coin_cap_ok and spread_ok and on_road and fewest >= 24, "coins %d to %d, widest gap %.0f px" % [fewest, most, sparse_gap])


# At the faster scroll the player must still see each turn coming and have time
# to make it. How long the cave is visible ahead of the fish, and how long the
# shortest real climb or descent lasts, are measured at the actual cave speed
# and compared with how fast the fish can reverse.
func _check_reaction_time() -> void:
	var visible_sec := (RR.VIEW_W - RR.PLAYER_X) / CoralCourse.CAVE_SPEED
	var shortest := 1.0e9
	for level in 4:
		for n in 80:
			var course: Dictionary = CoralCourse.build(55000 + n * 29 + level, level, 1)
			var samples: Array = course["samples"]
			var lead := float(course["lead"])
			var body := float(course["body"])
			var dir := 0
			var start := 0.0
			var start_y := 0.0
			for i in range(1, samples.size()):
				var point: Vector3 = samples[i]
				var local := point.x - lead
				if local < CoralCourse.STRAIGHT_PX or local > body:
					continue
				var slope := (point.y - (samples[i - 1] as Vector3).y) / CoralCourse.SAMPLE_STEP
				var d := 0
				if slope > 0.06:
					d = 1
				elif slope < -0.06:
					d = -1
				if d != 0 and d != dir:
					# A flat top that coasts through a few pixels is not a turn.
					if dir != 0 and absf(point.y - start_y) >= 40.0:
						shortest = minf(shortest, (local - start) / CoralCourse.CAVE_SPEED)
					dir = d
					start = local
					start_y = point.y
	var stats := CoralCourse.measure()
	var reverse := maxf(float(stats["reverse_sec"]), float(stats["rise_to_fall_sec"]))
	# The screen is as wide as it is, so 287.5 px/s shows 1.50 s of cave. That is
	# over five times what the fish needs to reverse.
	# The shortest runs are shallow, 50 to 60 px over about 170 px, a vertical
	# speed under 100 px/s that the fish reverses into in a quarter second.
	_check("turns_are_visible_well_ahead", visible_sec >= 1.45 and visible_sec >= reverse * 5.0, "%.2f s of cave visible ahead at %.0f px/s" % [visible_sec, CoralCourse.CAVE_SPEED])
	_check("shortest_climb_or_descent_leaves_time_to_react", shortest >= 0.55 and shortest >= reverse * 2.0 and shortest < visible_sec, "shortest real climb or descent %.2f s, fish reverses in %.2f s" % [shortest, reverse])

# Every road is flown with the real swimming physics, on time and with every
# input 100 ms late, at both tick rates. The fish must never touch a wall and
# must keep clear of it by a real margin, not a pixel.
func _check_flight_clearance() -> void:
	var detail := ""
	var ok := true
	var all_clear := true
	for level in 4:
		var on_time := 1.0e9
		var late60 := 1.0e9
		var late120 := 1.0e9
		for n in 60:
			var course: Dictionary = CoralCourse.build(77000 + n * 19 + level, level, 1)
			on_time = minf(on_time, CoralCourse.flight_margin(course, 1.0 / 60.0, 0))
			late60 = minf(late60, CoralCourse.flight_margin(course, 1.0 / 60.0, 6))
			late120 = minf(late120, CoralCourse.flight_margin(course, 1.0 / 120.0, 12))
		detail += "L%d %.0f/%.0f/%.0f  " % [level, on_time, late60, late120]
		if on_time < 15.0 or late60 < 10.0 or late120 < 10.0:
			ok = false
		if minf(on_time, minf(late60, late120)) < 0.0:
			all_clear = false
	_check("flown_roads_never_touch_a_wall", all_clear, "worst clearance on time / 100ms late at 60Hz / at 120Hz: " + detail)
	_check("flown_roads_keep_real_clearance", ok, "needs 15 px on time and 10 px 100 ms late")

func _check_synthetic_runs() -> void:
	var cases := {
		"three_up": _shaped(-0.25, 560.0, 70.0),
		"three_down": _shaped(0.25, 400.0, 70.0),
		"gentle_up": _shaped(-0.09, 520.0, 70.0),
		"gentle_down": _shaped(0.09, 440.0, 70.0),
		"flat": _shaped(0.0, 500.0, 70.0),
	}
	for label in cases:
		var course: Dictionary = cases[label]
		var parent := Node2D.new()
		_art.build(parent, course)
		var ok := true
		var run := 0
		var longest := 0
		var direction := -1.0 if label.contains("up") else 1.0
		for side in ["top", "bottom"]:
			var plan: Array = _art.last_plan[side]
			var upper: bool = side == "top"
			ok = ok and _plan_is_continuous(plan, course, upper)
			run = 0
			var road_start := float(course["mouth"]) + float(course["lead"])
			var road_end := road_start + float(course["body"])
			for fit in plan:
				# Only the road counts here. The funnels slope on their own.
				if float(fit["x_left"]) < road_start or float(fit["x_right"]) > road_end:
					run = 0
					continue
				var rise := _art._edge(course, float(fit["x_right"]), upper) - _art._edge(course, float(fit["x_left"]), upper)
				if direction != 0.0 and rise * direction > 12.0:
					run += 1
					longest = maxi(longest, run)
				else:
					run = 0
		if label.begins_with("three"):
			ok = ok and longest >= 3
		_check("plan_%s" % label, ok, "longest_slope_run=%d" % longest)
		parent.free()


# The plan starts at the mouth, reaches the end, and every joint overlaps by
# the same arc along the edge (RAMP + TAIL), flat road or steep funnel alike.
func _plan_is_continuous(plan: Array, course: Dictionary, upper: bool) -> bool:
	if plan.is_empty():
		return false
	var start := float(course["mouth"])
	var end := start + float(course["length"])
	if absf(float(plan[0]["x_left"]) - start) > 0.001:
		return false
	if float(plan[plan.size() - 1]["x_right"]) < end:
		return false
	for i in range(1, plan.size()):
		var a := Vector2(float(plan[i - 1]["x_right"]), _art._edge(course, float(plan[i - 1]["x_right"]), upper))
		var b := Vector2(float(plan[i]["x_left"]), _art._edge(course, float(plan[i]["x_left"]), upper))
		if absf(a.distance_to(b) - (CoralReefArt.RAMP + CoralReefArt.TAIL)) > 0.01:
			return false
		if float(plan[i]["x_right"]) <= float(plan[i]["x_left"]) + 4.0:
			return false
	return true


# Real courses at every level: pieces cover the whole cave, joints overlap by
# a fixed amount, rotation and misfit stay small, and every visible rock face
# lies on the collision edge.
func _check_survey_plans() -> void:
	var gaps := 0
	var worst_miss := 0.0
	var worst_tilt := 0.0
	var worst_tall_tilt := 0.0
	var worst_lift := 0.0
	var worst_off := 0.0
	var worst_thick := 0.0
	var plans := 0
	var repeats := 0
	var max_run := 0
	var max_pieces := 0
	var drawn := 0
	var road_tilt := 0.0
	var road_miss := 0.0
	for level in 4:
		for n in SEEDS:
			var course: Dictionary = CoralCourse.build(9000 + n * 7 + level, level, 1)
			var parent := Node2D.new()
			_art.build(parent, course)
			for side in ["top", "bottom"]:
				var upper: bool = side == "top"
				var plan: Array = _art.last_plan[side]
				plans += 1
				max_pieces = maxi(max_pieces, plan.size())
				if not _plan_is_continuous(plan, course, upper):
					gaps += 1
				var run := 1
				var road_start := float(course["mouth"]) + float(course["lead"])
				var road_end := road_start + float(course["body"])
				for i in plan.size():
					var fit: Dictionary = plan[i]
					# Pieces far above or below the screen are planned for the
					# joints but never drawn, so fit quality is judged on what is.
					if _art._is_off_screen(course, upper, fit):
						run = 1
						continue
					drawn += 1
					var tilt := absf(rad_to_deg(float(fit["theta"])))
					var seen := _on_screen(course, upper, fit, maxf(RR.screen_bottom(), RR.VIEW_H))
					# The tallest phone the cave is built for. Pieces below it are
					# only drawn as slack in the culling and are never seen.
					var seen_tall := _on_screen(course, upper, fit, CoralReefArt.DRAW_BOTTOM)
					if float(fit["x_left"]) >= road_start and float(fit["x_right"]) <= road_end:
						road_tilt = maxf(road_tilt, tilt)
						road_miss = maxf(road_miss, float(fit["worst"]))
					if seen_tall:
						worst_miss = maxf(worst_miss, float(fit["worst"]))
						worst_tall_tilt = maxf(worst_tall_tilt, tilt)
					if seen:
						worst_tilt = maxf(worst_tilt, tilt)
					var piece: Dictionary = fit["piece"]
					var u := float(piece["left"])
					while u <= float(piece["right"]):
						var point: Vector3 = _art.face_world(course, upper, fit, u)
						if seen_tall:
							worst_lift = maxf(worst_lift, absf(point.z))
						worst_off = maxf(worst_off, absf(point.y - _art._edge(course, point.x, upper)))
						u += 9.0
					if i > 0:
						var prev: Dictionary = plan[i - 1]["piece"]
						worst_thick = maxf(worst_thick, absf(float(prev["thick_right"]) - float(piece["thick_left"])) * CoralReefArt.ART_SCALE)
						if str(prev["id"]) == str(piece["id"]) and seen:
							run += 1
							max_run = maxi(max_run, run)
						else:
							run = 1
						if str(prev["id"]) == str(piece["id"]):
							repeats += 1
			parent.free()
	_check("survey_plans_cover_every_cave", gaps == 0, "plans=%d gaps=%d" % [plans, gaps])
	_check("survey_plans_always_advance", max_pieces <= 150, "most pieces on one side %d" % max_pieces)
	_check("survey_face_on_collision_edge", worst_off < 0.01, "worst_off=%.4f" % worst_off)
	_check("survey_road_rotation_bounded", road_tilt < 55.0, "road_tilt=%.1f deg" % road_tilt)
	_check("survey_road_misfit_bounded", road_miss < 22.0, "road_misfit=%.1f px" % road_miss)
	# Version 10 roads can end anywhere from top to bottom, and when one ends low
	# the upper lip of the exit funnel leaves through the top corner nearly
	# straight up. That is a sliver of a near-vertical lip, not a misfit.
	_check("survey_funnel_rotation_bounded", worst_tilt < 88.0 and worst_tall_tilt < 90.0, "drawn=%d visible worst_tilt=%.1f deg, on a 1400px screen %.1f deg" % [drawn, worst_tilt, worst_tall_tilt])
	_check("survey_funnel_misfit_bounded", worst_miss < 40.0, "worst_misfit=%.1f px" % worst_miss)
	# Measured on the 1400px screens, where the funnel lips dominate. 40 px of
	# column lift across a piece over 100 px wide is a gentle bend.
	_check("survey_lift_bounded", worst_lift < 44.0, "worst_lift=%.1f px" % worst_lift)
	_check("survey_joint_thickness_bounded", worst_thick < 14.0, "worst_thickness_step=%.1f px" % worst_thick)
	_check("survey_repeat_runs_bounded", max_run <= 12, "longest_same_piece_run=%d repeats=%d" % [max_run, repeats])


# True when at least 50px of the piece's run along the edge lies inside the
# screen rows, which run from 0 down to the given bottom. A piece whose last
# few pixels clip a screen corner is not a visible piece, and on a near
# vertical lip it would only judge the corner.
func _on_screen(course: Dictionary, upper: bool, fit: Dictionary, bottom: float) -> bool:
	var a := float(_art._edge(course, float(fit["x_left"]), upper))
	var b := float(_art._edge(course, float(fit["x_right"]), upper))
	var inside := minf(maxf(a, b), bottom) - maxf(minf(a, b), 0.0)
	return inside >= 50.0


# The rock mass is opaque from its first column to its last and reaches fixed
# rows far past any screen, so a tall phone cannot show the end of it.
func _check_fill_covers_every_screen() -> void:
	var opaque := true
	var reaches := true
	var checked := 0
	for level in [0, 3]:
		var course: Dictionary = CoralCourse.build(333 + level, level, 1)
		var parent := Node2D.new()
		_art.build(parent, course)
		for child in parent.get_children():
			if not (child is MeshInstance2D) or not str(child.name).begins_with("ReefFill"):
				continue
			checked += 1
			var arrays: Array = (child as MeshInstance2D).mesh.surface_get_arrays(0)
			var verts: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var top := str(child.name).ends_with("Top")
			var far := 1.0e9 if top else -1.0e9
			for v in verts:
				far = minf(far, v.y) if top else maxf(far, v.y)
			if top and far > CoralReefArt.FILL_TOP + 0.01:
				reaches = false
			if not top and far < CoralReefArt.FILL_BOTTOM - 0.01:
				reaches = false
			for c in colors:
				if c.a < 0.999:
					opaque = false
		parent.free()
	_check("fill_is_opaque_to_both_ends", opaque and checked == 4, "meshes %d" % checked)
	_check("fill_reaches_past_any_screen", reaches and CoralReefArt.DRAW_BOTTOM >= 1400.0 and CoralReefArt.FILL_BOTTOM > CoralReefArt.DRAW_BOTTOM + CoralReefArt.OFF_SCREEN)

func _check_build_cost() -> void:
	var course: Dictionary = CoralCourse.build(777, 3, 1)
	var parent := Node2D.new()
	_art.build(parent, course)
	var start := Time.get_ticks_usec()
	for _i in 5:
		_art.build(parent, course)
	var ms := float(Time.get_ticks_usec() - start) / 5000.0
	var count := 0
	for child in parent.get_children():
		if child is MeshInstance2D and child.visible:
			count += 1
	_check("build_is_one_time_and_cheap", ms < 250.0, "%.1f ms per course, %d meshes" % [ms, count])
	parent.free()


# The 5750 px tunnel takes about 90 ms to build, so it is built a few
# milliseconds per frame while the event waits for its corridor. That must make
# exactly the cave that one call to build makes, keep it hidden until shown, and
# never leave a piece of an earlier cave showing.
func _check_sliced_build() -> void:
	for level in [0, 3]:
		var course: Dictionary = CoralCourse.build(777 + level, level, 1)
		var whole := Node2D.new()
		_art.build(whole, course)
		var sliced := Node2D.new()
		var art := CoralReefArt.new()
		art.reveal = false
		art.begin_build(sliced, course)
		var steps := 0
		var worst_us := 0
		var hidden_while_building := true
		while art.building() and steps < 100000:
			var started := Time.get_ticks_usec()
			art.build_step(3000)
			worst_us = maxi(worst_us, Time.get_ticks_usec() - started)
			steps += 1
			for child in sliced.get_children():
				if child is MeshInstance2D and child.visible:
					hidden_while_building = false
		var same := whole.get_child_count() == sliced.get_child_count() and str(_art.last_plan["top"].size()) == str(art.last_plan["top"].size()) and str(_art.last_plan["bottom"].size()) == str(art.last_plan["bottom"].size())
		if same:
			for i in whole.get_child_count():
				var a := whole.get_child(i) as MeshInstance2D
				var b := sliced.get_child(i) as MeshInstance2D
				if a.name != b.name or (a.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector2Array) != (b.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector2Array):
					same = false
					break
		_check("sliced_build_makes_the_same_cave", same, "level %d, %d pieces in %d steps" % [level, whole.get_child_count(), steps])
		_check("sliced_build_stays_hidden_and_in_small_steps", hidden_while_building and steps > 8 and worst_us < 30000, "worst step %.1f ms" % (float(worst_us) / 1000.0))
		art.set_shown(sliced, true)
		var shown := 0
		for child in sliced.get_children():
			if child is MeshInstance2D and child.visible:
				shown += 1
		_check("sliced_build_shows_when_asked", shown == sliced.get_child_count() and shown > 100, "shown %d" % shown)
		# Building an empty cave over it must not leave the old pieces visible.
		art.reveal = true
		art.begin_build(sliced, {})
		art.set_shown(sliced, true)
		var stale := 0
		for child in sliced.get_children():
			if child is MeshInstance2D and child.visible:
				stale += 1
		_check("pieces_of_an_earlier_cave_stay_hidden", stale == 0, "stale %d" % stale)
		whole.free()
		sliced.free()


func _check_missing_art() -> void:
	var empty := CoralReefArt.new()
	empty._preload_done = true
	var parent := Node2D.new()
	empty.build(parent, CoralCourse.build(5, 1, 1))
	_check("missing_art_builds_nothing", not empty.has_art() and parent.get_child_count() == 0)
	parent.free()


func _plateau(x: float, start: float, ramp: float, length: float) -> float:
	return smoothstep(start, start + ramp, x) * (1.0 - smoothstep(start + length, start + length + ramp, x))


func _shaped(slope: float, base: float, half: float) -> Dictionary:
	var samples: Array[Vector3] = []
	var y := base
	var x := 0.0
	var length := 1300.0
	while x <= length:
		samples.append(Vector3(x, y, half))
		y += slope * _plateau(x, 150.0, 120.0, 650.0) * CoralCourse.SAMPLE_STEP
		x += CoralCourse.SAMPLE_STEP
	var course := {
		"samples": samples,
		"length": length,
		"difficulty": 1,
		"half": half,
		"coins": PackedVector2Array(),
	}
	CoralCourse._frame(course, RR.PLAY_TOP + 94.0, RR.PLAY_BOTTOM - 94.0)
	return course
