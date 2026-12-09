extends Node

signal share_finished(status: String)
signal utility_finished(status: String)

const WebShareScript := preload("res://scripts/share/web_share_provider.gd")
const NativeShareScript := preload("res://scripts/share/native_share_provider.gd")

var _provider: ShareProvider


func _ready() -> void:
	_provider = _make_provider()
	add_child(_provider)
	_provider.share_finished.connect(_on_provider_finished)
	_provider.utility_finished.connect(_on_utility_finished)


func is_busy() -> bool:
	return _provider != null and _provider.is_busy()


func share_image(bytes: PackedByteArray, message: String = "") -> String:
	if _provider == null:
		share_finished.emit("failed")
		return "failed"
	return _provider.share_image(bytes, message)


func copy_text(text: String) -> String:
	if _provider == null:
		return "failed"
	return _provider.copy_text(text)


func copy_image(bytes: PackedByteArray) -> String:
	if _provider == null:
		return "failed"
	return _provider.copy_image(bytes)


func save_image(bytes: PackedByteArray) -> String:
	if _provider == null:
		return "failed"
	return _provider.save_image(bytes)


func _make_provider() -> ShareProvider:
	if OS.has_feature("web"):
		return WebShareScript.new()
	return NativeShareScript.new()


func _on_provider_finished(status: String) -> void:
	share_finished.emit(status)


func _on_utility_finished(status: String) -> void:
	utility_finished.emit(status)
