extends SceneTree

# Safe enclosure for the moon and both text lines on the 1024x1536 plate.
# The plate is scaled to 0.875 around its center, so the logo sits inside this
# rect with a larger margin. Cover mode still has to keep the whole rect.
const LOGO := Rect2(180, 320, 660, 620)
const WORDMARK := Vector2i(512, 656)
const ART_SIZE := Vector2(1024, 1536)

const VIEWS := [
	["9:16", Vector2(1080, 1920), true],
	["19.5:9", Vector2(1080, 2340), true],
	["20:9", Vector2(1080, 2400), true],
	["iphone13", Vector2(1170, 2532), true],
	["desktop_window", Vector2(393, 852), true],
	["desktop_viewport", Vector2(540, 960), true],
	["web_viewport", Vector2(540, 960), true],
	["web_landscape", Vector2(1920, 1080), false],
]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	ok = _check("project cover", _project()) and ok
	ok = _check("ios launch fill", _ios()) and ok
	ok = _check("loading screen unchanged", _loading_screen()) and ok
	ok = _check("cover geometry", _geometry()) and ok
	ok = _check("scaled plate", _scaled_plate()) and ok
	print("[boot-splash] ok=%s" % ok)
	quit(0 if ok else 1)


func _project() -> bool:
	var project := FileAccess.get_file_as_string("res://project.godot")
	var mode := int(ProjectSettings.get_setting("application/boot_splash/stretch_mode"))
	if mode != RenderingServer.SPLASH_STRETCH_MODE_COVER:
		push_error("[boot-splash] stretch_mode %s is not cover" % mode)
		return false
	if not bool(ProjectSettings.get_setting("application/boot_splash/use_filter")):
		push_error("[boot-splash] splash filtering is off")
		return false
	if not project.contains('boot_splash/image="uid://b0dou2y616hse"'):
		push_error("[boot-splash] boot image is not the Lunar Entertainment splash")
		return false
	var imported := FileAccess.get_file_as_string("res://assets/ui/Lunar Entertainment Splash Screen.png.import")
	if not imported.contains('uid="uid://b0dou2y616hse"'):
		push_error("[boot-splash] splash uid does not match the Lunar Entertainment artwork")
		return false
	var texture := load("res://assets/ui/Lunar Entertainment Splash Screen.png") as Texture2D
	if texture == null or texture.get_size() != ART_SIZE:
		push_error("[boot-splash] artwork size %s" % (texture.get_size() if texture else Vector2.ZERO))
		return false
	return true


func _ios() -> bool:
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	var ios_at := preset.find('name="iOS"')
	var web_at := preset.find('name="Web"')
	if ios_at < 0 or web_at < ios_at:
		push_error("[boot-splash] iOS export preset was not found")
		return false
	var ios := preset.substr(ios_at, web_at - ios_at)
	if not ios.contains("storyboard/image_scale_mode=3"):
		push_error("[boot-splash] iOS launch image is not Scale to Fill")
		return false
	if not ios.contains('storyboard/custom_image@2x="res://assets/ui/Lunar Entertainment Splash Screen.png"'):
		return false
	if not ios.contains('storyboard/custom_image@3x="res://assets/ui/Lunar Entertainment Splash Screen.png"'):
		return false
	var android_at := preset.find('name="Android"')
	if android_at < 0 or not preset.substr(android_at).contains("screen/edge_to_edge=true"):
		push_error("[boot-splash] Android is not edge to edge")
		return false
	return true


func _loading_screen() -> bool:
	var script := FileAccess.get_file_as_string("res://scenes/boot/loading_screen.gd")
	return (
		script.contains('const ART_PATH := "res://assets/sprites/loading_screen.png"')
		and script.contains("const PREPARE_CAP := 0.9")
		and script.contains("const SMOOTH_RATE := 14.0")
		and script.contains("const FINISH_RATE := 28.0")
		and script.contains("const BATCH := 3")
	)


func _scaled_plate() -> bool:
	var image := Image.load_from_file("res://assets/ui/Lunar Entertainment Splash Screen.png")
	if image == null or image.get_width() != 1024 or image.get_height() != 1536:
		push_error("[boot-splash] plate is not 1024x1536")
		return false
	var word := image.get_pixel(WORDMARK.x, WORDMARK.y)
	# The unscaled wordmark lived at y=640. After the 0.875 scale it sits here.
	if word.r < 0.45 or word.g < 0.65 or word.b < 0.90:
		push_error("[boot-splash] wordmark pixel %s is not the scaled logo" % word)
		return false
	var corner := image.get_pixel(0, 0)
	var opposite := image.get_pixel(1023, 1535)
	if corner.a < 0.99 or opposite.a < 0.99 or corner.b < 0.08 or opposite.b < 0.08:
		push_error("[boot-splash] plate corner is blank")
		return false
	return true


func _geometry() -> bool:
	var ok := true
	for view in VIEWS:
		var name: String = view[0]
		var size: Vector2 = view[1]
		var require_logo: bool = view[2]
		var visible := _cover_source(ART_SIZE, size)
		if not _covers(visible, size) or not _centered(visible):
			push_error("[boot-splash] %s does not cover the window %s" % [name, visible])
			ok = false
			continue
		var source_aspect := visible.size.x / visible.size.y
		var view_aspect := size.x / size.y
		if not is_equal_approx(source_aspect, view_aspect):
			push_error("[boot-splash] %s distorts the artwork" % name)
			ok = false
		var logo_ok := visible.encloses(LOGO)
		print("[boot-splash] %s %sx%s logo=%s crop=%s" % [name, size.x, size.y, logo_ok, visible])
		if require_logo and not logo_ok:
			push_error("[boot-splash] %s crops the Lunar Entertainment logo" % name)
			ok = false
	return ok


func _cover_source(image_size: Vector2, view: Vector2) -> Rect2:
	var scale := maxf(view.x / image_size.x, view.y / image_size.y)
	var drawn := image_size * scale
	var offset := (drawn - view) * 0.5
	return Rect2(offset / scale, view / scale)


func _centered(visible: Rect2) -> bool:
	var left := visible.position.x
	var right := ART_SIZE.x - visible.end.x
	var top := visible.position.y
	var bottom := ART_SIZE.y - visible.end.y
	return is_equal_approx(left, right) and is_equal_approx(top, bottom)


func _covers(visible: Rect2, view: Vector2) -> bool:
	if visible.position.x < -0.05 or visible.position.y < -0.05:
		return false
	if visible.end.x > ART_SIZE.x + 0.05 or visible.end.y > ART_SIZE.y + 0.05:
		return false
	var scale := maxf(view.x / ART_SIZE.x, view.y / ART_SIZE.y)
	var drawn := ART_SIZE * scale
	return drawn.x + 0.05 >= view.x and drawn.y + 0.05 >= view.y


func _check(label: String, passed: bool) -> bool:
	if not passed:
		push_error("[boot-splash] failed %s" % label)
	return passed
