class_name CoralCourse
extends RefCounted

# Ship glide used only by Coral Caverns. Gravity is always on. Holding adds
# upward acceleration on top of it and never assigns a cruise speed. Release
# leaves gravity to spend the upward momentum. These values are not RR.GRAVITY
# or RR.TERMINAL, so pipe, harpoon, shark, and dive flight stay unchanged.
# The road is one centerline with both walls following it. The mouth starts
# past the right edge and scrolls in.
# Course version 5 scrolled the road in from off screen with thrust 4400 and
# gravity 2300. Course version 6 lowers both by 15% and rebuilds the curves
# around that softer glide. Course version 7 lowers gravity another 10%, caps
# the fall at 442, and adds a stronger recovery while the fish is still
# falling. Normal climb acceleration stays 1785. Older event recordings are
# not replayed. Course version 10 keeps the speed, the widths and the physics
# and lays the road out as a winding track: every course climbs to a high peak
# near the top of the playfield and falls to a deep valley near the bottom,
# and the pieces between get longer, not steeper, to cover the height.

# Net climb while already rising stays 1785. Gravity is 10% below 1955.
const UP_ACCEL := 3544.5
const GRAVITY := 1759.5
# Used only while holding and the fish is still moving downward. Net recovery
# is 2499, about 40% stronger than the normal climb.
const RECOVERY_ACCEL := 4258.5
# Downward speed where recovery eases into the normal climb. Velocity itself
# is never reset.
const RECOVERY_BLEND := 60.0
const MAX_UP := 460.0
const MAX_DOWN := 442.0
# A hold or release about this late must still fit. The path keeps spare
# acceleration and spare tunnel air so the turn is not frame-perfect.
const INPUT_SLACK_SEC := 0.10
const ROTATION_RISE := -0.62
const ROTATION_FALL := 0.72
const ROTATION_SMOOTH := 12.0
const SAMPLE_STEP := 8.0
# Normal swimming scroll speed, used in open water on both sides of the cave.
const SPEED := 200.0
# Course version 12 swims 25% faster inside the cave than version 10 did (230
# px/s), which is 287.5 px/s against 200 in open water. The tunnel itself lasts
# 20 seconds at that speed, 5750 px, and the approach and the exit are not
# counted in it. Speed eases up from the start of the run, through the
# entrance funnel, and stays at cave speed until the fish has cleared the
# tunnel. Only then does it ease back to open-water speed, as a smoothstep in
# time, so there is no jump in speed or in acceleration and the scroll never
# drops below normal swimming speed. Distance is always travel(time), never a
# running sum, so 60 and 120 Hz agree exactly and a ghost replaying the same
# ticks lands on the same distance.
const CAVE_PREVIOUS := 230.0
const CAVE_BOOST := 1.25
# CAVE_PREVIOUS * CAVE_BOOST, written out so no floating point product can
# leave the 20 second road a sample short.
const CAVE_SPEED := 287.5
# Where the cave first shows, measured from the start of the run. It starts
# past the right edge of the 540px playfield, so it scrolls in.
const MOUTH_PX := 440.0
# Both ends of the cave are a bell shaped funnel. The opening is wider than the
# whole playfield at the outer end, so the rock reads as a cave mouth growing
# out of open water, and narrows to the tunnel along a curve that flattens
# into the road. The same funnel, reversed, is the exit. Collision uses the
# funnel samples like any other wall, so what is drawn is what is hit.
# FUNNEL_PX must be a multiple of SAMPLE_STEP.
# The funnel is centered about 403px down, and FUNNEL_OPEN is how far each lip
# is from that center where the funnel proper starts.
const FUNNEL_PX := 416.0
const FUNNEL_OPEN := 780.0
const FUNNEL_POWER := 2.4
# The entrance keeps widening in a straight line, the tangent of the funnel at
# its outer end, for this far before the funnel proper, the way the exit does
# after it. At 64px the lips are over 1030px from the center, past the bottom
# of a 540x1400 screen, taller than any phone, so no vertical end of the rock
# can show on a tall screen. The funnel proper is untouched, so what is on a
# normal screen is the same shape as before. A straight lip is also easy for
# the artwork to follow, which a steeper and tighter curve is not.
const RUNIN_PX := 64.0
# The exit keeps widening along the same tangent for this far past the funnel.
# The road can end high or low on screen, and the lips must be off screen
# whichever it is, or the end of the cave would show as a vertical edge. With
# the road ending as high as it can, 120px puts the lips past a 1400px screen.
# Version 12 runs out 440px, which only extends the straight lips further out.
# The fish stays at cave speed through that run-out. The ease back to open
# water starts only after the cave end has passed, and nothing about the lips
# is visible once they are off screen.
const RUNOUT_PX := 440.0
# While the funnel is still wider than this the caged fish cannot touch it.
const CAGE_HALF := 372.0
# Distance from the start of the run to where the funnel proper starts, after
# the run-in, and to where the tunnel proper starts, after the funnel.
const LEAD_PX := MOUTH_PX + RUNIN_PX
const APPROACH_PX := LEAD_PX + FUNNEL_PX
# The entrance ramp starts this far into the run. At 0 the speed starts to rise
# as soon as the event begins, with the cave mouth still off screen to the
# right, so the fish speeds up as it approaches the cave and is at full speed
# when the tunnel proper begins. A longer ramp keeps the acceleration gentle.
const RAMP_START_PX := 0.0
# A ramp's average speed is halfway between the two speeds, which is what makes
# it cover its distance exactly. The exit funnel and run-out stay at cave
# speed. The ease back to open water begins once that road has passed.
const EXIT_RAMP_PX := FUNNEL_PX + RUNOUT_PX
const RAMP_IN_SEC := (APPROACH_PX - RAMP_START_PX) / ((SPEED + CAVE_SPEED) * 0.5)
const RAMP_OUT_SEC := EXIT_RAMP_PX / ((SPEED + CAVE_SPEED) * 0.5)
# Seconds to ease from cave speed back to open-water speed after the cave end.
const EXIT_SPEED_BLEND_SEC := 1.0
const RAMP_START_SEC := RAMP_START_PX / SPEED
# Seconds from the start of the run until the tunnel proper begins. The ship
# glide is active the whole time, so the approach and funnel are part of it.
const APPROACH_SEC := RAMP_START_SEC + RAMP_IN_SEC
const STRAIGHT_PX := 220.0
# Most coins a tunnel holds, and the least they are spaced apart in px.
const COIN_MAX := 28
const COIN_GAP := 89.0
const WIDTH_EASE_PX := 180.0
# Course version 8 makes the road 20% wider at every level and adds the
# funnel at each end. The centerline, slopes and curve limits are still made
# from the old road widths, so a seed keeps its shape and only gains room.
const ROAD_WIDEN := 1.2
# Widths the path is designed against. They set how steep and how tight the
# centerline may be, and they never change with ROAD_WIDEN.
const PATH_ENTRANCE := 4.0
const PATH_SCALES: Array[float] = [4.0, 3.75, 3.5, 3.0]
# Full wall-to-wall opening, as a multiple of the fish body height.
# Hats are not part of RR.FISH_BODY.
const ROAD_ENTRANCE := PATH_ENTRANCE * ROAD_WIDEN
const ROAD_EASY := 4.0 * ROAD_WIDEN
const ROAD_MEDIUM := 3.75 * ROAD_WIDEN
const ROAD_HARD := 3.5 * ROAD_WIDEN
const ROAD_EXTREME := 3.0 * ROAD_WIDEN
const ROAD_SCALES: Array[float] = [ROAD_EASY, ROAD_MEDIUM, ROAD_HARD, ROAD_EXTREME]

# Share of the fish's best climb or fall the path may ask for, and of its
# braking acceleration for the tightest peak or valley.
const VERTICAL_SHARE_EASY := 0.40
const VERTICAL_SHARE_HARD := 0.31
const TURN_SHARE_EASY := 0.34
const TURN_SHARE_HARD := 0.28


static func step(y: float, vy: float, held: bool, delta: float) -> Vector2:
	var accel := GRAVITY
	if held:
		accel = hold_accel(vy)
	var next_vy := clampf(vy + accel * delta, -MAX_UP, MAX_DOWN)
	return Vector2(y + next_vy * delta, next_vy)


static func hold_accel(vy: float) -> float:
	var normal := GRAVITY - UP_ACCEL
	if vy <= 0.0:
		return normal
	var recovery := GRAVITY - RECOVERY_ACCEL
	if vy >= RECOVERY_BLEND:
		return recovery
	var t := vy / RECOVERY_BLEND
	var weight := t * t * (3.0 - 2.0 * t)
	return lerpf(normal, recovery, weight)


static func cage(y: float, vy: float) -> Vector2:
	var lo := RR.PLAY_TOP + 36.0
	var hi := RR.PLAY_BOTTOM - 48.0
	if y < lo:
		return Vector2(lo, maxf(vy, 0.0))
	if y > hi:
		return Vector2(hi, minf(vy, 0.0))
	return Vector2(y, vy)


# Control hand-over. Normal swimming (tap to jump) and the cave glide (hold to
# rise) are two ways of flying the same fish, and a weight from 0 to 1 says how
# much of the cave glide is in charge. It is a pure function of the cave clock,
# so every tick length, every device and every ghost sees the same weight at the
# same moment. Nothing about the glide itself changes. At weight 1 this is
# exactly step() and cage(), and at weight 0 it is the normal flight.
# A water ring marks each hand-over. The fish stays at PLAYER_X and the cave
# scrolls, so the ring's center reaches the fish at one fixed distance, and the
# hand-over starts on the tick that distance is reached. Height never matters.
#   Entering: the ring rides just ahead of the cave mouth. Weight stays 0 until
#   its center reaches the fish, then a smoothstep takes it to 1 over
#   BLEND_IN_SEC. That finishes as the mouth arrives, so the funnel is flown
#   on the full glide and the hand-over is done before the tunnel proper.
#   Exiting: the ring sits in open water just past the cave exit, close enough
#   that the fish is not left waiting, and far enough that the ring clears the
#   cave. The field starts the hand-over when the fish crosses or misses it.
const BLEND_IN_SEC := 1.0
# Half the ring's width. The rim is drawn inside this, and the center stays open.
const RING_HALF_W := 72.0

static var _blend_in_start := -1.0
static var _blend_out_start := -1.0
static var _blend_out_end := -1.0


# Course distance of the entrance ring's center. The hand-over takes
# BLEND_IN_SEC, and the funnel is flown on the full glide, so the center
# reaches the fish that long before the mouth. The ring still scrolls in from
# the right with the cave, just ahead of the entrance, and the hand-over is
# finished before the tunnel proper.
static func entrance_ring_x() -> float:
	return travel(mouth_sec() - BLEND_IN_SEC)


# Far end of the cave, after the exit funnel and its run-out.
static func cave_end_x() -> float:
	var body := ceilf(CAVE_SPEED * EventRotation.CORAL_DURATION / SAMPLE_STEP) * SAMPLE_STEP
	return MOUTH_PX + RUNIN_PX + FUNNEL_PX + body + FUNNEL_PX + RUNOUT_PX


const EXIT_BLEND_SEC := 0.25
# Exit ring art, used only to leave the ring just past the final cave wall.
const EXIT_RING_ART_W := 338.0
const EXIT_RING_ART_H := 1844.0
const EXIT_RING_SCALE := 0.4


# Half the drawn exit ring, plus one fish body of open water past the wall.
static func exit_ring_gap() -> float:
	var art_half := EXIT_RING_ART_W * (RR.screen_bottom() / EXIT_RING_ART_H) * 0.5 * EXIT_RING_SCALE
	return art_half + RR.FISH_BODY


# Course distance of the exit ring's center. It sits just beyond the final
# cave wall, with only enough clearance for the fish to leave the cave. The
# hand-over back to tapping starts when the fish crosses that ring, or when
# the ring has passed and the fish missed it.
static func exit_ring_x() -> float:
	return cave_end_x() + exit_ring_gap()


static func blend_in_start() -> float:
	if _blend_in_start < 0.0:
		_blend_in_start = time_at(entrance_ring_x())
	return _blend_in_start


static func blend_in_end() -> float:
	return blend_in_start() + BLEND_IN_SEC


static func blend_out_start() -> float:
	if _blend_out_start < 0.0:
		_blend_out_start = time_at(exit_ring_x())
	return _blend_out_start


static func blend_out_end() -> float:
	if _blend_out_end < 0.0:
		# Latest safe restore: the ring has fully passed, then the short blend.
		_blend_out_end = time_at(exit_ring_x() + RING_HALF_W) + EXIT_BLEND_SEC
	return _blend_out_end


# How much of the cave glide is in control at a time since the run began.
static func control_weight(t: float) -> float:
	var in_start := blend_in_start()
	if t <= in_start:
		return 0.0
	var in_end := blend_in_end()
	if t < in_end:
		return smoothstep(in_start, in_end, t)
	# The exit blend is started by the field when the ring is crossed or missed.
	# Until then the glide stays in charge, including the swim up to the ring.
	return 1.0


# One fixed step of the hand-over. Gravity, the climb and the speed limits are
# each blended from the normal flight to the cave glide, so the velocity the
# fish arrives with is carried through and nothing is ever reset. The thrust is
# scaled by the weight, so a held screen is felt at once and grows into the full
# glide, and nothing is added on top of the normal flight at weight 0.
static func blend_step(y: float, vy: float, held: bool, delta: float, weight: float) -> Vector2:
	if weight >= 1.0:
		return step(y, vy, held, delta)
	var accel := lerpf(RR.GRAVITY, GRAVITY, weight)
	if held:
		accel += weight * (hold_accel(vy) - GRAVITY)
	var lowest := lerpf(-RR.FLAP, -MAX_UP, weight)
	var highest := lerpf(RR.TERMINAL, MAX_DOWN, weight)
	var next_vy := clampf(vy + accel * delta, lowest, highest)
	return Vector2(y + next_vy * delta, next_vy)


# A tap during the hand-over. The normal flap sets the climb to FLAP, and here
# it only closes the share of the way to it that the cave glide has not taken
# yet, so a tap and a held screen together never add up to more than one full
# push. It never slows a fish that is already climbing faster.
static func tap_velocity(vy: float, weight: float) -> float:
	if weight <= 0.0:
		return -RR.FLAP
	return minf(vy, lerpf(vy, -RR.FLAP, 1.0 - clampf(weight, 0.0, 1.0)))


# The cage while the controls are handed over on the way in. The limits start
# where the normal flight ends and close to the cave's, so a fish that is near
# an edge is eased in instead of snapped. At weight 1 it is cage().
static func cage_blend(y: float, vy: float, weight: float) -> Vector2:
	if weight >= 1.0:
		return cage(y, vy)
	var lo := lerpf(RR.PLAY_TOP, RR.PLAY_TOP + 36.0, weight)
	var hi := lerpf(RR.screen_bottom(), RR.PLAY_BOTTOM - 48.0, weight)
	if y < lo:
		return Vector2(lo, maxf(vy, 0.0))
	if y > hi:
		return Vector2(hi, minf(vy, 0.0))
	return Vector2(y, vy)


# On the way out the fish is already past the cage. Until normal flight is back
# it still keeps to the screen the normal flight would keep it to, so it never
# leaves through the top or the bottom while the glide is in charge and then
# dies the moment the normal rules take over. A fish that is already outside is
# eased back at EXIT_GUARD_SPEED rather than moved at once.
const EXIT_GUARD_SPEED := 120.0

static func exit_guard(y: float, vy: float, delta: float) -> Vector2:
	if y < RR.PLAY_TOP:
		return Vector2(minf(y + EXIT_GUARD_SPEED * delta, RR.PLAY_TOP), maxf(vy, 0.0))
	var bottom := RR.screen_bottom()
	if y > bottom:
		return Vector2(maxf(y - EXIT_GUARD_SPEED * delta, bottom), minf(vy, 0.0))
	return Vector2(y, vy)


static func tilt_target(vy: float) -> float:
	if vy <= 0.0:
		return lerpf(0.0, ROTATION_RISE, clampf(-vy / MAX_UP, 0.0, 1.0))
	return lerpf(0.0, ROTATION_FALL, clampf(vy / MAX_DOWN, 0.0, 1.0))


static func smooth_tilt(current: float, vy: float, delta: float) -> float:
	var follow := 1.0 - exp(-ROTATION_SMOOTH * maxf(delta, 0.0))
	return lerp_angle(current, tilt_target(vy), follow)


static func collision_height() -> float:
	return RR.FISH_BODY


# Distance at which the tunnel proper starts, once the entrance funnel has
# passed. The ACTIVE phase and its 20 seconds begin here.
static func approach() -> float:
	return APPROACH_PX


# Seconds the tunnel proper lasts. The 20 seconds are at cave speed.
static func active_sec() -> float:
	return EventRotation.CORAL_DURATION


# Time since the start of the run when the exit ramp begins.
static func ramp_out_start() -> float:
	return APPROACH_SEC + active_sec()


# Time when the cave end reaches the fish. Cave speed is held until then.
static func exit_speed_blend_start() -> float:
	var cleared := cave_end_x() - travel(APPROACH_SEC)
	return APPROACH_SEC + cleared / CAVE_SPEED


# Scroll speed at a time since the start of the run, in px per second.
static func speed_at(t: float) -> float:
	var boost := CAVE_SPEED - SPEED
	if t <= RAMP_START_SEC:
		return SPEED
	if t < APPROACH_SEC:
		return SPEED + boost * smoothstep(0.0, 1.0, (t - RAMP_START_SEC) / RAMP_IN_SEC)
	var clear_at := exit_speed_blend_start()
	if t <= clear_at:
		return CAVE_SPEED
	if t < clear_at + EXIT_SPEED_BLEND_SEC:
		return CAVE_SPEED - boost * smoothstep(0.0, 1.0, (t - clear_at) / EXIT_SPEED_BLEND_SEC)
	return SPEED


# Seconds since the start of the run at which a distance is reached. travel()
# only ever grows, so this halves the interval until it closes in.
static func time_at(distance: float) -> float:
	var lo := 0.0
	var hi := 60.0
	for _i in 48:
		var mid := (lo + hi) * 0.5
		if travel(mid) < distance:
			lo = mid
		else:
			hi = mid
	return hi


# Seconds until the cave first shows.
static func mouth_sec() -> float:
	return time_at(MOUTH_PX)


# Distance scrolled by a time since the start of the run. This is the exact
# integral of speed_at, so it needs no stepping and has no drift.
static func travel(t: float) -> float:
	if t <= 0.0:
		return 0.0
	var boost := CAVE_SPEED - SPEED
	var d := SPEED * minf(t, RAMP_START_SEC)
	if t > RAMP_START_SEC:
		var span := minf(t - RAMP_START_SEC, RAMP_IN_SEC)
		var u := span / RAMP_IN_SEC
		d += SPEED * span + boost * RAMP_IN_SEC * (u * u * u - 0.5 * u * u * u * u)
	# The approach distance does not depend on the exit blend, so the blend
	# start can ask for it without coming back through here.
	if t <= APPROACH_SEC:
		return d
	var clear_at := exit_speed_blend_start()
	var blend_end := clear_at + EXIT_SPEED_BLEND_SEC
	if t > APPROACH_SEC:
		d += CAVE_SPEED * (minf(t, clear_at) - APPROACH_SEC)
	if t > clear_at:
		var span := minf(t - clear_at, EXIT_SPEED_BLEND_SEC)
		var u := span / EXIT_SPEED_BLEND_SEC
		d += CAVE_SPEED * span - boost * EXIT_SPEED_BLEND_SEC * (u * u * u - 0.5 * u * u * u * u)
	if t > blend_end:
		d += SPEED * (t - blend_end)
	return d


static func entrance_half() -> float:
	return collision_height() * ROAD_ENTRANCE * 0.5


# Half opening of a funnel. u is 0 at the outer end and 1 where it meets the
# road. The power makes it steep out in open water and flat at the road. A
# negative u keeps widening past the outer end along the tangent there, a
# straight line with no kink where it joins.
static func funnel_half(u: float, road_half: float) -> float:
	var reach := FUNNEL_OPEN - road_half
	if u < 0.0:
		return FUNNEL_OPEN - reach * FUNNEL_POWER * u
	return road_half + reach * pow(maxf(1.0 - u, 0.0), FUNNEL_POWER)


# What the centerline is designed against. Never widened.
static func path_half(level: int) -> float:
	return collision_height() * float(PATH_SCALES[clampi(level, 0, PATH_SCALES.size() - 1)]) * 0.5


static func path_entrance_half() -> float:
	return collision_height() * PATH_ENTRANCE * 0.5


# Seconds the glide stays on after the tunnel proper ends, so the exit funnel
# is flown with the same controls as the tunnel.
static func exit_secs() -> float:
	return RAMP_OUT_SEC


static func tunnel_width(level: int) -> float:
	return collision_height() * float(ROAD_SCALES[clampi(level, 0, ROAD_SCALES.size() - 1)])


static func tunnel_half(level: int) -> float:
	return tunnel_width(level) * 0.5


static func net_up() -> float:
	return UP_ACCEL - GRAVITY


static func net_recovery() -> float:
	return RECOVERY_ACCEL - GRAVITY


static func measure(delta: float = 1.0 / 60.0) -> Dictionary:
	var step_dt := maxf(delta, 0.0001)
	var reverse_t := 0.0
	var drop := 0.0
	var y := 0.0
	var vy := MAX_DOWN
	var guard := 0
	while vy > 0.0 and guard < 600:
		guard += 1
		var moved := step(y, vy, true, step_dt)
		y = moved.x
		vy = moved.y
		reverse_t += step_dt
		drop = maxf(drop, y)
	var turn_t := 0.0
	y = 0.0
	vy = -MAX_UP
	guard = 0
	while vy < 0.0 and guard < 600:
		guard += 1
		var moved := step(y, vy, false, step_dt)
		y = moved.x
		vy = moved.y
		turn_t += step_dt
	return {
		"reverse_sec": reverse_t,
		"drop_px": drop,
		"rise_to_fall_sec": turn_t,
		"max_up": MAX_UP,
		"max_down": MAX_DOWN,
	}


static func tuning_text() -> String:
	var stats := measure()
	return "accel %.1f  grav %.1f  net %.0f\nrecover %.1f  net %.0f\nmax up %.0f  max down %.0f  speed %.0f\nreverse %.2fs  drop %.1fpx\nrise to fall %.2fs\nmouth %.1f  road %.1f / %.2f / %.1f / %.1f x fish" % [
		UP_ACCEL,
		GRAVITY,
		net_up(),
		RECOVERY_ACCEL,
		net_recovery(),
		MAX_UP,
		MAX_DOWN,
		CAVE_SPEED,
		float(stats["reverse_sec"]),
		float(stats["drop_px"]),
		float(stats["rise_to_fall_sec"]),
		ROAD_ENTRANCE,
		ROAD_EASY,
		ROAD_MEDIUM,
		ROAD_HARD,
		ROAD_EXTREME,
	]


static func build(seed: int, difficulty: int, event_index: int = 1) -> Dictionary:
	var job := start_build(seed, difficulty, event_index)
	while not step_build(job, 1 << 30):
		pass
	return job["course"]


# Same cave as build(), produced a few milliseconds at a time so the first
# pending frame does not fly every candidate course at once.
static func start_build(seed: int, difficulty: int, event_index: int = 1) -> Dictionary:
	var level := clampi(difficulty, 0, 3)
	var length := ceilf(CAVE_SPEED * EventRotation.CORAL_DURATION / SAMPLE_STEP) * SAMPLE_STEP
	return {
		"seed": seed,
		"level": level,
		"index": maxi(event_index, 1),
		"length": length,
		"geo": CourseStreams.mix(seed, EventRotation.LAYOUT_EVENTS, "%s:coral:%d" % [CourseStreams.OBSTACLE, maxi(event_index, 1)]),
		"coins": CourseStreams.mix(seed, EventRotation.LAYOUT_EVENTS, "%s:coral:%d" % [CourseStreams.COIN, maxi(event_index, 1)]),
		"attempt": 0,
		"stage": "trace",
		"course": {},
		"fly": {},
		"done": false,
	}


static func step_build(job: Dictionary, budget_usec: int) -> bool:
	if bool(job.get("done", false)):
		return true
	var started := Time.get_ticks_usec()
	while not bool(job.get("done", false)):
		_build_unit(job)
		if Time.get_ticks_usec() - started >= budget_usec:
			break
	return bool(job.get("done", false))


static func _build_unit(job: Dictionary) -> void:
	var stage := str(job["stage"])
	if stage == "trace":
		var attempt := int(job["attempt"])
		var course := _trace(int(job["geo"]) + attempt * 29, int(job["level"]), float(job["length"]), 1.0 - float(attempt) * 0.1, int(job["coins"]))
		course["tries"] = attempt + 1
		course["flat"] = false
		job["course"] = course
		if not _reversals_fit(course):
			_next_attempt(job)
			return
		_start_fly(job, 1.0 / 60.0, 0, float(course.get("comfort", 8.0)))
		job["stage"] = "fly60"
		return
	if stage.begins_with("fly"):
		if not _fly_steps(job, 48):
			return
		var fly: Dictionary = job["fly"]
		if not bool(fly.get("ok", false)):
			_next_attempt(job)
			return
		var course: Dictionary = job["course"]
		var comfort := float(course.get("comfort", 8.0))
		if stage == "fly60":
			var late := maxi(int(round(INPUT_SLACK_SEC / (1.0 / 60.0))), 1)
			_start_fly(job, 1.0 / 60.0, late, maxf(comfort * 0.45, 4.0))
			job["stage"] = "fly60late"
		elif stage == "fly60late":
			_start_fly(job, 1.0 / 120.0, 0, comfort)
			job["stage"] = "fly120"
		elif stage == "fly120":
			var late120 := maxi(int(round(INPUT_SLACK_SEC / (1.0 / 120.0))), 1)
			_start_fly(job, 1.0 / 120.0, late120, maxf(comfort * 0.45, 4.0))
			job["stage"] = "fly120late"
		else:
			job["done"] = true
		return
	var fallback := _flat(float(job["length"]), int(job["level"]), int(job["coins"]))
	fallback["tries"] = 9
	fallback["flat"] = true
	job["course"] = fallback
	job["done"] = true


static func _next_attempt(job: Dictionary) -> void:
	job["attempt"] = int(job["attempt"]) + 1
	if int(job["attempt"]) >= 8:
		job["stage"] = "flat"
	else:
		job["stage"] = "trace"


static func _start_fly(job: Dictionary, delta: float, delay: int, air: float) -> void:
	var course: Dictionary = job["course"]
	var mouth := float(course.get("mouth", approach()))
	var holds := PackedByteArray()
	holds.resize(maxi(delay, 1))
	job["fly"] = {
		"delta": delta,
		"delay": delay,
		"radius": RR.FISH_HIT + air,
		"y": float((course.get("samples", []) as Array)[0].y),
		"vy": 0.0,
		"clock": mouth_sec(),
		"distance": travel(mouth_sec()),
		"end": mouth + float(course.get("length", 0.0)),
		"holds": holds,
		"cursor": 0,
		"filled": 0,
		"guard": 0,
		"ok": false,
	}


static func _fly_steps(job: Dictionary, count: int) -> bool:
	var course: Dictionary = job["course"]
	var fly: Dictionary = job["fly"]
	var samples: Array = course.get("samples", [])
	if samples.size() < 2:
		fly["ok"] = false
		return true
	for _i in count:
		var distance := float(fly["distance"])
		if distance >= float(fly["end"]) - SAMPLE_STEP or int(fly["guard"]) >= 20000:
			fly["ok"] = int(fly["guard"]) < 20000 and int(fly["guard"]) > 0
			return true
		fly["guard"] = int(fly["guard"]) + 1
		var decided: bool = _should_hold(course, distance, float(fly["y"]), float(fly["vy"]))
		var held := decided
		var delay := int(fly["delay"])
		if delay > 0:
			var holds: PackedByteArray = fly["holds"]
			var cursor := int(fly["cursor"])
			held = int(fly["filled"]) >= delay and holds[cursor] == 1
			holds[cursor] = 1 if decided else 0
			fly["holds"] = holds
			fly["cursor"] = (cursor + 1) % delay
			fly["filled"] = int(fly["filled"]) + 1
		var moved := step(float(fly["y"]), float(fly["vy"]), held, float(fly["delta"]))
		fly["y"] = moved.x
		fly["vy"] = moved.y
		fly["clock"] = float(fly["clock"]) + float(fly["delta"])
		fly["distance"] = travel(float(fly["clock"]))
		if hits(course, float(fly["distance"]), float(fly["y"]), float(fly["radius"])):
			fly["ok"] = false
			return true
	return false


static func navigable(course: Dictionary, delta: float) -> bool:
	if not _reversals_fit(course):
		return false
	var late := maxi(int(round(INPUT_SLACK_SEC / maxf(delta, 0.0001))), 1)
	var comfort := float(course.get("comfort", 8.0))
	# The on-time line keeps a wide cushion. The same line pressed about
	# 100ms late still has to clear the walls with air left over.
	return _fly(course, delta, 0, comfort) and _fly(course, delta, late, maxf(comfort * 0.45, 4.0))


static func _fly(course: Dictionary, delta: float, delay: int, air: float) -> bool:
	var samples: Array = course.get("samples", [])
	if samples.size() < 2:
		return false
	var radius := RR.FISH_HIT + air
	var mouth := float(course.get("mouth", approach()))
	var y := float(samples[0].y)
	var vy := 0.0
	# The bot starts at the mouth, so its clock starts when the run reaches it.
	var clock := mouth_sec()
	var distance := travel(clock)
	var end := mouth + float(course.get("length", 0.0))
	var holds := PackedByteArray()
	holds.resize(maxi(delay, 1))
	var cursor := 0
	var filled := 0
	var guard := 0
	while distance < end - SAMPLE_STEP and guard < 20000:
		guard += 1
		var decided: bool = _should_hold(course, distance, y, vy)
		var held := decided
		if delay > 0:
			held = filled >= delay and holds[cursor] == 1
			holds[cursor] = 1 if decided else 0
			cursor = (cursor + 1) % delay
			filled += 1
		var moved := step(y, vy, held, delta)
		y = moved.x
		vy = moved.y
		clock += delta
		distance = travel(clock)
		if hits(course, distance, y, radius):
			return false
	return guard < 20000 and guard > 0


# Flies the course with the same bot and the real physics and returns the
# smallest gap, in px, between the fish's hit circle and either wall. A late
# input of delay ticks is allowed. Negative means the bot touched a wall.
static func flight_margin(course: Dictionary, delta: float, delay: int = 0) -> float:
	var samples: Array = course.get("samples", [])
	if samples.size() < 2:
		return -1.0e9
	var mouth := float(course.get("mouth", approach()))
	var end := mouth + float(course.get("length", 0.0))
	var y := float(samples[0].y)
	var vy := 0.0
	var clock := mouth_sec()
	var distance := travel(clock)
	var holds := PackedByteArray()
	holds.resize(maxi(delay, 1))
	var cursor := 0
	var filled := 0
	var worst := 1.0e9
	var guard := 0
	while distance < end - SAMPLE_STEP and guard < 20000:
		guard += 1
		var decided: bool = _should_hold(course, distance, y, vy)
		var held := decided
		if delay > 0:
			held = filled >= delay and holds[cursor] == 1
			holds[cursor] = 1 if decided else 0
			cursor = (cursor + 1) % delay
			filled += 1
		var moved := step(y, vy, held, delta)
		y = moved.x
		vy = moved.y
		clock += delta
		distance = travel(clock)
		var local := distance - mouth
		if local >= 0.0 and local <= float(course.get("length", 0.0)):
			var sample := sample_at(course, distance)
			worst = minf(worst, sample.y - absf(y - sample.x) - RR.FISH_HIT)
	return worst


static func sample_at(course: Dictionary, distance: float) -> Vector2:
	var samples: Array = course.get("samples", [])
	if samples.is_empty():
		return Vector2(RR.VIEW_H * 0.42, entrance_half())
	var local := distance - float(course.get("mouth", approach()))
	var scaled := clampf(local / SAMPLE_STEP, 0.0, float(samples.size() - 1))
	var index := int(floor(scaled))
	var next := mini(index + 1, samples.size() - 1)
	var t := scaled - float(index)
	var a: Vector3 = samples[index]
	var b: Vector3 = samples[next]
	return Vector2(lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))


static func hits(course: Dictionary, distance: float, y: float, radius: float) -> bool:
	var mouth := float(course.get("mouth", approach()))
	var local := distance - mouth
	if local < 0.0 or local > float(course.get("length", 0.0)):
		return false
	var sample := sample_at(course, distance)
	return absf(y - sample.x) + radius > sample.y


static func _should_hold(course: Dictionary, distance: float, y: float, vy: float) -> bool:
	# Aim at the centerline a short way ahead. Hold only while the current
	# speed is still falling through that aim, so a small miss is a tap and a
	# climb keeps the hold. The deadzone keeps the correction from fluttering.
	var level := clampi(int(course.get("difficulty", 1)), 0, 3)
	var look := lerpf(0.40, 0.30, float(level) / 3.0)
	var target := sample_at(course, distance + CAVE_SPEED * look).x
	var desired := clampf((target - y) / look, -MAX_UP, MAX_DOWN)
	var dead := lerpf(48.0, 30.0, float(level) / 3.0)
	return vy > desired + dead


static func _profile(level: int) -> Dictionary:
	var ranked := clampi(level, 0, 3)
	var t := float(ranked) / 3.0
	# Slope, curve and reversal limits come from the designed road width, not
	# the widened one, so a wider road does not make the path any steeper.
	var free := maxf(path_half(ranked) - RR.FISH_HIT, 8.0)
	# Extra drop from a late release: v*slack + 1/2*g*slack^2. Keep that
	# inside about half of the air around the fish, and cap the cruise speed
	# so climbs stay gradual.
	var slack_drop := 0.5 * GRAVITY * INPUT_SLACK_SEC * INPUT_SLACK_SEC
	var speed_budget := maxf(free * 0.50 - slack_drop, 12.0) / INPUT_SLACK_SEC
	# Vertical speed the path may ask of the fish. Version 9 asks a larger
	# share of what the fish can do, because the same climb now passes under
	# a faster scroll, and the late-input budget above still caps it.
	var peak_vy := minf(speed_budget, minf(MAX_UP, MAX_DOWN) * lerpf(VERTICAL_SHARE_EASY, VERTICAL_SHARE_HARD, t))
	var max_slope := peak_vy / CAVE_SPEED
	var brake := maxf(minf(net_up(), GRAVITY), 1.0)
	# Tightest turn the path may ask for, as a share of the braking
	# acceleration the fish has. Per px it is accel / speed squared.
	var turn_accel := brake * lerpf(TURN_SHARE_EASY, TURN_SHARE_HARD, t)
	return {
		"half": tunnel_half(ranked),
		"max_slope": max_slope,
		"max_curve": turn_accel / (CAVE_SPEED * CAVE_SPEED),
		"reversal": CAVE_SPEED * (2.0 * peak_vy) / brake * 1.6,
		"comfort": lerpf(14.0, 8.0, t),
	}


static func _reversals_fit(course: Dictionary) -> bool:
	var samples: Array = course.get("samples", [])
	if samples.size() < 3:
		return false
	var min_run := float(course.get("reversal", 48.0))
	var sign := 0
	var last := 0.0
	var prev: Vector3 = samples[0]
	for i in range(1, samples.size()):
		var point: Vector3 = samples[i]
		var slope := (point.y - prev.y) / maxf(point.x - prev.x, 0.001)
		var dir := 0
		if slope > 0.08:
			dir = 1
		elif slope < -0.08:
			dir = -1
		if dir != 0 and sign != 0 and dir != sign and point.x - last < min_run:
			return false
		if dir != 0 and dir != sign:
			sign = dir
			last = point.x
		prev = point
	return true


# The road is a run of turning points, each one a peak or a valley, joined by
# climbs and descents. Course version 10 makes the road wind: every course
# visits a high peak near the top of the playfield and a deep valley near the
# bottom, so it uses 75 to 85% of the height available to the centerline, and
# it adds a few more peaks and valleys of its own height at random.
#
# Between two turning points the climb or descent is one to three pieces in a
# row. The pieces are each steep, moderate or gradual and are separated by a
# shelf where the road almost levels out, which makes S curves and the
# three-in-a-row climbs and descents. How steep a piece may be is capped by what
# the fish can fly, so the pieces simply get longer, never steeper, to cover
# more height. The curve through the knots is a Hermite spline whose tangent is
# zero at every peak and valley, so there is no overshoot and no kink.
#
# What a course is allowed to ask never changes: the slope, the curve and the
# reversal limits come from _profile, and the follower in _trace enforces them.
const BAND_MIN := 0.80
const BAND_MAX := 0.90
# The centerline must use this share of the height available to it, after the
# follower has rounded every peak and valley.
const RANGE_MIN := 0.75
const RANGE_MAX := 0.88
# Peaks and valleys a course may have, extremes included.
const TURNS_MIN := 4
const TURNS_MAX := 9
const TURN_WEIGHT: Array[float] = [0.08, 0.16, 0.24, 0.24, 0.18, 0.10]
# Share of the budget the steepest possible plan may take. The rest is room
# for the pieces to be longer than the minimum.
const PLAN_FILL := 0.92
# The steepest average slope of a piece, as a share of the slope cap.
const STEEP_SHARE := 0.72
# Shortest a piece may be and the most any peak or valley may stay flat.
const PIECE_MIN_PX := 160.0
const DWELL_MAX_PX := 300.0
# Piece steepness as a share of the steepest the plan allows.
const CLASS_STEEP := "steep"
const CLASS_MODERATE := "moderate"
const CLASS_GRADUAL := "gradual"
const CLASSES: Array[String] = [CLASS_STEEP, CLASS_MODERATE, CLASS_GRADUAL]


# Height available to the centerline, top to bottom, in screen y. The road
# can be taller than the fish by its own width, so this keeps its lips inside
# the playfield at the highest and lowest points.
static func available_range() -> Vector2:
	var margin := path_entrance_half() + 14.0
	return Vector2(RR.PLAY_TOP + margin, RR.PLAY_BOTTOM - margin)


static func _pick_turns(rng: RandomNumberGenerator) -> int:
	var roll := rng.randf()
	var sum := 0.0
	for i in TURN_WEIGHT.size():
		sum += float(TURN_WEIGHT[i])
		if roll <= sum:
			return TURNS_MIN + i
	return TURNS_MAX


# Heights of the turning points as a fraction of the band, 0 at the top. x is
# the height, y is -1 for a peak and 1 for a valley. Peaks and valleys
# alternate, and one peak is a high one and one valley is a deep one.
static func _turn_points(rng: RandomNumberGenerator, f0: float, count: int) -> Array[Vector2]:
	var first_peak := rng.randf() < 0.5
	# There must be room to climb or fall to the first turn.
	if first_peak and f0 < 0.30:
		first_peak = false
	elif not first_peak and f0 > 0.70:
		first_peak = true
	var peaks: Array[int] = []
	var valleys: Array[int] = []
	for i in count:
		if (i % 2 == 0) == first_peak:
			peaks.append(i)
		else:
			valleys.append(i)
	var top: int = peaks[rng.randi() % peaks.size()]
	var bottom: int = valleys[rng.randi() % valleys.size()]
	var f: Array[float] = []
	for i in count:
		if i == top:
			f.append(rng.randf_range(0.0, 0.04))
		elif i == bottom:
			f.append(rng.randf_range(0.96, 1.0))
		elif peaks.has(i):
			f.append(rng.randf_range(0.06, 0.55))
		else:
			f.append(rng.randf_range(0.45, 0.94))
	# A peak sits at least this far above its neighbours and a valley this far
	# below, so no turn is a small wiggle.
	var gap := 0.26
	for _pass in 3:
		for i in count:
			if i == top or i == bottom:
				continue
			var before := f0 if i == 0 else f[i - 1]
			var after := f[i + 1] if i + 1 < count else (f[i] + gap if peaks.has(i) else f[i] - gap)
			if peaks.has(i):
				f[i] = clampf(f[i], 0.0, maxf(minf(before, after) - gap, 0.0))
			else:
				f[i] = clampf(f[i], minf(maxf(before, after) + gap, 1.0), 1.0)
	var turns: Array[Vector2] = []
	for i in count:
		turns.append(Vector2(f[i], -1.0 if peaks.has(i) else 1.0))
	return turns


static func _turn_cost(f0: float, turns: Array[Vector2]) -> float:
	var cost := 0.0
	var at := f0
	for turn in turns:
		cost += absf(turn.x - at)
		at = turn.x
	return cost


static func _harmonic(d0: float, d1: float) -> float:
	if d0 * d1 <= 0.0:
		return 0.0
	return 2.0 * d0 * d1 / (d0 + d1)


# Returns {xs, ys, ms, plan, band}. Heights are screen y, so a smaller y is
# higher. x_end is the end of the road, where the plan must be finished.
static func _terrain(rng: RandomNumberGenerator, max_slope: float, y0: float, lo: float, hi: float, x_end: float) -> Dictionary:
	var avail := hi - lo
	# A leg averages this slope at most. A Hermite leg peaks higher than its
	# average, and the follower clips what is over the cap, which only makes
	# the road lag a little behind the plan.
	var steep := max_slope * STEEP_SHARE
	var budget := x_end - STRAIGHT_PX
	var band_h := avail * rng.randf_range(BAND_MIN, BAND_MAX)
	var count := _pick_turns(rng)
	var band_lo := lo + rng.randf_range(0.0, avail - band_h)
	var f0 := clampf((y0 - band_lo) / band_h, 0.0, 1.0)
	var turns := _turn_points(rng, f0, count)
	# Fewer turns until the steepest version of the plan fits the road. The
	# plan always keeps its high peak and deep valley.
	while count > TURNS_MIN and _turn_cost(f0, turns) * band_h / steep > budget * PLAN_FILL:
		count -= 1
		turns = _turn_points(rng, f0, count)
	var cost := _turn_cost(f0, turns) * band_h / steep
	if cost > budget * PLAN_FILL:
		band_h *= budget * PLAN_FILL / cost
		band_lo = clampf(y0 - f0 * band_h, lo, hi - band_h)
		f0 = clampf((y0 - band_lo) / band_h, 0.0, 1.0)
	var y_start := band_lo + f0 * band_h
	var xs := PackedFloat64Array([STRAIGHT_PX])
	var ys := PackedFloat64Array([y_start])
	# Tangent at each knot. Negative means it comes from the shelf rule below.
	var shelf := PackedFloat64Array([0.0])
	var plan: Array[String] = []
	# Pieces first, as {rise, k, turn}. k is the share of the steepest slope.
	var pieces: Array[Dictionary] = []
	var at := f0
	for turn in turns:
		var rise := (turn.x - at) * band_h
		var span_f := absf(turn.x - at)
		var m := 1
		if span_f >= 0.55:
			var roll := rng.randf()
			m = 1 if roll < 0.22 else (2 if roll < 0.60 else 3)
		elif span_f >= 0.30:
			m = 2 if rng.randf() < 0.45 else 1
		var weights: Array[float] = []
		var total := 0.0
		for j in m:
			var w := rng.randf_range(0.6, 1.4)
			weights.append(w)
			total += w
		var longest := ""
		var longest_len := 0.0
		for j in m:
			var klass := rng.randf()
			var name := CLASS_STEEP
			var k := rng.randf_range(0.80, 0.95)
			if klass >= 0.36 and klass < 0.72:
				name = CLASS_MODERATE
				k = rng.randf_range(0.50, 0.75)
			elif klass >= 0.72:
				name = CLASS_GRADUAL
				k = rng.randf_range(0.28, 0.48)
			var piece_rise := rise * weights[j] / total
			var length := absf(piece_rise) / (steep * k)
			if length > longest_len:
				longest_len = length
				longest = name
			pieces.append({
				"rise": piece_rise,
				"k": k,
				"last": j == m - 1,
				"shelf": rng.randf_range(0.10, 0.60),
			})
		var word := "climb" if rise < 0.0 else "descent"
		plan.append("%s %s%s" % [word, longest, (" x%d" % m) if m > 1 else ""])
		at = turn.x
	var lengths: Array[float] = []
	var run_total := 0.0
	for piece in pieces:
		var length := maxf(absf(float(piece["rise"])) / (steep * float(piece["k"])), PIECE_MIN_PX)
		lengths.append(length)
		run_total += length
	var ceiling := budget * 0.97
	if run_total > ceiling:
		# Steeper, never past the cap. The plan was sized so this fits.
		var tighten := run_total / ceiling
		run_total = 0.0
		for i in pieces.size():
			var k := minf(float(pieces[i]["k"]) * tighten, 0.97)
			pieces[i]["k"] = k
			lengths[i] = maxf(absf(float(pieces[i]["rise"])) / (steep * k), PIECE_MIN_PX)
			run_total += lengths[i]
	elif run_total < ceiling:
		# Gentler by a random share of the slack, so some roads are lazy and
		# some are packed. What is left becomes flat ground at the turns.
		var ease := lerpf(1.0, run_total / ceiling, rng.randf_range(0.35, 1.0))
		run_total = 0.0
		for i in pieces.size():
			var k := maxf(float(pieces[i]["k"]) * ease, 0.24)
			pieces[i]["k"] = k
			lengths[i] = maxf(absf(float(pieces[i]["rise"])) / (steep * k), PIECE_MIN_PX)
			run_total += lengths[i]
	var spare := maxf(ceiling - run_total, 0.0)
	var turn_count := turns.size()
	var dwell_weights: Array[float] = []
	var dwell_sum := 0.0
	for i in turn_count:
		var w := rng.randf()
		dwell_weights.append(w)
		dwell_sum += w
	var x := STRAIGHT_PX
	var y := y_start
	var turn_index := 0
	for i in pieces.size():
		var piece: Dictionary = pieces[i]
		x += float(lengths[i])
		y += float(piece["rise"])
		xs.append(x)
		ys.append(y)
		if bool(piece["last"]):
			shelf.append(0.0)
			var dwell := minf(spare * dwell_weights[turn_index] / maxf(dwell_sum, 0.0001), DWELL_MAX_PX)
			turn_index += 1
			if dwell > 24.0:
				x += dwell
				xs.append(x)
				ys.append(y)
				shelf.append(0.0)
		else:
			shelf.append(float(piece["shelf"]))
	# Hold the last height to the end of the road and past it.
	xs.append(maxf(x + 40.0, x_end + 2.0 * STRAIGHT_PX))
	ys.append(y)
	shelf.append(0.0)
	var count_knots := xs.size()
	var ms := PackedFloat64Array()
	ms.resize(count_knots)
	for k in range(1, count_knots - 1):
		if shelf[k] <= 0.0:
			ms[k] = 0.0
			continue
		var d0 := (ys[k] - ys[k - 1]) / (xs[k] - xs[k - 1])
		var d1 := (ys[k + 1] - ys[k]) / (xs[k + 1] - xs[k])
		ms[k] = _harmonic(d0, d1) * shelf[k]
	return {"xs": xs, "ys": ys, "ms": ms, "plan": plan, "band": Vector2(band_lo, band_lo + band_h)}


# Describes a built road for the diagnostics. The road is cut into runs where
# the direction holds, ignoring a shelf that only levels out for a moment.
# Returns {range, share, total, turns, climb, drop}. climb and drop are the
# biggest single run each, as {x0, x1, y0, y1} in road-local px, or {} if there
# is none. share is the height covered over the height available.
static func analyze(course: Dictionary) -> Dictionary:
	var samples: Array = course.get("samples", [])
	var lead := float(course.get("lead", 0.0))
	var body := float(course.get("body", course.get("length", 0.0)))
	var bounds := available_range()
	var runs: Array[Dictionary] = []
	var dir := 0
	var run_from := Vector2.ZERO
	var last := Vector2.ZERO
	var total := 0.0
	var lo := 1.0e9
	var hi := -1.0e9
	var have_last := false
	for point in samples:
		var local := (point as Vector3).x - lead
		if local < STRAIGHT_PX or local > body:
			continue
		var here := Vector2(local, (point as Vector3).y)
		lo = minf(lo, here.y)
		hi = maxf(hi, here.y)
		if not have_last:
			run_from = here
			last = here
			have_last = true
			continue
		total += absf(here.y - last.y)
		var slope := (here.y - last.y) / SAMPLE_STEP
		var d := 0
		if slope > 0.06:
			d = 1
		elif slope < -0.06:
			d = -1
		if d != 0 and d != dir:
			if dir != 0:
				runs.append({"x0": run_from.x, "x1": last.x, "y0": run_from.y, "y1": last.y})
			# The new run starts where the last one stopped climbing.
			run_from = last
			dir = d
		last = here
	if dir != 0:
		runs.append({"x0": run_from.x, "x1": last.x, "y0": run_from.y, "y1": last.y})
	var climb := {}
	var drop := {}
	for run in runs:
		var rise := float(run["y1"]) - float(run["y0"])
		if rise < 0.0 and (climb.is_empty() or -rise > float(climb["y0"]) - float(climb["y1"])):
			climb = run
		elif rise > 0.0 and (drop.is_empty() or rise > float(drop["y1"]) - float(drop["y0"])):
			drop = run
	var covered := maxf(hi - lo, 0.0)
	return {
		"range": covered,
		"share": covered / maxf(bounds.y - bounds.x, 1.0),
		"total": total,
		"turns": maxi(runs.size() - 1, 0),
		"climb": climb,
		"drop": drop,
	}


# A short readout for the lab and the render tool.
static func describe(course: Dictionary) -> String:
	var info := analyze(course)
	var text := "road %.0f px, %.0f%% of the room, %d turns" % [float(info["range"]), float(info["share"]) * 100.0, int(info["turns"])]
	var climb: Dictionary = info["climb"]
	var drop: Dictionary = info["drop"]
	text += "\nclimb %.0f px  drop %.0f px" % [absf(float(climb["y1"]) - float(climb["y0"])) if not climb.is_empty() else 0.0, absf(float(drop["y1"]) - float(drop["y0"])) if not drop.is_empty() else 0.0]
	return text

# Height covered by the road once it has finished easing in, in px.
static func range_of(course: Dictionary) -> float:
	var samples: Array = course.get("samples", [])
	var lead := float(course.get("lead", 0.0))
	var body := float(course.get("body", course.get("length", 0.0)))
	var lo := 1.0e9
	var hi := -1.0e9
	for point in samples:
		var local := (point as Vector3).x - lead
		if local < 0.0 or local > body:
			continue
		lo = minf(lo, (point as Vector3).y)
		hi = maxf(hi, (point as Vector3).y)
	return maxf(hi - lo, 0.0)


static func _terrain_y(terrain: Dictionary, x: float, flat_y: float) -> float:
	var xs: PackedFloat64Array = terrain["xs"]
	if x <= xs[0]:
		return flat_y
	var count := xs.size()
	if x >= xs[count - 1]:
		return terrain["ys"][count - 1]
	var lo := 0
	var hi := count - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if xs[mid] <= x:
			lo = mid
		else:
			hi = mid
	var ys: PackedFloat64Array = terrain["ys"]
	var ms: PackedFloat64Array = terrain["ms"]
	var h := xs[hi] - xs[lo]
	var t := (x - xs[lo]) / h
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * ys[lo] + (t3 - 2.0 * t2 + t) * h * ms[lo] + (-2.0 * t3 + 3.0 * t2) * ys[hi] + (t3 - t2) * h * ms[hi]


static func _trace(seed: int, level: int, length: float, amp_scale: float, coin_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed if seed != 0 else 1
	var profile := _profile(level)
	var mouth_y := RR.VIEW_H * 0.42
	var bounds := available_range()
	var lo := bounds.x
	var hi := bounds.y
	var center := clampf(mouth_y, lo, hi)
	var amp := clampf(amp_scale, 0.35, 1.0)
	var max_slope := float(profile["max_slope"]) * amp
	# A plan is drawn again from the same seeded stream until the road that
	# comes out of the follower, after it has rounded every peak and valley,
	# really covers the share of the height it should. The best of the draws
	# is kept if none does.
	var best := {}
	var best_miss := 1.0e9
	var low := (hi - lo) * RANGE_MIN * amp
	var high := (hi - lo) * RANGE_MAX
	for _try in 10:
		var terrain := _terrain(rng, max_slope, center, lo, hi, length)
		var course := _follow(terrain, profile, amp, level, length, lo, hi, mouth_y, center)
		var covered := range_of(course)
		var miss := maxf(low - covered, 0.0) + maxf(covered - high, 0.0)
		if miss < best_miss:
			best_miss = miss
			best = course
		if miss <= 0.0:
			break
	best["coins"] = _coins(best, coin_seed)
	return best


# Walks the plan with the follower, which is what enforces the slope, the
# curve and the reversal limits, and returns the framed course.
static func _follow(terrain: Dictionary, profile: Dictionary, amp: float, level: int, length: float, lo: float, hi: float, mouth_y: float, start: float) -> Dictionary:
	var half := float(profile["half"])
	var mouth_half := entrance_half()
	var max_slope := float(profile["max_slope"]) * amp
	var max_curve := float(profile["max_curve"]) * amp
	var reversal := float(profile["reversal"])
	var center := start
	var slope := 0.0
	var committed := 0
	var last_flip := -reversal
	var samples: Array[Vector3] = []
	var x := 0.0
	while x <= length + 0.001:
		var desired := clampf(_terrain_y(terrain, x, mouth_y), lo, hi)
		var desired_slope := (desired - center) / SAMPLE_STEP
		var curve_step := max_curve * SAMPLE_STEP
		var next := clampf(desired_slope, slope - curve_step, slope + curve_step)
		next = clampf(next, -max_slope, max_slope)
		# Near the top or the bottom of the playfield the road may only go as
		# fast as it can still stop in the room left, braking at the same
		# curve limit as every other turn. A soft landing like this never
		# asks for a tighter turn than the rest of the road, and it lets the
		# road reach right up to the limit.
		# A little room is kept back so a step never lands on the hard limit.
		var brake := _stop_slope(max_curve * 0.8, center - lo - 1.5)
		var brake_down := _stop_slope(max_curve * 0.8, hi - center - 1.5)
		next = clampf(next, -brake, brake_down)
		if committed != 0 and x - last_flip < reversal:
			next = maxf(next, 0.0) if committed > 0 else minf(next, 0.0)
		if absf(next) > 0.04:
			var dir := 1 if next > 0.0 else -1
			if dir != committed:
				committed = dir
				last_flip = x
		slope = next
		center += slope * SAMPLE_STEP
		center = clampf(center, lo, hi)
		var ease := smoothstep(STRAIGHT_PX, STRAIGHT_PX + WIDTH_EASE_PX, x)
		var opening := lerpf(mouth_half, half, ease)
		samples.append(Vector3(x, center, opening))
		x += SAMPLE_STEP
	var course := {
		"samples": samples,
		"length": length,
		"difficulty": level,
		"half": half,
		"comfort": float(profile["comfort"]),
		"reversal": reversal,
		"plan": terrain["plan"],
		"coins": PackedVector2Array(),
	}
	_frame(course, lo, hi)
	return course


# Fastest slope from which the road can still level off inside room px at the
# curve limit, stepping SAMPLE_STEP at a time. Stopping from slope s takes
# s*s / (2 curve) + s * SAMPLE_STEP / 2 px, because every step moves at the
# slope it ends with, so that is solved for s. The plain s*s / (2 curve) leaves
# the last half step out and can run a step into the limit.
static func _stop_slope(curve: float, room: float) -> float:
	var half := SAMPLE_STEP * 0.5
	return curve * (sqrt(half * half + 2.0 * maxf(room, 0.0) / curve) - half)


# Wraps a finished road with its two funnels. The road samples keep their
# shape and move later by FUNNEL_PX. After this call:
#   mouth  world x where the cave first shows, local 0
#   lead   local x where the road starts, after the run-in and entrance funnel
#   body   length of the road itself, the 20 second tunnel
#   length the whole cave, funnel to funnel
#   cage   local x until which the fish is kept inside the playfield
static func _frame(course: Dictionary, lo: float, hi: float) -> void:
	var road: Array = course["samples"]
	var body := float(course["length"])
	var first: Vector3 = road[0]
	var last: Vector3 = road[road.size() - 1]
	var before: Vector3 = road[maxi(road.size() - 2, 0)]
	var samples: Array[Vector3] = []
	var cage := 0.0
	var x := 0.0
	var lead := RUNIN_PX + FUNNEL_PX
	while x < lead - 0.01:
		# Negative u in the run-in, where the funnel continues as a tangent.
		var opening := funnel_half((x - RUNIN_PX) / FUNNEL_PX, first.z)
		samples.append(Vector3(x, first.y, opening))
		if opening > CAGE_HALF:
			cage = x + SAMPLE_STEP
		x += SAMPLE_STEP
	for point in road:
		var shifted := point as Vector3
		samples.append(Vector3(shifted.x + lead, shifted.y, shifted.z))
	# The exit holds the last opening and lets the last slope die out, then
	# opens up the same way the entrance closed in.
	var center := last.y
	var slope := (last.y - before.y) / SAMPLE_STEP if road.size() > 1 else 0.0
	var steps := int(round(FUNNEL_PX / SAMPLE_STEP))
	var run_steps := steps + int(round(RUNOUT_PX / SAMPLE_STEP))
	for k in range(1, run_steps + 1):
		var u := float(k) / float(steps)
		center = clampf(center + slope * (1.0 - smoothstep(0.0, 0.7, u)) * SAMPLE_STEP, lo, hi)
		# u runs past 1 in the run-out, where the funnel continues as a tangent.
		samples.append(Vector3(lead + body + float(k) * SAMPLE_STEP, center, funnel_half(1.0 - u, last.z)))
	course["samples"] = samples
	course["body"] = body
	course["lead"] = lead
	course["length"] = lead + body + FUNNEL_PX + RUNOUT_PX
	course["mouth"] = approach() - lead
	course["cage"] = cage


# The coins sit on the road, past the funnel, so the entrance stays clear.
static func _coins(course: Dictionary, coin_seed: int) -> PackedVector2Array:
	var coins := PackedVector2Array()
	var picker := RandomNumberGenerator.new()
	picker.seed = coin_seed if coin_seed != 0 else 1
	var mouth := float(course.get("mouth", approach())) + float(course.get("lead", 0.0))
	var length := float(course.get("body", course.get("length", 0.0)))
	var distance := mouth + STRAIGHT_PX
	# The tunnel pays at most COIN_MAX coins, however long it is, so a longer
	# tunnel spaces them further apart and keeps the same payout. A short road
	# keeps the old spacing.
	var room := maxf(length - STRAIGHT_PX - 80.0, 1.0)
	var spacing := maxf(COIN_GAP, room / float(COIN_MAX))
	while distance < mouth + length - 80.0 and coins.size() < COIN_MAX:
		var center := sample_at(course, distance).x
		coins.append(Vector2(distance, center))
		distance += spacing * (0.88 + picker.randf() * 0.24)
	return coins


static func _flat(length: float, level: int, coin_seed: int) -> Dictionary:
	var half := tunnel_half(level)
	var mouth_half := entrance_half()
	var band_half := path_entrance_half()
	var lo := RR.PLAY_TOP + band_half + 14.0
	var hi := RR.PLAY_BOTTOM - band_half - 14.0
	var center := clampf(RR.VIEW_H * 0.42, lo, hi)
	var samples: Array[Vector3] = []
	var x := 0.0
	while x <= length:
		var ease := smoothstep(STRAIGHT_PX, STRAIGHT_PX + WIDTH_EASE_PX, x)
		samples.append(Vector3(x, center, lerpf(mouth_half, half, ease)))
		x += SAMPLE_STEP
	var profile := _profile(level)
	var course := {
		"samples": samples,
		"length": length,
		"difficulty": level,
		"half": half,
		"comfort": float(profile["comfort"]),
		"reversal": float(profile["reversal"]),
		"coins": PackedVector2Array(),
	}
	_frame(course, lo, hi)
	course["coins"] = _coins(course, coin_seed)
	return course
