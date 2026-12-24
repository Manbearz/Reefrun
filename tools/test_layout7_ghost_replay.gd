extends SceneTree

# Layout 7 recordings keep hold spans and replay only on course version 26.

func _init() -> void:
	var run := GhostRun.new()
	run.course_seed = 4242
	run.course_version = GhostRun.COURSE_VERSION_WIDE
	run.layout_version = GhostRun.LAYOUT_WIDE
	run.physics_version = RR.PHYSICS_VERSION
	run.version = GhostRun.VERSION_HOLDS
	run.hold_spans = PackedInt32Array([8, 16])
	run.flap_ticks = PackedInt32Array([0, 12, 24])
	run.death_tick = 40
	run.score = 2
	run.source = GhostRun.SOURCE_REAL
	var legacy := GhostRun.new()
	legacy.course_seed = 4242
	legacy.course_version = GhostRun.COURSE_VERSION_EVENTS
	legacy.layout_version = GhostRun.LAYOUT_EVENTS
	legacy.physics_version = RR.PHYSICS_VERSION
	legacy.version = GhostRun.VERSION_HOLDS
	legacy.hold_spans = PackedInt32Array([8, 16])
	var ok := (
		run.is_compatible()
		and run.is_valid()
		and run.hold_at(8)
		and not run.hold_at(16)
		and run.matches_course(4242, GhostRun.COURSE_VERSION_WIDE, GhostRun.LAYOUT_WIDE, RR.PHYSICS_VERSION)
		and not run.matches_course(4242, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and legacy.matches_course(4242, GhostRun.COURSE_VERSION_EVENTS, GhostRun.LAYOUT_EVENTS, RR.PHYSICS_VERSION)
		and not legacy.matches_course(4242, GhostRun.COURSE_VERSION_WIDE, GhostRun.LAYOUT_WIDE, RR.PHYSICS_VERSION)
	)
	var filler = load("res://scripts/ghost_match.gd").new()
	var layout: Array = load("res://scripts/course_builder.gd").generate(4242, RR.PIPE_COUNT, 0, load("res://scripts/course_builder.gd").PLACEMENT_WIDE)["layout"]
	var field: Array = filler.fill_competitors(4242, layout, "local_me")
	var fallbacks := 0
	for item in field:
		if item.source == GhostRun.SOURCE_FALLBACK:
			fallbacks += 1
			if int(item.course_version) != GhostRun.COURSE_VERSION_WIDE or int(item.layout_version) != GhostRun.LAYOUT_WIDE or not item.is_valid():
				ok = false
	ok = ok and field.size() == RR.GHOST_COUNT and fallbacks == RR.GHOST_COUNT
	print("[layout7-ghost] holds=%s field=%d fallback=%d ok=%s" % [run.hold_at(8), field.size(), fallbacks, ok])
	quit(0 if ok else 1)
