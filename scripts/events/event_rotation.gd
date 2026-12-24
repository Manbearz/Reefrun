class_name EventRotation
extends RefCounted

# Layout 5 is the live Daily and Unlimited schedule: a harpoon volley every
# 30 pipes from pipe 15, and a deep dive every 30 pipes from pipe 30. Those
# land on the same pipes as one special every 15 pipes.
#
# Layout 6 keeps that same slot (pipe 15, then every 15 pipes) and fills it
# from a seeded shuffle bag of four events. Each event appears once per bag.
# The bag is reshuffled from the course seed, and the first event of a bag is
# swapped if it would repeat the last event of the previous bag. Two extra
# events do not add slots, so specials stay at the current rate.
#
# Scoring, so a leaderboard run is not faster than today's pipe clock:
# - Harpoon and Shark Attack add no score. The corridor is held clear, then
#   pipes resume. Shark Attack is a hazard, like the harpoon volley.
# - Deep Dive is unchanged: pipe score pauses for its existing 20 seconds.
# - Coral Caverns pauses the pipe scroll for 12 seconds and awards one point
#   per RR.PIPE_INTERVAL, eight points, the same rate as swimming that long.
#   Coins on the tunnel are normal +1 pickups. Nothing is awarded twice.
#
# Layout 6 becomes the Daily layout only after an approved Eastern cutover
# publishes daily:<date>:cv1:pv1:lv6. Until that date, Daily stays on layout 5.
# DiveCourse.LAYOUT_VERSION stays 5 because dive obstacles still use that
# generator. The client claims the layout written in the published id.

const LAYOUT_PRODUCTION := 5
const LAYOUT_EVENTS := 6
const SLOT_FIRST := 15
const SLOT_STRIDE := 15
const KINDS: PackedStringArray = ["harpoon", "dive", "shark", "coral"]

const CORAL_DURATION := 20.0
const CORAL_SCORE_POINTS := 8
const SHARK_ACTIVE := 20.0
# Harpoon warnings and shots stay the same. The volley keeps firing until this
# much active time has passed, then the shot already underway finishes.
const HARPOON_ACTIVE := 20.0
# Fire starts on frame 1 and holds the last frame for HARPOON_HOLD.
const HARPOON_FLIGHT := 0.70
# Failsafe only. The active attacks last SHARK_ACTIVE, then the last sharks
# still have to leave the screen.
const SHARK_LIMIT := 32.0


static func order(seed: int, count: int, layout: int = LAYOUT_EVENTS) -> PackedStringArray:
	var out := PackedStringArray()
	for index in maxi(count, 0):
		out.append(kind_at(seed, index, layout))
	return out


static func kind_at(seed: int, index: int, layout: int = LAYOUT_EVENTS) -> String:
	if layout < LAYOUT_EVENTS:
		return "harpoon" if index % 2 == 0 else "dive"
	# Layout 7 keeps the layout 6 event order. The layout number changes the
	# Daily identity and the pipe openings, not the four-event shuffle.
	var rng := CourseStreams.rng(seed, LAYOUT_EVENTS, CourseStreams.SCHEDULE)
	var previous := ""
	var cursor := 0
	var bag: PackedStringArray = PackedStringArray()
	while cursor <= index:
		bag = _next_bag(rng, previous)
		if index < cursor + bag.size():
			return bag[index - cursor]
		previous = bag[bag.size() - 1]
		cursor += bag.size()
	return bag[0]


static func bag_count() -> int:
	return KINDS.size()


static func _next_bag(rng: RandomNumberGenerator, previous: String) -> PackedStringArray:
	var items: Array[String] = []
	for kind in KINDS:
		items.append(kind)
	for i in range(items.size() - 1, 0, -1):
		var swap := rng.randi_range(0, i)
		var tmp := items[i]
		items[i] = items[swap]
		items[swap] = tmp
	if previous != "" and items[0] == previous:
		var swap_at := 1
		for k in range(1, items.size()):
			if items[k] != previous:
				swap_at = k
				break
		var first := items[0]
		items[0] = items[swap_at]
		items[swap_at] = first
	var out := PackedStringArray()
	for kind in items:
		out.append(kind)
	return out
