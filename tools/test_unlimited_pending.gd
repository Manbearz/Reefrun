extends SceneTree

# Pending Unlimited scores stay inside the weekly and monthly boards they were earned on.
# Godot --headless --path . --script res://tools/test_unlimited_pending.gd

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var session := root.get_node("GameSession")
	var sunday := DailyChallenge.unix_utc(2026, 12, 27, 15)
	var monday := DailyChallenge.unix_utc(2026, 12, 28, 0)
	var january := DailyChallenge.unix_utc(2027, 1, 1, 0)
	_check("sunday_week_is_prior_monday", session.unlimited_week_key(sunday) == "2026-12-21", session.unlimited_week_key(sunday))
	_check("monday_starts_new_week", session.unlimited_week_key(monday) == "2026-12-28", session.unlimited_week_key(monday))
	_check("january_month", session.unlimited_month_key(january) == "2027-01", session.unlimited_month_key(january))
	_check("december_month", session.unlimited_month_key(sunday) == "2026-12", session.unlimited_month_key(sunday))

	session.pending_unlimited_score = 0
	session.pending_unlimited_terminal = false
	session.remember_pending_unlimited(40, "EEL", "run-pending-1")
	_check("same_period_stays_queued", session.has_pending_unlimited() and session.pending_unlimited_week == session.unlimited_week_key() and session.pending_unlimited_month == session.unlimited_month_key() and session.pending_unlimited_run_id == "run-pending-1")

	session.pending_unlimited_week = "2026-12-21"
	session.pending_unlimited_month = session.unlimited_month_key()
	if session.unlimited_week_key() == "2026-12-21":
		session.pending_unlimited_week = "2026-12-14"
	_check("earlier_week_stops_retry", not session.has_pending_unlimited() and session.pending_unlimited_terminal)

	session.remember_pending_unlimited(44, "EEL", "run-pending-2")
	session.pending_unlimited_month = "2026-11"
	if session.unlimited_month_key() == "2026-11":
		session.pending_unlimited_month = "2026-10"
	_check("earlier_month_stops_retry", not session.has_pending_unlimited() and session.pending_unlimited_terminal)

	session.clear_pending_unlimited_if(44)
	_check("cleared_queue_is_empty", session.pending_unlimited_score == 0 and session.pending_unlimited_week == "" and not session.has_pending_unlimited())
	print("[unlimited-pending] failed=%d" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[unlimited-pending] ok %s" % name)
		return
	_failed += 1
	print("[unlimited-pending] FAIL %s %s" % [name, detail])
