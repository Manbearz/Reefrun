extends SceneTree


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var backend: Node = root.get_node("Backend")
	var session: Node = root.get_node("GameSession")
	var pending_before: int = session.pending_mission_runs.size()
	var blocks: bool = backend.gameplay_blocks_mission_sync("res://scenes/game/game.tscn")
	var allows: bool = not backend.gameplay_blocks_mission_sync("res://scenes/menu/main_menu.tscn")
	backend.set_mission_sync_blocked(true)
	backend.flush_daily_missions()
	var deferred: bool = bool(backend.get("_mission_deferred"))
	var busy: bool = backend.mission_busy()
	backend.flush_daily_missions()
	var pending_same: bool = session.pending_mission_runs.size() == pending_before
	var still_deferred: bool = bool(backend.get("_mission_deferred"))
	backend.set_mission_sync_blocked(false)
	var ok := blocks and allows and deferred and not busy and pending_same and still_deferred
	print("[mission-defer] block=%s allow_menu=%s deferred=%s busy=%s pending=%d ok=%s" % [
		blocks, allows, deferred, busy, pending_before, ok,
	])
	quit(0 if ok else 1)
