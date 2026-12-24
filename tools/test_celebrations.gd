extends SceneTree

## Last-fish and personal-best celebrations. Restores user://reefrun.cfg.

func _initialize() -> void:
	root.add_child(Runner.new())


class Runner extends Node:
	const SAVE_PATH := "user://reefrun.cfg"

	func _ready() -> void:
		var snap := _snapshot()
		var fail := _checks()
		_restore(snap)
		var code := 0
		if fail != "":
			push_error("[celebrations] " + fail)
			code = 1
		else:
			print("[celebrations] personal best, last fish, and both together ok")
		print("[celebrations] %s" % ("ok" if code == 0 else "failed"))
		get_tree().quit(code)

	func _checks() -> String:
		var audio := _check_audio()
		if audio != "":
			return audio
		var session := get_node("/root/GameSession")
		var stored := _check_records(session)
		if stored != "":
			return stored
		var game: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(game)
		game.set_physics_process(false)
		game.set_process(false)
		var bus := AudioServer.get_bus_index("Master")
		if bus >= 0:
			AudioServer.set_bus_mute(bus, false)
		var cel := game.get_node_or_null("Celebrations")
		if cel == null:
			return "celebrations were not created with the run"
		cel.set_process(false)
		var hud := game.get("hud") as Node
		var fish := game.get("player") as Node2D
		if hud == null or fish == null:
			return "run is missing the fish or the hud"
		var bubbles := hud.get_node("BubbleBurst") as CPUParticles2D
		var pb_banner := hud.get_node("PersonalBestBanner") as Control
		var last_banner := hud.get_node("LastFishBanner") as Control
		if cel.get_node_or_null("RunCrown") != null or cel.get_node_or_null("GoldBurst") != null:
			return "last fish still spawns a crown or gold burst"
		if bubbles == null or pb_banner == null or last_banner == null:
			return "celebration nodes were not preloaded"
		var crown_err := _check_hud_crown(hud)
		if crown_err != "":
			return crown_err
		var pay_err := _check_standing_pay(game, session)
		if pay_err != "":
			return pay_err
		var bubble_id := bubbles.get_instance_id()
		var bubble_amount := bubbles.amount
		if not bubbles.one_shot:
			return "bursts were not armed as reusable one-shots"
		if bubbles.get_parent() == fish:
			return "a celebration is parented to the fish"
		if pb_banner.mouse_filter != Control.MOUSE_FILTER_IGNORE or last_banner.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			return "announcement blocks input"
		var early := _swim(game, session, "unlimited", 10, -1, 10)
		if early != "":
			return early
		game.set("started", false)
		game.set("score", 99)
		game.set("swimming", 1)
		fish.set("alive", true)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")) or int(cel.call("queued_announcements")) != 0:
			return "celebration ran before the swim started"
		var sfx := get_node("/root/Sfx")
		var first := _swim(game, session, "unlimited", 0, -1, -1)
		if first != "":
			return first
		var pb_plays: int = int(sfx.get("new_best_plays"))
		game.set("score", 1)
		var first_us := _usec(game)
		game.set("score", 4)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")) or int(cel.call("queued_announcements")) != 0 or int(sfx.get("new_best_plays")) != pb_plays:
			return "first run celebrated a new best"
		if first_us > 8000:
			return "first-run score spiked %s us" % first_us
		game.call("_note_personal_best")
		if not bool(game.get("_wipe_new_best")):
			return "first run did not record the existing score mark"
		game.call("_show_over", 8, 6)
		var first_card: Node = game.get("overlay")
		if _count_named(first_card, "PersonalBestMark") != 0:
			return "first run showed the personal best celebration"
		session.set("_result_signature", "")
		session.call("record_run", 4, 40, 20, false)
		if int(session.best_score) != 4 or int(session.best_score_unlimited) != 4:
			return "first run did not establish a personal best"
		var held := _swim(game, session, "unlimited", 10, 4, 10)
		if held != "":
			return held
		session.set("best_score", 100)
		session.set("best_score_unlimited", 100)
		pb_plays = int(sfx.get("new_best_plays"))
		game.set("score", 11)
		var beat_us := _usec(game)
		if not bool(cel.call("showed_personal_best")) or int(sfx.get("new_best_plays")) != pb_plays + 1:
			return "changing the saved best during the run moved the captured target"
		if beat_us > 8000:
			return "personal best spiked %s us" % beat_us
		if bubbles.get_instance_id() != bubble_id:
			return "a burst allocated a new emitter"
		if bubbles.amount != bubble_amount:
			return "a burst changed its particle budget"
		if not bubbles.emitting or bubbles.z_index >= 0:
			return "personal best bubbles cover the score"
		var scale_err := _ease_in(cel)
		if scale_err != "":
			return scale_err
		var pulse := _finish_pulse(cel)
		if pulse != "":
			return pulse
		var score_line := hud.get("score_text") as CanvasItem
		if score_line == null or score_line.modulate.g > 0.95 or not is_equal_approx(score_line.scale.x, 1.0):
			return "score did not stay gold after the pulse"
		if score_line.scale.x > 1.12:
			return "score pulse grew over the hud"
		var tied := _swim(game, session, "unlimited", 25, 25, 25)
		if tied != "":
			return tied
		game.set("score", 25)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")):
			return "equaling the best celebrated"
		var split := _swim(game, session, "unlimited", 30, 4, 30)
		if split != "":
			return split
		game.set("score", 5)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")):
			return "unlimited treated the daily best as its own"
		var daily := _swim(game, session, "daily", 30, 4, 30)
		if daily != "":
			return daily
		game.set("score", 5)
		game.call("_note_celebrations")
		if not bool(cel.call("showed_personal_best")):
			return "daily run did not use the daily best"
		game.call("_note_personal_best")
		if bool(game.get("_wipe_new_best")):
			return "a mode best was marked as the overall best"
		game.call("_show_over", 6, 4)
		var overlay: Node = game.get("overlay")
		if _count_named(overlay, "PersonalBestMark") != 1 or _count_named(overlay, "ScoreNew") != 0:
			return "wiped out missed the mode personal best"
		var placed := _mark_sits_under_score(overlay)
		if placed != "":
			return placed
		var both := _swim(game, session, "unlimited", 20, 20, 20)
		if both != "":
			return both
		var fish_plays: int = int(sfx.get("last_fish_plays"))
		var nudges: int = int(sfx.get("haptic_nudges"))
		pb_plays = int(sfx.get("new_best_plays"))
		game.set("score", 21)
		game.set("swimming", 1)
		fish.set("alive", true)
		game.call("_note_celebrations")
		if int(cel.call("queued_announcements")) != 2:
			return "simultaneous achievements did not both queue"
		if int(cel.call("visible_banner_count")) != 0:
			return "announcements showed before they were sequenced"
		if cel.get_node_or_null("GoldBurst") != null:
			return "last fish spawned a gold burst"
		var both_us := _usec_call(cel)
		if both_us > 8000:
			return "last fish spiked %s us" % both_us
		if int(sfx.get("new_best_plays")) != pb_plays + 1 or int(sfx.get("last_fish_plays")) != fish_plays + 1:
			return "simultaneous achievements did not both play a sound"
		if int(sfx.get("haptic_nudges")) != nudges:
			return "desktop played a haptic"
		var seq := _play_queue(cel, 1.0 / 120.0)
		if seq != "":
			return seq
		if str(cel.call("active_announcement")) != "":
			return "announcements did not finish"
		var again := _swim(game, session, "unlimited", 8, 8, 8)
		if again != "":
			return again
		fish.set("alive", false)
		game.set("score", 0)
		game.set("swimming", 1)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")) or int(cel.call("queued_announcements")) != 0 or cel.get_node_or_null("RunCrown") != null:
			return "a dead fish was crowned"
		fish.set("alive", true)
		game.set("swimming", 2)
		game.call("_note_celebrations")
		if int(cel.call("queued_announcements")) != 0 or cel.get_node_or_null("RunCrown") != null:
			return "two fish left was treated as last fish"
		var lone_plays: int = int(sfx.get("last_fish_plays"))
		game.set("swimming", 1)
		game.call("_note_celebrations")
		game.call("_note_celebrations")
		if int(cel.call("queued_announcements")) != 1 or int(sfx.get("last_fish_plays")) != lone_plays + 1:
			return "last fish celebrated twice"
		var rate := _play_one(cel, 1.0 / 60.0, "LAST FISH STANDING!")
		if rate != "":
			return rate
		var practice := _swim(game, session, "unlimited", 3, 3, 3)
		if practice != "":
			return practice
		session.set("practice_daily", true)
		game.set("started", false)
		game.set("finished", false)
		game.call("_begin_run")
		game.set("score", 40)
		game.set("swimming", 1)
		fish.set("alive", true)
		game.call("_note_celebrations")
		if bool(cel.call("showed_personal_best")) or int(cel.call("queued_announcements")) != 0:
			return "practice run celebrated"
		session.set("practice_daily", false)
		if DiveTestMode.arm(1, 1):
			game.set("started", false)
			game.set("finished", false)
			session.set("match_mode", "unlimited")
			game.call("_begin_run")
			game.set("score", 40)
			game.set("swimming", 1)
			fish.set("alive", true)
			game.call("_note_celebrations")
			DiveTestMode.disarm()
			if bool(cel.call("showed_personal_best")) or int(cel.call("queued_announcements")) != 0:
				return "dive test celebrated"
		var reset := _swim(game, session, "unlimited", 15, 15, 15)
		if reset != "":
			return reset
		if cel.get_node_or_null("RunCrown") != null or bool(cel.call("showed_personal_best")) or str(cel.call("active_announcement")) != "":
			return "restart kept a celebration"
		var score_now := hud.get("score_text") as CanvasItem
		if score_now == null or score_now.modulate.g < 0.99 or not is_equal_approx(score_now.scale.x, 1.0):
			return "restart kept the gold score"
		game.set("_wipe_new_best", true)
		game.call("_show_over", 2, 2)
		overlay = game.get("overlay")
		if _count_named(overlay, "PersonalBestMark") != 1 or _count_named(overlay, "ScoreNew") != 1:
			return "saved personal best did not mark Wiped Out"
		game.set("started", false)
		game.set("finished", false)
		game.call("_begin_run")
		game.call("_show_over", 2, 2)
		overlay = game.get("overlay")
		if _count_named(overlay, "PersonalBestMark") != 0 or _count_named(overlay, "ScoreNew") != 0:
			return "a new run kept the wiped out mark"
		if not is_equal_approx(Engine.time_scale, 1.0) or get_tree().paused:
			return "celebrations changed gameplay time"
		var gsrc := FileAccess.get_file_as_string("res://scenes/game/game.gd")
		if gsrc.count("mount_result") != 1:
			return "the wiped out mark is mounted outside the results card"
		return ""

	func _check_audio() -> String:
		var sfx := get_node("/root/Sfx")
		var streams: Dictionary = sfx.get("_streams")
		var victory := streams.get("last_fish") as AudioStreamWAV
		var sparkle := streams.get("new_best") as AudioStreamWAV
		if victory == null or sparkle == null:
			return "achievement sounds were not preloaded"
		if victory == sparkle or absf(victory.get_length() - sparkle.get_length()) < 0.05:
			return "achievement sounds are not distinct"
		if victory.get_length() < 0.2 or sparkle.get_length() < 0.2 or victory.get_length() > 0.8 or sparkle.get_length() > 0.8:
			return "achievement sound length is %s / %s" % [victory.get_length(), sparkle.get_length()]
		var bus := AudioServer.get_bus_index("Master")
		var was_muted := false
		if bus >= 0:
			was_muted = AudioServer.is_bus_mute(bus)
			AudioServer.set_bus_mute(bus, true)
		var fish_before: int = int(sfx.get("last_fish_plays"))
		var best_before: int = int(sfx.get("new_best_plays"))
		var haptic_before: int = int(sfx.get("haptic_nudges"))
		sfx.call("play_last_fish")
		sfx.call("play_new_best")
		if int(sfx.get("last_fish_plays")) != fish_before or int(sfx.get("new_best_plays")) != best_before or int(sfx.get("haptic_nudges")) != haptic_before:
			if bus >= 0:
				AudioServer.set_bus_mute(bus, was_muted)
			return "muted bus still played an achievement"
		if bus >= 0:
			AudioServer.set_bus_mute(bus, false)
		sfx.call("play_last_fish")
		sfx.call("play_new_best")
		if int(sfx.get("last_fish_plays")) != fish_before + 1 or int(sfx.get("new_best_plays")) != best_before + 1:
			if bus >= 0:
				AudioServer.set_bus_mute(bus, was_muted)
			return "achievement sound did not play"
		if int(sfx.get("haptic_nudges")) != haptic_before:
			if bus >= 0:
				AudioServer.set_bus_mute(bus, was_muted)
			return "desktop played a haptic"
		if bus >= 0:
			AudioServer.set_bus_mute(bus, was_muted)
		return ""

	func _check_records(session: Node) -> String:
		var src := FileAccess.get_file_as_string("res://autoload/game_session.gd")
		if src.find("submit_unlimited_score") < 0 or src.find("finalize_daily_attempt") < 0 or src.find("_upsert(daily") < 0:
			return "leaderboard submission changed"
		if src.find("if practice_daily or diagnostic_daily_active() or DiveTestMode.engaged():") < 0:
			return "record_run lost its practice gate"
		session.set("practice_daily", false)
		session.set("match_mode", "unlimited")
		session.set("best_score", 12)
		session.set("best_score_daily", 12)
		session.set("best_score_unlimited", 4)
		session.set("_result_signature", "")
		session.call("record_run", 9, 8, 7, false)
		if int(session.best_score) != 12 or int(session.best_score_unlimited) != 9 or int(session.best_score_daily) != 12:
			return "unlimited record stored best=%s daily=%s unlimited=%s" % [session.best_score, session.best_score_daily, session.best_score_unlimited]
		session.set("_result_signature", "")
		session.call("record_run", 13, 4, 3, false)
		if int(session.best_score) != 13 or int(session.best_score_unlimited) != 13 or int(session.best_score_daily) != 12:
			return "beating the overall best stored best=%s unlimited=%s" % [session.best_score, session.best_score_unlimited]
		session.set("match_mode", "daily")
		session.set("_result_signature", "")
		session.call("record_run", 14, 3, 2, false)
		if int(session.best_score) != 14 or int(session.best_score_daily) != 14 or int(session.best_score_unlimited) != 13:
			return "daily record stored best=%s daily=%s unlimited=%s" % [session.best_score, session.best_score_daily, session.best_score_unlimited]
		session.call("_load")
		if int(session.best_score) != 14 or int(session.best_score_daily) != 14 or int(session.best_score_unlimited) != 13:
			return "reload lost a mode best"
		session.set("match_mode", "daily")
		session.set("_result_signature", "")
		session.call("record_run", 2, 9, 9, false)
		if int(session.best_score) != 14 or int(session.best_score_daily) != 14:
			return "a lower score reduced a best"
		session.set("practice_daily", true)
		session.set("_result_signature", "")
		session.call("record_run", 80, 1, 1, false)
		if int(session.best_score) != 14 or int(session.best_score_daily) != 14:
			return "practice run changed a best"
		session.set("practice_daily", false)
		return ""

	func _swim(game: Node, session: Node, mode: String, overall: int, daily: int, unlimited: int) -> String:
		session.set("practice_daily", false)
		session.set("match_mode", mode)
		session.set("best_score", overall)
		session.set("best_score_daily", daily)
		session.set("best_score_unlimited", unlimited)
		game.set("started", false)
		game.set("finished", false)
		game.set("paused", false)
		var fish := game.get("player") as Node
		if fish:
			fish.set("alive", true)
		game.call("_begin_run")
		if not bool(game.get("started")):
			return "the run did not start"
		game.set("score", 0)
		game.set("swimming", 100)
		return ""

	func _usec(game: Node) -> int:
		var started := Time.get_ticks_usec()
		game.call("_note_celebrations")
		return int(Time.get_ticks_usec() - started)

	func _usec_call(cel: Node) -> int:
		var started := Time.get_ticks_usec()
		cel.call("_process", 1.0 / 120.0)
		return int(Time.get_ticks_usec() - started)

	func _check_standing_pay(game: Node, session: Node) -> String:
		session.set("practice_daily", false)
		var before := int(session.get("coins"))
		game.set("_run_coins", 2)
		game.set("_standing_paid", false)
		game.call("_grant_standing_bonus", 99)
		if int(session.get("coins")) != before or int(game.get("_run_coins")) != 2:
			return "bronze standing paid coins"
		game.set("_standing_paid", false)
		game.call("_grant_standing_bonus", 3)
		if int(session.get("coins")) != before + 5 or int(game.get("_run_coins")) != 7:
			return "silver standing did not pay 5"
		game.set("_standing_paid", false)
		game.call("_grant_standing_bonus", 0)
		if int(session.get("coins")) != before + 15 or int(game.get("_run_coins")) != 17:
			return "gold standing did not pay 10"
		game.call("_grant_standing_bonus", 0)
		if int(session.get("coins")) != before + 15 or int(game.get("_run_coins")) != 17:
			return "standing bonus paid twice"
		session.set("practice_daily", true)
		game.set("_standing_paid", false)
		game.call("_grant_standing_bonus", 0)
		if int(session.get("coins")) != before + 15:
			return "practice run paid a standing bonus"
		session.set("practice_daily", false)
		game.set("_run_coins", 0)
		game.set("_standing_paid", false)
		return ""

	func _check_hud_crown(hud: Node) -> String:
		var crown := hud.get("crown") as TextureRect
		if crown == null or crown.texture == null:
			return "hud crown is missing"
		var home := crown.position
		var box := crown.size
		if box != Vector2(34, 28):
			return "hud crown size changed"
		if absf(crown.modulate.a - 1.0) > 0.001:
			return "hud crown transparency changed"
		var sprites := hud.get_node("/root/Sprites")
		var metals: Array[String] = ["bronze", "silver", "gold"]
		for metal in metals:
			var resident: Texture2D = sprites.call("peek", "crown_%s" % metal)
			if resident == null:
				return "crown %s was not preloaded" % metal
			var warm := hud.get_node_or_null("CrownWarm%s" % metal.capitalize()) as CanvasItem
			if warm == null or warm.modulate.a <= 0.0:
				return "crown %s was not drawn before the run" % metal
		var counts: Array[int] = [100, 6, 5, 2, 1, 1, 100, 0]
		var started: Array[bool] = [true, true, true, true, true, true, false, true]
		var alive: Array[bool] = [true, true, true, true, true, false, true, true]
		var want: Array[String] = ["bronze", "bronze", "silver", "silver", "gold", "", "", ""]
		var pay: Array[int] = [0, 0, 5, 5, 10, 10, 0, 0]
		for i in counts.size():
			hud.call("refresh", counts[i], 0, started[i], alive[i])
			if crown.position != home or crown.size != box:
				return "crown metal change moved the hud crown"
			if int(hud.call("standing_bonus", counts[i])) != pay[i]:
				return "standing bonus for %s fish is not %s" % [counts[i], pay[i]]
			if absf(crown.modulate.a - 1.0) > 0.001:
				return "crown metal change changed transparency"
			if want[i] == "":
				if crown.visible:
					return "crown shown for %s fish" % counts[i]
				continue
			if not crown.visible:
				return "crown hidden for %s fish" % counts[i]
			var path := ""
			if crown.texture != null:
				path = crown.texture.resource_path
			if not path.contains("crown_%s" % want[i]):
				return "crown for %s fish is %s" % [counts[i], path]
		hud.call("refresh", 100, 0, true, true)
		var opened := ""
		if crown.texture != null:
			opened = crown.texture.resource_path
		if not crown.visible or not opened.contains("crown_bronze"):
			return "a new run did not start on the bronze crown"
		return ""

	func _ease_in(cel: Node) -> String:
		var prev := 0.0
		for _i in 8:
			cel.call("_process", 1.0 / 120.0)
			if int(cel.call("visible_banner_count")) != 1:
				return "personal best announcement was not alone"
			var scl: float = float(cel.call("banner_scale"))
			var alpha: float = float(cel.call("banner_alpha"))
			if scl <= prev or scl >= 1.0:
				return "scale-in stalled at %s" % scl
			prev = scl
			if alpha <= 0.0:
				return "announcement did not fade in"
		if str(cel.call("active_announcement")) != "NEW PERSONAL BEST!":
			return "the first announcement was %s" % cel.call("active_announcement")
		return ""

	func _finish_pulse(cel: Node) -> String:
		var grew := false
		var elapsed := 0.0
		while elapsed < 0.7:
			cel.call("_process", 1.0 / 120.0)
			elapsed += 1.0 / 120.0
			if float(cel.call("banner_scale")) > 1.05:
				return "banner scaled past its rest size"
			var hud_scale := 1.0
			var score := _score_of(cel)
			if score:
				hud_scale = score.scale.x
			if hud_scale > 1.05:
				grew = true
		if not grew:
			return "score did not pulse"
		return ""

	func _play_one(cel: Node, dt: float, expected: String) -> String:
		var elapsed := 0.0
		var saw := false
		while elapsed < 2.6:
			cel.call("_process", dt)
			elapsed += dt
			if int(cel.call("visible_banner_count")) > 1:
				return "announcements overlapped"
			var active := str(cel.call("active_announcement"))
			if active == expected:
				saw = true
			if saw and active == "":
				break
		if not saw:
			return "missing %s" % expected
		if elapsed < 1.85 or elapsed > 2.25:
			return "%s took %s s" % [expected, elapsed]
		return ""

	func _play_queue(cel: Node, dt: float) -> String:
		var elapsed := 0.0
		var saw_pb := str(cel.call("active_announcement")) == "NEW PERSONAL BEST!"
		var saw_last := false
		var switches := 0
		var previous := str(cel.call("active_announcement"))
		while elapsed < 4.6:
			cel.call("_process", dt)
			elapsed += dt
			if int(cel.call("visible_banner_count")) > 1:
				return "announcements overlapped"
			var active := str(cel.call("active_announcement"))
			if active == "NEW PERSONAL BEST!":
				saw_pb = true
			elif active == "LAST FISH STANDING!":
				saw_last = true
			if active != previous and active != "" and previous != "":
				switches += 1
			previous = active
			if saw_pb and saw_last and active == "":
				break
		if not saw_pb or not saw_last:
			return "queued announcements did not both play"
		if switches != 1:
			return "announcements switched %s times" % switches
		if elapsed < 3.6 or elapsed > 4.4:
			return "two announcements took %s s" % elapsed
		return ""

	func _score_of(cel: Node) -> Control:
		var host := cel.get("_host") as Node
		if host == null:
			return null
		var hud := host.get("hud") as Node
		if hud == null:
			return null
		return hud.get("score_text") as Control

	func _mark_sits_under_score(overlay: Node) -> String:
		var box := _find(overlay, "ScoreDigits") as Control
		var mark := _find(overlay, "PersonalBestMark") as Control
		if box == null or mark == null:
			return "wiped out score mark missing"
		if mark.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			return "wiped out mark blocks input"
		if mark.position.y + 1.0 < box.position.y + box.size.y:
			return "wiped out mark covers the score"
		if mark.position.y > box.position.y + box.size.y + 36.0:
			return "wiped out mark left the score"
		return ""

	func _count_named(node: Node, wanted: String) -> int:
		if node == null:
			return 0
		var count := 0
		if str(node.name) == wanted:
			count += 1
		for child in node.get_children():
			count += _count_named(child, wanted)
		return count

	func _find(node: Node, wanted: String) -> Node:
		if node == null:
			return null
		if str(node.name) == wanted:
			return node
		for child in node.get_children():
			var found := _find(child, wanted)
			if found:
				return found
		return null

	func _snapshot() -> Dictionary:
		var existed := FileAccess.file_exists(SAVE_PATH)
		var bytes := PackedByteArray()
		if existed:
			bytes = FileAccess.get_file_as_bytes(SAVE_PATH)
		var session := get_node("/root/GameSession")
		var bus := AudioServer.get_bus_index("Master")
		var muted := false
		if bus >= 0:
			muted = AudioServer.is_bus_mute(bus)
		return {
			"existed": existed,
			"bytes": bytes,
			"best": int(session.best_score),
			"daily": int(session.best_score_daily),
			"unlimited": int(session.best_score_unlimited),
			"mode": str(session.match_mode),
			"practice": bool(session.practice_daily),
			"muted": muted,
		}

	func _restore(snap: Dictionary) -> void:
		DiveTestMode.disarm()
		var bus := AudioServer.get_bus_index("Master")
		if bus >= 0:
			AudioServer.set_bus_mute(bus, bool(snap["muted"]))
		var session := get_node("/root/GameSession")
		if bool(snap["existed"]):
			var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
			if f:
				f.store_buffer(snap["bytes"])
				f.close()
			session.call("_load")
		else:
			var abs_path := ProjectSettings.globalize_path(SAVE_PATH)
			if FileAccess.file_exists(SAVE_PATH):
				DirAccess.remove_absolute(abs_path)
			session.best_score = int(snap["best"])
			session.best_score_daily = int(snap["daily"])
			session.best_score_unlimited = int(snap["unlimited"])
		session.match_mode = str(snap["mode"])
		session.practice_daily = bool(snap["practice"])
