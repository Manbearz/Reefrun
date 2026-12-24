class_name GameHUD
extends CanvasLayer

const SpriteTextScript := preload("res://scripts/sprite_text.gd")

var alive_text: SpriteTextScript
var swimming_text: SpriteTextScript
var score_text: SpriteTextScript
var hint_text: SpriteTextScript
var lobby_text: SpriteTextScript
var lobby_time: SpriteTextScript
var jump_hint: TextureRect
var feed_text: SpriteTextScript
var feed_row: Control
var feed_name: SpriteTextScript
const FEED_GLYPH := 14.0
const FEED_NAME_GLYPH := 21.0
const FEED_BOX_H := 24.0
var crown: TextureRect
var _crown_tex: Dictionary = {}
var _crown_metal := ""
var _coin_icon: TextureRect
var _coin_text: SpriteTextScript
var _alive := -1
var _score := -1
var _coins := -1
var _feed_tween: Tween
var _glyph_probe: SpriteTextScript
var _results_glyphs_warm := false
var _suppress_lobby_chrome := false
var _chrome_fade: Tween
var dive_text: SpriteTextScript
var _top_chrome: Array[Dictionary] = []


func _ready() -> void:
	layer = 20
	alive_text = _line("1", 28, Vector2(12, 18), Vector2(280, 36), HORIZONTAL_ALIGNMENT_LEFT)
	swimming_text = _line("SWIMMING", 12, Vector2(12, 52), Vector2(320, 18), HORIZONTAL_ALIGNMENT_LEFT)
	score_text = _line("0", 40, Vector2(0, 76), Vector2(RR.VIEW_W, 70), HORIZONTAL_ALIGNMENT_CENTER, true)
	_preload_crowns()
	crown = TextureRect.new()
	crown.texture = _crown_tex["bronze"]
	crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crown.position = Vector2(RR.VIEW_W * 0.5 - 17, 48)
	crown.size = Vector2(34, 28)
	crown.visible = false
	crown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(crown)
	_warm_crowns()
	_coin_icon = TextureRect.new()
	_coin_icon.texture = Sprites.tex("coin")
	_coin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_coin_icon.position = Vector2(RR.VIEW_W - 108, 16)
	_coin_icon.size = Vector2(30, 30)
	_coin_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_coin_icon)
	var coin_x := RR.VIEW_W - 74.0
	_coin_text = _line("0", 22, Vector2(coin_x, 16), Vector2(RR.VIEW_W - coin_x - 6.0, 30), HORIZONTAL_ALIGNMENT_LEFT, true)
	_coin_text.configure("0", 22, Vector2(RR.VIEW_W - coin_x - 6.0, 30), HORIZONTAL_ALIGNMENT_LEFT, true, true)
	_track_top(alive_text)
	_track_top(swimming_text)
	_track_top(score_text)
	_track_top(crown)
	_track_top(_coin_icon)
	_track_top(_coin_text)
	hint_text = _line("3", 78, Vector2(0, RR.VIEW_H * 0.34), Vector2(RR.VIEW_W, 110), HORIZONTAL_ALIGNMENT_CENTER, true)
	hint_text.visible = false
	lobby_text = _line("LOBBY", 22, Vector2(0, RR.VIEW_H * 0.30), Vector2(RR.VIEW_W, 32), HORIZONTAL_ALIGNMENT_CENTER)
	lobby_time = _line("12", 64, Vector2(0, RR.VIEW_H * 0.36), Vector2(RR.VIEW_W, 80), HORIZONTAL_ALIGNMENT_CENTER, true)
	_build_jump_hint()
	_build_feed()
	apply_screen_layout()
	_prewarm_glyphs()


func apply_screen_layout() -> void:
	var inset := _top_safe_inset()
	for entry in _top_chrome:
		var node := entry["node"] as CanvasItem
		if node == null:
			continue
		var base: Vector2 = entry["base"]
		node.position = base + Vector2(0.0, inset)
	if feed_row:
		_place_feed()


func _track_top(node: CanvasItem) -> void:
	_top_chrome.append({"node": node, "base": node.position})


func _top_safe_inset() -> float:
	# Status bar, camera hole, and Dynamic Island. Pipes, the fish, and
	# PLAY_TOP are not moved.
	return RR.display_insets(RR.screen_size()).y


func _prewarm_glyphs() -> void:
	_glyph_probe = SpriteTextScript.new()
	_glyph_probe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glyph_probe.position = Vector2(2, 2)
	_glyph_probe.modulate.a = 0.04
	_glyph_probe.configure("0123456789", 8, Vector2(72, 10), HORIZONTAL_ALIGNMENT_LEFT, true)
	add_child(_glyph_probe)
	prewarm_results_glyphs()
	score_text.set_value("1")
	score_text.set_value("0")
	show_feed(" ")
	feed_row.modulate.a = 0.0


func prewarm_results_glyphs() -> void:
	if _results_glyphs_warm:
		return
	_results_glyphs_warm = true
	var white := SpriteTextScript.new()
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	white.position = Vector2(2, 14)
	white.modulate.a = 0.04
	white.configure("0123456789/", 8, Vector2(88, 10), HORIZONTAL_ALIGNMENT_LEFT, false)
	add_child(white)


func hide_prewarm() -> void:
	if _glyph_probe:
		_glyph_probe.visible = false


func _build_jump_hint() -> void:
	jump_hint = TextureRect.new()
	jump_hint.texture = Sprites.tex("jump_overlay")
	jump_hint.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	jump_hint.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	jump_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	jump_hint.visible = false
	var tex := jump_hint.texture
	var aspect := 2.6
	if tex:
		aspect = float(tex.get_width()) / maxf(1.0, float(tex.get_height()))
	var w := RR.VIEW_W * 0.62
	var h := w / aspect
	jump_hint.size = Vector2(w, h)
	jump_hint.position = Vector2((RR.VIEW_W - w) * 0.5, lobby_time.position.y + lobby_time.size.y + 6.0)
	add_child(jump_hint)


func _line(text: String, height: float, pos: Vector2, box: Vector2, align: HorizontalAlignment, gold := false) -> SpriteTextScript:
	var line := SpriteTextScript.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.position = pos
	line.configure(text, height, box, align, gold)
	add_child(line)
	return line


func refresh(alive_count: int, score: int, started: bool, player_alive: bool) -> void:
	if alive_count != _alive:
		_alive = alive_count
		alive_text.set_value(str(alive_count))
	if score != _score:
		_score = score
		score_text.set_value(str(score))
	var metal := _crown_for(alive_count, started, player_alive)
	crown.visible = metal != ""
	if metal != "":
		hide_crown_warm()
	if metal != "" and metal != _crown_metal:
		_crown_metal = metal
		crown.texture = _crown_tex[metal]


func _preload_crowns() -> void:
	# Resident before the first swim. A later metal change only swaps the texture.
	for metal in ["bronze", "silver", "gold"]:
		_crown_tex[metal] = Sprites.tex("crown_%s" % metal)


func _warm_crowns() -> void:
	# Draw every metal at the HUD crown's real size before the swim.
	# Off-screen warmers can be culled, and the gold swap then lands on the
	# Last Fish Standing frame.
	for metal in ["bronze", "silver", "gold"]:
		var warm := TextureRect.new()
		warm.name = "CrownWarm%s" % metal.capitalize()
		warm.texture = _crown_tex[metal]
		warm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		warm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		warm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		warm.position = crown.position
		warm.size = crown.size
		warm.modulate = Color(1, 1, 1, 0.03)
		add_child(warm)
		_track_top(warm)
	call_deferred("_hide_crown_warm_after_draw")


func _hide_crown_warm_after_draw() -> void:
	# Two draws cover the first process, which can run before the screen updates.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	hide_crown_warm()


func hide_crown_warm() -> void:
	for metal in ["bronze", "silver", "gold"]:
		var warm := get_node_or_null("CrownWarm%s" % metal.capitalize()) as CanvasItem
		if warm:
			warm.visible = false


func standing_bonus(alive_count: int) -> int:
	# The count still includes this fish. Bronze pays nothing.
	var metal := _crown_for(alive_count, true, true)
	if metal == "gold":
		return 10
	if metal == "silver":
		return 5
	return 0


func _crown_for(alive_count: int, started: bool, player_alive: bool) -> String:
	# A new run opens at 100 swimmers, which is bronze. Gold is only the
	# local fish still alive on its own.
	if not started or not player_alive:
		return ""
	if alive_count >= 6:
		return "bronze"
	if alive_count >= 2:
		return "silver"
	if alive_count == 1:
		return "gold"
	return ""


func set_mission_card(active: bool, reveal_sec := 0.0) -> void:
	_suppress_lobby_chrome = active
	if active:
		_stop_chrome_fade()
		_show_lobby_chrome(false)
		return
	if reveal_sec > 0.0:
		_fade_in_lobby_chrome(reveal_sec)


func set_lobby(active: bool, starts_in: int) -> void:
	var show_chrome := active and not _suppress_lobby_chrome
	score_text.visible = not active
	if not show_chrome:
		if _chrome_fade == null:
			_show_lobby_chrome(false)
	elif _chrome_fade == null:
		_show_lobby_chrome(true)
	if active:
		hint_text.visible = false
		lobby_text.set_value("LOBBY")
		lobby_time.set_value(str(maxi(0, starts_in)))


func _show_lobby_chrome(show: bool) -> void:
	lobby_text.visible = show
	lobby_time.visible = show
	lobby_text.modulate.a = 1.0 if show else 0.0
	lobby_time.modulate.a = 1.0 if show else 0.0
	if jump_hint:
		jump_hint.visible = show
		jump_hint.modulate.a = 1.0 if show else 0.0


func _stop_chrome_fade() -> void:
	if _chrome_fade:
		_chrome_fade.kill()
		_chrome_fade = null


func _fade_in_lobby_chrome(seconds: float) -> void:
	_stop_chrome_fade()
	lobby_text.visible = true
	lobby_time.visible = true
	lobby_text.modulate.a = 0.0
	lobby_time.modulate.a = 0.0
	if jump_hint:
		jump_hint.visible = true
		jump_hint.modulate.a = 0.0
	var fade := create_tween()
	_chrome_fade = fade
	fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	fade.set_parallel(true)
	fade.tween_property(lobby_text, "modulate:a", 1.0, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	fade.tween_property(lobby_time, "modulate:a", 1.0, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if jump_hint:
		fade.tween_property(jump_hint, "modulate:a", 1.0, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	fade.finished.connect(func() -> void:
		if _chrome_fade == fade:
			_chrome_fade = null
	)


func set_countdown(value: String) -> void:
	hint_text.visible = not value.is_empty()
	if value.is_empty():
		return
	hint_text.set_value(value)


func set_dive_timer(label: String, show: bool) -> void:
	if dive_text == null:
		dive_text = _line("DIVE", 16, Vector2(12, 96), Vector2(230, 24), HORIZONTAL_ALIGNMENT_LEFT, true)
		_track_top(dive_text)
		apply_screen_layout()
	var visible_label := show and not label.is_empty()
	dive_text.visible = visible_label
	if visible_label:
		dive_text.set_value(label)


func set_coins(value: int) -> void:
	if value == _coins:
		return
	_coins = value
	if _coin_text != null:
		_coin_text.set_value(str(maxi(0, value)))


func _build_feed() -> void:
	feed_row = Control.new()
	feed_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed_row.position = Vector2(12, RR.screen_bottom() - 92.0)
	feed_row.size = Vector2(RR.VIEW_W - 24.0, FEED_BOX_H)
	_place_feed()
	add_child(feed_row)
	feed_name = SpriteTextScript.new()
	feed_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed_name.visible = false
	feed_name.configure("", FEED_NAME_GLYPH, Vector2(1, FEED_BOX_H), HORIZONTAL_ALIGNMENT_LEFT)
	feed_row.add_child(feed_name)
	feed_text = SpriteTextScript.new()
	feed_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed_text.configure("", FEED_GLYPH, feed_row.size, HORIZONTAL_ALIGNMENT_LEFT)
	feed_row.add_child(feed_text)


func show_elimination(player_name: String) -> void:
	var name := player_name.strip_edges().substr(0, GameSession.NAME_MAX_LEN)
	var rest := "WIPED OUT"
	var limit := RR.VIEW_W - 24.0
	var name_h := FEED_GLYPH * 1.5
	var name_w := feed_name.layout_width(name, name_h)
	if name_w > limit and name_w > 1.0:
		name_h = name_h * limit / name_w
		name_w = limit
	var name_box_h := name_h + 4.0
	var rest_box_h := FEED_GLYPH + 4.0
	feed_row.size = Vector2(limit, name_box_h + rest_box_h)
	feed_name.visible = true
	feed_name.position = Vector2.ZERO
	feed_name.configure(name, name_h, Vector2(limit, name_box_h), HORIZONTAL_ALIGNMENT_CENTER)
	feed_text.visible = true
	feed_text.position = Vector2(0.0, name_box_h)
	feed_text.configure(rest, FEED_GLYPH, Vector2(limit, rest_box_h), HORIZONTAL_ALIGNMENT_CENTER)
	_place_feed()
	_present_feed()


func show_feed(text: String) -> void:
	feed_name.visible = false
	feed_row.size = Vector2(RR.VIEW_W - 24.0, FEED_BOX_H)
	feed_text.position = Vector2.ZERO
	feed_text.configure(text, FEED_GLYPH, feed_row.size, HORIZONTAL_ALIGNMENT_LEFT)
	_place_feed()
	_present_feed()


func _place_feed() -> void:
	if feed_row == null:
		return
	var screen := RR.screen_bottom()
	var inset := RR.display_insets(RR.screen_size()).w
	# Center of the notice sits about 93.5% down, then rises only as far as the
	# home-indicator inset requires.
	var y := screen * 0.935 - feed_row.size.y * 0.5
	var lowest := screen - inset - 6.0 - feed_row.size.y
	feed_row.position = Vector2(12.0, minf(y, lowest))


func _present_feed() -> void:
	feed_row.modulate.a = 1.0
	if _feed_tween:
		_feed_tween.kill()
	_feed_tween = create_tween()
	_feed_tween.tween_interval(0.9)
	_feed_tween.tween_property(feed_row, "modulate:a", 0.0, 0.5)
