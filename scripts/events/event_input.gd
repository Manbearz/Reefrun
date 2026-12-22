class_name EventInput
extends RefCounted

# Touch and mouse are read in one place, so they can never disagree. The screen
# is either held or it is not, and Coral Caverns reads that same state whether
# the finger went down before the controls changed over or after. Pausing and
# leaving the mode clear it, and a new press is needed after that. Nothing here
# emits a flap.


# 1 for a press, 0 for a release, -1 for anything that is neither.
static func pointer_edge(event: InputEvent) -> int:
	if event is InputEventScreenTouch:
		return 1 if (event as InputEventScreenTouch).pressed else 0
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		return 1 if (event as InputEventMouseButton).pressed else 0
	return -1


# Whether a tap is ignored. suppressed is the event state saying so, and the
# cave glide only really takes the tap away once it is fully in charge. While
# the controls are handed over, on the way in and on the way out, and again once
# they are back, a tap flaps.
static func tap_ignored(suppressed: bool, coral_locked: bool, weight: float) -> bool:
	if not suppressed:
		return false
	return not (coral_locked and weight < 1.0)


# Whether a press or release is used up as a hold or a release of the glide
# instead of being a tap. Only when the glide is fully in charge.
static func edge_used_by_glide(coral_locked: bool, weight: float, event: InputEvent) -> bool:
	return coral_locked and weight >= 1.0 and pointer_edge(event) >= 0


# Whether the screen is held down, from every press and release the game sees,
# in every mode. A finger that is already down when the controls change over
# counts at once and needs no release and press again. The previous value is
# returned for any event that is not a press or a release.
static func pointer_down(event: InputEvent, down: bool) -> bool:
	var edge := pointer_edge(event)
	if edge < 0:
		return down
	return edge == 1
