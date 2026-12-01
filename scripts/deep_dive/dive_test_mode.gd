class_name DiveTestMode
extends RefCounted

# Editor practice for the approved Deep Dive set. Export templates do not
# have the editor feature, so arm() cannot turn this on in a shipped build.
static var active := false
static var level := 1
static var seed := 1
static var asset_index := 0


static func allowed() -> bool:
	return OS.has_feature("editor") and not OS.has_feature("template")


static func engaged() -> bool:
	return active and allowed()


static func arm(next_level: int, next_seed: int) -> bool:
	if not allowed():
		active = false
		return false
	active = true
	level = clampi(next_level, 1, 17)
	seed = next_seed if next_seed != 0 else 1
	asset_index = clampi(asset_index, 0, catalog().size() - 1)
	DeepDiveConfig.show_bodies = false
	DeepDiveConfig.freeze_on_death = false
	return true


static func disarm() -> void:
	active = false
	DeepDiveConfig.show_bodies = false
	DeepDiveConfig.freeze_on_death = false


static func pipe_for_level(dive_level: int) -> int:
	return DeepDiveConfig.dive_pipe(clampi(dive_level, 1, 17) - 1)


static func catalog() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var nets := [
		["DD28", "net_a", 0, 0],
		["DD29", "net_a mirrored", 0, 1],
		["DD30", "net_b", 1, 0],
		["DD31", "net_b mirrored", 1, 1],
		["DD32", "net_c", 2, 0],
		["DD33", "net_c mirrored", 2, 1],
		["DD34", "net_d", 3, 0],
		["DD35", "net_d mirrored", 3, 1],
	]
	for row in nets:
		var slot := int(row[3])
		items.append(_item(str(row[0]), str(row[1]), _opening("net", 3, 1, 2, int(row[2]), slot)))
	var left_rocks := [
		["DD07", "rock_c", 0],
		["DD09", "rock_d", 1],
		["DD11", "rock_e", 2],
		["DD13", "rock_f", 3],
	]
	for row in left_rocks:
		items.append(_item(str(row[0]), str(row[1]), _opening("pillar", 3, 1, 0, int(row[2]), 0)))
	var right_rocks := [
		["DD06", "rock_b mirrored", 0],
		["DD08", "rock_c mirrored", 1],
		["DD10", "rock_d mirrored", 2],
		["DD12", "rock_e mirrored", 3],
		["DD14", "rock_f mirrored", 4],
	]
	for row in right_rocks:
		items.append(_item(str(row[0]), str(row[1]), _opening("pillar", 3, 1, 1, int(row[2]), 1)))
	items.append(_item("DD26", "bubbles_b", {"kind": "decor", "decor": "bubbles_b"}))
	items.append(_item("DD27", "bubbles_d", {"kind": "decor", "decor": "bubbles_d"}))
	items.append(_item("DD36", "planks left", _opening("wreck", 3, 1, 0, 0, -1)))
	items.append(_item("DD37", "planks right", _opening("wreck", 3, 1, 1, 1, -1)))
	items.append(_item("DD38", "mine_a", _opening("mine", 3, 1, 0, 0, -1)))
	items.append(_item("DD39", "mine_b", _opening("mine", 3, 1, 0, 1, -1)))
	items.append(_item("DD40", "mine_c", _opening("mine", 3, 1, 0, 2, -1)))
	return items


static func current_asset() -> Dictionary:
	var items := catalog()
	if items.is_empty():
		return {}
	return items[clampi(asset_index, 0, items.size() - 1)]


static func step_asset(delta: int) -> Dictionary:
	var items := catalog()
	if items.is_empty():
		return {}
	var n := items.size()
	asset_index = posmod(asset_index + delta, n)
	return items[asset_index]


static func _item(id: String, label: String, spec: Dictionary) -> Dictionary:
	return {"id": id, "label": label, "spec": spec}


static func _opening(kind: String, lane: int, span: int, side: int, variant: int, preview_slot: int) -> Dictionary:
	var gap_x := DeepDiveConfig.lane_center(lane) - DeepDiveConfig.LANE_CLEAR
	var gap_w := DeepDiveConfig.lane_center(lane + span - 1) + DeepDiveConfig.LANE_CLEAR - gap_x
	return {
		"kind": kind,
		"gap_x": gap_x,
		"gap_w": gap_w,
		"lane": lane,
		"span": span,
		"side": side,
		"variant": variant,
		"drift": 16.0,
		"travel": 0.0,
		"preview_slot": preview_slot,
	}
