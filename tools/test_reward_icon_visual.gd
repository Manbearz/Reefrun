extends SceneTree

# Short visual check of the coin counter, crown layout, and mission icons.
# Godot --path . --script res://tools/test_reward_icon_visual.gd --resolution 540x1170

const OUT := "C:/Users/civis/AppData/Local/Temp/reefrun-reward-icon-shots"
const Missions := preload("res://scripts/daily_missions.gd")

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	DirAccess.make_dir_recursive_absolute(OUT)
	await process_frame
	await _check_reward(4, 0, 4, "plain")
	await _check_reward(4, 5, 9, "silver")
	await _check_reward(4, 10, 14, "gold")
	await _check_icons()
	print("[reward-visual] failed=%d" % _failed)
	print("[reward-visual] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _check_reward(collected: int, bonus: int, total: int, tag: String) -> void:
	var overlay = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(overlay)
	overlay.set_process(false)
	overlay.open_reward(collected, bonus, total, func() -> void: pass)
	overlay.layout()
	var screen := RR.screen_size()
	var coin: TextureRect = overlay._coin
	var count: Control = overlay._count
	_check(tag + "_counter_centered", absf(coin.position.x + coin.size.x * 0.5 - screen.x * 0.5) < 1.5, str(coin.position))
	_check(tag + "_counter_near_fifth", absf(coin.position.y / screen.y - 0.20) < 0.06, "y=%s screen=%s" % [coin.position.y, screen.y])
	var saw_crown := false
	var saw_bonus := false
	var saw_fly := false
	var crowned_shot := false
	var flight_shot := false
	var overlap := false
	var guard := 0
	while overlay.is_open() and guard < 900:
		overlay.advance(1.0 / 60.0)
		guard += 1
		if bonus > 0 and overlay._crown != null and overlay._crown.visible and not overlay._crown_gone:
			saw_crown = true
			var crown_center: Vector2 = overlay._crown_point()
			_check(tag + "_crown_centered", crown_center.distance_to(screen * 0.5) < 1.5, str(crown_center))
			var counter_bottom: float = count.position.y + count.size.y
			var glow_top: float = crown_center.y - overlay._crown_glow_half()
			if glow_top < counter_bottom + 8.0:
				overlap = true
			if overlay._bonus_amount != null and overlay._bonus_amount.visible:
				saw_bonus = true
				if overlay._bonus_amount.position.y < crown_center.y:
					overlap = true
			if not crowned_shot and overlay._bonus_title != null and overlay._bonus_title.modulate.a > 0.9:
				crowned_shot = true
				await _shot(tag + "_crown")
		if bonus > 0 and overlay._crown_gone:
			var flying := false
			var rise_line: float = overlay._boom_at.y - 160.0
			for flyer in overlay._flyers:
				if flyer.visible and flyer.position.y < overlay._boom_at.y - 40.0:
					saw_fly = true
				if flyer.visible and flyer.position.y < rise_line:
					flying = true
			if not saw_bonus and overlay._bonus_amount != null and overlay._bonus_amount.visible:
				saw_bonus = true
			if flying and not flight_shot:
				flight_shot = true
				await _shot(tag + "_flight")
		if overlay.awaiting_continue():
			await create_timer(0.85).timeout
			await _shot(tag + "_total")
			break
	_check(tag + "_no_overlap", not overlap)
	if bonus > 0:
		_check(tag + "_crown_played", saw_crown)
		_check(tag + "_bonus_text", saw_bonus)
		_check(tag + "_coins_flew_up", saw_fly)
	_check(tag + "_total_hold", overlay.awaiting_continue() and int(overlay.displayed()) == total, "shown=%s" % overlay.displayed())
	overlay.skip()
	overlay.queue_free()
	await process_frame


func _check_icons() -> void:
	var Overlay = load("res://scripts/daily_missions_overlay.gd")
	var overlay = Overlay.new()
	overlay.use_screen_board()
	root.add_child(overlay)
	overlay.present("board", true)
	overlay.show_board({
		"ok": true,
		"slots": [
			{"slot": "easy", "mission_id": 91, "complete": false, "claimed": false, "goal": 4, "progress": 1, "reward": 5, "description": "Dodge 4 sharks."},
			{"slot": "medium", "mission_id": 66, "complete": false, "claimed": false, "goal": 5, "progress": 2, "reward": 10, "description": "Mine Dodger: pass 5 mines."},
			{"slot": "hard", "mission_id": 131, "complete": false, "claimed": false, "goal": 4, "progress": 0, "reward": 20, "description": "Complete all four events in one run."},
		],
		"bonus": {"unlocked": false, "claimed": false, "reward": 25},
	}, "")
	await process_frame
	await process_frame
	var holders: Array = overlay.get("_icon_holders")
	var want := ["shark", "mine", "events_all"]
	var ok := holders.size() == 3
	for i in holders.size():
		var holder: Control = holders[i]
		if holder.get_child_count() != 1:
			ok = false
			continue
		var shown: Texture2D = holder.get_child(0).get("texture") as Texture2D
		if shown == null or not str(shown.resource_path).ends_with("/%s.png" % want[i]):
			ok = false
	_check("board_icons", ok)
	await _shot("mission_board")
	overlay.queue_free()


func _shot(name: String) -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	if image == null:
		_check("shot_" + name, false, "no image")
		return
	image.save_png(OUT + "/" + name + ".png")


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[reward-visual] PASS %s" % name)
		return
	_failed += 1
	print("[reward-visual] FAIL %s %s" % [name, detail])
