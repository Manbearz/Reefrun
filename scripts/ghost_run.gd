class_name GhostRun
extends RefCounted

const VERSION_LEGACY := 1
# Flap ticks are the physics tick they are integrated on. Version 1 real runs
# stored the tick before that integration, except the opening flap at 0.
const VERSION := 2
const PHYSICS_VERSION := 1
const COURSE_VERSION := 1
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
	return (
		version >= VERSION_LEGACY
		and version <= VERSION
		and physics_version == RR.PHYSICS_VERSION
		and course_version == RR.COURSE_VERSION
	)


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
	return true
