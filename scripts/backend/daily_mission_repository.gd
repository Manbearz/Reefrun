extends RefCounted

const ConfigScript := preload("res://scripts/backend/supabase_config.gd")
const DailyMissions := preload("res://scripts/daily_missions.gd")


func board_url() -> String:
	return ConfigScript.project_url() + "/rest/v1/rpc/get_daily_missions"


func record_url() -> String:
	return ConfigScript.project_url() + "/rest/v1/rpc/record_unlimited_mission_run"


func claim_url() -> String:
	return ConfigScript.project_url() + "/rest/v1/rpc/claim_daily_mission"


func dive_record_body(run_id: String, pipes: int, seconds: int, gameplay_coins: int, dive: Dictionary = {}) -> String:
	# Production still validates the 12-argument Deep Dive recorder. A timed
	# event, an event coin, or a dive before pipe 30 makes that recorder reject
	# the whole run, including pipe progress. Keep the uploaded facts inside
	# those limits so existing missions still record. Event-only progress waits
	# for the approved recorder.
	var fitted := _production_dive_facts(pipes, dive)
	return JSON.stringify({
		"p_run_id": run_id,
		"p_pipes": pipes,
		"p_seconds": _production_seconds(pipes, seconds, int(fitted.get("dives_entered", 0))),
		"p_gameplay_coins": mini(maxi(gameplay_coins, 0), int(pipes / 5.0)),
		"p_dives_entered": int(fitted.get("dives_entered", 0)),
		"p_dives_completed": int(fitted.get("dives_completed", 0)),
		"p_dive_seconds": int(fitted.get("dive_seconds", 0)),
		"p_lane_changes": int(fitted.get("lane_changes", 0)),
		"p_lanes_left": int(fitted.get("lanes_left", 0)),
		"p_lanes_right": int(fitted.get("lanes_right", 0)),
		"p_obstacles": int(fitted.get("obstacles", 0)),
		"p_mines": int(fitted.get("mines", 0)),
	})


func _production_seconds(pipes: int, seconds: int, dives_entered: int) -> int:
	var capped := maxi(seconds, 0)
	if pipes <= 0:
		return capped
	var base := int(floor(1.8 + float(pipes) * 1.5 + 12.0 + 12.0 * float(pipes / 20)))
	var limit := 1800
	if pipes < 80:
		limit = base + 28 * maxi(dives_entered, 0)
	elif pipes > 80:
		limit = base + 28 * maxi(dives_entered, 0)
	capped = mini(capped, limit)
	return maxi(capped, pipes - 1)


func dive_facts_reduced(pipes: int, dive: Dictionary) -> bool:
	var fitted := _production_dive_facts(pipes, dive)
	for key in ["dives_entered", "dives_completed", "dive_seconds", "lane_changes", "lanes_left", "lanes_right", "obstacles", "mines"]:
		if int(fitted.get(key, 0)) != int(dive.get(key, 0)):
			return true
	return false


func _production_dive_facts(pipes: int, dive: Dictionary) -> Dictionary:
	var entered := int(dive.get("dives_entered", 0))
	var allowed := DailyMissions.scheduled_dives(pipes)
	# The live recorder still counts a Deep Dive only from pipe 30, on the
	# old 30-pipe cadence. A dive before that, or with no entered dive, cannot
	# be uploaded. Extra dives from the 15-pipe cycle are capped to the live
	# allowance so the dives the recorder can store are not wiped with them.
	if pipes < 30 or allowed <= 0 or entered <= 0:
		return {
			"dives_entered": 0,
			"dives_completed": 0,
			"dive_seconds": 0,
			"lane_changes": 0,
			"lanes_left": 0,
			"lanes_right": 0,
			"obstacles": 0,
			"mines": 0,
		}
	entered = mini(entered, allowed)
	var completed := mini(int(dive.get("dives_completed", 0)), entered)
	var dive_seconds := mini(maxi(int(dive.get("dive_seconds", 0)), 0), entered * 20)
	var lane_cap := maxi(400, entered * 160)
	var obstacle_cap := maxi(80, entered * 30)
	var lanes := maxi(int(dive.get("lane_changes", 0)), 0)
	var left := maxi(int(dive.get("lanes_left", 0)), 0)
	var right := maxi(int(dive.get("lanes_right", 0)), 0)
	if left + right != lanes:
		lanes = 0
		left = 0
		right = 0
	elif lanes > lane_cap:
		lanes = lane_cap
		left = mini(left, lanes)
		right = lanes - left
	var obstacles := mini(maxi(int(dive.get("obstacles", 0)), 0), obstacle_cap)
	var mines := mini(maxi(int(dive.get("mines", 0)), 0), obstacles)
	return {
		"dives_entered": entered,
		"dives_completed": completed,
		"dive_seconds": dive_seconds,
		"lane_changes": lanes,
		"lanes_left": left,
		"lanes_right": right,
		"obstacles": obstacles,
		"mines": mines,
	}


func record_body(run_id: String, pipes: int, seconds: int, gameplay_coins: int, dive: Dictionary = {}) -> String:
	return JSON.stringify({
		"p_run_id": run_id,
		"p_pipes": pipes,
		"p_seconds": seconds,
		"p_gameplay_coins": gameplay_coins,
		"p_dives_entered": int(dive.get("dives_entered", 0)),
		"p_dives_completed": int(dive.get("dives_completed", 0)),
		"p_dive_seconds": int(dive.get("dive_seconds", 0)),
		"p_lane_changes": int(dive.get("lane_changes", 0)),
		"p_lanes_left": int(dive.get("lanes_left", 0)),
		"p_lanes_right": int(dive.get("lanes_right", 0)),
		"p_obstacles": int(dive.get("obstacles", 0)),
		"p_mines": int(dive.get("mines", 0)),
		"p_sharks_started": int(dive.get("sharks_started", 0)),
		"p_sharks_completed": int(dive.get("sharks_completed", 0)),
		"p_sharks_dodged": int(dive.get("sharks_dodged", 0)),
		"p_shark_coins": int(dive.get("shark_coins", 0)),
		"p_harpoons_started": int(dive.get("harpoons_started", 0)),
		"p_harpoons_completed": int(dive.get("harpoons_completed", 0)),
		"p_harpoons_dodged": int(dive.get("harpoons_dodged", 0)),
		"p_harpoon_coins": int(dive.get("harpoon_coins", 0)),
		"p_corals_started": int(dive.get("corals_started", 0)),
		"p_corals_completed": int(dive.get("corals_completed", 0)),
		"p_coral_seconds": int(dive.get("coral_seconds", 0)),
		"p_coral_coins": int(dive.get("coral_coins", 0)),
		"p_dive_coins": int(dive.get("dive_coins", 0)),
		"p_events_completed": int(dive.get("events_completed", 0)),
		"p_events_mask": int(dive.get("events_mask", 0)),
		"p_events_run_kinds": int(dive.get("events_run_kinds", 0)),
	})


func legacy_record_body(run_id: String, pipes: int, seconds: int, gameplay_coins: int) -> String:
	return JSON.stringify({
		"p_run_id": run_id,
		"p_pipes": pipes,
		"p_seconds": seconds,
		"p_gameplay_coins": gameplay_coins,
	})


func claim_body(slot: String) -> String:
	return JSON.stringify({"p_slot": slot})
