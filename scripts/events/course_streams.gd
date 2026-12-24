class_name CourseStreams
extends RefCounted

# Four independent streams from the course seed and layout version.
# Scheduling never consumes the obstacle stream. Coins never consume the
# geometry stream. Cosmetic rolls are not read by course generation.
# None of these streams use the global RNG, the frame clock, or player input.

const SCHEDULE := "schedule"
const OBSTACLE := "obstacle"
const COIN := "coin"
const COSMETIC := "cosmetic"


static func mix(course_seed: int, layout_version: int, stream: String) -> int:
	var text := "%d|%d|%s" % [course_seed, layout_version, stream]
	var hash := 2166136261
	for i in text.length():
		hash = int((hash ^ text.unicode_at(i)) * 16777619) & 0xffffffff
	if hash == 0:
		hash = 1
	return hash


static func rng(course_seed: int, layout_version: int, stream: String) -> RandomNumberGenerator:
	var generated := RandomNumberGenerator.new()
	generated.seed = mix(course_seed, layout_version, stream)
	return generated


static func cosmetic_roll(course_seed: int, layout_version: int, draws: int = 4) -> int:
	var generated := rng(course_seed, layout_version, COSMETIC)
	var total := 0
	for _i in maxi(draws, 1):
		total = (total + generated.randi()) & 0x7fffffff
	return total


static func describe(course_seed: int, layout_version: int, ghost_count: int) -> String:
	var kinds := EventRotation.order(course_seed, 4, layout_version)
	var joined := ""
	for i in kinds.size():
		if i > 0:
			joined += " > "
		joined += kinds[i]
	var state := "live" if layout_version < EventRotation.LAYOUT_EVENTS else "not live"
	return "seed %d\nlayout %d (%s)\n%s\ncompatible ghosts %d" % [course_seed, layout_version, state, joined, ghost_count]


static func fingerprint(course_seed: int, layout_version: int) -> String:
	var parts: PackedStringArray = PackedStringArray()
	parts.append("L%d" % layout_version)
	for kind in EventRotation.order(course_seed, 8, layout_version):
		parts.append(kind)
	var placement := CourseBuilder.PLACEMENT_WIDE if layout_version >= GhostRun.LAYOUT_WIDE else CourseBuilder.PLACEMENT_LEGACY
	var built: Dictionary = CourseBuilder.generate(course_seed, RR.PIPE_COUNT, 0, placement)
	var specs: Array = built.get("layout", [])
	for i in mini(12, specs.size()):
		var spec: Dictionary = specs[i]
		parts.append("%d:%d" % [int(spec.get("x", 0.0)), int(spec.get("gap_y", 0.0))])
	var lanes: PackedInt32Array = built.get("harpoon_lanes", PackedInt32Array())
	for i in mini(9, lanes.size()):
		parts.append("h%d" % int(lanes[i]))
	if layout_version >= EventRotation.LAYOUT_EVENTS:
		var shark: Dictionary = SharkPattern.make(course_seed, 1, 1)
		for attack in shark.get("attacks", []):
			parts.append("s%d-%d@%d" % [int(attack.get("lane", 0)), int(attack.get("lane_b", 0)), int(float(attack.get("launch", 0.0)) * 100.0)])
		var coral: Dictionary = CoralCourse.build(course_seed, 1, 1)
		var samples: Array = coral.get("samples", [])
		var acc := 0
		var step := 0
		while step < samples.size():
			var point: Vector3 = samples[step]
			acc = int((acc * 33 + int(point.y * 10.0) + int(point.z)) & 0x7fffffff)
			step += 10
		parts.append("c%d" % acc)
		var coins: PackedVector2Array = coral.get("coins", PackedVector2Array())
		parts.append("coins%d" % coins.size())
		if coins.size() > 0:
			parts.append("coin0:%d,%d" % [int(coins[0].x), int(coins[0].y)])
		parts.append("dur%d" % int(EventRotation.CORAL_DURATION * 100.0))
	return "|".join(parts)
