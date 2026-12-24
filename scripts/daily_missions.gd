class_name DailyMissions
extends RefCounted

# Live mission selection happens in Supabase. The mission day is midnight
# America/New_York, the same boundary as the Daily Challenge and Daily board.
# preview_rotation() mirrors the picker for tests. The game never uses it
# to decide which missions a player receives.

const MAX_DAILY_REWARD := 60
const MAX_PIPES_PER_RUN := 20000
const MAX_SECONDS_PER_RUN := 86400
const MAX_STORED_RUNS := 60
const MAX_PENDING_RUNS := 40
# Extra durable rows once the active queue is full. Still bounded.
# A further valid run is refused out loud instead of deleting an older one.
const MAX_MISSION_HOLD := 40
const REWARDS := {
	"easy": 5,
	"medium": 10,
	"hard": 20,
	"bonus": 25,
}
const EXCLUDED := [6, 13, 23, 35, 36, 37]

static var _catalog: Array = []


static func catalog() -> Array:
	if _catalog.is_empty():
		_catalog = _build_catalog()
	return _catalog


static func mission_by_id(mission_id: int) -> Dictionary:
	for mission in catalog():
		if int(mission.get("id", 0)) == mission_id:
			return mission
	return {}


static func should_report(mode: String, practice: bool, diagnostic: bool = false) -> bool:
	if practice or diagnostic:
		return false
	return mode == "unlimited" or mode == "daily"


const EVENT_HARPOON := 1
const EVENT_DIVE := 2
const EVENT_SHARK := 4
const EVENT_CORAL := 8
const EVENT_FACT_KEYS := [
	"sharks_started", "sharks_completed", "sharks_dodged", "shark_coins",
	"harpoons_started", "harpoons_completed", "harpoons_dodged", "harpoon_coins",
	"corals_started", "corals_completed", "coral_seconds", "coral_coins",
	"dive_coins", "events_completed", "events_mask", "events_run_kinds",
]


static func gameplay_payload(picked_up: int, _ad_bonus: int) -> int:
	return maxi(0, picked_up)


static func scheduled_dives(pipes: int) -> int:
	# Production's Deep Dive recorder still uses the layout 5 cadence.
	if pipes < 30:
		return 0
	return 1 + int((pipes - 30) / 30.0)


static func event_dive_cap(pipes: int) -> int:
	# The four-event cycle can open a Deep Dive after the first 15 pipes.
	if pipes < 15:
		return 0
	return 1 + int((pipes - 15) / 15.0)


static func survival_limit(pipes: int, dives_entered: int, timed_events: int = 0) -> int:
	# floor(1.8 + pipes * 1.5 + 12 + 12 * (pipes / 20))
	# plus 28 seconds for each Deep Dive the run actually entered.
	# Shark Attack, Coral Caverns, and a timed Harpoon volley each add 40 seconds.
	var harpoon_slack: int = 12 * int(pipes / 20.0)
	return int(floorf(1.8 + float(pipes) * 1.5 + 12.0 + float(harpoon_slack))) + 28 * dives_entered + 40 * maxi(timed_events, 0)


static func event_coins(facts: Dictionary) -> int:
	return (
		maxi(0, int(facts.get("shark_coins", 0)))
		+ maxi(0, int(facts.get("coral_coins", 0)))
		+ maxi(0, int(facts.get("dive_coins", 0)))
		+ maxi(0, int(facts.get("harpoon_coins", 0)))
	)


static func timed_events(facts: Dictionary) -> int:
	return (
		maxi(0, int(facts.get("sharks_started", 0)))
		+ maxi(0, int(facts.get("corals_started", 0)))
		+ maxi(0, int(facts.get("harpoons_started", 0)))
	)


static func accept_run(pipes: int, seconds: int, coins: int, dives_entered: int = 0, facts: Dictionary = {}) -> bool:
	if pipes < 0 or pipes > MAX_PIPES_PER_RUN:
		return false
	if seconds < 0 or seconds > MAX_SECONDS_PER_RUN:
		return false
	var bonus_coins := event_coins(facts)
	if coins < 0 or bonus_coins > coins or coins > int(pipes / 5.0) + bonus_coins:
		return false
	if pipes > 0 and seconds < pipes - 1:
		return false
	if dives_entered < 0 or dives_entered > event_dive_cap(pipes):
		return false
	var slack := timed_events(facts)
	if pipes < 80 and seconds > survival_limit(pipes, dives_entered, slack):
		return false
	if pipes <= 80 and seconds > 1800:
		return false
	if pipes > 80 and seconds > survival_limit(pipes, dives_entered, slack):
		return false
	return true


static func valid_run_id(run_id: String) -> bool:
	if run_id.length() < 8 or run_id.length() > 80:
		return false
	for i in run_id.length():
		var code := run_id.unicode_at(i)
		var digit := code >= 48 and code <= 57
		var upper := code >= 65 and code <= 90
		var lower := code >= 97 and code <= 122
		var extra := code == 45 or code == 95
		if not (digit or upper or lower or extra):
			return false
	return true


static func accept_dive(pipes: int, dive: Dictionary) -> bool:
	var entered := int(dive.get("dives_entered", 0))
	var completed := int(dive.get("dives_completed", 0))
	var dive_seconds := int(dive.get("dive_seconds", 0))
	var lanes := int(dive.get("lane_changes", 0))
	var left := int(dive.get("lanes_left", 0))
	var right := int(dive.get("lanes_right", 0))
	var obstacles := int(dive.get("obstacles", 0))
	var mines := int(dive.get("mines", 0))
	if entered < 0 or entered > event_dive_cap(pipes) or completed < 0 or completed > entered:
		return false
	if dive_seconds < 0 or dive_seconds > entered * 20:
		return false
	var lane_cap := maxi(400, entered * 160)
	var obstacle_cap := maxi(80, entered * 30)
	if lanes < 0 or lanes > lane_cap or left < 0 or right < 0 or left + right != lanes:
		return false
	if obstacles < 0 or obstacles > obstacle_cap or mines < 0 or mines > obstacles:
		return false
	if entered == 0 and (completed > 0 or dive_seconds > 0 or lanes > 0 or obstacles > 0):
		return false
	return accept_events(pipes, dive)


static func event_kind_count(mask: int) -> int:
	var count := 0
	for bit in [EVENT_HARPOON, EVENT_DIVE, EVENT_SHARK, EVENT_CORAL]:
		if mask & bit:
			count += 1
	return count


static func accept_events(pipes: int, facts: Dictionary) -> bool:
	var sharks_started := int(facts.get("sharks_started", 0))
	var sharks_completed := int(facts.get("sharks_completed", 0))
	var sharks_dodged := int(facts.get("sharks_dodged", 0))
	var shark_coins := int(facts.get("shark_coins", 0))
	var harpoons_started := int(facts.get("harpoons_started", 0))
	var harpoons_completed := int(facts.get("harpoons_completed", 0))
	var harpoons_dodged := int(facts.get("harpoons_dodged", 0))
	var harpoon_coins := int(facts.get("harpoon_coins", 0))
	var corals_started := int(facts.get("corals_started", 0))
	var corals_completed := int(facts.get("corals_completed", 0))
	var coral_seconds := int(facts.get("coral_seconds", 0))
	var coral_coins := int(facts.get("coral_coins", 0))
	var dive_coins := int(facts.get("dive_coins", 0))
	var events_completed := int(facts.get("events_completed", 0))
	var events_mask := int(facts.get("events_mask", 0))
	var events_run_kinds := int(facts.get("events_run_kinds", 0))
	var dives_entered := int(facts.get("dives_entered", 0))
	var dives_completed := int(facts.get("dives_completed", 0))
	var event_marked := false
	for key in EVENT_FACT_KEYS:
		if int(facts.get(key, 0)) != 0:
			event_marked = true
			break
	# Older queued dive rows have no event fields. A new run always writes them.
	if not event_marked:
		return true
	if (
		sharks_started < 0 or sharks_completed < 0 or sharks_dodged < 0 or shark_coins < 0
		or harpoons_started < 0 or harpoons_completed < 0 or harpoons_dodged < 0 or harpoon_coins < 0
		or corals_started < 0 or corals_completed < 0 or coral_seconds < 0 or coral_coins < 0
		or dive_coins < 0 or events_completed < 0 or events_mask < 0 or events_run_kinds < 0
	):
		return false
	var started := sharks_started + harpoons_started + corals_started + dives_entered
	if started > maxi(8, pipes + 4):
		return false
	if sharks_completed > sharks_started or harpoons_completed > harpoons_started or corals_completed > corals_started:
		return false
	if sharks_dodged > sharks_started * 80 or shark_coins > sharks_started * 36:
		return false
	if harpoons_dodged > harpoons_started * 120 or harpoon_coins > harpoons_started * 20:
		return false
	if coral_seconds > corals_started * 20 or coral_coins > corals_started * 28:
		return false
	if dive_coins > dives_entered * 20:
		return false
	if sharks_started == 0 and (sharks_completed > 0 or sharks_dodged > 0 or shark_coins > 0):
		return false
	if harpoons_started == 0 and (harpoons_completed > 0 or harpoons_dodged > 0 or harpoon_coins > 0):
		return false
	if corals_started == 0 and (corals_completed > 0 or coral_seconds > 0 or coral_coins > 0):
		return false
	if dives_entered == 0 and dive_coins > 0:
		return false
	var expect_mask := 0
	if harpoons_completed > 0:
		expect_mask |= EVENT_HARPOON
	if dives_completed > 0:
		expect_mask |= EVENT_DIVE
	if sharks_completed > 0:
		expect_mask |= EVENT_SHARK
	if corals_completed > 0:
		expect_mask |= EVENT_CORAL
	if events_mask != expect_mask:
		return false
	if events_completed != sharks_completed + harpoons_completed + corals_completed + dives_completed:
		return false
	if events_run_kinds != event_kind_count(events_mask):
		return false
	return true


static func count_lane_change(before: int, after: int) -> Dictionary:
	if after == before:
		return {"lanes": 0, "left": 0, "right": 0}
	if after < before:
		return {"lanes": 1, "left": 1, "right": 0}
	return {"lanes": 1, "left": 0, "right": 1}


static func contains_run(rows: Array, run_id: String) -> bool:
	for item in rows:
		if typeof(item) == TYPE_DICTIONARY and str(item.get("id", "")) == run_id:
			return true
	return false


static func enqueue(pending: Array, run_id: String, pipes: int, seconds: int, coins: int, dive: Dictionary = {}, player_id: String = "", mission_date: String = "") -> Array:
	var entered := int(dive.get("dives_entered", 0))
	if not valid_run_id(run_id) or not accept_run(pipes, seconds, coins, entered, dive) or not accept_dive(pipes, dive):
		return pending
	if contains_run(pending, run_id):
		return pending
	# The active queue stays at 40. A full queue keeps every unsubmitted run.
	if pending.size() >= MAX_PENDING_RUNS:
		return pending
	var next: Array = pending.duplicate(true)
	var row := {
		"id": run_id,
		"pipes": pipes,
		"seconds": seconds,
		"coins": coins,
		"dives_entered": entered,
		"dives_completed": int(dive.get("dives_completed", 0)),
		"dive_seconds": int(dive.get("dive_seconds", 0)),
		"lane_changes": int(dive.get("lane_changes", 0)),
		"lanes_left": int(dive.get("lanes_left", 0)),
		"lanes_right": int(dive.get("lanes_right", 0)),
		"obstacles": int(dive.get("obstacles", 0)),
		"mines": int(dive.get("mines", 0)),
	}
	for key in EVENT_FACT_KEYS:
		row[key] = int(dive.get(key, 0))
	if player_id != "":
		row["player_id"] = player_id
	if mission_date != "":
		row["mission_date"] = mission_date
	next.append(row)
	return next


static func reward_delta(applied: int, server_total: int) -> int:
	return maxi(0, server_total - maxi(0, applied))


# The next reward the server can credit. Bonus waits until easy, medium, and hard
# are already claimed. A blocked slot is skipped so a failed request cannot loop.
static func next_auto_claim(board: Dictionary, blocked: String = "") -> String:
	if not bool(board.get("ok", false)):
		return ""
	var found := {}
	var rows: Variant = board.get("slots", [])
	if typeof(rows) == TYPE_ARRAY:
		for row in rows:
			if typeof(row) != TYPE_DICTIONARY:
				continue
			var name := str(row.get("slot", ""))
			if name == "easy" or name == "medium" or name == "hard":
				found[name] = row
	for name in ["easy", "medium", "hard"]:
		if name == blocked:
			continue
		var row: Dictionary = found.get(name, {})
		if bool(row.get("complete", false)) and not bool(row.get("claimed", false)):
			return name
	if blocked == "bonus":
		return ""
	var bonus: Variant = board.get("bonus", {})
	if typeof(bonus) != TYPE_DICTIONARY:
		return ""
	if bool(bonus.get("unlocked", false)) and not bool(bonus.get("claimed", false)):
		return "bonus"
	return ""


static func claim_payout(claimed: Dictionary, slot: String, slot_complete: bool, bonus_unlocked: bool) -> int:
	if bool(claimed.get(slot, false)):
		return 0
	var amount := int(REWARDS.get(slot, 0))
	if amount <= 0:
		return 0
	if slot == "bonus":
		if not bonus_unlocked:
			return 0
	elif not slot_complete:
		return 0
	var total := 0
	for key in claimed.keys():
		if bool(claimed[key]):
			total += int(REWARDS.get(str(key), 0))
	if total + amount > MAX_DAILY_REWARD:
		return 0
	return amount


static func utc_date_key(unix_utc: int) -> String:
	var stamp := Time.get_datetime_dict_from_unix_time(unix_utc)
	return "%04d-%02d-%02d" % [int(stamp.year), int(stamp.month), int(stamp.day)]


static func mission_index(key: String, count: int) -> int:
	if count <= 0:
		return 0
	var acc := 0
	for i in key.length():
		acc = (acc * 33 + key.unicode_at(i)) % 1000003
	return acc % count


static func preview_rotation(date_key: String, recent_ids: Array) -> Dictionary:
	var used: Array = []
	var result := {}
	for tier in ["easy", "medium", "hard"]:
		var picked := _pick(date_key, tier, recent_ids, used)
		result[tier] = int(picked.get("id", 0))
		result[tier + "_family"] = str(picked.get("family", ""))
		used.append(str(picked.get("family", "")))
	return result


static func evaluate(rule: String, goal: int, goal_b: int, stats: Dictionary) -> Dictionary:
	var samples: Array = stats.get("run_pipes", [])
	var progress := 0
	var target := goal
	match rule:
		"pipes_total":
			progress = int(stats.get("pipes_total", 0))
		"pipes_best":
			progress = int(stats.get("best_pipes", 0))
		"runs":
			progress = int(stats.get("runs", 0))
		"survive_best":
			progress = int(stats.get("best_seconds", 0))
		"coins_total":
			progress = int(stats.get("gameplay_coins", 0))
		"coin_runs":
			progress = int(stats.get("coin_runs", 0))
		"runs_at_least":
			progress = _count_at_least(samples, goal)
			target = goal_b
		"window_sum":
			progress = _window_sum(samples, goal_b)
			target = goal
		"dives_entered":
			progress = int(stats.get("dives_entered", 0))
		"dives_completed":
			progress = int(stats.get("dives_completed", 0))
		"dives_best":
			progress = int(stats.get("best_dives", 0))
		"dive_seconds":
			progress = int(stats.get("dive_seconds", 0))
		"lanes_total":
			progress = int(stats.get("lane_changes", 0))
		"lanes_left":
			progress = int(stats.get("lanes_left", 0))
		"lanes_right":
			progress = int(stats.get("lanes_right", 0))
		"obstacles_total":
			progress = int(stats.get("obstacles_dodged", 0))
		"obstacles_best":
			progress = int(stats.get("best_obstacles", 0))
		"mines_total":
			progress = int(stats.get("mines_passed", 0))
		"sharks_dodged":
			progress = int(stats.get("sharks_dodged", 0))
		"harpoons_dodged":
			progress = int(stats.get("harpoons_dodged", 0))
		"rocks_passed":
			progress = int(stats.get("rocks_passed", stats.get("obstacles_dodged", 0)))
		"coral_seconds":
			progress = int(stats.get("coral_seconds", 0))
		"shark_coins":
			progress = int(stats.get("shark_coins", 0))
		"coral_coins":
			progress = int(stats.get("coral_coins", 0))
		"dive_coins":
			progress = int(stats.get("dive_coins", 0))
		"harpoon_coins":
			progress = int(stats.get("harpoon_coins", 0))
		"sharks_completed":
			progress = int(stats.get("sharks_completed", 0))
		"corals_completed":
			progress = int(stats.get("corals_completed", 0))
		"harpoons_completed":
			progress = int(stats.get("harpoons_completed", 0))
		"events_completed":
			progress = int(stats.get("events_completed", 0))
		"events_variety":
			progress = int(stats.get("events_variety", event_kind_count(int(stats.get("events_mask", 0)))))
		"events_run_kinds":
			progress = int(stats.get("events_run_kinds", stats.get("best_event_kinds", 0)))
		_:
			progress = 0
	return {
		"progress": progress,
		"goal": target,
		"complete": target > 0 and progress >= target,
	}


const WAITING_LABEL := "CONNECTING"
const RESET_CONFIRM_MSEC := 30000


# Honest elapsed samples only. The live countdown uses anchored_remaining so a
# changed phone clock cannot move this value.
static func remaining_seconds(server_now: int, resets_at: int, fetched_at: int, now_unix: int) -> int:
	return maxi(0, resets_at - server_now - (now_unix - fetched_at))


static func anchored_remaining(board: Dictionary, ticks_now: int = -1) -> int:
	var server_now := int(board.get("server_now", 0))
	var resets_at := int(board.get("resets_at", 0))
	if server_now <= 0 or resets_at <= 0:
		return -1
	var now_ticks := Time.get_ticks_msec() if ticks_now < 0 else ticks_now
	var fetched := int(board.get("fetched_ticks", 0))
	if fetched <= 0:
		board["fetched_ticks"] = now_ticks
		fetched = now_ticks
	var elapsed := int((now_ticks - fetched) / 1000.0)
	if elapsed < 0:
		elapsed = 0
	return maxi(0, resets_at - server_now - elapsed)


static func confirm_retry_due(last_ticks: int, now_ticks: int) -> bool:
	if last_ticks <= 0:
		return true
	return now_ticks - last_ticks >= RESET_CONFIRM_MSEC


# One daily period keeps one Easy, Medium, and Hard assignment.
# A response for that same mission_date cannot swap the missions or
# walk progress, completion, or a claim backwards. The next period is
# accepted only after the stored reset instant, which comes from the server.
static func settle_board(current: Dictionary, incoming: Dictionary) -> Dictionary:
	if not bool(incoming.get("ok", false)):
		return current
	if not bool(current.get("ok", false)):
		return incoming.duplicate(true)
	var current_date := str(current.get("mission_date", ""))
	var incoming_date := str(incoming.get("mission_date", ""))
	if incoming_date == "":
		return current.duplicate(true)
	if current_date == "" or current_date != incoming_date:
		if incoming_date > current_date and _period_still_open(current, incoming):
			var kept := current.duplicate(true)
			var server_now := int(incoming.get("server_now", 0))
			if server_now > 0:
				kept["server_now"] = server_now
			return kept
		return incoming.duplicate(true)
	var merged := incoming.duplicate(true)
	var current_slots := _slots_map(current)
	var incoming_rows: Variant = merged.get("slots", [])
	var next_slots: Array = []
	for name in ["easy", "medium", "hard"]:
		var incoming_row := {}
		if typeof(incoming_rows) == TYPE_ARRAY:
			for row in incoming_rows:
				if typeof(row) == TYPE_DICTIONARY and str(row.get("slot", "")) == name:
					incoming_row = row
					break
		next_slots.append(_merge_slot(current_slots.get(name, {}), incoming_row, name))
	merged["slots"] = next_slots
	merged["bonus"] = _merge_bonus(current.get("bonus", {}), merged.get("bonus", {}), next_slots)
	return merged


# The mission card has one objective line per row. "COMPLETE" fits that line
# at the same glyph size as the objective. The row order is Easy, Medium, Hard.
static func completed_label(_slot: String) -> String:
	return "COMPLETE"


static func _period_still_open(current: Dictionary, incoming: Dictionary) -> bool:
	var resets_at := int(current.get("resets_at", 0))
	var server_now := int(incoming.get("server_now", 0))
	return resets_at > 0 and server_now > 0 and server_now < resets_at


static func _slots_map(board: Dictionary) -> Dictionary:
	var found := {}
	var rows: Variant = board.get("slots", [])
	if typeof(rows) != TYPE_ARRAY:
		return found
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var name := str(row.get("slot", ""))
		if name == "easy" or name == "medium" or name == "hard":
			found[name] = row
	return found


static func _merge_slot(current: Dictionary, incoming: Dictionary, slot: String) -> Dictionary:
	if current.is_empty():
		return incoming.duplicate(true) if not incoming.is_empty() else {}
	if incoming.is_empty():
		var kept_only := current.duplicate(true)
		kept_only["slot"] = slot
		return kept_only
	var current_id := int(current.get("mission_id", 0))
	var incoming_id := int(incoming.get("mission_id", 0))
	if current_id > 0 and incoming_id > 0 and current_id != incoming_id:
		var kept := current.duplicate(true)
		kept["slot"] = slot
		kept["claimed"] = bool(current.get("claimed", false)) or bool(incoming.get("claimed", false))
		kept["complete"] = bool(current.get("complete", false)) or bool(kept.get("claimed", false))
		return kept
	var row := incoming.duplicate(true)
	var goal := int(row.get("goal", current.get("goal", 0)))
	var progress := maxi(int(current.get("progress", 0)), int(row.get("progress", 0)))
	row["slot"] = slot
	row["progress"] = progress
	row["goal"] = goal
	row["complete"] = bool(current.get("complete", false)) or bool(row.get("complete", false)) or (goal > 0 and progress >= goal)
	row["claimed"] = bool(current.get("claimed", false)) or bool(row.get("claimed", false))
	if int(row.get("reward", 0)) <= 0:
		row["reward"] = int(current.get("reward", 0))
	if str(row.get("description", "")) == "":
		row["description"] = str(current.get("description", ""))
	if int(row.get("mission_id", 0)) <= 0 and current_id > 0:
		row["mission_id"] = current_id
	return row


static func _merge_bonus(current: Variant, incoming: Variant, slots: Array) -> Dictionary:
	var bonus: Dictionary = incoming.duplicate(true) if typeof(incoming) == TYPE_DICTIONARY else {}
	var previous: Dictionary = current if typeof(current) == TYPE_DICTIONARY else {}
	var claimed_slots := 0
	for row in slots:
		if typeof(row) == TYPE_DICTIONARY and bool(row.get("claimed", false)):
			claimed_slots += 1
	bonus["claimed"] = bool(previous.get("claimed", false)) or bool(bonus.get("claimed", false))
	bonus["progress"] = maxi(claimed_slots, maxi(int(previous.get("progress", 0)), int(bonus.get("progress", 0))))
	bonus["unlocked"] = bool(previous.get("unlocked", false)) or bool(bonus.get("unlocked", false)) or claimed_slots >= 3
	bonus["goal"] = 3
	if int(bonus.get("reward", 0)) <= 0:
		bonus["reward"] = int(previous.get("reward", int(REWARDS.bonus)))
	if str(bonus.get("description", "")) == "":
		bonus["description"] = str(previous.get("description", "COMPLETE ALL 3"))
	return bonus


static func progress_ratio(current: int, goal: int) -> float:
	if goal <= 0:
		return 0.0
	return clampf(float(current) / float(goal), 0.0, 1.0)


# Short labels are display-only. Catalog and database descriptions stay unchanged.
static func display_text(description: String, mission_id: int = -1) -> String:
	var mission := {}
	if mission_id > 0:
		mission = mission_by_id(mission_id)
	if mission.is_empty():
		mission = _mission_by_description(description)
	if mission.is_empty():
		return _strip_period(description)
	return short_label(mission)


static func short_label(mission: Dictionary) -> String:
	var goal := int(mission.get("goal", 0))
	var extra := int(mission.get("goal_b", 0))
	var stored := str(mission.get("description", ""))
	if stored.to_lower().contains("checkpoint"):
		return "Checkpoint %d" % goal
	match str(mission.get("rule", "")):
		"pipes_total":
			return "Pass %d %s" % [goal, _plural("Pipe", goal)]
		"pipes_best":
			return "%d %s One Run" % [goal, _plural("Pipe", goal)]
		"runs":
			return "Play %d %s" % [goal, _plural("Run", goal)]
		"survive_best":
			return "Survive %d %s" % [goal, _plural("Second", goal)]
		"coins_total":
			return "Collect %d %s" % [goal, _plural("Coin", goal)]
		"coin_runs":
			return "Coins In %d %s" % [goal, _plural("Run", goal)]
		"runs_at_least":
			return "%d %s %d %s" % [extra, _plural("Run", extra), goal, _plural("Pipe", goal)]
		"window_sum":
			return "%d %s %d %s" % [goal, _plural("Pipe", goal), extra, _plural("Run", extra)]
		"dives_entered":
			return "Enter %d %s" % [goal, _plural("Dive", goal)]
		"dives_completed":
			return "Finish %d %s" % [goal, _plural("Dive", goal)]
		"dives_best":
			return "%d %s One Run" % [goal, _plural("Dive", goal)]
		"dive_seconds":
			return "Dive %d %s" % [goal, _plural("Second", goal)]
		"lanes_total":
			return "Switch Lanes %d" % goal
		"lanes_left":
			return "Move Left %d" % goal
		"lanes_right":
			return "Move Right %d" % goal
		"obstacles_total":
			return "Dodge %d %s" % [goal, _plural("Obstacle", goal)]
		"obstacles_best":
			return "%d %s One Run" % [goal, _plural("Dodge", goal)]
		"mines_total":
			return "Pass %d %s" % [goal, _plural("Mine", goal)]
		"sharks_dodged":
			return "Dodge %d %s" % [goal, _plural("Shark", goal)]
		"harpoons_dodged":
			return "Dodge %d %s" % [goal, _plural("Harpoon", goal)]
		"rocks_passed":
			return "Pass %d %s" % [goal, _plural("Rock", goal)]
		"coral_seconds":
			return "Caverns %d %s" % [goal, _plural("Second", goal)]
		"shark_coins":
			return "%d Shark %s" % [goal, _plural("Coin", goal)]
		"coral_coins":
			return "%d Cavern %s" % [goal, _plural("Coin", goal)]
		"dive_coins":
			return "%d Dive %s" % [goal, _plural("Coin", goal)]
		"harpoon_coins":
			return "%d Harpoon %s" % [goal, _plural("Coin", goal)]
		"sharks_completed":
			return "Finish %d Shark %s" % [goal, _plural("Attack", goal)]
		"corals_completed":
			return "Finish %d %s" % [goal, _plural("Cavern", goal)]
		"harpoons_completed":
			return "Finish %d Harpoon %s" % [goal, _plural("Volley", goal)]
		"events_completed":
			return "Finish %d %s" % [goal, _plural("Event", goal)]
		"events_variety":
			return "%d Different %s" % [goal, _plural("Event", goal)]
		"events_run_kinds":
			return "%d Events One Run" % goal
		_:
			return _strip_period(stored)


static func _plural(word: String, count: int) -> String:
	if count == 1:
		return word
	return word + "s"


static func _mission_by_description(description: String) -> Dictionary:
	var key := _normalize_desc(description)
	if key.is_empty():
		return {}
	for mission in catalog():
		if _normalize_desc(str(mission.get("description", ""))) == key:
			return mission
	return {}


static func _normalize_desc(text: String) -> String:
	return _strip_period(text).to_lower()


static func _strip_period(text: String) -> String:
	var value := text.strip_edges()
	while value.ends_with("."):
		value = value.substr(0, value.length() - 1).strip_edges()
	return value


static func icon_kind(mission_id: int, description: String = "") -> String:
	var text := description.strip_edges()
	if text.is_empty():
		text = str(mission_by_id(mission_id).get("description", ""))
	var lower := text.to_lower()
	if lower.contains("checkpoint"):
		return "flag"
	var family := str(mission_by_id(mission_id).get("family", ""))
	match family:
		"total_pipes", "one_run_pipes":
			return "pipe"
		"run_count":
			return "fish"
		"survive":
			return "stopwatch"
		"earn_coins", "coin_runs":
			return "coin"
		"multi_threshold", "window_sum", "dive_lanes", "dive_left", "dive_right":
			return "medal"
		"dive_dodge", "dive_rocks":
			return "rock"
		"dive_mines":
			return "mine"
		"dive_enter", "dive_complete", "dive_one_run":
			return "fish"
		"dive_time", "coral_time":
			return "stopwatch"
		"shark_coins", "coral_coins", "dive_coins", "harpoon_coins":
			return "coin"
		"shark_dodge", "shark_complete":
			return "shark"
		"harpoon_dodge", "harpoon_complete":
			return "harpoon"
		"coral_complete":
			return "coral"
		"event_count", "event_variety", "event_one_run":
			return "events"
		_:
			if lower.contains("second"):
				return "stopwatch"
			if lower.contains("coin"):
				return "coin"
			if lower.contains("pipe"):
				return "pipe"
			if lower.contains("run"):
				return "fish"
			return "medal"


const ICON_DIR := "res://assets/ui/mission_icons/"
const ICON_FALLBACK := "mystery_mission"
const RULE_ICONS := {
	"pipes_total": "pipes",
	"runs_at_least": "pipes",
	"window_sum": "pipes",
	"pipes_best": "high_score",
	"runs": "complete_runs",
	"survive_best": "survive_x_seconds",
	"coins_total": "collect_x_coins",
	"coin_runs": "collect_coins",
	"dives_entered": "enter_deep_dive",
	"dives_completed": "complete_deep_dives",
	"lanes_total": "change_lanes",
	"lanes_left": "move_left",
	"lanes_right": "move_right",
	"obstacles_total": "rock",
	"obstacles_best": "rock",
	"mines_total": "mine",
	"dives_best": "survive_without_hitting",
	"dive_seconds": "dive_timer",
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

static var _icon_textures: Dictionary = {}
static var _icon_warnings: Dictionary = {}


static func icon_file(mission_id: int) -> String:
	var mission := mission_by_id(mission_id)
	var rule := str(mission.get("rule", ""))
	if mission.is_empty() or not RULE_ICONS.has(rule):
		if mission_id > 0 and not _icon_warnings.has(mission_id):
			_icon_warnings[mission_id] = true
			push_warning("Daily Missions has no icon for mission %d (rule '%s'). Using mystery_mission." % [mission_id, rule])
		return ICON_FALLBACK
	return str(RULE_ICONS[rule])


static func icon_texture(mission_id: int) -> Texture2D:
	var file := icon_file(mission_id)
	if _icon_textures.has(file):
		return _icon_textures[file]
	var path := ICON_DIR + file + ".png"
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	if texture == null:
		push_warning("Daily Missions icon file is missing: %s" % path)
		if file != ICON_FALLBACK and ResourceLoader.exists(ICON_DIR + ICON_FALLBACK + ".png"):
			texture = load(ICON_DIR + ICON_FALLBACK + ".png") as Texture2D
	_icon_textures[file] = texture
	return texture


static func format_countdown(seconds: int) -> String:
	var left := maxi(0, seconds)
	var hours := int(left / 3600)
	var minutes := int((left % 3600) / 60)
	var secs := int(left % 60)
	return "RESETS IN %02d:%02d:%02d" % [hours, minutes, secs]


static func _pick(date_key: String, tier: String, recent_ids: Array, used_families: Array) -> Dictionary:
	var enabled: Array = []
	var fresh: Array = []
	for mission in catalog():
		if str(mission.get("tier", "")) != tier or not bool(mission.get("enabled", false)):
			continue
		enabled.append(mission)
		if not recent_ids.has(int(mission.get("id", 0))):
			fresh.append(mission)
	var pool: Array = fresh if not fresh.is_empty() else enabled
	var preferred: Array = []
	for mission in pool:
		if not used_families.has(str(mission.get("family", ""))):
			preferred.append(mission)
	if not preferred.is_empty():
		pool = preferred
	if pool.is_empty():
		return {}
	var index := mission_index(date_key + "|" + tier, pool.size())
	return pool[index]


static func _count_at_least(samples: Array, threshold: int) -> int:
	var count := 0
	for value in samples:
		if int(value) >= threshold:
			count += 1
	return count


static func _window_sum(samples: Array, max_len: int) -> int:
	var count := samples.size()
	if count == 0 or max_len <= 0:
		return 0
	var best := 0
	var width := 1
	while width <= mini(max_len, count):
		var start := 0
		while start <= count - width:
			var total := 0
			for offset in width:
				total += int(samples[start + offset])
			if total > best:
				best = total
			start += 1
		width += 1
	return best


static func _build_catalog() -> Array:
	return [
		_m(1, "easy", "total_pipes", "Pass 10 pipes total.", 5, "pipes_total", 10, 0, true),
		_m(2, "easy", "total_pipes", "Pass 25 pipes total.", 5, "pipes_total", 25, 0, true),
		_m(3, "easy", "one_run_pipes", "Pass 10 pipes in one run.", 5, "pipes_best", 10, 0, true),
		_m(4, "easy", "run_count", "Complete 3 runs.", 5, "runs", 3, 0, true),
		_m(5, "easy", "run_count", "Complete 5 runs.", 5, "runs", 5, 0, true),
		_m(6, "easy", "one_run_pipes", "Reach checkpoint 5.", 5, "pipes_best", 5, 0, false),
		_m(7, "easy", "survive", "Survive 30 seconds in one run.", 5, "survive_best", 30, 0, true),
		_m(8, "easy", "earn_coins", "Earn 50 coins through normal gameplay.", 5, "coins_total", 50, 0, true),
		_m(9, "easy", "earn_coins", "Earn 100 coins through normal gameplay.", 5, "coins_total", 100, 0, true),
		_m(10, "easy", "coin_runs", "Collect coins in 3 separate runs.", 5, "coin_runs", 3, 0, true),
		_m(11, "easy", "multi_threshold", "Pass at least 5 pipes in 3 different runs.", 5, "runs_at_least", 5, 3, true),
		_m(12, "easy", "one_run_pipes", "Reach 5 pipes in one run.", 5, "pipes_best", 5, 0, true),
		_m(13, "easy", "one_run_pipes", "Reach 10 pipes in one run.", 5, "pipes_best", 10, 0, false),
		_m(14, "easy", "total_pipes", "Pass 15 pipes total.", 5, "pipes_total", 15, 0, true),
		_m(15, "easy", "multi_threshold", "Complete 2 runs with at least 5 pipes each.", 5, "runs_at_least", 5, 2, true),
		_m(16, "medium", "total_pipes", "Pass 50 pipes total.", 10, "pipes_total", 50, 0, true),
		_m(17, "medium", "total_pipes", "Pass 75 pipes total.", 10, "pipes_total", 75, 0, true),
		_m(18, "medium", "total_pipes", "Pass 100 pipes total.", 10, "pipes_total", 100, 0, true),
		_m(19, "medium", "one_run_pipes", "Pass 25 pipes in one run.", 10, "pipes_best", 25, 0, true),
		_m(20, "medium", "one_run_pipes", "Pass 40 pipes in one run.", 10, "pipes_best", 40, 0, true),
		_m(21, "medium", "run_count", "Complete 10 runs.", 10, "runs", 10, 0, true),
		_m(22, "medium", "run_count", "Complete 15 runs.", 10, "runs", 15, 0, true),
		_m(23, "medium", "one_run_pipes", "Reach checkpoint 10.", 10, "pipes_best", 10, 0, false),
		_m(24, "medium", "survive", "Survive 60 seconds in one run.", 10, "survive_best", 60, 0, true),
		_m(25, "medium", "survive", "Survive 90 seconds in one run.", 10, "survive_best", 90, 0, true),
		_m(26, "medium", "earn_coins", "Earn 250 coins through normal gameplay.", 10, "coins_total", 250, 0, true),
		_m(27, "medium", "coin_runs", "Collect coins in 5 separate runs.", 10, "coin_runs", 5, 0, true),
		_m(28, "medium", "multi_threshold", "Pass at least 10 pipes in 3 different runs.", 10, "runs_at_least", 10, 3, true),
		_m(29, "medium", "multi_threshold", "Reach 15 pipes in 2 different runs.", 10, "runs_at_least", 15, 2, true),
		_m(30, "medium", "window_sum", "Pass 50 pipes across no more than 3 runs.", 10, "window_sum", 50, 3, true),
		_m(31, "hard", "total_pipes", "Pass 150 pipes total.", 20, "pipes_total", 150, 0, true),
		_m(32, "hard", "total_pipes", "Pass 200 pipes total.", 20, "pipes_total", 200, 0, true),
		_m(33, "hard", "one_run_pipes", "Pass 50 pipes in one run.", 20, "pipes_best", 50, 0, true),
		_m(34, "hard", "one_run_pipes", "Pass 75 pipes in one run.", 20, "pipes_best", 75, 0, true),
		_m(35, "hard", "one_run_pipes", "Pass 100 pipes in one run.", 20, "pipes_best", 100, 0, false),
		_m(36, "hard", "one_run_pipes", "Pass 125 pipes in one run.", 20, "pipes_best", 125, 0, false),
		_m(37, "hard", "one_run_pipes", "Pass 150 pipes in one run.", 20, "pipes_best", 150, 0, false),
		_m(38, "hard", "run_count", "Complete 20 runs.", 20, "runs", 20, 0, true),
		_m(39, "hard", "one_run_pipes", "Reach checkpoint 20.", 20, "pipes_best", 20, 0, true),
		_m(40, "hard", "survive", "Survive 120 seconds in one run.", 20, "survive_best", 120, 0, true),
		_m(41, "hard", "survive", "Survive 180 seconds in one run.", 20, "survive_best", 180, 0, true),
		_m(42, "hard", "earn_coins", "Earn 500 coins through normal gameplay.", 20, "coins_total", 500, 0, true),
		_m(43, "hard", "multi_threshold", "Pass at least 20 pipes in 3 different runs.", 20, "runs_at_least", 20, 3, true),
		_m(44, "hard", "multi_threshold", "Reach 25 pipes in 2 different runs.", 20, "runs_at_least", 25, 2, true),
		_m(45, "hard", "window_sum", "Pass 100 pipes across no more than 5 runs.", 20, "window_sum", 100, 5, true),
		_m(46, "easy", "dive_enter", "Deep Diver: enter a dive.", 5, "dives_entered", 1, 0, true),
		_m(47, "easy", "dive_lanes", "First Splash: switch lanes 10 times.", 5, "lanes_total", 10, 0, true),
		_m(48, "easy", "dive_time", "Into the Abyss: spend 20 seconds diving.", 5, "dive_seconds", 20, 0, true),
		_m(49, "easy", "dive_left", "Side Stepper: move left 10 times.", 5, "lanes_left", 10, 0, true),
		_m(50, "easy", "dive_enter", "Deep Traveler: enter 2 dives.", 5, "dives_entered", 2, 0, true),
		_m(51, "easy", "dive_dodge", "Quick Fins: dodge 5 obstacles.", 5, "obstacles_total", 5, 0, true),
		_m(52, "easy", "dive_right", "Right Turn: move right 10 times.", 5, "lanes_right", 10, 0, true),
		_m(53, "easy", "dive_time", "Warm Up: spend 10 seconds diving.", 5, "dive_seconds", 10, 0, true),
		_m(54, "easy", "dive_dodge", "Light Dodge: dodge 3 obstacles.", 5, "obstacles_total", 3, 0, true),
		_m(55, "easy", "dive_complete", "Surface: finish a dive.", 5, "dives_completed", 1, 0, true),
		_m(56, "easy", "dive_lanes", "Little Nudge: switch lanes 5 times.", 5, "lanes_total", 5, 0, true),
		_m(57, "easy", "dive_left", "Port Side: move left 5 times.", 5, "lanes_left", 5, 0, true),
		_m(58, "easy", "dive_right", "Starboard: move right 5 times.", 5, "lanes_right", 5, 0, true),
		_m(59, "easy", "dive_dodge", "Clear Path: dodge 8 obstacles.", 5, "obstacles_total", 8, 0, true),
		_m(60, "easy", "dive_time", "Hold Breath: spend 15 seconds diving.", 5, "dive_seconds", 15, 0, true),
		_m(61, "medium", "dive_dodge", "Close Call: dodge 15 obstacles.", 10, "obstacles_total", 15, 0, true),
		_m(62, "medium", "dive_enter", "Deep Explorer: enter 3 dives.", 10, "dives_entered", 3, 0, true),
		_m(63, "medium", "dive_dodge", "Slippery Fish: dodge 30 obstacles.", 10, "obstacles_total", 30, 0, true),
		_m(64, "medium", "dive_lanes", "Ocean Navigator: switch lanes 30 times.", 10, "lanes_total", 30, 0, true),
		_m(65, "medium", "dive_complete", "Deep Survivor: finish 2 dives.", 10, "dives_completed", 2, 0, true),
		_m(66, "medium", "dive_mines", "Mine Dodger: pass 5 mines.", 10, "mines_total", 5, 0, true),
		_m(67, "medium", "dive_time", "Deep Breath: spend 40 seconds diving.", 10, "dive_seconds", 40, 0, true),
		_m(68, "medium", "dive_left", "Left Current: move left 20 times.", 10, "lanes_left", 20, 0, true),
		_m(69, "medium", "dive_right", "Right Current: move right 20 times.", 10, "lanes_right", 20, 0, true),
		_m(70, "medium", "dive_enter", "Return Trip: enter 4 dives.", 10, "dives_entered", 4, 0, true),
		_m(71, "medium", "dive_dodge", "Steady Weave: dodge 20 obstacles.", 10, "obstacles_total", 20, 0, true),
		_m(72, "medium", "dive_mines", "Mine Watch: pass 3 mines.", 10, "mines_total", 3, 0, true),
		_m(73, "medium", "dive_lanes", "Lane Hopper: switch lanes 20 times.", 10, "lanes_total", 20, 0, true),
		_m(74, "medium", "dive_time", "One Minute: spend 60 seconds diving.", 10, "dive_seconds", 60, 0, true),
		_m(75, "medium", "dive_mines", "Mine Line: pass 8 mines.", 10, "mines_total", 8, 0, true),
		_m(76, "hard", "dive_complete", "Survivor of the Deep: finish 3 dives.", 20, "dives_completed", 3, 0, true),
		_m(77, "hard", "dive_complete", "Depth Master: finish 4 dives.", 20, "dives_completed", 4, 0, true),
		_m(78, "hard", "dive_one_run", "Untouchable: finish 2 dives in one run.", 20, "dives_best", 2, 0, true),
		_m(79, "hard", "dive_dodge", "Danger Below: dodge 60 obstacles.", 20, "obstacles_total", 60, 0, true),
		_m(80, "hard", "dive_lanes", "Master Navigator: switch lanes 75 times.", 20, "lanes_total", 75, 0, true),
		_m(81, "hard", "dive_mines", "Minefield Expert: pass 15 mines.", 20, "mines_total", 15, 0, true),
		_m(82, "hard", "dive_dodge", "Wide Berth: dodge 45 obstacles.", 20, "obstacles_total", 45, 0, true),
		_m(83, "hard", "dive_lanes", "Swift Fins: switch lanes 50 times.", 20, "lanes_total", 50, 0, true),
		_m(84, "hard", "dive_mines", "Mine Course: pass 10 mines.", 20, "mines_total", 10, 0, true),
		_m(85, "hard", "dive_time", "Stay Down: spend 80 seconds diving.", 20, "dive_seconds", 80, 0, true),
		_m(86, "hard", "dive_left", "Port Master: move left 35 times.", 20, "lanes_left", 35, 0, true),
		_m(87, "hard", "dive_right", "Starboard Master: move right 35 times.", 20, "lanes_right", 35, 0, true),
		_m(88, "hard", "dive_enter", "Frequent Diver: enter 6 dives.", 20, "dives_entered", 6, 0, true),
		_m(89, "hard", "dive_dodge", "Full Course: dodge 18 obstacles in one run.", 20, "obstacles_best", 18, 0, true),
		_m(90, "hard", "dive_enter", "Five Down: enter 5 dives.", 20, "dives_entered", 5, 0, true),
		_m(91, "easy", "shark_dodge", "Dodge 4 sharks.", 5, "sharks_dodged", 4, 0, true),
		_m(92, "easy", "harpoon_dodge", "Dodge 6 harpoons.", 5, "harpoons_dodged", 6, 0, true),
		_m(93, "easy", "dive_rocks", "Pass 6 Deep Dive rocks.", 5, "rocks_passed", 6, 0, true),
		_m(94, "easy", "coral_time", "Survive 8 seconds in Coral Caverns.", 5, "coral_seconds", 8, 0, true),
		_m(95, "easy", "shark_coins", "Collect 2 coins in Shark Attack.", 5, "shark_coins", 2, 0, true),
		_m(96, "easy", "coral_coins", "Collect 3 coins in Coral Caverns.", 5, "coral_coins", 3, 0, true),
		_m(97, "easy", "dive_coins", "Collect 2 coins in a Deep Dive.", 5, "dive_coins", 2, 0, true),
		_m(98, "easy", "harpoon_coins", "Collect 2 coins during Harpoon.", 5, "harpoon_coins", 2, 0, true),
		_m(99, "easy", "shark_complete", "Survive a Shark Attack.", 5, "sharks_completed", 1, 0, true),
		_m(100, "easy", "coral_complete", "Survive Coral Caverns.", 5, "corals_completed", 1, 0, true),
		_m(101, "easy", "harpoon_complete", "Survive a Harpoon volley.", 5, "harpoons_completed", 1, 0, true),
		_m(102, "easy", "event_count", "Complete 3 events.", 5, "events_completed", 3, 0, true),
		_m(103, "easy", "event_variety", "Complete 2 different events.", 5, "events_variety", 2, 0, true),
		_m(104, "medium", "shark_dodge", "Dodge 12 sharks.", 10, "sharks_dodged", 12, 0, true),
		_m(105, "medium", "harpoon_dodge", "Dodge 18 harpoons.", 10, "harpoons_dodged", 18, 0, true),
		_m(106, "medium", "dive_rocks", "Pass 16 Deep Dive rocks.", 10, "rocks_passed", 16, 0, true),
		_m(107, "medium", "coral_time", "Survive 20 seconds in Coral Caverns.", 10, "coral_seconds", 20, 0, true),
		_m(108, "medium", "shark_coins", "Collect 6 coins in Shark Attack.", 10, "shark_coins", 6, 0, true),
		_m(109, "medium", "coral_coins", "Collect 8 coins in Coral Caverns.", 10, "coral_coins", 8, 0, true),
		_m(110, "medium", "dive_coins", "Collect 6 coins in Deep Dives.", 10, "dive_coins", 6, 0, true),
		_m(111, "medium", "harpoon_coins", "Collect 6 coins during Harpoon.", 10, "harpoon_coins", 6, 0, true),
		_m(112, "medium", "shark_complete", "Survive 2 Shark Attacks.", 10, "sharks_completed", 2, 0, true),
		_m(113, "medium", "coral_complete", "Survive Coral Caverns twice.", 10, "corals_completed", 2, 0, true),
		_m(114, "medium", "harpoon_complete", "Survive 3 Harpoon volleys.", 10, "harpoons_completed", 3, 0, true),
		_m(115, "medium", "event_count", "Complete 8 events.", 10, "events_completed", 8, 0, true),
		_m(116, "medium", "event_variety", "Complete 3 different events.", 10, "events_variety", 3, 0, true),
		_m(117, "medium", "event_one_run", "Complete 2 different events in one run.", 10, "events_run_kinds", 2, 0, true),
		_m(118, "hard", "shark_dodge", "Dodge 24 sharks.", 20, "sharks_dodged", 24, 0, true),
		_m(119, "hard", "harpoon_dodge", "Dodge 36 harpoons.", 20, "harpoons_dodged", 36, 0, true),
		_m(120, "hard", "dive_rocks", "Pass 36 Deep Dive rocks.", 20, "rocks_passed", 36, 0, true),
		_m(121, "hard", "coral_time", "Survive 40 seconds in Coral Caverns.", 20, "coral_seconds", 40, 0, true),
		_m(122, "hard", "shark_coins", "Collect 12 coins in Shark Attack.", 20, "shark_coins", 12, 0, true),
		_m(123, "hard", "coral_coins", "Collect 16 coins in Coral Caverns.", 20, "coral_coins", 16, 0, true),
		_m(124, "hard", "dive_coins", "Collect 12 coins in Deep Dives.", 20, "dive_coins", 12, 0, true),
		_m(125, "hard", "harpoon_coins", "Collect 12 coins during Harpoon.", 20, "harpoon_coins", 12, 0, true),
		_m(126, "hard", "shark_complete", "Survive 4 Shark Attacks.", 20, "sharks_completed", 4, 0, true),
		_m(127, "hard", "coral_complete", "Survive Coral Caverns 4 times.", 20, "corals_completed", 4, 0, true),
		_m(128, "hard", "harpoon_complete", "Survive 6 Harpoon volleys.", 20, "harpoons_completed", 6, 0, true),
		_m(129, "hard", "event_count", "Complete 16 events.", 20, "events_completed", 16, 0, true),
		_m(130, "hard", "event_variety", "Complete all four different events.", 20, "events_variety", 4, 0, true),
		_m(131, "hard", "event_one_run", "Complete all four events in one run.", 20, "events_run_kinds", 4, 0, true),
	]


static func _m(id: int, tier: String, family: String, description: String, reward: int, rule: String, goal: int, goal_b: int, enabled: bool) -> Dictionary:
	return {
		"id": id,
		"tier": tier,
		"family": family,
		"description": description,
		"reward": reward,
		"rule": rule,
		"goal": goal,
		"goal_b": goal_b,
		"enabled": enabled,
	}
