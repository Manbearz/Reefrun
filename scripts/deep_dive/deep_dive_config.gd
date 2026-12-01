class_name DeepDiveConfig
extends RefCounted

# Shared schedule for ranked Daily and Unlimited. A harpoon stage is one
# existing 3-shot volley, not a five-pipe sequence. Practice runs that leave
# the event system off still count pipes with RR.HARPOON_EVERY.
const HARPOON_FIRST_PIPE := 15
const HARPOON_PIPE_STRIDE := 30
const DIVE_FIRST_PIPE := 30
const DIVE_PIPE_STRIDE := 30

const DURATION := 20.0
const TRANSITION_IN := 2.0
const COUNTDOWN_STEP := 0.75
const TRANSITION_OUT := 1.45
const RESUME_SECS := 0.5
const HARPOON_CLEANUP := 0.35

const FISH_Y := 300.0
const SIDE_MARGIN := 46.0
# Five lanes. Lane 3 is the center. One tap moves exactly one lane.
const LANE_COUNT := 5
const CENTER_LANE := 3
const LANE_GAP := 100.0
const LANE_SLIDE := 0.12
# Half-width of a one-lane opening. Wider than the fish, so a lane is safe
# without shrinking the fish sprite.
const LANE_CLEAR := 42.0

const MIN_GAP := 80.0
const MIN_REACTION_TRAVEL := 780.0
# One falling speed for every dive. Obstacles and the surrounding water
# scroll upward at this rate while the fish stays on screen.
const DEEP_DIVE_SPEED := 786.0
# Matches the speed so the time between openings stays the same on every dive.
const DEEP_DIVE_SPACING := 733.0


static func harpoon_pipe(index: int) -> int:
	return HARPOON_FIRST_PIPE + HARPOON_PIPE_STRIDE * index


static func dive_pipe(index: int) -> int:
	return DIVE_FIRST_PIPE + DIVE_PIPE_STRIDE * index


static func intro_total() -> float:
	return TRANSITION_IN + COUNTDOWN_STEP * 3.0


static func lane_center(lane: int) -> float:
	var clamped := clampi(lane, 1, LANE_COUNT)
	return RR.VIEW_W * 0.5 + float(clamped - CENTER_LANE) * LANE_GAP


# The open lane is this full column. Fish, sprites, and collision all use
# lane_center(); this is the same edge, not a second measurement.
static func lane_window(lane: int) -> Vector2:
	var center := lane_center(lane)
	return Vector2(center - LANE_GAP * 0.5, LANE_GAP)


static func one_lane_gap() -> float:
	return LANE_CLEAR * 2.0


# How many lane changes fit in the seconds between obstacles, leaving a
# short beat so the fish is not required to leave before the last opening.
static func lanes_reachable(seconds: float) -> int:
	var usable := maxf(seconds - 0.30, LANE_SLIDE)
	return maxi(1, int(floor(usable / LANE_SLIDE)))


# Editor-only lane overlay. A release export never draws it. The dive test
# panel flips show_bodies, and collision_debug() still requires the editor.
const DEBUG_LANES := false
static var show_bodies := false
static var freeze_on_death := false
# A blocked lane counts when the solid body covers this much of it. A sliver
# from padding or a shape that only touches the boundary does not.
const LANE_BODY := 0.35


static func editor_tools() -> bool:
	return OS.has_feature("editor") and not OS.has_feature("template")


static func collision_debug() -> bool:
	if not show_bodies and not DEBUG_LANES:
		return false
	return editor_tools()


# Vertical radius of the fish capsule. The dive holds that capsule sideways,
# so this is how far the body reaches above and below FISH_Y. The capsule is
# a circle, so the same radius is the horizontal reach through an opening.
static func fish_half_y() -> float:
	return RR.FISH_HIT * 1.12


static func fish_diameter() -> float:
	return fish_half_y() * 2.0


# Opening width as a multiple of the fish collision diameter. These are the
# starting sizes; the course still has to be reachable at the current slide
# speed, and the controls are not part of the difficulty.
static func opening_multiplier(dive_number: int) -> float:
	var n := maxi(1, dive_number)
	if n >= 16:
		return 1.6
	if n >= 13:
		return 1.8
	if n >= 10:
		return 2.0
	if n >= 7:
		return 2.3
	if n >= 4:
		return 2.6
	return 3.0


static func opening_width(dive_number: int) -> float:
	return fish_diameter() * opening_multiplier(dive_number)


# One opening centered on a lane. The width stays on the dive's target.
# A lane near the screen edge is shifted inward so the gap keeps a 20px
# margin, without narrowing it.
static func passage_gap(lane: int, dive_number: int) -> Vector2:
	var gap_w := opening_width(dive_number)
	var center := lane_center(lane)
	var gap_x := center - gap_w * 0.5
	var min_x := 20.0
	var max_x := RR.VIEW_W - 20.0 - gap_w
	if max_x < min_x:
		max_x = min_x
	gap_x = clampf(gap_x, min_x, max_x)
	return Vector2(gap_x, gap_w)


static func passage_fits(lane: int, gap_x: float, gap_w: float) -> bool:
	return passage_fits_center(lane_center(lane), gap_x, gap_w)


static func passage_fits_center(center: float, gap_x: float, gap_w: float) -> bool:
	var need := fish_half_y()
	return center - need >= gap_x - 0.01 and center + need <= gap_x + gap_w + 0.01


# How fast a dive tap slides the fish. One lane width per LANE_SLIDE second.
static func dive_slide_speed() -> float:
	return LANE_GAP / LANE_SLIDE


# Lane the fish sprite is in. DiveMotion.lane is the swipe destination and
# updates on the tap; this follows the drawn x and changes at the midpoint
# between lane centers. At the exact midpoint the higher lane wins.
static func lane_at(x: float) -> int:
	var raw := (x - lane_center(1)) / LANE_GAP
	return clampi(int(round(raw)) + 1, 1, LANE_COUNT)


# Lanes a solid interval actually sits in. The lane under the interval's
# center is included. Another lane is included only when the body covers
# LANE_BODY of it. Lanes inside the designed opening are never returned.
static func lanes_under(x0: float, x1: float, safe_lane: int, safe_span: int) -> PackedInt32Array:
	var found := PackedInt32Array()
	var left_edge := minf(x0, x1)
	var right_edge := maxf(x0, x1)
	if right_edge - left_edge < 1.0:
		return found
	var safe_first := clampi(safe_lane, 1, LANE_COUNT)
	var safe_last := clampi(safe_first + maxi(safe_span, 1) - 1, 1, LANE_COUNT)
	var need := LANE_GAP * LANE_BODY
	var home := lane_at((left_edge + right_edge) * 0.5)
	for lane in range(1, LANE_COUNT + 1):
		if lane >= safe_first and lane <= safe_last:
			continue
		var center := lane_center(lane)
		var overlap := minf(right_edge, center + LANE_GAP * 0.5) - maxf(left_edge, center - LANE_GAP * 0.5)
		var covered := lane == home or overlap + 0.001 >= need
		if covered and overlap > 1.0:
			found.append(lane)
	return found


static func profile(dive_number: int) -> Dictionary:
	var n := maxi(1, dive_number)
	var kinds := PackedStringArray(["net", "pillar"])
	if n == 2:
		kinds = PackedStringArray(["net", "pillar", "mine"])
	elif n == 3:
		# "jelly" keeps this dive's extra drifting slot and the same random
		# stream. DiveObstacle draws that slot as an approved mine.
		kinds = PackedStringArray(["net", "pillar", "mine", "jelly"])
	elif n >= 4:
		kinds = PackedStringArray(["net", "pillar", "mine", "jelly", "wreck"])
	var lead := RR.screen_bottom() - FISH_Y + 220.0
	return {
		"scroll": DEEP_DIVE_SPEED,
		"min_gap": LANE_GAP,
		"spacing": DEEP_DIVE_SPACING,
		"kinds": kinds,
		"duration": DURATION,
		"first_travel": maxf(MIN_REACTION_TRAVEL, lead),
	}
