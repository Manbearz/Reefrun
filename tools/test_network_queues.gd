extends SceneTree

# Fault injection for ghost uploads, mission queue bounds, and Daily finalize
# recovery. The HTTP client is replaced. No production request is made.

const GhostRunScript := preload("res://scripts/ghost_run.gd")
const GhostBankScript := preload("res://scripts/ghost_bank.gd")
const DailyMissionsScript := preload("res://scripts/daily_missions.gd")
const DailyChallengeScript := preload("res://scripts/daily_challenge.gd")
const StoreScript := preload("res://scripts/atomic_config_store.gd")

var _failed := 0
var _passed := 0


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session = root.get_node("GameSession")
	var backend = root.get_node("Backend")
	var net := FakeNet.new()
	if backend._client != null and backend._client.has_method("cancel"):
		backend._client.cancel()
	backend._client = net
	for _i in 8:
		while backend._busy or backend._mission_busy or backend._finalize_running or backend._followup_busy or backend._ghost_flushing:
			await process_frame
		await process_frame
	backend._mission_flush_again = false
	session.pending_mission_runs = []
	session.pending_mission_hold = []
	_check("swim_interval_unchanged", session.SWIM_SAVE_MSEC == 2500)
	_check("physics_unchanged", int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")) == 60 and bool(ProjectSettings.get_setting("physics/common/physics_interpolation")))
	_test_mission_bounds(session)
	_test_ghost_files()
	await _test_ghost_queue(session, backend, net)
	await _test_missions_and_finalize(session, backend)
	await _test_retry_edges(session, backend)
	_test_save_cost(session)
	GhostBankScript.fault = ""
	StoreScript.fault = ""
	session._profile_hold = false
	print("[queue] scenarios=%d passed=%d failed=%d" % [_passed + _failed, _passed, _failed])
	print("[queue] %s" % ("ok=true" if _failed == 0 else "ok=false"))
	quit(0 if _failed == 0 else 1)


func _test_mission_bounds(session) -> void:
	session.pending_mission_runs = []
	session.pending_mission_hold = []
	session.mission_runs_refused = 0
	session.player_id = "player-queue-a"
	session.match_mode = session.MODE_UNLIMITED
	session.practice_daily = false
	for i in DailyMissionsScript.MAX_PENDING_RUNS:
		session.remember_mission_run("run-a-%04d" % i, 4, 10, 0, {}, false)
	_check("mission_queue_stops_at_40", session.pending_mission_runs.size() == 40)
	var oldest := str(session.pending_mission_runs[0].get("id", ""))
	session.remember_mission_run("run-hold-0001", 4, 10, 0, {}, false)
	_check(
		"mission_full_keeps_oldest",
		oldest == str(session.pending_mission_runs[0].get("id", ""))
		and session.pending_mission_runs.size() == 40
		and session.pending_mission_hold.size() == 1
		and str(session.pending_mission_hold[0].get("id", "")) == "run-hold-0001"
	)
	var stamped := str(session.pending_mission_runs[0].get("mission_date", ""))
	var eastern := DailyChallengeScript.challenge_date_from_unix(int(Time.get_unix_time_from_system()))
	_check("mission_keeps_eastern_date_and_player", stamped == eastern and str(session.pending_mission_runs[0].get("player_id", "")) == "player-queue-a", stamped)
	session.remember_mission_run("run-a-0000", 4, 10, 0, {}, false)
	_check("mission_duplicate_run_ignored", session.pending_mission_runs.size() == 40 and session.pending_mission_hold.size() == 1)
	for i in DailyMissionsScript.MAX_MISSION_HOLD - 1:
		session.remember_mission_run("run-h-%04d" % i, 4, 10, 0, {}, false)
	var midnight := DailyChallengeScript.eastern_midnight_unix(2026, 12, 5)
	var day_before := DailyChallengeScript.challenge_date_from_unix(midnight - 1)
	var day_after := DailyChallengeScript.challenge_date_from_unix(midnight)
	var dated: Array = DailyMissionsScript.enqueue([], "east-before-01", 4, 10, 0, {}, "player-queue-a", day_before)
	dated = DailyMissionsScript.enqueue(dated, "east-after-001", 4, 10, 0, {}, "player-queue-a", day_after)
	_check(
		"mission_eastern_midnight_keeps_both_dates",
		day_before != day_after
		and str(dated[0].get("mission_date", "")) == day_before
		and str(dated[1].get("mission_date", "")) == day_after
		and day_before == "2026-12-04"
		and day_after == "2026-12-05"
	)
	session.remember_mission_run("run-refused-1", 4, 10, 0, {}, false)
	_check(
		"mission_overflow_is_refused_not_dropped",
		session.pending_mission_runs.size() == 40
		and session.pending_mission_hold.size() == 40
		and session.mission_runs_refused == 1
		and oldest == str(session.pending_mission_runs[0].get("id", ""))
	)
	session.drop_mission_run(oldest)
	_check("mission_hold_promotes_when_a_slot_frees", session.pending_mission_runs.size() == 40 and session.pending_mission_hold.size() == 39)


func _test_ghost_files() -> void:
	GhostBankScript.fault = ""
	var bank = GhostBankScript.new()
	var seed := 880011
	_wipe_ghost(seed)
	var first = _make_run(seed, "ghost-run-first-1", 3)
	bank.save_run(first)
	GhostBankScript.fault = "replace"
	bank.save_run(_make_run(seed, "ghost-run-second1", 9))
	GhostBankScript.fault = ""
	var kept: Array = bank.get_runs(seed)
	_check("interrupted_replace_keeps_previous_replay", kept.size() == 1 and str(kept[0].run_id) == "ghost-run-first-1" and int(kept[0].score) == 3, "n=%d" % kept.size())
	_check("interrupted_replace_leaves_no_temp", not FileAccess.file_exists("user://ghost_runs/%d.cfg.tmp" % seed))
	GhostBankScript.fault = "torn"
	bank.save_run(_make_run(seed, "ghost-run-torn-01", 4))
	GhostBankScript.fault = ""
	kept = bank.get_runs(seed)
	_check("torn_write_does_not_replace_replay", kept.size() == 1 and int(kept[0].score) == 3)
	bank.save_run(_make_run(seed, "ghost-run-second1", 9))
	var live := FileAccess.get_file_as_string("user://ghost_runs/%d.cfg" % seed)
	var backup := FileAccess.get_file_as_string("user://ghost_runs/%d.cfg.bak" % seed)
	var wreck := FileAccess.open("user://ghost_runs/%d.cfg" % seed, FileAccess.WRITE)
	wreck.store_string("truncated")
	wreck.close()
	kept = bank.get_runs(seed)
	var kept_id := str(kept[0].run_id) if kept.size() > 0 else ""
	_check(
		"corrupt_primary_uses_previous_backup",
		kept.size() == 1 and kept_id == "ghost-run-first-1" and backup.contains("ghost-run-first-1") and not live.is_empty(),
		"n=%d id=%s bak=%s live=%d" % [kept.size(), kept_id, "yes" if backup.contains("ghost-run-first-1") else "no", live.length()]
	)
	_wipe_ghost(seed)


func _test_ghost_queue(session, backend, net) -> void:
	_sign(backend, session, "player-queue-a")
	session.pending_ghost_uploads = []
	var seed := 880012
	_wipe_ghost(seed)
	var bank = GhostBankScript.new()
	var run = _make_run(seed, "ghost-upload-001", 6)
	run.challenge_id = "challenge-queue-1"
	bank.save_run(run)
	backend.upload_ghost_run(run)
	backend.upload_ghost_run(run)
	_check("ghost_duplicate_queue_entry", session.pending_ghost_uploads.size() == 1)
	await process_frame
	await process_frame
	_check("ghost_network_failure_stays_queued", session.pending_ghost_uploads.size() == 1 and str(session.pending_ghost_uploads[0].get("state", "")) == "retry", str(session.pending_ghost_uploads[0].get("state", "")))
	var posts_before: int = net.calls.size()
	backend._ghost_flushing = true
	backend._flush_uploads()
	await process_frame
	_check("ghost_duplicate_flush_does_not_post", net.calls.size() == posts_before)
	backend._ghost_flushing = false
	backend._ghost_flush_again = false
	net.next.append({"ok": false, "status": 0, "error": "timeout", "godot_http_result": HTTPRequest.RESULT_TIMEOUT, "retry_after": 0})
	await backend._flush_uploads()
	_check("ghost_lost_response_is_not_replayed", session.pending_ghost_uploads.size() == 1 and str(session.pending_ghost_uploads[0].get("state", "")) == "unacked")
	var held_posts: int = net.calls.size()
	await backend._flush_uploads()
	_check("ghost_unacked_is_not_posted_again", net.calls.size() == held_posts)
	session.pending_ghost_uploads[0]["state"] = "pending"
	for status in [408, 429, 503]:
		session.pending_ghost_uploads[0]["state"] = "pending"
		net.next.append({"ok": false, "status": status, "error": "http_%d" % status, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 12 if status == 429 else 0})
		await backend._flush_uploads()
		_check("ghost_http_%d_is_unacked" % status, str(session.pending_ghost_uploads[0].get("state", "")) == "unacked")
	session.pending_ghost_uploads[0]["state"] = "pending"
	net.next.append({"ok": false, "status": 422, "error": "invalid", "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend._flush_uploads()
	_check("ghost_terminal_failure_is_kept", session.pending_ghost_uploads.size() == 1 and str(session.pending_ghost_uploads[0].get("state", "")) == "terminal")
	_check("ghost_terminal_keeps_local_replay", bank.get_runs(seed).size() == 1)
	session.pending_ghost_uploads = []
	var other = _make_run(seed, "ghost-upload-002", 6)
	other.challenge_id = "challenge-queue-1"
	other.player_id = "player-queue-b"
	bank.save_run(other)
	backend.upload_ghost_run(other)
	var mismatched: int = net.calls.size()
	await backend._flush_uploads()
	_check("ghost_account_mismatch_does_not_upload", net.calls.size() == mismatched and session.pending_ghost_uploads.size() == 1)
	session.pending_ghost_uploads[0]["player_id"] = "player-queue-a"
	session.pending_ghost_uploads[0]["state"] = "pending"
	var wreck := FileAccess.open("user://ghost_runs/%d.cfg" % seed, FileAccess.WRITE)
	wreck.store_string("truncated")
	wreck.close()
	var bak := FileAccess.open("user://ghost_runs/%d.cfg.bak" % seed, FileAccess.WRITE)
	if bak != null:
		bak.store_string("truncated")
		bak.close()
	await backend._flush_uploads()
	_check("ghost_corrupt_replay_is_terminal", str(session.pending_ghost_uploads[0].get("state", "")) == "terminal")
	session._save()
	var before: Array = session.pending_ghost_uploads.duplicate(true)
	session._load()
	_check("ghost_queue_survives_restart", session.pending_ghost_uploads.size() == before.size() and str(session.pending_ghost_uploads[0].get("key", "")) == str(before[0].get("key", "")))
	session.pending_ghost_uploads = [{
		"key": "ghost-upload-003",
		"run_id": "ghost-upload-003",
		"player_id": "player-queue-a",
		"challenge_id": "challenge-queue-1",
		"course_seed": seed,
		"score": 6,
		"state": "pending",
	}]
	session.pending_ghost_uploads[0]["state"] = "retry"
	var fresh = _make_run(seed, "ghost-upload-003", 6)
	fresh.challenge_id = "challenge-queue-1"
	bank.save_run(fresh)
	net.next.append({"ok": true, "status": 201, "error": "", "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend._flush_uploads()
	_check("ghost_ack_removes_queue_entry", session.pending_ghost_uploads.is_empty(), "left=%d" % session.pending_ghost_uploads.size())
	_check("ghost_reconnect_after_offline_is_acked", session.pending_ghost_uploads.is_empty())
	_check("ghost_ack_keeps_local_replay", bank.get_runs(seed).size() >= 1)
	_wipe_ghost(seed)


func _test_missions_and_finalize(session, backend) -> void:
	var net: FakeNet = backend._client
	_sign(backend, session, "player-queue-a")
	session.pending_mission_runs = [
		{"id": "mission-run-bad", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
		{"id": "mission-run-ok1", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
	]
	session.pending_mission_hold = []
	while backend._mission_busy:
		await process_frame
	backend._mission_flush_again = false
	net.next.clear()
	net.next.append({"ok": false, "status": 503, "error": "http_503", "data": {}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "reason": "recorded", "mission_reward_coins": 0, "mission_date": "2026-12-04", "slots": []}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "mission_date": "2026-12-04", "slots": [], "mission_reward_coins": 0}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	var calls_before: int = net.calls.size()
	await backend.flush_daily_missions()
	var ids: Array = []
	for row in session.pending_mission_runs:
		ids.append(str(row.get("id", "")))
	_check(
		"mission_failed_item_does_not_block_the_next",
		ids == ["mission-run-bad"],
		"left=%s note=%s calls=%d session=%s busy=%s" % [str(ids), backend.mission_note, net.calls.size() - calls_before, str(backend.has_session()), str(backend._mission_busy)]
	)
	var coins_before := int(session.coins)
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": false, "reason": "duplicate", "mission_reward_coins": 999}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "mission_date": "2026-12-04", "slots": [], "mission_reward_coins": 0}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.flush_daily_missions()
	_check("mission_duplicate_does_not_grant_again", session.pending_mission_runs.is_empty() and int(session.coins) == coins_before)
	session.remember_mission_run("mission-auth-1", 4, 10, 0, {}, false)
	backend.auth.access_token = ""
	var calls: int = net.calls.size()
	await backend.flush_daily_missions()
	_check("mission_auth_failure_keeps_pending", net.calls.size() == calls and session.pending_mission_runs.size() == 1)
	_sign(backend, session, "player-queue-a")
	session.pending_mission_runs = [{"id": "mission-run-bad", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-b", "mission_date": "2026-12-03"}]
	calls = _url_count(net, "record_unlimited_mission_run")
	# The board may still refresh. Another player's run must not be uploaded.
	await backend.flush_daily_missions()
	_check("mission_identity_mismatch_is_not_submitted", _url_count(net, "record_unlimited_mission_run") == calls and session.pending_mission_runs.size() == 1)
	session.pending_finalizes = []
	session.remember_pending_finalize("attempt-queue-1", 15, "REEF")
	session.remember_pending_finalize("attempt-queue-2", 9, "REEF")
	_finalize_player(session, "attempt-queue-1", "player-queue-b")
	net.next.clear()
	calls = net.calls.size()
	await backend.finalize_daily_attempt("attempt-queue-1", 40, "REEF")
	var kept_row := _finalize_by_id(session, "attempt-queue-1")
	_check(
		"finalize_identity_mismatch_keeps_original",
		net.calls.size() == calls
		and int(kept_row.get("score", 0)) == 15
		and str(kept_row.get("player_id", "")) == "player-queue-b",
		"score=%s player=%s calls=%d" % [str(kept_row.get("score", "")), str(kept_row.get("player_id", "")), net.calls.size() - calls]
	)
	_finalize_player(session, "attempt-queue-1", "player-queue-a")
	net.next.clear()
	for _i in 3:
		net.next.append({"ok": false, "status": 408, "error": "timeout", "data": null, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.finalize_daily_attempt("attempt-queue-1", 15, "REEF")
	_check("finalize_lost_response_stays_pending", session.has_pending_finalize() and _finalize_by_id(session, "attempt-queue-1").get("score", 0) == 15)
	var second_kept := false
	for row in session.pending_finalize_entries():
		if str(row.get("attempt_id", "")) == "attempt-queue-2":
			second_kept = true
	_check("finalize_failure_keeps_unrelated_attempt", second_kept)
	net.next.clear()
	net.next.append({"ok": false, "status": 400, "error": "invalid score", "data": {"message": "invalid score"}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.finalize_daily_attempt("attempt-queue-2", 9, "REEF")
	var terminal := false
	for row in session.pending_finalizes:
		if str(row.get("attempt_id", "")) == "attempt-queue-2" and bool(row.get("terminal", false)):
			terminal = true
	_check("finalize_invalid_score_is_terminal_and_kept", terminal and session.pending_finalizes.size() == 2)
	calls = net.calls.size()
	net.next.clear()
	for _retry in 3:
		net.next.append({"ok": false, "status": 408, "error": "timeout", "data": null, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend._retry_pending_finalize()
	_check("finalize_terminal_is_not_retried", net.calls.size() == calls + 3, "delta=%d" % (net.calls.size() - calls))
	StoreScript.fault = "busy"
	session.pending_ghost_uploads = [{"key": "ghost-save-1", "run_id": "ghost-save-1", "player_id": "player-queue-a", "state": "pending"}]
	session._save()
	_check("queue_save_failure_stays_dirty", session._save_dirty and session.pending_ghost_uploads.size() == 1)
	StoreScript.fault = ""
	session._save()
	_check("queue_save_retries_without_losing_rows", not session._save_dirty and session.pending_ghost_uploads.size() == 1)
	_check("queue_flush_does_not_pause_gameplay", not paused)
	session.pending_mission_runs = []
	session.pending_mission_hold = []
	session.pending_finalizes = []
	session.pending_finalize_attempt = ""
	session.pending_ghost_uploads = []
	session._save()


func _test_retry_edges(session, backend) -> void:
	var net: FakeNet = backend._client
	_sign(backend, session, "player-queue-a")
	var life_urls := 0
	for url in net.calls:
		var text := str(url)
		if text.contains("start_daily_attempt") or text.contains("claim_daily_attempt"):
			life_urls += 1
	_check("finalize_retries_do_not_consume_lives", life_urls == 0)
	session._pinned_challenge_date = "2026-12-03"
	session._pinned_challenge_id = "chal-east-1"
	session.active_challenge = {"challenge_date": "2026-12-03", "challenge_id": "chal-east-1"}
	session.pending_finalizes = []
	session.remember_pending_finalize("attempt-date-01", 18, "REEF")
	session.remember_pending_finalize("attempt-date-01", 40, "OTHER")
	var dated := _finalize_by_id(session, "attempt-date-01")
	_check(
		"finalize_keeps_original_date_and_score",
		int(dated.get("score", 0)) == 18
		and str(dated.get("challenge_date", "")) == "2026-12-03"
		and str(dated.get("challenge_id", "")) == "chal-east-1"
		and str(dated.get("name", "")) == "REEF"
	)
	backend.auth.access_token = ""
	backend.auth.refresh_token = ""
	net.next.clear()
	var auth_calls: int = net.calls.size()
	await backend.finalize_daily_attempt("attempt-date-01", 40, "REEF")
	_check(
		"finalize_auth_failure_keeps_pending",
		net.calls.size() == auth_calls and int(_finalize_by_id(session, "attempt-date-01").get("score", 0)) == 18
	)
	_sign(backend, session, "player-queue-a")
	net.next.clear()
	for _offline in 6:
		net.next.append({"ok": false, "status": 0, "error": "offline", "data": null, "godot_http_result": HTTPRequest.RESULT_CANT_CONNECT, "retry_after": 0})
	await backend.finalize_daily_attempt("attempt-date-01", 18, "REEF")
	_check("finalize_offline_run_stays_pending", int(_finalize_by_id(session, "attempt-date-01").get("score", 0)) == 18)
	net.next.clear()
	net.next.append({"ok": true, "status": 200, "error": "", "data": [{"accepted": false, "duplicate": true, "score": 18}], "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.finalize_daily_attempt("attempt-date-01", 18, "REEF")
	var after_dup: int = _url_count(net, "finalize_daily_attempt")
	await backend.finalize_daily_attempt("attempt-date-01", 99, "REEF")
	_check(
		"finalize_duplicate_ack_is_not_posted_again",
		_finalize_by_id(session, "attempt-date-01").is_empty() and _url_count(net, "finalize_daily_attempt") == after_dup
	)
	while backend._lb_busy or backend._mission_busy:
		await process_frame
	session.pending_mission_runs = [
		{"id": "mission-wait-01", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
		{"id": "mission-wait-02", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
	]
	net.next.clear()
	net.next.append({"ok": false, "status": 429, "error": "rate", "data": {}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 120})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "reason": "recorded", "mission_reward_coins": 0, "mission_date": "2026-12-04", "slots": []}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "mission_date": "2026-12-04", "slots": [], "mission_reward_coins": 0}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.flush_daily_missions()
	var waiting: Array = []
	for row in session.pending_mission_runs:
		waiting.append(str(row.get("id", "")))
	var waited: int = net.calls.size()
	await backend.flush_daily_missions()
	_check("mission_retry_after_does_not_block_or_repost", waiting == ["mission-wait-01"] and net.calls.size() == waited, str(waiting))
	session.pending_mission_runs = [
		{"id": "mission-reject1", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
		{"id": "mission-accept1", "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"},
	]
	var reward_coins := int(session.coins)
	net.next.clear()
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": false, "reason": "rejected", "mission_reward_coins": 50}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "reason": "recorded", "mission_reward_coins": 0, "mission_date": "2026-12-04", "slots": []}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "mission_date": "2026-12-04", "slots": [], "mission_reward_coins": 0}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	await backend.flush_daily_missions()
	_check("mission_rejected_does_not_block_or_reward", session.pending_mission_runs.is_empty() and int(session.coins) == reward_coins)
	session.remember_mission_run("mission-restart1", 4, 10, 0, {}, false)
	var restart_date := str(session.pending_mission_runs[0].get("mission_date", ""))
	session._save()
	session.pending_mission_runs = []
	session._load()
	_check(
		"mission_queue_survives_restart",
		session.pending_mission_runs.size() == 1
		and str(session.pending_mission_runs[0].get("id", "")) == "mission-restart1"
		and str(session.pending_mission_runs[0].get("player_id", "")) == "player-queue-a"
		and str(session.pending_mission_runs[0].get("mission_date", "")) == restart_date
	)
	backend._mission_busy = true
	var busy_calls: int = net.calls.size()
	backend.flush_daily_missions()
	_check("mission_duplicate_flush_does_not_post", net.calls.size() == busy_calls)
	backend._mission_busy = false
	backend._mission_flush_again = false
	session.pending_mission_runs = []
	net.next.clear()
	net.next.append({"ok": true, "status": 200, "error": "", "data": {"ok": true, "mission_date": "2026-12-04", "slots": [], "mission_reward_coins": 0}, "godot_http_result": HTTPRequest.RESULT_SUCCESS, "retry_after": 0})
	backend._resume_sync_ticks = 0
	var resume_calls: int = net.calls.size()
	backend._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	while backend._mission_busy:
		await process_frame
	var resume_once: int = net.calls.size() - resume_calls
	backend._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	_check("resume_does_not_storm", resume_once == 1 and net.calls.size() == resume_calls + resume_once, "first=%d" % resume_once)
	session.pending_mission_runs = []
	session.pending_finalizes = []
	session.pending_finalize_attempt = ""
	session._save()


func _test_save_cost(session) -> void:
	session.pending_ghost_uploads = []
	session.pending_mission_hold = []
	session.pending_mission_runs = []
	session._save()
	var bare := FileAccess.get_file_as_bytes("user://reefrun.cfg").size()
	var bare_usec := int(session.last_save_usec)
	for i in 8:
		session.pending_ghost_uploads.append({
			"key": "ghost-cost-%02d" % i,
			"run_id": "ghost-cost-%02d" % i,
			"player_id": "player-queue-a",
			"challenge_id": "challenge-cost",
			"course_seed": 42,
			"score": 10 + i,
			"state": "pending",
		})
	for i in 40:
		session.pending_mission_hold.append({"id": "hold-cost-%04d" % i, "pipes": 4, "seconds": 10, "coins": 0, "player_id": "player-queue-a", "mission_date": "2026-12-04"})
	session._save()
	var full := FileAccess.get_file_as_bytes("user://reefrun.cfg").size()
	print("[queue] profile_bytes bare=%d with_queues=%d delta=%d save_usec bare=%d with_queues=%d" % [bare, full, full - bare, bare_usec, int(session.last_save_usec)])
	_check("queue_records_stay_bounded", full > bare and full - bare < 20000 and int(session.last_save_usec) < 100000)
	session.pending_ghost_uploads = []
	session.pending_mission_hold = []
	session._save()


func _url_count(net, needle: String) -> int:
	var count := 0
	for url in net.calls:
		if str(url).contains(needle):
			count += 1
	return count


func _finalize_by_id(session, attempt_id: String) -> Dictionary:
	for row in session.pending_finalizes:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("attempt_id", "")) == attempt_id:
			return row
	return {}


func _finalize_player(session, attempt_id: String, player: String) -> void:
	for row in session.pending_finalizes:
		if typeof(row) == TYPE_DICTIONARY and str(row.get("attempt_id", "")) == attempt_id:
			row["player_id"] = player


func _sign(backend, session, player: String) -> void:
	session.player_id = player
	backend.auth.user_id = player
	backend.auth.access_token = "queue-test-token"
	backend.auth.refresh_token = ""
	backend.auth.expires_at = int(Time.get_unix_time_from_system()) + 7200
	backend.auth.identity_mismatch = false
	backend.auth.identity_held = false


func _make_run(seed: int, run_id: String, score: int):
	var run = GhostRunScript.new()
	run.course_seed = seed
	run.run_id = run_id
	run.player_id = "player-queue-a"
	run.score = score
	run.death_tick = 12
	run.flap_ticks = PackedInt32Array([0, 4])
	run.created_at = 1
	return run


func _wipe_ghost(seed: int) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var path := "user://ghost_runs/%d.cfg%s" % [seed, suffix]
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[queue] %s=pass" % name)
	else:
		_failed += 1
		print("[queue] %s=FAIL %s" % [name, detail])


class FakeNet:
	var calls: Array = []
	var next: Array = []

	func request_json(_method: String, url: String, _headers: PackedStringArray, _body: String = "") -> Dictionary:
		calls.append(str(url))
		if next.is_empty():
			return {"ok": false, "status": 0, "error": "offline", "data": null, "godot_http_result": HTTPRequest.RESULT_CANT_CONNECT, "retry_after": 0}
		return next.pop_front()

	func request_json_independent(method: String, url: String, headers: PackedStringArray, body: String = "") -> Dictionary:
		return request_json(method, url, headers, body)

	func auth_headers(_token: String = "") -> PackedStringArray:
		return PackedStringArray()

	func cancel() -> void:
		pass

	func is_ready() -> bool:
		return true
