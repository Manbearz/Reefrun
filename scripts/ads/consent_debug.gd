class_name ConsentDebug
extends RefCounted

const AdCfg := preload("res://scripts/ads/ad_config.gd")

# These match DebugGeography and UMP SDK 3.1.0. They are not applied unless
# the packed ad mode is exactly "diagnostic".
const GEO_DISABLED := 0
const GEO_EEA := 1
const GEO_NOT_EEA := 2
const GEO_REGULATED_US_STATE := 3
const GEO_OTHER := 4


static func enabled(mode: String) -> bool:
	return AdCfg.normalize_mode(mode) == "diagnostic"


static func geography_name(geography: int) -> String:
	match geography:
		GEO_EEA:
			return "eea"
		GEO_NOT_EEA:
			return "not_eea"
		GEO_REGULATED_US_STATE:
			return "regulated_us_state"
		GEO_OTHER:
			return "other"
		_:
			return "disabled"


static func settings(mode: String, geography: int, device_id: String) -> ConsentDebugSettings:
	if not enabled(mode):
		return null
	var hashed := device_id.strip_edges()
	if geography == GEO_DISABLED and hashed.is_empty():
		return null
	var debug := ConsentDebugSettings.new()
	debug.debug_geography = geography
	if not hashed.is_empty():
		var ids: Array[String] = [hashed]
		debug.test_device_hashed_ids = ids
	return debug
