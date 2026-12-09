extends SceneTree

const ProviderScript := preload("res://scripts/share/native_share_provider.gd")
const RulesScript := preload("res://scripts/share/referral_rules.gd")
const StoreLinksScript := preload("res://scripts/share/store_links.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _check("desktop_save", _test_desktop_save()) and ok
	ok = _check("busy_gate", _test_busy_gate()) and ok
	ok = _check("wiring", _test_wiring()) and ok
	ok = _check("score_message", _test_score_message()) and ok
	ok = _check("store_links", _test_store_links()) and ok
	ok = _check("image_tools", _test_image_tools()) and ok
	print("[share-sheet] ok=%s" % ok)
	quit(0 if ok else 1)


func _check(name: String, passed: bool) -> bool:
	print("[share-sheet] %s=%s" % [name, passed])
	return passed


func _test_desktop_save() -> bool:
	if OS.has_feature("android") or OS.has_feature("ios"):
		push_error("[share-sheet] this check is for desktop or headless only")
		return false
	var provider := ProviderScript.new()
	root.add_child(provider)
	var statuses: PackedStringArray = PackedStringArray()
	provider.share_finished.connect(func(status: String) -> void: statuses.append(status))
	var first := provider.share_image(PackedByteArray([137, 80, 78, 71]), "I scored 42 in ReefRun! Can you beat me?")
	var second := provider.share_image(PackedByteArray([137, 80, 78, 71]), "I scored 9 in ReefRun! Can you beat me?")
	var empty := provider.share_image(PackedByteArray(), "unused")
	var busy_after := provider.is_busy()
	provider.queue_free()
	return (
		first == "saved"
		and second == "saved"
		and empty == "failed"
		and not busy_after
		and statuses == PackedStringArray(["saved", "saved", "failed"])
		and FileAccess.file_exists("user://reefrun-run.png")
	)


func _test_busy_gate() -> bool:
	var provider := ProviderScript.new()
	root.add_child(provider)
	var statuses: PackedStringArray = PackedStringArray()
	provider.share_finished.connect(func(status: String) -> void: statuses.append(status))
	provider.set("_busy", true)
	var status := provider.share_image(PackedByteArray([1]), "I scored 42 in ReefRun! Can you beat me?")
	var still_busy: bool = provider.is_busy()
	provider.queue_free()
	return status == "busy" and still_busy and statuses.is_empty()


func _test_wiring() -> bool:
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	var ios_at := preset.find("name=\"iOS\"")
	var web_at := preset.find("name=\"Web\"")
	var ios_block := preset.substr(ios_at, web_at - ios_at) if ios_at >= 0 and web_at > ios_at else ""
	var game := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	var native := FileAccess.get_file_as_string("res://scripts/share/native_share_provider.gd")
	var release_bin := "res://ios/plugins/SharePlugin.release.xcframework/ios-arm64/SharePlugin.a"
	var debug_bin := "res://ios/plugins/SharePlugin.debug.xcframework/ios-arm64/SharePlugin.a"
	var gdip := ConfigFile.new()
	var gdip_err := gdip.load("res://ios/plugins/SharePlugin.gdip")
	var flags: PackedStringArray = gdip.get_value("dependencies", "linker_flags", PackedStringArray())
	return (
		ios_block.contains("plugins/SharePlugin=true")
		and not preset.substr(web_at).contains("plugins/SharePlugin=true")
		and FileAccess.file_exists(release_bin)
		and FileAccess.file_exists(debug_bin)
		and gdip_err == OK
		and str(gdip.get_value("config", "name", "")) == "SharePlugin"
		and str(gdip.get_value("config", "initialization", "")) == "share_plugin_init"
		and str(gdip.get_value("config", "binary", "")) == "SharePlugin.xcframework"
		and flags.has("-ObjC")
		and game.contains("StoreLinksScript.result_message(score, GameSession.match_mode == GameSession.MODE_DAILY)")
		and not game.contains("run_share_message(score, GameSession.referral_code)")
		and not game.contains("ReferralRulesScript.share_message(")
		and not native.contains("OS.shell_open")
		and not native.contains("facebook")
		and not native.contains("instagram")
		and game.contains("COPY LINK")
		and game.contains("COPY IMAGE")
		and game.contains("_save_share_image")
		and game.contains("_close_share_overlay")
	)


func _test_score_message() -> bool:
	var message := RulesScript.run_share_message(42, "")
	return message == "I scored 42 in ReefRun! Can you beat me? 🐟" and "http" not in message.to_lower()


func _test_store_links() -> bool:
	var daily := StoreLinksScript.compose(42, true, "")
	var unlimited := StoreLinksScript.compose(42, false, "")
	var linked := StoreLinksScript.compose(7, true, "https://lunarent.gg/play")
	var blocked := StoreLinksScript.compose(7, false, "http://lunarent.gg/play")
	var live := StoreLinksScript.result_message(3, true)
	return (
		StoreLinksScript.download_url() == ""
		and StoreLinksScript.app_store_url() == ""
		and StoreLinksScript.play_store_url() == ""
		and not StoreLinksScript.stores_ready()
		and daily == "I scored 42 in ReefRun Daily! Can you beat me?"
		and unlimited == "I scored 42 in ReefRun Unlimited! Can you beat me?"
		and linked == "I scored 7 in ReefRun Daily! Can you beat me?\nhttps://lunarent.gg/play"
		and blocked == "I scored 7 in ReefRun Unlimited! Can you beat me?"
		and live == daily.replace("42", "3").replace("Daily", "Daily")
		and "http" not in live.to_lower()
		and "ref=" not in linked
		and "eyJ" not in linked
		and not RulesScript.rewards_change_on_share("ok")
		and not RulesScript.rewards_change_on_share("cancel")
		and not RulesScript.rewards_change_on_share("started")
		and not RulesScript.rewards_change_on_share("saved")
	)


func _test_image_tools() -> bool:
	var provider := ProviderScript.new()
	root.add_child(provider)
	var saved := provider.save_image(PackedByteArray([137, 80, 78, 71]))
	var again := provider.save_image(PackedByteArray([137, 80, 78, 71]))
	var copied := provider.copy_image(PackedByteArray([137, 80, 78, 71]))
	var link := provider.copy_text("https://lunarent.gg/play")
	var secret := provider.copy_text("eyJsecret")
	var empty := provider.copy_text("")
	provider.queue_free()
	var count := 0
	var dir := DirAccess.open("user://")
	if dir:
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if name == "reefrun-run.png":
				count += 1
			name = dir.get_next()
	return (
		saved == "saved"
		and again == "saved"
		and copied == "unavailable"
		and link == "copied"
		and secret == "failed"
		and empty == "failed"
		and count == 1
		and FileAccess.file_exists("user://reefrun-run.png")
	)
