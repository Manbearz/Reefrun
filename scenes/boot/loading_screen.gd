extends Control

const MENU_PATH := "res://scenes/menu/main_menu.tscn"
const ART_PATH := "res://assets/sprites/loading_screen.png"
const BAR_PATH := "res://assets/sprites/loading_bar.png"
const ART_SIZE := Vector2(941, 1672)
# Empty trough inside the splash bar, in art pixels.
const BAR := Rect2(208, 1068, 524, 56)
# Opaque capsule inside loading_bar.png. The file has a large transparent margin.
const BAR_ART := Rect2(45, 228, 2050, 313)
const FISH_ID := "fish_blue"
const BATCH := 3
# Sprite and menu-file progress fill up to this. The remainder is the live menu.
const PREPARE_CAP := 0.9
# How quickly the bar closes the gap to the measured value. Not a load duration.
const SMOOTH_RATE := 14.0
const FINISH_RATE := 28.0
# Optional pictures may finish later. The menu scene may not.
const OPTIONAL_DEADLINE_MSEC := 12000
const MENU_FAILURE := "Couldn't open the menu."

# Editor and headless tests only. Export templates report template=true.
static var test_stall_id := ""
static var test_fail_id := ""
static var test_fail_menu := false
static var test_deadline_msec := -1

var _overlay: CanvasLayer
var _plate: Control
var _art: TextureRect
var _clip: Control
var _fill: TextureRect
var _status: Label
var _retry_button: Button
var _ids: PackedStringArray = PackedStringArray()
var _cursor := 0
var _finished := 0
var _failed := 0
var _inflight: PackedStringArray = PackedStringArray()
var _deferred: PackedStringArray = PackedStringArray()
var _retries := {}
var _actual := 0.0
var _displayed := 0.0
var _visual_ready := false
var _aspect_saved := -1
var _menu_requested := false
var _menu_packed: PackedScene
var _menu_node: Node
var _menu_retries := 0
var _menu_gave_up := false
var _retry_armed := false
var _optional_released := false
var _handoff := false
var _suspended := false
var _elapsed_msec := 0
var _tick_msec := 0
var _hooks := false
var menu_requests := 0
var retry_presses := 0
var _t0 := 0
var boot_ms := {}


static func test_reset() -> void:
	if not _static_hooks():
		return
	test_stall_id = ""
	test_fail_id = ""
	test_fail_menu = false
	test_deadline_msec = -1


static func _static_hooks() -> bool:
	return OS.has_feature("editor") and not OS.has_feature("template")


func _ready() -> void:
	_t0 = Time.get_ticks_usec()
	_tick_msec = Time.get_ticks_msec()
	_hooks = _static_hooks()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_full_screen()
	_build()
	_ids = _priority_first(Sprites.boot_ids())
	_request_menu()
	DiveObstacle.start_mask_warm()
	_kick()
	set_process(true)
	_stamp("screen")


func _process(delta: float) -> void:
	_advance_clock()
	if _handoff:
		return
	if _suspended:
		_layout()
		return
	# The menu was created last frame, so its first draw has finished.
	if _menu_node != null and not _visual_ready:
		_visual_ready = true
		_actual = 1.0
	elif _menu_node == null:
		_kick()
		_poll()
		DiveObstacle.warm_one_mask()
		if DiveObstacle.masks_ready():
			DiveCourse.warm_one_profile()
		_release_optional_if_due()
		_try_open()
	elif not DiveObstacle.masks_ready():
		DiveObstacle.warm_one_mask()
	elif not DiveCourse.profiles_ready():
		DiveCourse.warm_one_profile()
	_poll_deferred()
	_follow(delta)
	_layout()
	if _visual_ready and _displayed >= 0.999:
		_stamp("shown")
		_finish_handoff(_menu_node)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_suspended = true
		_tick_msec = Time.get_ticks_msec()
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_suspended = false
		_tick_msec = Time.get_ticks_msec()


func _advance_clock() -> void:
	var now := Time.get_ticks_msec()
	if _tick_msec <= 0:
		_tick_msec = now
	if _suspended:
		_tick_msec = now
		return
	var step := now - _tick_msec
	if step < 0:
		step = 0
	_elapsed_msec += step
	_tick_msec = now


func _deadline_msec() -> int:
	if _hooks and test_deadline_msec >= 0:
		return test_deadline_msec
	return OPTIONAL_DEADLINE_MSEC


func _priority_first(ids: PackedStringArray) -> PackedStringArray:
	var ordered := PackedStringArray()
	var seen := {}
	for id in [FISH_ID, "background", "bubbles_small"]:
		if ids.has(id) and not seen.has(id):
			seen[id] = true
			ordered.append(id)
	for id in ids:
		if id == "loading_screen" or id == "loading_bar" or seen.has(id):
			continue
		seen[id] = true
		ordered.append(id)
	return ordered


func _request_menu() -> void:
	if _menu_requested:
		return
	_menu_requested = true
	menu_requests += 1
	var err := ResourceLoader.load_threaded_request(MENU_PATH, "", false)
	if err != OK and err != ERR_ALREADY_EXISTS and err != ERR_BUSY:
		push_warning("[boot] menu request failed: %s" % error_string(err))


func _kick() -> void:
	if _optional_released:
		return
	while _inflight.size() < BATCH and _cursor < _ids.size():
		var id := _ids[_cursor]
		_cursor += 1
		var path := Sprites.sprite_path(id)
		if not ResourceLoader.exists(path):
			_failed += 1
			push_warning("[boot] missing sprite %s" % path)
			continue
		if _deferred.has(path):
			continue
		var err := ResourceLoader.load_threaded_request(path, "", false)
		if err == OK or err == ERR_ALREADY_EXISTS or err == ERR_BUSY:
			_inflight.append(path)
		else:
			var status := ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
				_inflight.append(path)
			else:
				_recover_sprite(path)


func _poll() -> void:
	var still := PackedStringArray()
	var partial := 0.0
	for path in _inflight:
		if _sprite_stalled(path):
			still.append(path)
			partial += 0.5
			continue
		if _sprite_failed(path):
			_failed += 1
			continue
		var progress: Array = [0.0]
		var status := ResourceLoader.load_threaded_get_status(path, progress)
		match status:
			ResourceLoader.THREAD_LOAD_LOADED:
				_take_sprite(path)
			ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				if not _retry_sprite(path):
					_recover_sprite(path)
				else:
					still.append(path)
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				still.append(path)
				# Stay under 1 until the loader reports the resource as loaded.
				if not progress.is_empty():
					partial += clampf(float(progress[0]), 0.0, 0.99)
			_:
				still.append(path)
	_inflight = still
	var required := float(_ids.size() + 1)
	var resource := clampf((float(_finished) + partial + _menu_fraction()) / required, 0.0, 1.0)
	# Leave the last slice for building and drawing the live menu.
	_actual = maxf(_actual, resource * PREPARE_CAP)


func _poll_deferred() -> void:
	if _deferred.is_empty():
		return
	var still := PackedStringArray()
	for path in _deferred:
		if _sprite_stalled(path):
			still.append(path)
			continue
		if _sprite_failed(path):
			_failed += 1
			continue
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_take_sprite(path)
		elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
		elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			if not _retries.has(path):
				_retries[path] = 1
				still.append(path)
			else:
				_recover_sprite(path)
		else:
			_recover_sprite(path)
	_deferred = still


func _release_optional_if_due() -> void:
	if _optional_released or _elapsed_msec < _deadline_msec():
		return
	_optional_released = true
	_stamp("deadline")
	while _cursor < _ids.size():
		var id := _ids[_cursor]
		_cursor += 1
		var path := Sprites.sprite_path(id)
		if _inflight.has(path) or _deferred.has(path):
			continue
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_deferred.append(path)
	for path in _inflight:
		if not _deferred.has(path):
			_deferred.append(path)
	_inflight = PackedStringArray()
	if not _menu_ready() and _menu_status() == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_menu_gave_up = true


func _follow(delta: float) -> void:
	# Ease toward the measured value. A stall does not count as animation time.
	var gap := _actual - _displayed
	if gap <= 0.0:
		return
	if _actual >= 1.0 and gap <= 0.004:
		_displayed = _actual
		return
	var rate := FINISH_RATE if _actual >= 1.0 else SMOOTH_RATE
	var step_delta := clampf(delta, 0.0, 0.05)
	var blend := 1.0 - exp(-rate * step_delta)
	_displayed = minf(_actual, _displayed + gap * blend)


func _retry_sprite(path: String) -> bool:
	var attempts := int(_retries.get(path, 0))
	if attempts >= 1:
		return false
	_retries[path] = attempts + 1
	var err := ResourceLoader.load_threaded_request(path, "", false)
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_take_sprite(path)
		return false
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return true
	if err != OK and err != ERR_ALREADY_EXISTS and err != ERR_BUSY:
		push_warning("[boot] retry failed for %s: %s" % [path, error_string(err)])
	return false


func _take_sprite(path: String) -> void:
	var resource := ResourceLoader.load_threaded_get(path)
	if resource is Texture2D:
		Sprites.remember(path.get_file().get_basename(), resource)
		_finished += 1
	else:
		_failed += 1
		push_warning("[boot] sprite was not a texture: %s" % path)


func _recover_sprite(path: String) -> void:
	if _sprite_failed(path):
		_failed += 1
		return
	var resource := load(path) as Texture2D
	if resource:
		Sprites.remember(path.get_file().get_basename(), resource)
		_finished += 1
	else:
		_failed += 1
		push_warning("[boot] could not load %s" % path)


func _menu_fraction() -> float:
	if _menu_forced_fail():
		return 0.0
	if _menu_packed != null:
		return 1.0
	var progress: Array = [0.0]
	var status := ResourceLoader.load_threaded_get_status(MENU_PATH, progress)
	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			var packed := ResourceLoader.load_threaded_get(MENU_PATH) as PackedScene
			if packed == null:
				return 0.0
			_menu_packed = packed
			return 1.0
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if progress.is_empty():
				return 0.0
			return clampf(float(progress[0]), 0.0, 0.99)
		_:
			return 0.0


func _menu_status() -> int:
	if _menu_forced_fail():
		return ResourceLoader.THREAD_LOAD_FAILED
	return ResourceLoader.load_threaded_get_status(MENU_PATH)


func _menu_ready() -> bool:
	if _menu_forced_fail():
		return false
	return _menu_packed != null or _menu_status() == ResourceLoader.THREAD_LOAD_LOADED


func _service_menu() -> void:
	if _menu_ready() or _menu_retries >= 2:
		return
	if _menu_forced_fail():
		_menu_retries += 1
		return
	var status := _menu_status()
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if status != ResourceLoader.THREAD_LOAD_FAILED and status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return
	_menu_retries += 1
	var err := ResourceLoader.load_threaded_request(MENU_PATH, "", false)
	status = _menu_status()
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		return
	if err != OK and err != ERR_ALREADY_EXISTS and err != ERR_BUSY:
		push_warning("[boot] menu request failed: %s" % error_string(err))
	var packed := load(MENU_PATH) as PackedScene
	if packed != null:
		_menu_packed = packed


func _assets_done() -> bool:
	return _cursor >= _ids.size() and _inflight.is_empty()


func _try_open() -> void:
	if _menu_node != null or _handoff:
		return
	if not _optional_released and not DiveObstacle.masks_ready():
		return
	if not _assets_done() and not _optional_released:
		_set_status("")
		return
	_service_menu()
	if not _menu_ready():
		if _menu_gave_up or _menu_retries >= 2:
			_show_retry()
		return
	if not _optional_released and _failed == 0 and _finished < _ids.size():
		return
	_hide_retry()
	_set_status("")
	_stamp("resources")
	_spawn_menu()


func _use_full_screen() -> void:
	var root := get_tree().root if get_tree() else null
	if root == null:
		return
	_aspect_saved = root.content_scale_aspect
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


func _restore_screen() -> void:
	if _aspect_saved < 0:
		return
	var root := get_tree().root if get_tree() else null
	if root:
		root.content_scale_aspect = _aspect_saved
	_aspect_saved = -1


func _spawn_menu() -> void:
	if _menu_node != null or _handoff:
		return
	var packed := _menu_packed if _menu_packed != null else ResourceLoader.load_threaded_get(MENU_PATH) as PackedScene
	if packed == null:
		_show_retry()
		return
	var menu := packed.instantiate()
	add_child(menu)
	move_child(menu, 0)
	if menu is Control:
		(menu as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_node = menu
	_hide_retry()
	_stamp("spawned")


func _stamp(key: String) -> void:
	boot_ms[key] = (Time.get_ticks_usec() - _t0) / 1000.0


func _finish_handoff(menu: Node) -> void:
	if _handoff or menu == null or not is_instance_valid(menu):
		return
	_handoff = true
	_restore_screen()
	var tree := get_tree()
	if tree == null:
		return
	var sprites := tree.root.get_node_or_null("Sprites")
	if sprites and sprites.has_method("adopt_deferred"):
		var pending := PackedStringArray()
		for path in _deferred:
			var id := path.get_file().get_basename()
			if sprites.peek(id) == null:
				pending.append(id)
		sprites.adopt_deferred(pending)
	tree.root.set_meta("boot_ms", boot_ms.duplicate())
	menu.reparent(tree.root, false)
	if menu is Control:
		(menu as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tree.current_scene = menu
	if sprites and sprites.has_method("start_gameplay"):
		sprites.start_gameplay()
	queue_free()


func _set_status(text: String) -> void:
	if _status == null:
		return
	_status.text = text
	_status.visible = not text.is_empty()


func _show_retry() -> void:
	_menu_gave_up = true
	_ensure_retry()
	_set_status(MENU_FAILURE)
	if _retry_button == null:
		return
	_retry_button.visible = true
	_retry_button.disabled = false
	_retry_armed = true


func _hide_retry() -> void:
	_retry_armed = false
	if _retry_button != null:
		_retry_button.visible = false
		_retry_button.disabled = true


func _on_retry_pressed() -> void:
	if not _retry_armed or _menu_node != null or _handoff:
		return
	_retry_armed = false
	retry_presses += 1
	if _retry_button != null:
		_retry_button.disabled = true
		_retry_button.visible = false
	_menu_gave_up = false
	_menu_retries = 0
	_elapsed_msec = 0
	_tick_msec = Time.get_ticks_msec()
	_optional_released = false
	_set_status("")
	if not _menu_ready() and not _menu_forced_fail():
		var status := ResourceLoader.load_threaded_get_status(MENU_PATH)
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS and status != ResourceLoader.THREAD_LOAD_LOADED:
			_menu_requested = false
			_request_menu()


func _ensure_retry() -> void:
	if _retry_button != null:
		return
	_retry_button = Button.new()
	_retry_button.name = "BootRetry"
	_retry_button.text = "Retry"
	_retry_button.focus_mode = Control.FOCUS_NONE
	_retry_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal := StyleBoxFlat.new()
	normal.bg_color = Palette.SAND
	normal.set_corner_radius_all(18)
	normal.content_margin_left = 28.0
	normal.content_margin_right = 28.0
	normal.content_margin_top = 14.0
	normal.content_margin_bottom = 14.0
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Palette.GOLD
	_retry_button.add_theme_stylebox_override("normal", normal)
	_retry_button.add_theme_stylebox_override("hover", normal)
	_retry_button.add_theme_stylebox_override("pressed", pressed)
	_retry_button.add_theme_stylebox_override("disabled", normal)
	_retry_button.add_theme_color_override("font_color", Palette.DEEP)
	_retry_button.add_theme_color_override("font_pressed_color", Palette.DEEP)
	_retry_button.add_theme_font_size_override("font_size", 28)
	_retry_button.visible = false
	_retry_button.disabled = true
	_retry_button.pressed.connect(_on_retry_pressed)
	_plate.add_child(_retry_button)


func _layout() -> void:
	var view := size
	if view.x < 8.0 or view.y < 8.0 or _art == null:
		return
	var scale := Vector2(view.x / ART_SIZE.x, view.y / ART_SIZE.y)
	_art.position = Vector2.ZERO
	_art.size = view
	var slot_pos := BAR.position * scale
	var slot_size := BAR.size * scale
	var amount := clampf(_displayed, 0.0, 1.0)
	_clip.position = slot_pos
	_clip.size = Vector2(slot_size.x * amount, slot_size.y)
	_fill.position = Vector2.ZERO
	_fill.size = slot_size
	if _status.visible:
		var note := Vector2(slot_size.x, maxf(28.0, slot_size.y * 0.8))
		_status.position = slot_pos + Vector2(0.0, slot_size.y + 10.0)
		_status.size = note
	if _retry_button != null and _retry_button.visible:
		var button_w := minf(view.x * 0.72, 460.0)
		var button_h := maxf(72.0, view.y * 0.055)
		_retry_button.position = Vector2((view.x - button_w) * 0.5, slot_pos.y + slot_size.y + 56.0)
		_retry_button.size = Vector2(button_w, button_h)


func _build() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 100
	add_child(_overlay)
	_plate = Control.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_plate.modulate = Color(1, 1, 1, 1)
	_overlay.add_child(_plate)
	_plate.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var plate := _plate
	var deep := ColorRect.new()
	deep.color = Color8(0, 82, 156)
	deep.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	deep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(deep)
	_art = TextureRect.new()
	_art.texture = load(ART_PATH)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_SCALE
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(_art)
	_clip = Control.new()
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.clip_contents = true
	plate.add_child(_clip)
	var bar_tex := load(BAR_PATH) as Texture2D
	var atlas := AtlasTexture.new()
	atlas.atlas = bar_tex
	atlas.region = BAR_ART
	_fill = TextureRect.new()
	_fill.texture = atlas
	_fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fill.stretch_mode = TextureRect.STRETCH_SCALE
	_fill.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(_fill)
	_status = UIKit.make_label("", 22, Palette.FOAM)
	_status.visible = false
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_child(_status)
	_ensure_retry()


func _sprite_id(path: String) -> String:
	return path.get_file().get_basename()


func _sprite_stalled(path: String) -> bool:
	return _hooks and test_stall_id != "" and _sprite_id(path) == test_stall_id


func _sprite_failed(path: String) -> bool:
	return _hooks and test_fail_id != "" and _sprite_id(path) == test_fail_id


func _menu_forced_fail() -> bool:
	return _hooks and test_fail_menu
