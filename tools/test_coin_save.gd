extends SceneTree


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := root.get_node("GameSession")
	var before := int(session.coins)
	var writes_before := int(session.save_writes)
	session.set_swim_save_hold(true)
	var pickups := 40
	for _i in pickups:
		session.add_coins(1)
	var during := int(session.save_writes) - writes_before
	var gained := int(session.coins) - before
	session.flush_pending_save()
	var flushed := int(session.save_writes) - writes_before
	var cfg := ConfigFile.new()
	var loaded := cfg.load("user://reefrun.cfg") == OK
	var stored := int(cfg.get_value("player", "coins", -1)) if loaded else -1
	session.coins = before
	session._save_dirty = true
	session.flush_pending_save()
	session.set_swim_save_hold(false)
	var restored := ConfigFile.new()
	restored.load("user://reefrun.cfg")
	var back := int(restored.get_value("player", "coins", -2))
	var ok := gained == pickups and during == 0 and flushed == 1 and stored == before + pickups and back == before
	print("[coin-save] before_writes=%d gained=%d writes_during=%d writes_after_flush=%d stored=%d restored=%d" % [
		pickups,
		gained,
		during,
		flushed,
		stored,
		back,
	])
	print("[coin-save] %s" % ("OK" if ok else "FAIL"))
	quit(0 if ok else 1)
