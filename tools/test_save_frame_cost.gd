extends SceneTree

# Measures the real swim flush. GameSession._process runs on the live tree
# and the 2.5 second interval is unchanged. Isolated app data only.

const RUN_MSEC := 9000


func _initialize() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := root.get_node("GameSession")
	_fill(session)
	session._save()
	session.set_swim_save_hold(true)
	session.add_coins(1)
	session._swim_flush_msec = Time.get_ticks_msec() - session.SWIM_SAVE_MSEC
	for _i in 5:
		await process_frame
	var idle: Array[int] = []
	var saves: Array[int] = []
	var last := Time.get_ticks_usec()
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < RUN_MSEC:
		var before := int(session.save_writes)
		await process_frame
		var now := Time.get_ticks_usec()
		var frame := now - last
		last = now
		if int(session.save_writes) > before:
			saves.append(frame)
		else:
			idle.append(frame)
		if not session._save_dirty:
			session.add_coins(1)
	session.set_swim_save_hold(false)
	saves.sort()
	idle.sort()
	var save_max := 0
	var idle_max := 0
	var save_median := 0
	var idle_median := 0
	if not saves.is_empty():
		save_max = saves[saves.size() - 1]
		save_median = saves[saves.size() / 2]
	if not idle.is_empty():
		idle_max = idle[idle.size() - 1]
		idle_median = idle[idle.size() / 2]
	var overall := maxi(save_max, idle_max)
	var line := "save_frames=%d save_median=%d save_max=%d idle_frames=%d idle_median=%d idle_max=%d overall_max=%d usec" % [
		saves.size(), save_median, save_max, idle.size(), idle_median, idle_max, overall,
	]
	print("[save-frame] %s" % line)
	var ok := saves.size() >= 2 and save_max < 100000 and idle.size() > saves.size()
	print("[save-frame] %s" % ("OK" if ok else "FAIL"))
	quit(0 if ok else 1)


func _fill(session) -> void:
	var runs: Array = []
	for i in 40:
		runs.append({"id": "run-%d" % i, "pipes": 80, "seconds": 40, "coins": 2})
	session.pending_mission_runs = runs
	var pending: Array = []
	for i in 20:
		pending.append({"attempt_id": "attempt-%d" % i, "score": 10 + i, "name": "REEF"})
	session.pending_finalizes = pending
	session.pending_finalize_attempt = "attempt-0"
	session.pending_finalize_score = 10
	session.player_name = "REEF"
	session.coins = 2500
	var fish := PackedInt32Array()
	for i in 12:
		fish.append(i)
	session.owned_fish = fish
	var hats := PackedInt32Array()
	for i in 12:
		hats.append(i)
	session.owned_hats = hats
