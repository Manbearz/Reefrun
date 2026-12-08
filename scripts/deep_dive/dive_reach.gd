class_name DiveReach
extends RefCounted

# Generation safety for a crossing. One tap moves one lane. The first tap
# waits until the player has had REACTION_SEC to read the opening, taps are
# TAP_GAP_SEC apart, and MARGIN_SEC of water remains after the body arrives.
# DiveMotion supplies the slide. The clock starts when the next opening's
# opaque leading edge is IDENTIFY_PX onto the reference phone screen, which
# is later than the first pixel of the sprite.
const REACTION_SEC := 0.30
const TAP_GAP_SEC := 0.15
const MARGIN_SEC := 0.10
const SETTLE_SEC := 0.08
const PHYSICS_DT := 1.0 / 60.0
const IDENTIFY_PX := 48.0
# iPhone 13 content height at the 540-wide viewport (1170x2532).
# Courses use this fixed bottom so a seed does not change with the window.
const SAFETY_BOTTOM := 1168.0

static var _moves_ready := false
static var _move_cache: Array[float] = []


static func hit_radius() -> float:
	return maxf(DeepDiveConfig.fish_half_y() - DiveObstacle.FORGIVE, 8.0)


static func move_seconds(lanes: int, reaction: float = -1.0, tap_gap: float = -1.0) -> float:
	var custom := reaction >= 0.0 or tap_gap >= 0.0
	if not custom:
		if not _moves_ready:
			_move_cache.clear()
			for i in DeepDiveConfig.LANE_COUNT:
				_move_cache.append(_simulate_move(i, REACTION_SEC, TAP_GAP_SEC))
			_moves_ready = true
		return float(_move_cache[clampi(lanes, 0, _move_cache.size() - 1)])
	var react := reaction if reaction >= 0.0 else REACTION_SEC
	var gap := tap_gap if tap_gap >= 0.0 else TAP_GAP_SEC
	return _simulate_move(lanes, react, gap)


# Seconds from the moment the path is clear until the body is centered.
# Settle is not included; callers add it as spare water before contact.
static func body_seconds(lanes: int, reaction: float = -1.0, tap_gap: float = -1.0) -> float:
	return maxf(move_seconds(lanes, reaction, tap_gap) - SETTLE_SEC, 0.0)


static func move_px(lanes: int) -> float:
	return move_seconds(lanes) * DeepDiveConfig.DEEP_DIVE_SPEED


# span.x > span.y means nothing solid lies on the path.
# The returned travel is only as large as this crossing's own geometry.
static func required_travel(prev_travel: float, leave: Vector2, approach: Vector2, lanes: int, has_prev: bool) -> float:
	var radius := hit_radius()
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var approach_top := 0.0
	if approach.x <= approach.y:
		approach_top = approach.x
	if lanes <= 0:
		return 0.0 if not has_prev else prev_travel
	var body := body_seconds(lanes, REACTION_SEC, TAP_GAP_SEC)
	var after_move := (body - REACTION_SEC + MARGIN_SEC) * speed
	if not has_prev:
		return after_move + REACTION_SEC * speed - approach_top + radius
	var leave_bot := -radius
	if leave.x <= leave.y:
		leave_bot = leave.y
	var clear := prev_travel + leave_bot + radius
	# Reaction can finish while the previous trailing edge still blocks the
	# path, once the next opening is already readable. The water after that
	# edge only has to cover the taps, the slide, and the margin.
	var after_clear := clear - approach_top + radius + after_move
	var readable_by := clear - approach_top - DeepDiveConfig.FISH_Y + SAFETY_BOTTOM - IDENTIFY_PX - REACTION_SEC * speed
	if after_clear <= readable_by + 0.5:
		return after_clear
	var screen_px := SAFETY_BOTTOM - DeepDiveConfig.FISH_Y - IDENTIFY_PX - radius
	var need := (body + MARGIN_SEC) * speed
	if screen_px + 0.5 >= need:
		var when_readable := clear - approach_top - DeepDiveConfig.FISH_Y + SAFETY_BOTTOM - IDENTIFY_PX
		return maxf(after_clear, when_readable)
	return after_clear


static func identify_scroll(next_travel: float, approach_top: float) -> float:
	return DeepDiveConfig.FISH_Y + next_travel + approach_top - SAFETY_BOTTOM + IDENTIFY_PX


# Spare seconds after the body arrives, when the reaction starts at the later
# of "the opening is readable" and "the previous trailing edge has cleared".
static func crossing_margin(prev_travel: float, next_travel: float, leave: Vector2, approach: Vector2, lanes: int, has_prev: bool, reaction: float = -1.0, tap_gap: float = -1.0) -> float:
	if lanes <= 0:
		return 999.0
	var radius := hit_radius()
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var approach_top := 0.0
	if approach.x <= approach.y:
		approach_top = approach.x
	var react := reaction if reaction >= 0.0 else REACTION_SEC
	var body := body_seconds(lanes, reaction, tap_gap)
	var hit := next_travel + approach_top - radius
	var clear := 0.0
	if has_prev:
		var leave_bot := -radius
		if leave.x <= leave.y:
			leave_bot = leave.y
		clear = prev_travel + leave_bot + radius
	var identify := identify_scroll(next_travel, approach_top)
	if identify + react * speed <= clear + 0.5:
		return (hit - clear) / speed - maxf(body - react, 0.0)
	return (hit - identify) / speed - body


static func slack_seconds(prev_travel: float, next_travel: float, leave: Vector2, approach: Vector2, lanes: int, has_prev: bool, reaction: float = -1.0, tap_gap: float = -1.0) -> float:
	var radius := hit_radius()
	var speed := DeepDiveConfig.DEEP_DIVE_SPEED
	var approach_top := 0.0
	if approach.x <= approach.y:
		approach_top = approach.x
	var hit := next_travel + approach_top - radius
	var clear := 0.0
	if has_prev:
		var leave_bot := -radius
		if leave.x <= leave.y:
			leave_bot = leave.y
		clear = prev_travel + leave_bot + radius
	if lanes <= 0:
		return 999.0
	return (hit - clear) / speed - body_seconds(lanes, reaction, tap_gap)


static func _simulate_move(lanes: int, reaction: float, tap_gap: float) -> float:
	if lanes <= 0:
		return 0.0
	var motion := DiveMotion.new()
	motion.configure(RR.VIEW_W)
	motion.reset(RR.VIEW_W * 0.5)
	var guard := 0
	while motion.lane != 1 and guard < 8:
		guard += 1
		motion.nudge(-1.0)
		motion.tick(1.0)
	var t := 0.0
	var next_tap := reaction
	var taps := 0
	var target := 1 + lanes
	while t < 6.0:
		if taps < lanes and t + 0.0000001 >= next_tap:
			motion.nudge(1.0)
			taps += 1
			next_tap = t + tap_gap
		motion.tick(PHYSICS_DT)
		t += PHYSICS_DT
		if taps == lanes and absf(motion.x - DeepDiveConfig.lane_center(target)) <= 0.75:
			return t + SETTLE_SEC
	return 6.0
