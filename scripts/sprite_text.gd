class_name SpriteText
extends Control

var _text := ""
var _glyph_h := 24.0
var _gold_digits := false
var _align := HORIZONTAL_ALIGNMENT_CENTER
var _kern := 0.74
var _fit_box := false
# Draw every glyph at exactly `_glyph_h`. Otherwise one scale fits the tallest
# texture in the string, so the same letter changes size from name to name.
var _match_height := false
var _block_width := -1.0
var _line_gap := 8.0
var block_lines := 0


func configure(p_text: String, height: float, box: Vector2, align := HORIZONTAL_ALIGNMENT_CENTER, gold_digits := false, fit_box := false, kern := 1.12, match_height := false) -> void:
	var was_block := _block_width > 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = fit_box
	size = box
	_glyph_h = height
	_align = align
	_gold_digits = gold_digits
	_fit_box = fit_box
	_kern = kern
	_match_height = match_height
	_block_width = -1.0
	if was_block:
		_text = ""
	set_value(p_text)


# Word-wrapped reef glyphs. Returns the height actually used.
func configure_block(p_text: String, height: float, width: float, align := HORIZONTAL_ALIGNMENT_CENTER, line_gap := 8.0) -> float:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	_fit_box = false
	_gold_digits = false
	_match_height = false
	_glyph_h = height
	_align = align
	_kern = 1.12
	_line_gap = line_gap
	_block_width = maxf(width, 1.0)
	_text = ""
	set_value(p_text)
	return size.y


func layout_width(value: String, height: float, gold_digits := false) -> float:
	var text := value.to_upper()
	var glyphs: Array = []
	var max_h := 1.0
	for i in text.length():
		var ch := text.substr(i, 1)
		if ch == " ":
			glyphs.append(null)
			continue
		var tex := Sprites.digit(ch) if gold_digits and ch >= "0" and ch <= "9" else Sprites.glyph(ch)
		glyphs.append(tex)
		if tex:
			max_h = maxf(max_h, float(tex.get_height()))
	var scale := height / max_h
	var total := 0.0
	var kern := 1.12
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		var w := max_h * scale * 0.34
		if tex:
			w = float(tex.get_width()) * scale
		if tex and i > 0 and glyphs[i - 1] != null:
			total -= w * (1.0 - kern)
		total += w
	return total


func _glyph_scale(tex: Texture2D, max_h: float) -> float:
	if _match_height and tex != null and tex.get_height() > 0:
		return _glyph_h / float(tex.get_height())
	return _glyph_h / maxf(max_h, 1.0)


func resize_box(height: float, box: Vector2) -> void:
	size = box
	_glyph_h = height
	if _fit_box:
		clip_contents = true
	_rebuild()


func set_value(value: String) -> void:
	var next := value.to_upper()
	if _text == next and get_child_count() > 0:
		return
	_text = next
	_rebuild()


func _rebuild() -> void:
	if _block_width > 0.0:
		_rebuild_block()
		return
	for child in get_children():
		remove_child(child)
		child.free()
	var glyphs: Array = []
	var max_h := 1.0
	for i in _text.length():
		var ch := _text.substr(i, 1)
		if ch == " ":
			glyphs.append(null)
			continue
		var tex := Sprites.digit(ch) if _gold_digits and ch >= "0" and ch <= "9" else Sprites.glyph(ch)
		glyphs.append(tex)
		if tex:
			max_h = maxf(max_h, float(tex.get_height()))
	var widths: PackedFloat32Array = PackedFloat32Array()
	var scales: PackedFloat32Array = PackedFloat32Array()
	var total := 0.0
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		var scale := _glyph_scale(tex, max_h)
		var w := max_h * scale * 0.34
		if tex:
			w = float(tex.get_width()) * scale
		widths.append(w)
		scales.append(scale)
		if tex and i > 0 and glyphs[i - 1] != null:
			total -= w * (1.0 - _kern)
		total += w
	if _fit_box and total > size.x and total > 0.0:
		var shrink := size.x / total
		total *= shrink
		for i in widths.size():
			widths[i] *= shrink
			scales[i] *= shrink
	var x := 0.0
	if _align == HORIZONTAL_ALIGNMENT_CENTER:
		x = (size.x - total) * 0.5
	elif _align == HORIZONTAL_ALIGNMENT_RIGHT:
		x = size.x - total
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		var w := widths[i]
		if tex == null:
			x += w
			continue
		if i > 0 and glyphs[i - 1] != null:
			x -= w * (1.0 - _kern)
		var dh := float(tex.get_height()) * scales[i]
		var digit := TextureRect.new()
		digit.texture = tex
		digit.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		digit.stretch_mode = TextureRect.STRETCH_SCALE
		digit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		digit.size = Vector2(w, dh)
		digit.position = Vector2(x, (size.y - dh) * 0.5)
		add_child(digit)
		x += w


func _rebuild_block() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	var words := _text.split(" ", false)
	var max_h := 1.0
	for word in words:
		max_h = maxf(max_h, _sample_height(word))
	var lines: PackedStringArray = PackedStringArray()
	var current := ""
	for word in words:
		var trial := word if current.is_empty() else "%s %s" % [current, word]
		if current.is_empty() or _line_width(trial, max_h, 1.0) <= _block_width:
			current = trial
		else:
			lines.append(current)
			current = word
	if not current.is_empty():
		lines.append(current)
	block_lines = lines.size()
	if lines.is_empty():
		size = Vector2(_block_width, _glyph_h)
		return
	var scale := 1.0
	for line in lines:
		var width := _line_width(line, max_h, 1.0)
		if width > _block_width and width > 0.0:
			scale = minf(scale, _block_width / width)
	var line_h := _glyph_h * scale
	var gap := _line_gap * scale
	var y := 0.0
	for line in lines:
		_place_line(line, max_h, scale, y, line_h)
		y += line_h + gap
	if lines.size() > 0:
		y -= gap
	size = Vector2(_block_width, maxf(y, line_h))


func _sample_height(text: String) -> float:
	var max_h := 1.0
	for i in text.length():
		var tex := _glyph_tex(text.substr(i, 1))
		if tex:
			max_h = maxf(max_h, float(tex.get_height()))
	return max_h


func _glyph_tex(ch: String) -> Texture2D:
	if ch == " ":
		return null
	return Sprites.digit(ch) if _gold_digits and ch >= "0" and ch <= "9" else Sprites.glyph(ch)


func _line_width(text: String, max_h: float, scale: float) -> float:
	var total := 0.0
	var prev := false
	for i in text.length():
		var tex := _glyph_tex(text.substr(i, 1))
		var glyph_scale := _glyph_scale(tex, max_h) * scale
		var w := max_h * glyph_scale * 0.34
		if tex:
			w = float(tex.get_width()) * glyph_scale
		if tex and prev:
			total -= w * (1.0 - _kern)
		total += w
		prev = tex != null
	return total


func _place_line(text: String, max_h: float, scale: float, y: float, line_h: float) -> void:
	var widths: PackedFloat32Array = PackedFloat32Array()
	var scales: PackedFloat32Array = PackedFloat32Array()
	var glyphs: Array = []
	var total := 0.0
	for i in text.length():
		var tex := _glyph_tex(text.substr(i, 1))
		var glyph_scale := _glyph_scale(tex, max_h) * scale
		var w := max_h * glyph_scale * 0.34
		if tex:
			w = float(tex.get_width()) * glyph_scale
		glyphs.append(tex)
		widths.append(w)
		scales.append(glyph_scale)
		if tex and i > 0 and glyphs[i - 1] != null:
			total -= w * (1.0 - _kern)
		total += w
	var x := 0.0
	if _align == HORIZONTAL_ALIGNMENT_CENTER:
		x = (_block_width - total) * 0.5
	elif _align == HORIZONTAL_ALIGNMENT_RIGHT:
		x = _block_width - total
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		var w := widths[i]
		if tex == null:
			x += w
			continue
		if i > 0 and glyphs[i - 1] != null:
			x -= w * (1.0 - _kern)
		var dh := float(tex.get_height()) * scales[i]
		var digit := TextureRect.new()
		digit.texture = tex
		digit.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		digit.stretch_mode = TextureRect.STRETCH_SCALE
		digit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		digit.size = Vector2(w, dh)
		digit.position = Vector2(x, y + (line_h - dh) * 0.5)
		add_child(digit)
		x += w
