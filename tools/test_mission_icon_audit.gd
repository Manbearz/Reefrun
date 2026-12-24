extends SceneTree

# Lightweight audit of every enabled Daily Mission icon.
# Godot --headless --path . --script res://tools/test_mission_icon_audit.gd

const Missions := preload("res://scripts/daily_missions.gd")

const EXPECTED := {
	"pipes_total": "pipes",
	"pipes_best": "high_score",
	"runs": "complete_runs",
	"survive_best": "survive_x_seconds",
	"coins_total": "collect_x_coins",
	"coin_runs": "collect_coins",
	"runs_at_least": "pipes",
	"window_sum": "pipes",
	"dives_entered": "enter_deep_dive",
	"dives_completed": "complete_deep_dives",
	"dives_best": "survive_without_hitting",
	"dive_seconds": "dive_timer",
	"lanes_total": "change_lanes",
	"lanes_left": "move_left",
	"lanes_right": "move_right",
	"obstacles_total": "rock",
	"obstacles_best": "rock",
	"mines_total": "mine",
	"sharks_dodged": "shark",
	"harpoons_dodged": "harpoon",
	"rocks_passed": "rock",
	"coral_seconds": "coral_timer",
	"shark_coins": "shark_coins",
	"coral_coins": "coral_coins",
	"dive_coins": "dive_coins",
	"harpoon_coins": "harpoon_coins",
	"sharks_completed": "shark",
	"corals_completed": "coral_cave",
	"harpoons_completed": "harpoon",
	"events_completed": "events_all",
	"events_variety": "events_all",
	"events_run_kinds": "events_all",
}

const LEGACY_EVENT_FALLBACKS := [
	"dodge_obstacles",
	"collect_x_coins",
	"survive_x_seconds",
	"complete_runs",
	"mine",
	"mystery_mission",
]

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var enabled := 0
	var seen := {}
	for mission in Missions.catalog():
		if not bool(mission.get("enabled", false)):
			continue
		enabled += 1
		var mission_id := int(mission.get("id", 0))
		var rule := str(mission.get("rule", ""))
		var description := str(mission.get("description", ""))
		var file := Missions.icon_file(mission_id)
		var want := str(EXPECTED.get(rule, ""))
		if description.to_lower().contains("checkpoint"):
			want = "high_score"
		_check("mission_%d_mapped" % mission_id, want != "" and file == want, "%s -> %s want %s" % [rule, file, want])
		if mission_id >= 91:
			_check("mission_%d_not_legacy" % mission_id, not LEGACY_EVENT_FALLBACKS.has(file), file)
		var path := "res://assets/ui/mission_icons/%s.png" % file
		var texture: Texture2D = Missions.icon_texture(mission_id)
		_check("mission_%d_texture" % mission_id, texture != null and ResourceLoader.exists(path), path)
		seen[file] = true
	_check("enabled_count", enabled == 125, "enabled=%d" % enabled)
	_check("shark_dodge_is_shark", Missions.icon_file(91) == "shark", Missions.icon_file(91))
	_check("harpoon_dodge_is_harpoon", Missions.icon_file(92) == "harpoon")
	_check("rock_pass_is_rock", Missions.icon_file(93) == "rock")
	_check("mine_stays_mine", Missions.icon_file(66) == "mine")
	_check("coral_complete_is_cave", Missions.icon_file(100) == "coral_cave")
	_check("all_four_is_combined", Missions.icon_file(131) == "events_all")
	_check("no_standing_mission", not _has_standing_rule())
	print("[mission-icons] enabled=%d icons=%d failed=%d" % [enabled, seen.size(), _failed])
	print("[mission-icons] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _has_standing_rule() -> bool:
	for mission in Missions.catalog():
		var rule := str(mission.get("rule", "")).to_lower()
		var text := str(mission.get("description", "")).to_lower()
		if rule.contains("crown") or rule.contains("standing") or text.contains("crown") or text.contains("standing"):
			return true
	return false


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		return
	_failed += 1
	print("[mission-icons] FAIL %s %s" % [name, detail])
