extends Control

const Links := preload("res://scripts/public_links.gd")
const AccountDeletion := preload("res://scripts/account/account_deletion.gd")
const MenuPromptScript := preload("res://scripts/menu_prompt.gd")
const ArtPromptScript := preload("res://scripts/art_prompt.gd")

signal closed

var _prompt: Control
var _art: Control
var _reset_armed := false
var _busy := false


func _ready() -> void:
	visible = false
	z_index = 40
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_prompt = MenuPromptScript.new()
	add_child(_prompt)
	_art = ArtPromptScript.new()
	_art.visible = false
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)
	_refresh()


func open_sheet() -> void:
	visible = true
	_refresh()


func press_at(pos: Vector2) -> bool:
	if not visible:
		return false
	if _art != null and _art.visible and _art.has_method("press_at"):
		return bool(_art.call("press_at", pos))
	if _prompt == null or not _prompt.has_method("press_at"):
		return false
	return bool(_prompt.call("press_at", pos))


func _refresh() -> void:
	var phase := str(GameSession.account_deletion_phase)
	var notice := str(GameSession.account_deletion_notice)
	var actions := _link_actions()
	if notice == AccountDeletion.CONFIRMED and phase == AccountDeletion.PHASE_NONE:
		_reset_armed = false
		actions.append({"label": "CLOSE", "call": _close})
		_show("This account is deleted. Scores, the name, ghosts, missions, coins, and cosmetics on this device are gone.", actions)
		return
	if notice == AccountDeletion.DEVICE_RESET and phase == AccountDeletion.PHASE_NONE:
		_reset_armed = false
		actions.append({"label": "CLOSE", "call": _close})
		_show("This device was reset. The server did not confirm that the account was deleted. The account may still exist.", actions)
		return
	if _busy or phase == AccountDeletion.PHASE_DELETING:
		_show("Deleting this account.", [])
		return
	if phase == AccountDeletion.PHASE_AMBIGUOUS or phase == AccountDeletion.PHASE_WIPE:
		var line := "The connection failed. The server did not confirm deletion. The account may still exist. Nothing on this device was erased."
		if notice == AccountDeletion.REJECTED:
			line = "Deletion was not confirmed. The account may still exist on the server. Nothing on this device was erased."
		elif phase == AccountDeletion.PHASE_WIPE:
			line = "The account delete finished, and this device still has to clear the local save."
			_reset_armed = false
		if phase == AccountDeletion.PHASE_AMBIGUOUS and _reset_armed:
			line = "Reset this device only? The server account is not deleted and may still exist."
		actions.append({"label": "TRY AGAIN", "call": _confirm_delete})
		if phase == AccountDeletion.PHASE_AMBIGUOUS:
			var reset_label := "RESET DEVICE"
			if _reset_armed:
				reset_label = "RESET NOW"
			actions.append({"label": reset_label, "call": _reset_device})
		actions.append({"label": "CLOSE", "call": _close})
		_show(line, actions)
		return
	_reset_armed = false
	if GameSession.has_established_supabase_id():
		_show_delete_art()
		return
	var idle := "This device has no online account to delete. Privacy Policy and Support are below."
	actions.append({"label": "CANCEL", "call": _close})
	_show(idle, actions)


func _link_actions() -> Array:
	var actions: Array = []
	if Links.privacy_url() != "":
		actions.append({"label": "PRIVACY POLICY", "call": _open_privacy})
	if Links.support_url() != "":
		actions.append({"label": "SUPPORT", "call": _open_support})
	return actions


func _show(message: String, actions: Array) -> void:
	if _art != null:
		_art.visible = false
		_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _prompt:
		_prompt.visible = true
		_prompt.call("show_message", message, actions)


func _show_delete_art() -> void:
	if _prompt != null:
		_prompt.visible = false
	if _art == null or not _art.has_method("show_art"):
		return
	var actions: Array = [{"label": "DELETE ACCOUNT", "call": _confirm_delete}]
	if Links.support_url() != "":
		actions.append({"label": "SUPPORT", "call": _open_support})
	actions.append({"label": "CANCEL", "call": _close})
	_art.call("show_art", "account_panel", actions, _close, ArtPromptScript.ACCOUNT_REGIONS)


func _confirm_delete() -> void:
	if _busy:
		return
	var backend := get_node_or_null("/root/Backend")
	if backend == null or not backend.has_method("delete_account"):
		return
	_busy = true
	_refresh()
	var result: Dictionary = await backend.delete_account()
	_busy = false
	if str(result.get("decision", "")) == "busy":
		_refresh()
		return
	_refresh()


func _reset_device() -> void:
	if _busy:
		return
	if str(GameSession.account_deletion_phase) != AccountDeletion.PHASE_AMBIGUOUS:
		return
	if not _reset_armed:
		_reset_armed = true
		_refresh()
		return
	_busy = true
	_refresh()
	GameSession.reset_device_without_server_confirmation()
	_reset_armed = false
	_busy = false
	_refresh()


func _close() -> void:
	if _busy:
		return
	_reset_armed = false
	var notice := str(GameSession.account_deletion_notice)
	if notice == AccountDeletion.CONFIRMED or notice == AccountDeletion.DEVICE_RESET:
		GameSession.acknowledge_account_deletion_notice()
	visible = false
	closed.emit()


func _open_privacy() -> void:
	var url := Links.privacy_url()
	if url != "":
		OS.shell_open(url)


func _open_support() -> void:
	var url := Links.support_url()
	if url != "":
		OS.shell_open(url)
