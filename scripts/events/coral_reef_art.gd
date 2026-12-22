class_name CoralReefArt
extends RefCounted

# Decorative cave for Coral Caverns. Collision stays on CoralCourse samples.
#
# Artwork comes from assets/source/coral_cave_new.png, cut into pieces by
# tools/extract_coral_caverns.py. Each piece carries its own connection
# endpoints and rock face line (scripts/events/coral_cave_pieces.gd).
#
# Placement never reads image bounds. A piece is pinned by its left endpoint
# onto the course edge, rotated as a rigid piece so its right endpoint lands on
# the same edge, then lifted column by column so its rock face lies exactly on
# the collision edge. The best fitting piece is chosen from the whole set, so a
# run of upward or downward slopes can repeat as often as the course needs.
#
# Pieces join with a short overlap. The next piece fades in over the previous
# one, then the previous one fades out under it, so coverage never dips and no
# background shows through the seam.
#
# Missing artwork leaves the generated course and collision unchanged.

const Pieces := preload("res://scripts/events/coral_cave_pieces.gd")

# Pixels of tunnel per source pixel. 0.5 reads each mip level exactly.
const ART_SCALE := 0.5
# World pixels shared by two joined pieces. The next piece fades in over RAMP,
# then the previous piece fades out over TAIL.
const RAMP := 20.0
const TAIL := 8.0
# Source pixels between mesh columns and number of mesh rows per piece.
const COLUMN_STEP := 6
const ROWS := 6
# 1.0 turns each piece fully to the local slope. Lower values keep coral more
# upright and bend the rock more.
const ROT_FRACTION := 1.0
const FIT_SAMPLES := 14
# Cost per degree of rotation, per repeated piece, and per source pixel of
# rock thickness mismatch at a joint.
const TILT_COST := 0.12
const REPEAT_COST := 2.5
# Each further repeat in a row costs this much more than the one before, up to
# REPEAT_GROWTH_CAP repeats, so a long steady slope mixes pieces instead of
# tiling the one that fits best.
const REPEAT_GROWTH := 0.9
const REPEAT_GROWTH_CAP := 8.0
const THICK_COST := 0.5
# The dark rock mass starts this far inside the artwork, measured along the
# edge normal, so no gap can open between the artwork and the fill. It is
# kept well under the thinnest rock band even when a piece is turned steep.
const FILL_INSET := 4.0
# How far from the edge, along the normal, the near color deepens to the far
# color. Past that the rock keeps the far color and darkens toward the screen
# edge, so the mass reads as rock fading into depth and not as a flat box.
const FILL_DEPTH := 120.0
const FILL_EDGE_DARKEN := 0.70
# Rock tones for the mass behind the artwork: dark indigo drawn from the rock
# bands themselves, lit near the rim and deeper inside. Not black.
const ROCK_NEAR := Color(0.255, 0.125, 0.43)
const ROCK_FAR := Color(0.16, 0.075, 0.30)
const FILL_STEP := 8.0
const OFF_SCREEN := 200.0
# The mass of rock is drawn to fixed rows well past the screen instead of to
# the screen as measured when the cave was built, so a tall phone, or a window
# that changes size mid run, never shows an edge. 1400 is taller than any
# phone shape, and pieces are only left out beyond it.
const FILL_TOP := -400.0
const FILL_BOTTOM := 1800.0
const DRAW_BOTTOM := 1400.0
# World pixels per tile of the rock texture, and its size in pixels.
const ROCK_TILE := 320.0
const ROCK_TEX_SIZE := 192

static var _rock_texture: ImageTexture

var sides: Dictionary = {"top": [], "bottom": []}
var _pool: Array[MeshInstance2D] = []
# False while a cave is built ahead of the event, so the pieces stay hidden
# until the field shows them.
var reveal := true
# Meshes the last build used, and the build still in progress, if any.
var _used: Dictionary = {}
var _job: Dictionary = {}
var _preload_done := false
var _missing := 0
var last_plan: Dictionary = {}


func preload_all() -> void:
	if _preload_done:
		return
	_preload_done = true
	rock_texture()
	for entry in Pieces.PIECES:
		var tex := _load_png(str(entry["file"]))
		if tex == null:
			_missing += 1
			continue
		var piece := {
			"id": str(entry["id"]),
			"tex": tex,
			"w": int(entry["width"]),
			"h": int(entry["height"]),
			"left": int(entry["left"]),
			"right": int(entry["right"]),
			"face": PackedFloat32Array(entry["face"]),
			"thick_left": float(entry["thick_left"]),
			"thick_right": float(entry["thick_right"]),
		}
		(sides[str(entry["side"])] as Array).append(piece)


func has_art() -> bool:
	return _preload_done and _missing == 0 and not (sides["top"] as Array).is_empty() and not (sides["bottom"] as Array).is_empty()


func build(parent: Node2D, course: Dictionary) -> void:
	begin_build(parent, course)
	build_step(1 << 40)


# The whole tunnel is 5750 px, so building it takes a good fraction of a
# second. begin_build and build_step lay it out in the same order as build, a
# few milliseconds at a time, so it can be done ahead of the event without a
# long frame. The result is the same as one call to build.
func begin_build(parent: Node2D, course: Dictionary) -> void:
	preload_all()
	_pool.clear()
	_used.clear()
	_job = {}
	for child in parent.get_children():
		if child is MeshInstance2D:
			_pool.append(child)
			child.visible = false
	last_plan = {}
	if not has_art():
		return
	var samples: Array = course.get("samples", [])
	if samples.is_empty():
		return
	var mouth := float(course.get("mouth", CoralCourse.approach()))
	var length := float(course.get("length", 0.0))
	_job = {
		"parent": parent,
		"course": course,
		"end": mouth + length,
		"upper": true,
		"stage": "plan",
		"state": _plan_state(mouth),
		"plan": [],
		"index": 0,
	}


func building() -> bool:
	return not _job.is_empty()


func cancel_build() -> void:
	_job = {}


# Works on the build for about budget_usec microseconds. Returns true once it
# has finished. A step always completes one piece, so it can run a little over.
func build_step(budget_usec: int) -> bool:
	var started := Time.get_ticks_usec()
	while not _job.is_empty():
		_job_unit()
		if Time.get_ticks_usec() - started >= budget_usec:
			break
	return _job.is_empty()


func _job_unit() -> void:
	var parent: Node2D = _job["parent"]
	var course: Dictionary = _job["course"]
	var upper: bool = _job["upper"]
	var stage: String = _job["stage"]
	if stage == "plan":
		if _plan_step(course, upper, float(_job["end"]), _job["state"]):
			var plan: Array = (_job["state"] as Dictionary)["plan"]
			last_plan["top" if upper else "bottom"] = plan
			_job["plan"] = plan
			_job["stage"] = "fill"
	elif stage == "fill":
		if not _job.has("fill"):
			_job["fill"] = _fill_state(course, upper, float(course.get("mouth", CoralCourse.approach())))
		if _fill_step(course, upper, float(_job["end"]), _job["fill"], 48):
			_finish_fill(parent, upper, _job["fill"])
			_job.erase("fill")
			_job["stage"] = "pieces"
			_job["index"] = 0
	else:
		var plan: Array = _job["plan"]
		var i: int = _job["index"]
		if i < plan.size():
			if not _is_off_screen(course, upper, plan[i]):
				_add_piece(parent, course, upper, plan[i], i == 0, i == plan.size() - 1)
			_job["index"] = i + 1
		elif upper:
			_job["upper"] = false
			_job["stage"] = "plan"
			_job["state"] = _plan_state(float(course.get("mouth", CoralCourse.approach())))
		else:
			_job = {}


# Shows or hides what the last build made. Pieces left over from an earlier,
# bigger cave stay hidden whatever is asked.
func set_shown(parent: Node2D, shown: bool) -> void:
	for child in parent.get_children():
		if child is MeshInstance2D:
			child.visible = shown and _used.has(child)


# The outer funnel runs far above and below the screen. Pieces out there are
# never seen, so they are planned, which keeps the joints consistent, but not
# drawn. OFF_SCREEN is larger than a join, so a visible piece never fades in
# over a piece that was skipped.
func _is_off_screen(course: Dictionary, upper: bool, fit: Dictionary) -> bool:
	var left := _edge(course, float(fit["x_left"]), upper)
	var right := _edge(course, float(fit["x_right"]), upper)
	if upper:
		return maxf(left, right) < -OFF_SCREEN
	return minf(left, right) > DRAW_BOTTOM + OFF_SCREEN


# Edge of the playable tunnel, the same line CoralCourse.hits tests.
func _edge(course: Dictionary, x: float, upper: bool) -> float:
	var sample := CoralCourse.sample_at(course, x)
	return sample.x - sample.y if upper else sample.x + sample.y


func _face_at(face: PackedFloat32Array, u: float) -> float:
	var i := clampi(int(floor(u)), 0, face.size() - 1)
	var j := mini(i + 1, face.size() - 1)
	return lerpf(face[i], face[j], clampf(u - float(i), 0.0, 1.0))


func _plan(course: Dictionary, upper: bool, x_start: float, x_end: float) -> Array:
	var state := _plan_state(x_start)
	while not _plan_step(course, upper, x_end, state):
		pass
	return state["plan"]


func _plan_state(x_start: float) -> Dictionary:
	return {"plan": [], "x": x_start, "previous": {}, "run": 0, "guard": 0, "cursor": 0, "best": {}}


# Fits one candidate piece. Returns true when the plan reaches x_end.
# The winner is the same piece a full scan would choose, including ties.
func _plan_step(course: Dictionary, upper: bool, x_end: float, state: Dictionary) -> bool:
	var list: Array = sides["top" if upper else "bottom"]
	var plan: Array = state["plan"]
	var previous: Dictionary = state["previous"]
	var run: int = state["run"]
	var cursor := int(state.get("cursor", 0))
	var best: Dictionary = state.get("best", {})
	if cursor < list.size():
		var fit := _fit(list[cursor], course, upper, float(state["x"]), previous, run)
		if best.is_empty() or float(fit["cost"]) < float(best["cost"]):
			best = fit
		state["best"] = best
		state["cursor"] = cursor + 1
		if cursor + 1 < list.size():
			return false
	state["guard"] = int(state["guard"]) + 1
	plan.append(best)
	state["run"] = run + 1 if not previous.is_empty() and str(previous["id"]) == str(best["id"]) else 1
	state["previous"] = best["piece"]
	state["cursor"] = 0
	state["best"] = {}
	if float(best["x_right"]) >= x_end or int(state["guard"]) >= 240:
		return true
	state["x"] = _back_along_edge(course, upper, float(best["x_right"]), RAMP + TAIL)
	return false


# The x that lies `distance` back from x_right, measured straight between the
# two edge points. The overlap between pieces is an arc along the rock, so on
# a steep funnel it spans less x than on a flat road, and every piece still
# advances. On a flat edge this is exactly x_right - distance.
func _back_along_edge(course: Dictionary, upper: bool, x_right: float, distance: float) -> float:
	var right := Vector2(x_right, _edge(course, x_right, upper))
	var lo := x_right - distance
	var hi := x_right
	for _i in 24:
		var mid := (lo + hi) * 0.5
		if Vector2(mid, _edge(course, mid, upper)).distance_to(right) > distance:
			lo = mid
		else:
			hi = mid
	return hi


func _fit(piece: Dictionary, course: Dictionary, upper: bool, x_left: float, previous: Dictionary, run: int = 1) -> Dictionary:
	var face: PackedFloat32Array = piece["face"]
	var left: int = piece["left"]
	var right: int = piece["right"]
	var dxn := float(right - left)
	var dyn := face[right] - face[left]
	var chord := sqrt(dxn * dxn + dyn * dyn) * ART_SCALE
	var y_left := _edge(course, x_left, upper)
	# The right endpoint is where the course edge is one chord away. Piece
	# length is fixed, so steep sections shorten the horizontal run instead
	# of stretching the artwork.
	var lo := x_left + 1.0
	var hi := x_left + chord + 1.0
	for _i in 22:
		var mid := (lo + hi) * 0.5
		var rise := _edge(course, mid, upper) - y_left
		if sqrt((mid - x_left) * (mid - x_left) + rise * rise) < chord:
			lo = mid
		else:
			hi = mid
	var aim := atan2(_edge(course, hi, upper) - y_left, hi - x_left)
	var theta := ROT_FRACTION * (aim - atan2(dyn, dxn))
	var c := cos(theta)
	var s := sin(theta)
	var x_right := x_left + ART_SCALE * (c * dxn - s * dyn)
	var squares := 0.0
	var worst := 0.0
	for k in FIT_SAMPLES + 1:
		var u := lerpf(float(left), float(right), float(k) / float(FIT_SAMPLES))
		var lx := (u - float(left)) * ART_SCALE
		var ly := (_face_at(face, u) - face[left]) * ART_SCALE
		var wx := x_left + c * lx - s * ly
		var wy := y_left + s * lx + c * ly
		var miss := _edge(course, wx, upper) - wy
		squares += miss * miss
		worst = maxf(worst, absf(miss))
	var rms := sqrt(squares / float(FIT_SAMPLES + 1))
	var cost := rms + TILT_COST * absf(rad_to_deg(theta))
	if not previous.is_empty():
		cost += THICK_COST * absf(float(previous["thick_right"]) - float(piece["thick_left"])) * ART_SCALE
		if str(previous["id"]) == str(piece["id"]):
			cost += REPEAT_COST + REPEAT_GROWTH * minf(float(maxi(run - 1, 0)), REPEAT_GROWTH_CAP)
	return {
		"piece": piece,
		"id": str(piece["id"]),
		"x_left": x_left,
		"x_right": x_right,
		"theta": theta,
		"rms": rms,
		"worst": worst,
		"cost": cost,
	}


# Where a column of a placed piece puts its rock face. x and y are world
# pixels with the lift already applied, so y lies exactly on the course edge.
# z is the lift itself: how far the column moved after the rigid rotation.
func face_world(course: Dictionary, upper: bool, fit: Dictionary, u: float) -> Vector3:
	var piece: Dictionary = fit["piece"]
	var face: PackedFloat32Array = piece["face"]
	var left: int = piece["left"]
	var theta: float = fit["theta"]
	var x_left: float = fit["x_left"]
	var y_left := _edge(course, x_left, upper)
	var lx := (u - float(left)) * ART_SCALE
	var fy := (_face_at(face, u) - face[left]) * ART_SCALE
	var x := x_left + cos(theta) * lx - sin(theta) * fy
	var y := y_left + sin(theta) * lx + cos(theta) * fy
	var lift := _edge(course, x, upper) - y
	return Vector3(x, y + lift, lift)


func _take_mesh(parent: Node2D, node_name: String) -> MeshInstance2D:
	var node: MeshInstance2D = null
	if not _pool.is_empty():
		node = _pool.pop_back()
		# Draw order follows child order, and a joined piece must draw after
		# the piece it fades in over.
		parent.move_child(node, parent.get_child_count() - 1)
	else:
		node = MeshInstance2D.new()
		parent.add_child(node)
	node.name = node_name
	node.visible = reveal
	node.material = null
	_used[node] = true
	return node


func _add_piece(parent: Node2D, course: Dictionary, upper: bool, fit: Dictionary, first: bool, last: bool) -> void:
	var piece: Dictionary = fit["piece"]
	var tex: Texture2D = piece["tex"]
	var face: PackedFloat32Array = piece["face"]
	var left: int = piece["left"]
	var right: int = piece["right"]
	var w: int = piece["w"]
	var h: int = piece["h"]
	var theta: float = fit["theta"]
	var x_left: float = fit["x_left"]
	var y_left := _edge(course, x_left, upper)
	var c := cos(theta)
	var s := sin(theta)
	# The first and last pieces keep their rounded end caps. Joined ends stop
	# at the connection endpoints.
	var u0 := 0.0 if first else float(left)
	var u1 := float(w) if last else float(right)
	var cols: Array[float] = []
	var u := u0
	while u < u1 - 0.01:
		cols.append(u)
		u += float(COLUMN_STEP)
	cols.append(u1)
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for col in cols.size():
		var uc: float = cols[col]
		var lx := (uc - float(left)) * ART_SCALE
		# Lift the whole column so its face point sits on the collision edge.
		var lift := face_world(course, upper, fit, uc).z
		var alpha := 1.0
		if not first:
			alpha = minf(alpha, clampf((uc - float(left)) * ART_SCALE / RAMP, 0.0, 1.0))
		if not last:
			alpha = minf(alpha, clampf((float(right) - uc) * ART_SCALE / TAIL, 0.0, 1.0))
		for row in ROWS + 1:
			var v := float(h) * float(row) / float(ROWS)
			var ly := (v - face[left]) * ART_SCALE
			verts.append(Vector2(x_left + c * lx - s * ly, y_left + s * lx + c * ly + lift))
			uvs.append(Vector2(uc / float(w), v / float(h)))
			colors.append(Color(1, 1, 1, alpha))
		if col > 0:
			var b := (col - 1) * (ROWS + 1)
			var n := ROWS + 1
			for row in ROWS:
				indices.append_array(PackedInt32Array([
					b + row, b + row + 1, b + n + row,
					b + row + 1, b + n + row + 1, b + n + row,
				]))
	var node := _take_mesh(parent, "ReefTop" if upper else "ReefBottom")
	node.mesh = _mesh(verts, uvs, indices, colors)
	node.texture = tex
	node.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	node.z_index = 1


# Dark rock behind and beyond the artwork. It follows the edge of the tunnel,
# including both funnels, so the outside of the cave takes the shape of the
# rock instead of a block. The shading runs along the edge normal: lit near
# the rim, deepening into the mass, and a little darker toward the screen
# edge. A seamless rock texture breaks up the flat color.
func _add_fill(parent: Node2D, course: Dictionary, upper: bool, x_start: float, x_end: float) -> void:
	var state := _fill_state(course, upper, x_start)
	while not _fill_step(course, upper, x_end, state, 1 << 20):
		pass
	_finish_fill(parent, upper, state)


func _fill_state(_course: Dictionary, upper: bool, x_start: float) -> Dictionary:
	return {
		"outer_y": FILL_TOP if upper else FILL_BOTTOM,
		"verts": PackedVector2Array(),
		"uvs": PackedVector2Array(),
		"colors": PackedColorArray(),
		"indices": PackedInt32Array(),
		"edge_dark": Color(ROCK_FAR.r * FILL_EDGE_DARKEN, ROCK_FAR.g * FILL_EDGE_DARKEN, ROCK_FAR.b * FILL_EDGE_DARKEN, 1.0),
		"x": x_start,
		"i": 0,
	}


# Adds up to `columns` fill columns. Returns true once the far end is included.
func _fill_step(course: Dictionary, upper: bool, x_end: float, state: Dictionary, columns: int) -> bool:
	var verts: PackedVector2Array = state["verts"]
	var uvs: PackedVector2Array = state["uvs"]
	var colors: PackedColorArray = state["colors"]
	var indices: PackedInt32Array = state["indices"]
	var edge_dark: Color = state["edge_dark"]
	var outer_y := float(state["outer_y"])
	var near := ROCK_NEAR
	var far := ROCK_FAR
	for _n in columns:
		var x := float(state["x"])
		var i := int(state["i"])
		var edge := _edge(course, x, upper)
		var slope := (_edge(course, x + 4.0, upper) - _edge(course, x - 4.0, upper)) / 8.0
		# Normal pointing into the rock: up for a ceiling, down for a floor.
		var normal := Vector2(slope, -1.0).normalized() if upper else Vector2(-slope, 1.0).normalized()
		var rim := Vector2(x, edge) + normal * FILL_INSET
		var deep := rim + normal * FILL_DEPTH
		var outer := Vector2(deep.x, outer_y)
		# Fully opaque from the first column to the last. Both ends of the
		# funnel are past the top and bottom of any screen, so there is no
		# visible end to soften, and a fade there is only a hole on a tall screen.
		var a := 1.0
		for point in [rim, deep, outer]:
			verts.append(point)
			uvs.append(point / ROCK_TILE)
		colors.append(Color(near.r, near.g, near.b, a))
		colors.append(Color(far.r, far.g, far.b, a))
		colors.append(Color(edge_dark.r, edge_dark.g, edge_dark.b, a))
		if i > 0:
			var b := (i - 1) * 3
			indices.append_array(PackedInt32Array([
				b, b + 1, b + 3, b + 1, b + 4, b + 3,
				b + 1, b + 2, b + 4, b + 2, b + 5, b + 4,
			]))
		state["i"] = i + 1
		if x >= x_end:
			state["verts"] = verts
			state["uvs"] = uvs
			state["colors"] = colors
			state["indices"] = indices
			return true
		state["x"] = minf(x + FILL_STEP, x_end)
	state["verts"] = verts
	state["uvs"] = uvs
	state["colors"] = colors
	state["indices"] = indices
	return false


func _finish_fill(parent: Node2D, upper: bool, state: Dictionary) -> void:
	var node := _take_mesh(parent, "ReefFillTop" if upper else "ReefFillBottom")
	node.mesh = _mesh(state["verts"], state["uvs"], state["indices"], state["colors"])
	node.texture = rock_texture()
	node.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	node.z_index = 0


# Seamless mottled rock, close to white so it only modulates the fill color:
# broad light and dark patches with faint cracks between cells.
static func rock_texture() -> ImageTexture:
	if _rock_texture != null:
		return _rock_texture
	var broad := FastNoiseLite.new()
	broad.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	broad.seed = 1207
	broad.frequency = 0.018
	broad.fractal_octaves = 3
	var cells := FastNoiseLite.new()
	cells.noise_type = FastNoiseLite.TYPE_CELLULAR
	cells.seed = 311
	cells.frequency = 0.045
	cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var patches := broad.get_seamless_image(ROCK_TEX_SIZE, ROCK_TEX_SIZE)
	var cracks := cells.get_seamless_image(ROCK_TEX_SIZE, ROCK_TEX_SIZE)
	var image := Image.create(ROCK_TEX_SIZE, ROCK_TEX_SIZE, false, Image.FORMAT_RGBA8)
	for py in ROCK_TEX_SIZE:
		for px in ROCK_TEX_SIZE:
			var p := patches.get_pixel(px, py).r
			var c := cracks.get_pixel(px, py).r
			var shade := 0.58 + 0.26 * p + 0.20 * minf(c * 1.6, 1.0)
			image.set_pixel(px, py, Color(shade, shade * 0.95, shade * 1.03, 1.0))
	image.generate_mipmaps()
	_rock_texture = ImageTexture.create_from_image(image)
	return _rock_texture


func _mesh(verts: PackedVector2Array, uvs: PackedVector2Array, indices: PackedInt32Array, colors: PackedColorArray) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	if uvs.size() == verts.size():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if colors.size() == verts.size():
		arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _load_png(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is Texture2D:
			return loaded
	if not FileAccess.file_exists(path):
		return null
	var image := Image.new()
	if image.load(path) != OK:
		return null
	return ImageTexture.create_from_image(image)
