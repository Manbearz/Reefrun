extends SceneTree

const SRC := "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/tools/output/splash/original.png"
const DEST := "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/assets/ui/Lunar Entertainment Splash Screen.png"
const OUT := "C:/Users/civis/Documents/LunarEnt/GodotGames/Reefrun/tools/output/splash"
# 12.5% smaller, the middle of the requested 10–15% range.
const SCALE := 0.875
const PHONE := Vector2i(1170, 2532)
const PREVIEW := Vector2i(585, 1266)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var original := Image.load_from_file(SRC)
	if original == null or original.is_empty():
		push_error("[splash] original missing")
		quit(1)
		return
	original.convert(Image.FORMAT_RGBA8)
	var scaled := _shrink(original, SCALE)
	var before := _cover(original, PREVIEW)
	var after := _cover(scaled, PREVIEW)
	before.save_png(OUT + "/iphone13_before.png")
	after.save_png(OUT + "/iphone13_after.png")
	var pair := Image.create(PREVIEW.x * 2 + 16, PREVIEW.y, false, Image.FORMAT_RGBA8)
	pair.fill(Color(0, 0, 0, 1))
	pair.blit_rect(before, Rect2i(0, 0, before.get_width(), before.get_height()), Vector2i(0, 0))
	pair.blit_rect(after, Rect2i(0, 0, after.get_width(), after.get_height()), Vector2i(PREVIEW.x + 16, 0))
	pair.save_png(OUT + "/iphone13_compare.png")
	var err := scaled.save_png(DEST)
	print("[splash] wrote scale %.3f size %dx%d err=%s phone %dx%d" % [SCALE, scaled.get_width(), scaled.get_height(), err, PHONE.x, PHONE.y])
	var mid := scaled.get_pixel(512, 656)
	var corner := scaled.get_pixel(0, 0)
	print("[splash] pixel 512,656 %s corner %s" % [mid, corner])
	quit(0)


func _shrink(source: Image, scale: float) -> Image:
	var w := source.get_width()
	var h := source.get_height()
	var nw := int(round(float(w) * scale))
	var nh := int(round(float(h) * scale))
	var small := source.duplicate()
	small.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var ox := int((w - nw) / 2)
	var oy := int((h - nh) / 2)
	for y in h:
		for x in w:
			var sx := _mirror(x - ox, nw)
			var sy := _mirror(y - oy, nh)
			out.set_pixel(x, y, small.get_pixel(sx, sy))
	out.blit_rect(small, Rect2i(0, 0, nw, nh), Vector2i(ox, oy))
	return out


func _mirror(index: int, length: int) -> int:
	var i := index
	var guard := 0
	while (i < 0 or i >= length) and guard < 8:
		guard += 1
		if i < 0:
			i = -i - 1
		elif i >= length:
			i = (length - 1) - (i - length)
	return clampi(i, 0, length - 1)


func _cover(source: Image, view: Vector2i) -> Image:
	var out := Image.create(view.x, view.y, false, Image.FORMAT_RGBA8)
	var scale := maxf(float(view.x) / float(source.get_width()), float(view.y) / float(source.get_height()))
	var drawn := Vector2(source.get_width(), source.get_height()) * scale
	var offset := (drawn - Vector2(view)) * 0.5
	for y in view.y:
		for x in view.x:
			var sx := (float(x) + offset.x) / scale
			var sy := (float(y) + offset.y) / scale
			out.set_pixel(x, y, source.get_pixel(clampi(int(sx), 0, source.get_width() - 1), clampi(int(sy), 0, source.get_height() - 1)))
	return out
