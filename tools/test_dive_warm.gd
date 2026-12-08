extends SceneTree

# Headless timings for the dive column-profile cache. These numbers are not
# device traces. The renderer is the headless dummy.


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var headless := DisplayServer.get_name() == "headless"
	print("[dive-warm] measurement=%s" % ("headless" if headless else "windowed"))
	var mem_before := OS.get_static_memory_usage()
	var cold := _generate_msec(16, 3)
	var cold_cache := DiveCourse.profile_cache_count()
	var mem_cold := OS.get_static_memory_usage()
	_clear_profiles()
	var peak := 0
	var total := 0
	var calls := 0
	var started := Time.get_ticks_usec()
	while not DiveCourse.profiles_ready() and calls < 4000:
		var one := Time.get_ticks_usec()
		DiveCourse.warm_one_profile()
		var spent := int(Time.get_ticks_usec() - one)
		if spent > peak:
			peak = spent
		total += spent
		calls += 1
	var spread := (Time.get_ticks_usec() - started) / 1000.0
	var mem_warm := OS.get_static_memory_usage()
	var warmed := _generate_msec(16, 3)
	var later := 0.0
	var later_start := Time.get_ticks_usec()
	for i in 8:
		DiveCourse.generate(1 + (i % 5), 1 + (i % 4))
	later = (Time.get_ticks_usec() - later_start) / 1000.0 / 8.0
	var field: DiveField = load("res://scenes/deep_dive/dive_field.tscn").instantiate()
	root.add_child(field)
	var entry := _start_msec(field, 16, 3)
	field.free()
	var budget_peak := 0
	_clear_profiles()
	var budget_calls := 0
	while not DiveCourse.profiles_ready() and budget_calls < 4000:
		var one := Time.get_ticks_usec()
		DiveCourse.warm_budget_msec(4.0)
		var spent := int(Time.get_ticks_usec() - one)
		if spent > budget_peak:
			budget_peak = spent
		budget_calls += 1
	var entry_again := 0.0
	var field_b: DiveField = load("res://scenes/deep_dive/dive_field.tscn").instantiate()
	root.add_child(field_b)
	entry_again = _start_msec(field_b, 1, 2)
	field_b.free()
	print("[dive-warm] cold_generate=%.1fms cold_cache=%d catalog=%d" % [cold, cold_cache, DiveCourse.profile_cache_count()])
	print("[dive-warm] spread_calls=%d spread_total=%.1fms max_profile=%dus mean_profile=%dus" % [
		calls, spread, peak, int(total / maxi(calls, 1)),
	])
	print("[dive-warm] warm_generate=%.2fms later_generate=%.2fms first_entry=%.2fms second_entry=%.2fms" % [
		warmed, later, entry, entry_again,
	])
	print("[dive-warm] budget_frames=%d max_budget_frame=%dus" % [budget_calls, budget_peak])
	print("[dive-warm] memory_before=%d memory_cold=%d memory_warm=%d extra=%d" % [
		mem_before, mem_cold, mem_warm, mem_warm - mem_before,
	])
	var ok := DiveCourse.profiles_ready()
	ok = _timeline() and ok
	if calls >= 4000:
		push_error("[dive-warm] catalog did not finish")
		ok = false
	if peak > 16000:
		push_error("[dive-warm] one profile took %dus" % peak)
		ok = false
	if budget_peak > 16000:
		push_error("[dive-warm] a budget frame took %dus" % budget_peak)
		ok = false
	if entry_again > 16000:
		push_error("[dive-warm] warmed dive entry took %.1fms" % entry_again)
		ok = false
	print("[dive-warm] %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _timeline() -> bool:
	var earliest := RR.LOBBY_SECS + DeepDiveConfig.DIVE_FIRST_PIPE * RR.PIPE_INTERVAL
	var ok := true
	# Immediate Play starts from a cold catalog. 120 Hz renders two frames per
	# 60 Hz physics step. 20 Hz is the slow-device case. No menu idle is credited.
	ok = _service_path("immediate-60", [1.0 / 60.0], earliest) and ok
	ok = _service_path("immediate-120", [1.0 / 120.0], earliest) and ok
	ok = _service_path("slow-20", [1.0 / 20.0], earliest) and ok
	ok = _resume_path(earliest) and ok
	ok = _incomplete_cache() and ok
	print("[dive-warm] background=pause freezes the dive clock, profile warm keeps running")
	return ok


func _service_path(label: String, renders: Array, earliest: float) -> bool:
	_clear_profiles()
	var elapsed := 0.0
	var frames := 0
	var peak := 0
	var cursor := 0
	var field: DiveField = null
	if label == "immediate-60":
		field = load("res://scenes/deep_dive/dive_field.tscn").instantiate()
		root.add_child(field)
	while elapsed < earliest and not DiveCourse.profiles_ready() and frames < 20000:
		var dt := float(renders[cursor % renders.size()])
		cursor += 1
		var t0 := Time.get_ticks_usec()
		DiveCourse.service_profile_warm(dt)
		var spent := int(Time.get_ticks_usec() - t0)
		if spent > peak:
			peak = spent
		if field != null and not DiveAssets.idle():
			DiveAssets.pump(2)
		elapsed += dt
		frames += 1
	var entry := -1.0
	var fit_entry := -1.0
	var preload_block := -1.0
	var prepare_ms := -1.0
	if DiveCourse.profiles_ready():
		var seed := CourseBuilder.dive_seed(1, 1)
		if field != null:
			var blocked := Time.get_ticks_usec()
			DiveAssets.finish()
			preload_block = (Time.get_ticks_usec() - blocked) / 1000.0
		var prepared_at := Time.get_ticks_usec()
		DiveCourse.prepare_dive(1, seed)
		prepare_ms = (Time.get_ticks_usec() - prepared_at) / 1000.0
		if field != null:
			entry = _start_msec(field, 1, seed)
			field.free()
			field = null
		else:
			entry = prepare_ms
		DiveCourse.test_fail_clears = 2
		fit_entry = _generate_msec(1, seed)
		DiveCourse.test_fail_clears = 0
	if field != null:
		field.free()
	print("[dive-warm] path=%s earliest=%.1fs frames=%d ready=%s peak_slice=%dus prepare=%.2fms entry=%.2fms fit_entry=%.2fms preload_block=%.2fms spare=%.1fs" % [
		label, earliest, frames, str(DiveCourse.profiles_ready()), peak, prepare_ms, entry, fit_entry, preload_block, maxf(earliest - elapsed, 0.0),
	])
	if not DiveCourse.profiles_ready() or peak > 8000 or entry > 16.0 or fit_entry > 16.0 or prepare_ms > 16.0:
		push_error("[dive-warm] %s can still hitch a dive entry" % label)
		return false
	if label == "immediate-60" and preload_block > 16.0:
		push_error("[dive-warm] asset finish still blocks the first dive")
		return false
	return true


# A long resume delta builds one profile. While the run is paused the dive
# clock stays put and warming continues, so the suspension cannot eat the
# spare time before the first dive.
func _resume_path(earliest: float) -> bool:
	_clear_profiles()
	var dive_t := 0.0
	var peak := 0
	while dive_t < 1.0 and not DiveCourse.profiles_ready():
		var t0 := Time.get_ticks_usec()
		DiveCourse.service_profile_warm(1.0 / 60.0)
		peak = maxi(peak, int(Time.get_ticks_usec() - t0))
		dive_t += 1.0 / 60.0
	var before := DiveCourse.profile_cache_count()
	var spike_t := Time.get_ticks_usec()
	DiveCourse.service_profile_warm(30.0)
	var spike := int(Time.get_ticks_usec() - spike_t)
	peak = maxi(peak, spike)
	var grown := DiveCourse.profile_cache_count() - before
	var paused_clock := dive_t
	var pause_frames := 0
	while pause_frames < 180 and not DiveCourse.profiles_ready():
		var t0 := Time.get_ticks_usec()
		DiveCourse.service_profile_warm(1.0 / 60.0)
		peak = maxi(peak, int(Time.get_ticks_usec() - t0))
		pause_frames += 1
	var clock_held := is_equal_approx(dive_t, paused_clock)
	while dive_t < earliest and not DiveCourse.profiles_ready():
		var t0 := Time.get_ticks_usec()
		DiveCourse.service_profile_warm(1.0 / 60.0)
		peak = maxi(peak, int(Time.get_ticks_usec() - t0))
		dive_t += 1.0 / 60.0
	var entry := -1.0
	if DiveCourse.profiles_ready():
		entry = _generate_msec(1, CourseBuilder.dive_seed(1, 1))
	print("[dive-warm] path=resume earliest=%.1fs ready=%s peak_slice=%dus resume_added=%d pause_frames=%d clock_held=%s entry=%.2fms spare=%.1fs" % [
		earliest, str(DiveCourse.profiles_ready()), peak, grown, pause_frames, str(clock_held), entry, maxf(earliest - dive_t, 0.0),
	])
	if grown > 1 or not clock_held or not DiveCourse.profiles_ready() or peak > 8000 or entry > 16.0:
		push_error("[dive-warm] resume can hitch or lose the first dive")
		return false
	return true


func _incomplete_cache() -> bool:
	_clear_profiles()
	for _i in 8:
		DiveCourse.service_profile_warm(1.0 / 60.0)
	var before := DiveCourse.profile_cache_count()
	var accepted := DiveCourse.prepare_dive(1, CourseBuilder.dive_seed(1, 1))
	var after := DiveCourse.profile_cache_count()
	var taken := DiveCourse.take_prepared(1, CourseBuilder.dive_seed(1, 1))
	print("[dive-warm] path=incomplete ready=%s prepare=%s cache_before=%d cache_after=%d taken=%d" % [
		str(DiveCourse.profiles_ready()), str(accepted), before, after, taken.size(),
	])
	if DiveCourse.profiles_ready() or accepted or after != before or not taken.is_empty():
		push_error("[dive-warm] an incomplete catalog still built a course")
		return false
	return true


func _clear_profiles() -> void:
	DiveCourse._art_cache.clear()
	DiveCourse._warm_queue.clear()
	DiveCourse._warm_started = false
	DiveCourse._warm_ready = false
	DiveCourse._warm_wait = 0.0
	DiveCourse._prepared.clear()
	DiveCourse._prepared_key = ""


func _generate_msec(dive: int, seed: int) -> float:
	var t0 := Time.get_ticks_usec()
	DiveCourse.generate(dive, seed)
	return (Time.get_ticks_usec() - t0) / 1000.0


func _start_msec(field: DiveField, dive: int, seed: int) -> float:
	var t0 := Time.get_ticks_usec()
	field.start(dive, seed)
	return (Time.get_ticks_usec() - t0) / 1000.0
