extends Control

const ConsentDebugScript := preload("res://scripts/ads/consent_debug.gd")

var _device: LineEdit


func _ready() -> void:
	if AdConfig.monetization_mode() != "diagnostic":
		queue_free()
		return
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 60
	position = Vector2(8, 8)
	var title := Label.new()
	title.text = "Diagnostic consent"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	_device = LineEdit.new()
	_device.placeholder_text = "UMP test device id"
	_device.position = Vector2(0, 24)
	_device.size = Vector2(300, 32)
	_device.virtual_keyboard_enabled = true
	add_child(_device)
	_choice("EEA", Vector2(0, 62), ConsentDebugScript.GEO_EEA)
	_choice("NOT EEA", Vector2(72, 62), ConsentDebugScript.GEO_NOT_EEA)
	_choice("US STATE", Vector2(164, 62), ConsentDebugScript.GEO_REGULATED_US_STATE)
	_choice("OTHER", Vector2(260, 62), ConsentDebugScript.GEO_OTHER)
	_choice("REAL", Vector2(340, 62), ConsentDebugScript.GEO_DISABLED)


func _choice(label: String, at: Vector2, geography: int) -> void:
	var button := Button.new()
	button.text = label
	button.position = at
	button.custom_minimum_size = Vector2(68, 28)
	button.pressed.connect(_apply.bind(geography))
	add_child(button)


func _apply(geography: int) -> void:
	var ads := get_node_or_null("/root/RewardedAds")
	if ads == null or not ads.has_method("configure_diagnostic_consent"):
		return
	var device := ""
	if geography != ConsentDebugScript.GEO_DISABLED and _device != null:
		device = _device.text
	ads.configure_diagnostic_consent(geography, device)
