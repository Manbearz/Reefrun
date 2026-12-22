extends SceneTree

# Quick visual check of the gold and silver crown explosion celebrations.
# Godot --path . --script res://tools/test_crown_swirl.gd --rendering-driver opengl3 --resolution 540x960

const OUT := "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/tools/crown_swirl_shots"

var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("REEFRUN_SEAL_NETWORK", "1")
	DirAccess.make_dir_recursive_absolute(OUT)
	await process_frame
	var sprites := root.get_node("Sprites")
	var overlay = load("res://scripts/coin_reward_overlay.gd").new()
	root.add_child(overlay)
	await process_frame
	overlay.prewarm()
	overlay.set_process(false)
	await process_frame
	_check("gold_sheet_preloaded", sprites.tex("crown_gold_anim") != null)
	_check("silver_sheet_preloaded", sprites.tex("crown_silver_anim") != null)
	_check("gold_frames_ready", overlay._gold_frames.size() == 20)
	_check("silver_frames_ready", overlay._silver_frames.size() == 20)
	_check("boom_fx_prewarmed", overlay._flash != null and overlay._flash.texture != null and overlay._dissipate_gold != null and overlay._dissipate_silver != null)
	var silver := await _celebrate(overlay, 4, 5, 9, "silver")
	var gold := await _celebrate(overlay, 4, 10, 14, "gold")
	_check("gold_burst_larger_than_silver", float(gold.get("flash", 0.0)) > float(silver.get("flash", 0.0)) + 100.0, "gold=%s silver=%s" % [gold.get("flash"), silver.get("flash")])
	print("[crown-sheet] failed=%d" % _failed)
	print("[crown-sheet] %s" % ("ok" if _failed == 0 else "failed"))
	quit(0 if _failed == 0 else 1)


func _celebrate(overlay: CanvasLayer, collected: int, bonus: int, total: int, tag: String) -> Dictionary:
	overlay.open_reward(collected, bonus, total, func() -> void: pass)
	var guard := 0
	var saw_build := false
	var saw_burst := false
	var saw_fade := false
	var saw_text := false
	var saw_fly := false
	var text_frame := -1
	var coins_before_text := false
	var crown_after_peak := false
	var flash_span := 0.0
	while overlay.is_open() and guard < 900:
		overlay.advance(1.0 / 60.0)
		guard += 1
		var frame: int = int(overlay._sheet_frame)
		if overlay._crown != null and overlay._crown.visible and frame <= 4 and not bool(overlay._crown_gone):
			saw_build = true
			if frame == 2:
				await _shot(tag + "_build")
		if bool(overlay._crown_gone):
			if overlay._crown != null and overlay._crown.visible:
				crown_after_peak = true
			if not saw_burst:
				saw_burst = true
				if overlay._flash != null:
					flash_span = overlay._flash.size.x
				await _shot(tag + "_burst")
				if overlay._bonus_amount != null and overlay._bonus_amount.visible and not saw_text:
					text_frame = frame
					if int(overlay.displayed()) > collected:
						coins_before_text = true
					await _shot(tag + "_bonus")
					saw_text = true
				for _i in 16:
					overlay.advance(1.0 / 60.0)
					guard += 1
					if overlay._crown != null and overlay._crown.visible:
						crown_after_peak = true
					for flyer in overlay._flyers:
						if flyer.visible:
							saw_fly = true
							break
				saw_fade = overlay._crown == null or not overlay._crown.visible
				await _shot(tag + "_fade")
				for _j in 12:
					overlay.advance(1.0 / 60.0)
					guard += 1
					if overlay._crown != null and overlay._crown.visible:
						crown_after_peak = true
					for flyer in overlay._flyers:
						if flyer.visible:
							saw_fly = true
							break
				await _shot(tag + "_flight")
		if overlay._bonus_amount != null and overlay._bonus_amount.visible:
			if not saw_text:
				text_frame = frame
				if int(overlay.displayed()) > collected:
					coins_before_text = true
				await _shot(tag + "_bonus")
			saw_text = true
		for flyer in overlay._flyers:
			if flyer.visible:
				saw_fly = true
				break
		if overlay.awaiting_continue():
			break
	_check(tag + "_build_frames", saw_build)
	_check(tag + "_explosion_peak", saw_burst and bool(overlay._boom_sent))
	_check(tag + "_crown_gone_after_peak", saw_fade and not crown_after_peak)
	_check(tag + "_bonus_text", saw_text and text_frame >= 11, "frame=%s" % text_frame)
	_check(tag + "_coins_after_text", not coins_before_text)
	_check(tag + "_bonus_coins_flew", saw_fly)
	_check(tag + "_holds_total", overlay.awaiting_continue() and int(overlay.displayed()) == total, "shown=%s" % overlay.displayed())
	_check(tag + "_bonus_amount", bonus == (5 if tag == "silver" else 10))
	_check(tag + "_crown_stays_gone", overlay._crown != null and not overlay._crown.visible and bool(overlay._crown_gone))
	_check(tag + "_swirl_hidden", overlay._swirl_back != null and not overlay._swirl_back.visible and not overlay._swirl_front.visible)
	_check(tag + "_tap_visible", overlay._tap != null and overlay._tap.visible)
	await _shot(tag + "_hold_a")
	for _i in 24:
		overlay.advance(1.0 / 60.0)
		if overlay._crown != null and overlay._crown.visible:
			crown_after_peak = true
	_check(tag + "_hold_keeps_crown_gone", overlay.awaiting_continue() and not overlay._crown.visible and not crown_after_peak)
	await _shot(tag + "_hold_b")
	overlay.skip()
	_check(tag + "_continue_closes", not overlay.is_open())
	return {"flash": flash_span}


func _shot(name: String) -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		print("[crown-sheet] shot_%s=skip headless" % name)
		return
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	if image == null:
		_check("shot_" + name, false, "no image")
		return
	var path := OUT + "/" + name + ".png"
	var err := image.save_png(path)
	_check("shot_" + name, err == OK and image.get_width() > 8, path)


func _check(name: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("[crown-sheet] PASS %s" % name)
		return
	_failed += 1
	print("[crown-sheet] FAIL %s %s" % [name, detail])
