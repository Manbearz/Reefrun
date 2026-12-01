extends SceneTree


func _init() -> void:
	var failed := 0
	for safe_lane in RR.HARPOON_LANES:
		var center := RR.harpoon_lane_center(safe_lane)
		var safe_hit := RR.harpoon_area_kills_at(center, (safe_lane + 1) % RR.HARPOON_LANES, safe_lane)
		failed += _check("safe_center_%d" % safe_lane, not safe_hit)
		var band := RR.harpoon_band()
		var height := RR.harpoon_lane_height()
		var top := band.x + height * float(safe_lane)
		var bottom := top + height - 0.01
		failed += _check("safe_top_%d" % safe_lane, not RR.harpoon_area_kills_at(top + 0.01, 0, safe_lane))
		failed += _check("safe_bottom_%d" % safe_lane, not RR.harpoon_area_kills_at(bottom, 0, safe_lane))
		if safe_lane + 1 < RR.HARPOON_LANES:
			var next_y := top + height + 0.01
			var neighbor := safe_lane + 1
			var kills := RR.harpoon_area_kills_at(next_y, neighbor, safe_lane)
			failed += _check("unsafe_next_%d" % safe_lane, kills and RR.harpoon_lane_of(next_y) != safe_lane)
		var own_spear := RR.harpoon_area_kills_at(center, safe_lane, safe_lane)
		failed += _check("safe_spear_%d" % safe_lane, not own_spear)
	# A fish just across the boundary is in the next lane and can be hit.
	var edge := RR.harpoon_band().x + RR.harpoon_lane_height()
	var below := RR.harpoon_lane_of(edge - 0.01)
	var above := RR.harpoon_lane_of(edge + 0.01)
	failed += _check("boundary_split", below == 0 and above == 1)
	failed += _check("boundary_safe", not RR.harpoon_area_kills_at(edge - 0.01, 1, 0))
	failed += _check("boundary_unsafe", RR.harpoon_area_kills_at(edge + 0.01, 1, 0))
	print("[harpoon] failed=%d" % failed)
	quit(0 if failed == 0 else 1)


func _check(name: String, ok: bool) -> int:
	print("[harpoon] %s %s" % ["OK" if ok else "FAIL", name])
	return 0 if ok else 1
