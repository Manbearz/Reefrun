class_name GhostRun
extends RefCounted

const VERSION_LEGACY := 1
# Flap ticks are the physics tick they are integrated on. Version 1 real runs
# stored the tick before that integration, except the opening flap at 0.
const VERSION := 2
# Layout 6 replays add hold spans. They never play on a course_version 1 reef.
# Course version 2 used the first coral integrator. Course version 3 is the
# ship glide on the wide tunnel. Course version 4 is the narrow road.
# Course version 5 scrolls that road in from off screen. Course version 6
# is the softer coral glide and the paths built for it. Course version 7
# adds the falling recovery and the lower fall cap. Course version 8 widens
# the road by 20% and adds the entrance and exit funnels. Course version 9
# swims 15% faster inside the cave, with eased ramps in the funnels, and lays
# the road out with 30% more height. Course version 10 lays out a winding road
# that uses 75 to 85% of the screen height. Course version 11 swims 25%
# faster than open water inside the cave and lays the road out for that speed.
# Course version 12 swims 287.5 px/s in the cave, 25% above version 10, and the
# tunnel lasts 20 seconds, 5750 px, with a longer road laid out to match.
# Course version 13 keeps all of that and replaces the hard switch between tap
# to jump and hold to rise with a hand-over of the controls, from a second
# before the cave mouth until the end of the exit funnel. A recording made with
# the hard switch would fly a different line through it.
# Course version 14 keeps the entrance hand-over and moves the exit hand-over
# into open water past the cave, at the exit ring. A version 13 recording lets
# go of the glide at the exit funnel and would fly a different line after it.
# Course version 15 moves that exit ring 25% closer to the cave exit. A version
# 14 recording starts the hand-over later and would fly a different line.
# Course version 16 moves the exit ring closer again and replaces the one-lane
# sharks with two-lane attacks. A version 15 recording would meet different
# sharks and start the cave hand-over at a different place.
# Course version 17 sends faster sharks in simultaneous and staggered groups,
# and holds normal pipes off until those sharks have left.
# Course version 18 keeps Shark Attack active for 20 seconds, with faster and
# denser groups.
# Course version 19 sends the sharks another 25% faster. A version 18
# recording would meet a slower attack.
# Course version 20 covers the full play height with shark waves of one,
# two, or three sharks. A version 19 recording would meet the old lanes.
# Course version 21 keeps Harpoon and Deep Dive at 20 seconds of active play
# and adds their coins. A version 20 recording would meet the old three-shot
# volley and a dive with no coins.
# Course version 22 starts Deep Dive from a water ring, drops the countdown,
# and ends on the last rock plus an exit ring. A version 21 recording would
# meet the old countdown and a dive that cuts off at 20 seconds.
# Course version 23 moves the Coral Caverns exit ring closer and keeps cave
# speed until the tunnel is cleared. A version 22 recording would leave the
# cave on the old exit timing.
# Course version 24 moves that exit ring to just past the final cave wall.
# A version 23 recording would meet the ring later and fly a different line.
# Course version 25 stops spawning after each cycle's 15th pipe, so the event
# starts once that pipe is passed. A version 24 recording flew two more pipes
# before the event and would meet the next pipes at the wrong time.
# Course version 25 is the layout 6 course build 33 records, including the
# original pipe openings. Course version 26 opens normal pipes across the
# shared visible water on Unlimited and layout 7. A version 25 recording
# aimed at the old openings and must not play on layout 7.
# Older event recordings are rejected.
# Production reefs stay on course version 1.
const VERSION_HOLDS := 3
const PHYSICS_VERSION := 1
const COURSE_VERSION := 1
const COURSE_VERSION_EVENTS := 25
const COURSE_VERSION_WIDE := 26
const LAYOUT_EVENTS := 6
const LAYOUT_WIDE := 7
const SOURCE_REAL := "REAL_PLAYER"
const SOURCE_FALLBACK := "FALLBACK"

var version: int = VERSION
var physics_version: int = PHYSICS_VERSION
var course_version: int = COURSE_VERSION
var course_seed: int = 0
var challenge_id: String = ""
var display_name: String = "YOU"
var player_name: String = "YOU"
var fish_id: String = "fish_blue"
var hat_id: int = -1
var flap_ticks: PackedInt32Array = PackedInt32Array()
var hold_spans: PackedInt32Array = PackedInt32Array()
var layout_version: int = 0
var death_tick: int = -1
var score: int = 0
var source: String = SOURCE_REAL
var run_id: String = ""
var player_id: String = ""
var created_at: int = 0


func label() -> String:
	var name := display_name.strip_edges()
	if name.is_empty():
		name = player_name.strip_edges()
	if name.is_empty():
		return "YOU"
	return name


func is_compatible() -> bool:
	if physics_version != RR.PHYSICS_VERSION:
		return false
	if course_version == COURSE_VERSION and layout_version == 0:
		return version >= VERSION_LEGACY and version <= VERSION and hold_spans.is_empty()
	if course_version == COURSE_VERSION_EVENTS and layout_version == LAYOUT_EVENTS and version == VERSION_HOLDS:
		return _holds_ordered()
	if course_version == COURSE_VERSION_WIDE and layout_version == LAYOUT_WIDE and version == VERSION_HOLDS:
		return _holds_ordered()
	return false


func matches_world(world_course: int, world_layout: int) -> bool:
	return is_compatible() and course_version == world_course and layout_version == world_layout


# A ghost plays only on the course it was recorded against. Layout 0 replays
# are the historical production reef. They are not layout 6.
func matches_course(world_seed: int, world_course: int, world_layout: int, world_physics: int) -> bool:
	if course_seed != world_seed or physics_version != world_physics:
		return false
	if world_layout >= LAYOUT_WIDE or world_course == COURSE_VERSION_WIDE:
		return (
			course_version == COURSE_VERSION_WIDE
			and layout_version == world_layout
			and version == VERSION_HOLDS
			and _holds_ordered()
		)
	if world_layout >= LAYOUT_EVENTS or world_course == COURSE_VERSION_EVENTS:
		return (
			course_version == COURSE_VERSION_EVENTS
			and layout_version == world_layout
			and version == VERSION_HOLDS
			and _holds_ordered()
		)
	return (
		course_version == COURSE_VERSION
		and layout_version == 0
		and version >= VERSION_LEGACY
		and version <= VERSION
		and hold_spans.is_empty()
	)


static func note_edge(edges: PackedInt32Array, tick: int, down: bool) -> PackedInt32Array:
	var next := edges.duplicate()
	var flag := 1 if down else 0
	if next.size() >= 2 and int(next[next.size() - 1]) == flag:
		return next
	next.append(tick)
	next.append(flag)
	return next


func hold_at(tick: int) -> bool:
	var index := 0
	while index + 1 < hold_spans.size():
		if tick >= hold_spans[index] and tick < hold_spans[index + 1]:
			return true
		index += 2
	return false


static func note_hold(spans: PackedInt32Array, open_tick: int, tick: int, down: bool) -> Dictionary:
	var next := spans.duplicate()
	var opened := open_tick
	if down and opened < 0:
		opened = tick
	elif not down and opened >= 0:
		next.append(opened)
		next.append(tick)
		opened = -1
	return {"spans": next, "open_tick": opened}


# Tick on which playback must call flap(), immediately before that step integrates.
func flap_apply_tick(stored: int) -> int:
	if version >= VERSION:
		return stored
	if source == SOURCE_REAL and stored > 0:
		return stored + 1
	return stored


# Server rows have no version column. Upload the legacy numbering so a download
# without a version still applies on the same physics tick.
func legacy_flap_ticks() -> PackedInt32Array:
	if version < VERSION:
		return flap_ticks
	var out := PackedInt32Array()
	for stored in flap_ticks:
		out.append(0 if int(stored) <= 0 else int(stored) - 1)
	return out


func is_valid() -> bool:
	if not is_compatible():
		return false
	if score < 0:
		return false
	if death_tick < -1:
		return false
	for i in flap_ticks.size():
		if flap_ticks[i] < 0:
			return false
		if i > 0 and flap_ticks[i] < flap_ticks[i - 1]:
			return false
	return _holds_ordered()


func _holds_ordered() -> bool:
	if hold_spans.size() % 2 != 0:
		return false
	var previous := -1
	for tick in hold_spans:
		if tick < previous:
			return false
		previous = tick
	return true
