extends SceneTree


func _initialize() -> void:
	# This run proves the suite cannot open a live anonymous account.
	# A real login is not claimed as a pass.
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var backend: Node = root.get_node_or_null("Backend")
	var session_node: Node = root.get_node_or_null("GameSession")
	if backend == null:
		print("[AUTH] Error: Backend autoload missing")
		quit(1)
		return
	var waited := 0.0
	while waited < 2.0:
		if backend.get("_auth_logged") == true or backend.get("_busy") != true:
			break
		await create_timer(0.1).timeout
		waited += 0.1
	var session: bool = false
	if backend.has_method("has_session"):
		session = bool(backend.has_session())
	var player_id := ""
	if session_node:
		player_id = str(session_node.get("player_id"))
	var configured := false
	if backend.has_method("is_configured"):
		configured = bool(backend.call("is_configured"))
	var sealed := OS.get_environment("REEFRUN_SEAL_NETWORK") == "1"
	var leak := session and not player_id.begins_with("local_") and not player_id.is_empty()
	print("[AUTH-TEST] sealed=%s configured=%s session=%s player_id_local=%s waited=%.1f" % [
		sealed,
		configured,
		session,
		player_id.begins_with("local_") or player_id.is_empty(),
		waited,
	])
	# Isolation holds when the project is configured and this process did not
	# obtain a live session. A skipped live login is not reported as a login.
	var ok := sealed and configured and not leak
	print("[AUTH-TEST] %s live_login=not_attempted" % ("OK" if ok else "FAIL"))
	quit(0 if ok else 1)
