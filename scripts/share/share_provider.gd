class_name ShareProvider
extends Node

signal share_finished(status: String)
signal utility_finished(status: String)


func is_busy() -> bool:
	return false


func share_image(_bytes: PackedByteArray, _message: String = "") -> String:
	share_finished.emit("failed")
	return "failed"


func copy_text(text: String) -> String:
	var clean := text.strip_edges()
	if clean == "" or clean.contains("eyJ") or clean.contains("sb_secret") or clean.contains("service_role"):
		return "failed"
	if DisplayServer.get_name() == "headless":
		return "copied"
	DisplayServer.clipboard_set(clean)
	return "copied"


func copy_image(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return "failed"
	return "unavailable"


func save_image(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return "failed"
	return "unavailable"
