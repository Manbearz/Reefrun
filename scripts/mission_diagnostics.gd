extends RefCounted

# TEMPORARY mission tracking diagnostics for development and TestFlight.
# Set TESTFLIGHT_PANEL to false before any App Store submission.
# Read only: it records what the mission pipeline does and changes nothing.
const TESTFLIGHT_PANEL := true

const BEST_RULES := ["pipes_best", "survive_best", "dives_best", "obstacles_best", "events_run_kinds"]
const KIND_RULES := {
	"pipe passed": ["pipes_total", "pipes_best", "runs_at_least", "window_sum"],
	"pipe coin": ["coins_total", "coin_runs"],
	"shark coin": ["shark_coins", "coins_total", "coin_runs"],
	"harpoon coin": ["harpoon_coins", "coins_total", "coin_runs"],
	"coral coin": ["coral_coins", "coins_total", "coin_runs"],
	"dive coin": ["dive_coins", "coins_total", "coin_runs"],
	"Harpoon survived": ["harpoons_completed", "events_completed", "events_variety", "events_run_kinds"],
	"Deep Dive survived": ["dives_completed", "dives_best", "events_completed", "events_variety", "events_run_kinds"],
	"Shark Attack survived": ["sharks_completed", "events_completed", "events_variety", "events_run_kinds"],
	"Coral Caverns survived": ["corals_completed", "events_completed", "events_variety", "events_run_kinds"],
}

static var _enabled := -1
static var run := {}
static var last_action := "none yet"
static var last_match := ""
static var last_save := "no run has ended this launch"
static var last_request := "none yet"
static var last_error := "none"
static var last_sync := "never this launch"
static var remote_slots: Array = []
static var overwrite := "no server board applied this launch"
static var standing := {}

const CROWN_ORDER := ["", "bronze", "silver", "gold"]


static func standing_started(total: int, loaded: int, mode: String) -> void:
	if not enabled():
		return
	standing = {
		"mode": mode, "total": total, "loaded": loaded, "surviving": total,
		"crown": "bronze", "best": "bronze", "expected": 0, "awarded": 0, "done": false,
	}


# surviving counts the local fish, so 1 means it is the last one.
static func standing_count(surviving: int, crown: String) -> void:
	if not enabled() or standing.is_empty() or bool(standing.done):
		return
	standing.surviving = surviving
	standing.crown = crown
	if CROWN_ORDER.find(crown) > CROWN_ORDER.find(standing.best):
		standing.best = crown


static func standing_finished(surviving: int, crown: String, expected: int, awarded: int) -> void:
	if not enabled() or standing.is_empty():
		return
	standing_count(surviving, crown)
	standing.expected = expected
	standing.awarded = awarded
	standing.done = true


static func standing_lines() -> String:
	if standing.is_empty():
		return "Fish standing: no run this launch"
	return "\n".join([
		"Fish standing (%s run, %s):" % [standing.mode, "at your finish" if standing.done else "not finished"],
		"  total %d, surviving %d (you included), eliminated %d" % [standing.total, standing.surviving, int(standing.total) - int(standing.surviving)],
		"  competitors loaded %d of %d" % [standing.loaded, int(standing.total) - 1],
		"  crown %s, best %s" % [standing.crown, standing.best],
		"  bonus expected %d, awarded %d" % [standing.expected, standing.awarded],
	])


static var ghost_fetch := {}
static var ghost_field := {}
static var ghost_saved := "no run finished this launch"


static func ghosts_fetched(status: String, received: int, compatible: int) -> void:
	if not enabled():
		return
	ghost_fetch = {"status": status, "received": received, "compatible": compatible}


static func ghosts_spawned(recorded: int, simulated: int, sprites: int, replaced: int) -> void:
	if not enabled():
		return
	ghost_field = {"recorded": recorded, "simulated": simulated, "sprites": sprites, "replaced": replaced}


static func ghost_upload(text: String) -> void:
	if not enabled():
		return
	ghost_saved = text


static func ghost_lines() -> String:
	var out := PackedStringArray(["Ghosts:"])
	if ghost_fetch.is_empty():
		out.append("  server request: none this launch (only a scored online Daily asks)")
		out.append("  recordings requested 0, received 0, compatible 0, incompatible 0")
	else:
		out.append("  server request: %s" % ghost_fetch.status)
		out.append("  recordings requested up to 12, received %d, compatible %d, incompatible %d" % [ghost_fetch.received, ghost_fetch.compatible, int(ghost_fetch.received) - int(ghost_fetch.compatible)])
	if ghost_field.is_empty():
		out.append("  no field spawned yet")
	else:
		out.append("  recorded ghosts spawned %d, simulated fish spawned %d" % [ghost_field.recorded, ghost_field.simulated])
		out.append("  drawn as sprites %d, wrong-course replaced %d" % [ghost_field.sprites, ghost_field.replaced])
	out.append("  this run's recording: %s" % ghost_saved)
	return "\n".join(out)


static func enabled() -> bool:
	if _enabled < 0:
		var on := EventLab.allowed()
		if not on and TESTFLIGHT_PANEL and OS.has_feature("ios"):
			# TestFlight carries a sandbox receipt. A store install carries "receipt".
			var container := OS.get_user_data_dir().get_base_dir()
			on = not FileAccess.file_exists(container.path_join("StoreKit/receipt"))
		_enabled = 1 if on else 0
	return _enabled == 1


static func mask(id: String) -> String:
	var clean := id.strip_edges()
	if clean == "":
		return "none"
	if clean.length() <= 8:
		return clean.left(2) + "..."
	return "%s...%s" % [clean.left(4), clean.right(4)]


static func _clock() -> String:
	return Time.get_time_string_from_system()


static func _slots(board: Dictionary) -> Array:
	var rows: Variant = board.get("slots", [])
	return (rows as Array).duplicate(true) if typeof(rows) == TYPE_ARRAY else []


static func run_started(run_id: String, tracked: bool, mode: String, board: Dictionary) -> void:
	if not enabled():
		return
	run = {
		"id": run_id, "tracked": tracked, "mode": mode, "start": _slots(board),
		"pipes": 0, "seconds": 0, "coins": 0, "facts": {},
	}
	last_action = "run started (%s)" % mode
	last_match = "" if tracked else "This run is NOT tracked (practice or test run)."


static func action(kind: String, pipes: int, seconds: int, coins: int, facts: Dictionary) -> void:
	if not enabled() or run.is_empty():
		return
	var before := run.duplicate(true)
	run["pipes"] = pipes
	run["seconds"] = seconds
	run["coins"] = coins
	run["facts"] = facts
	last_action = "%s at %s (run: %d pipes, %d coins)" % [kind, _clock(), pipes, coins]
	if not bool(run.get("tracked", false)):
		return
	var hits := PackedStringArray()
	for slot in run.get("start", []):
		var mission := DailyMissions.mission_by_id(int(slot.get("mission_id", 0)))
		var rule := str(mission.get("rule", ""))
		if not (KIND_RULES.get(kind, []) as Array).has(rule):
			continue
		hits.append("%s [%s] this run %d -> %d" % [
			slot.get("slot", "?"), rule, _run_value(mission, before), _run_value(mission, run)])
	last_match = "MATCHES " + "; ".join(hits) if not hits.is_empty() else "matches no active mission"


static func _run_value(mission: Dictionary, source: Dictionary) -> int:
	var facts: Dictionary = source.get("facts", {})
	var pipes := int(source.get("pipes", 0))
	var coins := int(source.get("coins", 0))
	var stats := facts.duplicate()
	stats.merge({
		"pipes_total": pipes, "best_pipes": pipes, "runs": 1, "run_pipes": [pipes],
		"best_seconds": int(source.get("seconds", 0)), "gameplay_coins": coins,
		"coin_runs": 1 if coins > 0 else 0,
		"best_dives": int(facts.get("dives_completed", 0)),
		"obstacles_dodged": int(facts.get("obstacles", 0)),
		"best_obstacles": int(facts.get("obstacles", 0)),
		"mines_passed": int(facts.get("mines", 0)),
	}, true)
	return int(DailyMissions.evaluate(str(mission.get("rule", "")), int(mission.get("goal", 0)), int(mission.get("goal_b", 0)), stats).get("progress", 0))


static func saved(text: String) -> void:
	if not enabled():
		return
	last_save = "%s at %s" % [text, _clock()]


static func request(text: String) -> void:
	if not enabled():
		return
	last_request = "%s at %s" % [text, _clock()]


static func error(text: String) -> void:
	if not enabled():
		return
	last_error = "%s at %s" % [text, _clock()]


static func board_applied(previous: Dictionary, incoming: Dictionary, merged: Dictionary) -> void:
	if not enabled():
		return
	remote_slots = _slots(incoming)
	last_sync = "%s (server mission day %s)" % [_clock(), incoming.get("mission_date", "?")]
	var notes := PackedStringArray()
	if str(previous.get("mission_date", "")) not in ["", str(incoming.get("mission_date", ""))]:
		notes.append("new mission day replaced the cached board")
	for after in _slots(merged):
		for server in remote_slots:
			if str(server.get("slot", "")) != str(after.get("slot", "")):
				continue
			if int(after.get("progress", 0)) != int(server.get("progress", 0)) or int(after.get("mission_id", 0)) != int(server.get("mission_id", 0)):
				notes.append("%s: phone keeps %d, server says %d" % [after.get("slot", "?"), int(after.get("progress", 0)), int(server.get("progress", 0))])
	overwrite = "no (screen matches server)" if notes.is_empty() else "; ".join(notes)


static func _slot_lines(rows: Array) -> String:
	if rows.is_empty():
		return "  (none)"
	var lines := PackedStringArray()
	for slot in rows:
		var mission := DailyMissions.mission_by_id(int(slot.get("mission_id", 0)))
		lines.append("  %s #%d [%s] %d/%d%s" % [
			slot.get("slot", "?"), int(slot.get("mission_id", 0)), mission.get("rule", "unknown"),
			int(slot.get("progress", 0)), int(slot.get("goal", 0)),
			" done" if bool(slot.get("complete", false)) else ""])
	return "\n".join(lines)


static func report(session: Node, backend: Node) -> String:
	var auth = backend.auth
	var uid := str(auth.user_id) if auth != null else ""
	var status := "no auth"
	if auth != null:
		if auth.identity_mismatch:
			status = "BLOCKED: session and saved profile are different players"
		elif auth.has_session():
			status = "signed in" if backend.has_usable_session() else "signed in, token needs refresh"
		else:
			status = "not signed in"
	var mine := 0
	var other := 0
	for row in session.pending_mission_runs:
		var owner := str(row.get("player_id", ""))
		if owner == "" or owner.begins_with("local_") or owner == uid:
			mine += 1
		else:
			other += 1
	var this_run := "  (no run this launch)"
	if not run.is_empty():
		var lines := PackedStringArray()
		lines.append("  %d pipes, %d coins, %ds, tracked=%s" % [run.pipes, run.coins, run.seconds, run.tracked])
		for slot in run.get("start", []):
			var mission := DailyMissions.mission_by_id(int(slot.get("mission_id", 0)))
			var now := "?"
			for current in _slots(session.mission_board):
				if str(current.get("slot", "")) == str(slot.get("slot", "")):
					now = str(int(current.get("progress", 0)))
			lines.append("  %s: before run %d, this run %s%d, now %s" % [
				slot.get("slot", "?"), int(slot.get("progress", 0)),
				"best " if str(mission.get("rule", "")) in BEST_RULES else "+", _run_value(mission, run), now])
		this_run = "\n".join(lines)
	return "\n".join([
		standing_lines(),
		ghost_lines(),
		"Stored in: Supabase (phone keeps a cached copy and an upload queue)",
		"Player: %s   session: %s" % [mask(str(session.player_id)), mask(uid)],
		"Supabase: %s, %s" % ["configured" if backend.is_configured() else "NOT configured", status],
		"Mission day: %s" % session.mission_board.get("mission_date", "no board"),
		"Phone board:", _slot_lines(_slots(session.mission_board)),
		"Server board (last reply):", _slot_lines(remote_slots),
		"Last action: %s" % last_action,
		"  %s" % (last_match if last_match != "" else "-"),
		"Last run (before / added / now):", this_run,
		"Save: %s" % last_save,
		"Upload queue: %d waiting, %d owned by another player, %d held" % [mine, other, session.pending_mission_hold.size()],
		"Last Supabase call: %s" % last_request,
		"Last error: %s" % last_error,
		"Last sync: %s" % last_sync,
		"Overwriting progress: %s" % overwrite,
	])
