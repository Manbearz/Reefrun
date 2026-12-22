class_name EventLab
extends RefCounted

# Editor and diagnostic builds only. A production export never offers this.
# An engaged lab run does not write coins, scores, personal bests, ghosts,
# daily lives, or a production rewarded ad.

const NAMES: PackedStringArray = ["harpoon", "dive", "shark", "coral", "rotation"]
const DIFFICULTIES: PackedStringArray = ["Easy", "Medium", "Hard", "Extreme"]

static var active := false
static var kind := "shark"
static var difficulty := 0
static var seed := 1
static var instant := true
static var show_hitboxes := false
static var perf := false
static var shark_color := -1
static var shark_lanes := false
static var shark_overlap := false
static var preview_ads := false
static var worst_us := 0


static func allowed() -> bool:
	if _diagnostic_build():
		return true
	return OS.has_feature("editor") and not OS.has_feature("template")


static func offered_on_pause() -> bool:
	return allowed() and _diagnostic_build()


static func engaged() -> bool:
	return active and allowed()


static func label_for(next_kind: String) -> String:
	match next_kind:
		"harpoon":
			return "HARPOON TEST"
		"dive":
			return "DEEP DIVE TEST"
		"shark":
			return "SHARK ATTACK TEST"
		"coral":
			return "CORAL CAVERNS TEST"
		"rotation":
			return "FULL EVENT ROTATION TEST"
		_:
			return next_kind


static func randomize_seed() -> void:
	var picker := RandomNumberGenerator.new()
	picker.randomize()
	var picked := picker.randi_range(1, 999999)
	seed = picked if picked != 0 else 1


static func engage(next_kind: String, next_difficulty: int, next_seed: int) -> void:
	if not allowed():
		return
	kind = next_kind if NAMES.has(next_kind) else "shark"
	difficulty = clampi(next_difficulty, 0, 3)
	seed = next_seed if next_seed != 0 else 1
	instant = true
	active = true
	worst_us = 0


static func disarm() -> void:
	active = false
	preview_ads = false


static func note_tick(usec: int) -> void:
	if not perf:
		return
	if usec > worst_us:
		worst_us = usec


static func _diagnostic_build() -> bool:
	var config = load("res://scripts/ads/ad_config.gd")
	if config == null or not config.has_method("monetization_mode"):
		return false
	return str(config.monetization_mode()) == "diagnostic"
