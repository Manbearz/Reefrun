extends SceneTree

const Missions := preload("res://scripts/daily_missions.gd")


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _check(_test_catalog(), "catalog") and ok
	ok = _check(_test_rotation(), "rotation") and ok
	ok = _check(_test_rules(), "rules") and ok
	ok = _check(_test_modes(), "modes") and ok
	ok = _check(_test_accept(), "accept") and ok
	ok = _check(_test_queue(), "queue") and ok
	ok = _check(_test_sources(), "sources") and ok
	print("[event-challenges] ok=%s" % ok)
	quit(0 if ok else 1)


func _check(passed: bool, label: String) -> bool:
	print("[event-challenges] %s %s" % [label, "ok" if passed else "FAIL"])
	return passed


func _test_catalog() -> bool:
	var rows: Array = Missions.catalog()
	if rows.size() != 131 or Missions.mission_by_id(1).is_empty() or Missions.mission_by_id(90).is_empty():
		return false
	var tiers := {"easy": 0, "medium": 0, "hard": 0}
	var rules := {}
	for mission in rows:
		var mission_id := int(mission.get("id", 0))
		if mission_id < 91:
			continue
		if not bool(mission.get("enabled", false)):
			return false
		var tier := str(mission.get("tier", ""))
		var reward := int(mission.get("reward", 0))
		if int(Missions.REWARDS.get(tier, -1)) != reward:
			return false
		tiers[tier] = int(tiers[tier]) + 1
		rules[str(mission.get("rule", ""))] = true
		if Missions.icon_file(mission_id) == Missions.ICON_FALLBACK:
			return false
	if int(tiers.easy) < 3 or int(tiers.medium) < 3 or int(tiers.hard) < 3:
		return false
	for rule in [
		"sharks_dodged", "harpoons_dodged", "rocks_passed", "coral_seconds",
		"shark_coins", "coral_coins", "dive_coins", "harpoon_coins",
		"sharks_completed", "corals_completed", "harpoons_completed",
		"events_completed", "events_variety", "events_run_kinds",
	]:
		if not rules.has(rule):
			return false
	return Missions.MAX_DAILY_REWARD == 60 and int(Missions.mission_by_id(55).get("goal", 0)) == 1


func _test_rotation() -> bool:
	var saw_new := false
	var saw_old := false
	for day in range(1, 29):
		var key := "2026-12-%02d" % day
		var picked: Dictionary = Missions.preview_rotation(key, [])
		for tier in ["easy", "medium", "hard"]:
			var mission_id := int(picked.get(tier, 0))
			if mission_id <= 0 or Missions.mission_by_id(mission_id).is_empty():
				return false
			if mission_id >= 91:
				saw_new = true
			else:
				saw_old = true
		var again: Dictionary = Missions.preview_rotation(key, [])
		if int(again.easy) != int(picked.easy) or int(again.medium) != int(picked.medium) or int(again.hard) != int(picked.hard):
			return false
	return saw_new and saw_old


func _test_rules() -> bool:
	var stats := {
		"sharks_dodged": 4,
		"harpoons_dodged": 6,
		"obstacles_dodged": 6,
		"coral_seconds": 8,
		"shark_coins": 2,
		"coral_coins": 3,
		"dive_coins": 2,
		"harpoon_coins": 2,
		"sharks_completed": 1,
		"corals_completed": 1,
		"harpoons_completed": 1,
		"dives_completed": 1,
		"events_completed": 4,
		"events_mask": 15,
		"events_run_kinds": 4,
	}
	if not bool(Missions.evaluate("sharks_dodged", 4, 0, stats).complete):
		return false
	if bool(Missions.evaluate("sharks_dodged", 12, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("harpoons_dodged", 6, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("rocks_passed", 6, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("coral_seconds", 8, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("shark_coins", 2, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("coral_coins", 3, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("dive_coins", 2, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("harpoon_coins", 2, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("events_variety", 4, 0, stats).complete):
		return false
	if not bool(Missions.evaluate("events_run_kinds", 4, 0, stats).complete):
		return false
	var partial := stats.duplicate(true)
	partial["sharks_completed"] = 0
	partial["events_mask"] = 11
	partial["events_run_kinds"] = 3
	partial["events_completed"] = 3
	if bool(Missions.evaluate("sharks_completed", 1, 0, partial).complete):
		return false
	if bool(Missions.evaluate("events_run_kinds", 4, 0, partial).complete):
		return false
	return int(Missions.evaluate("coral_seconds", 20, 0, stats).progress) == 8


func _test_modes() -> bool:
	if not Missions.should_report("daily", false) or not Missions.should_report("unlimited", false):
		return false
	if Missions.should_report("daily", true) or Missions.should_report("unlimited", true):
		return false
	if Missions.should_report("daily", false, true) or Missions.should_report("unlimited", false, true):
		return false
	return not Missions.should_report("practice", false)


func _facts(completed: bool) -> Dictionary:
	var mask := 15 if completed else 0
	return {
		"dives_entered": 1,
		"dives_completed": 1 if completed else 0,
		"dive_seconds": 12,
		"lane_changes": 2,
		"lanes_left": 1,
		"lanes_right": 1,
		"obstacles": 6,
		"mines": 0,
		"sharks_started": 1,
		"sharks_completed": 1 if completed else 0,
		"sharks_dodged": 5,
		"shark_coins": 2,
		"harpoons_started": 1,
		"harpoons_completed": 1 if completed else 0,
		"harpoons_dodged": 9,
		"harpoon_coins": 2,
		"corals_started": 1,
		"corals_completed": 1 if completed else 0,
		"coral_seconds": 8,
		"coral_coins": 3,
		"dive_coins": 2,
		"events_completed": 4 if completed else 0,
		"events_mask": mask,
		"events_run_kinds": 4 if completed else 0,
	}


func _test_accept() -> bool:
	var facts := _facts(false)
	# Death during the events keeps the partial dodges, rocks, time, and coins.
	if not Missions.accept_dive(40, facts):
		return false
	if not Missions.accept_run(40, 150, 12, 1, facts):
		return false
	# The old pipe-coin cap still rejects a plain run, and event coins can exceed it.
	if Missions.accept_run(10, 20, 4):
		return false
	var rich := _facts(true)
	if not Missions.accept_run(40, 160, 14, 1, rich):
		return false
	var cheat := facts.duplicate(true)
	cheat["sharks_started"] = 0
	cheat["sharks_completed"] = 1
	cheat["sharks_dodged"] = 0
	cheat["shark_coins"] = 0
	cheat["events_completed"] = 1
	cheat["events_mask"] = 4
	cheat["events_run_kinds"] = 1
	if Missions.accept_events(40, cheat):
		return false
	var early := facts.duplicate(true)
	early["coral_seconds"] = 21
	return not Missions.accept_events(40, early)


func _test_queue() -> bool:
	var facts := _facts(false)
	var first: Array = Missions.enqueue([], "event-run-1", 40, 150, 12, facts)
	if first.size() != 1:
		return false
	var again: Array = Missions.enqueue(first, "event-run-1", 40, 150, 12, facts)
	if again.size() != 1 or int(again[0].get("sharks_dodged", 0)) != 5:
		return false
	if int(again[0].get("coral_seconds", 0)) != 8 or int(again[0].get("events_completed", -1)) != 0:
		return false
	var claimed := {"easy": true, "medium": false, "hard": false, "bonus": false}
	if Missions.claim_payout(claimed, "easy", true, false) != 0:
		return false
	return Missions.claim_payout({"easy": false}, "easy", true, false) == 5


func _test_sources() -> bool:
	var game := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var session := FileAccess.get_file_as_string("res://autoload/game_session.gd")
	var sql := FileAccess.get_file_as_string("res://tools/supabase/daily_missions_events.sql")
	if game == "" or session == "" or sql == "":
		return false
	if not game.contains("_mission_track = _mission_run_allowed()"):
		return false
	if not game.contains("MODE_DAILY") or not game.contains("practice_daily") or not game.contains("EventLab.engaged()"):
		return false
	if not game.contains("take_new_passes()") or not game.contains("_mission_coral_seconds"):
		return false
	if not game.contains("EVENT_SHARK") or not game.contains("EVENT_CORAL") or not game.contains("EVENT_HARPOON"):
		return false
	if game.contains("_halt_dive()") and game.find("_mission_dives_completed += 1") < 0:
		return false
	if not session.contains("should_report(match_mode, practice_daily, diagnostic)"):
		return false
	if not session.contains("contains_run(pending_mission_runs, run_id)"):
		return false
	if not sql.contains("DO NOT RUN") or not sql.contains("events_mask") or sql.contains("finalize_daily_attempt"):
		return false
	return sql.contains("on conflict (player_id, run_id) do nothing")
