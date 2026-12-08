extends Control

const SpriteTextScript := preload("res://scripts/sprite_text.gd")
const Links := preload("res://scripts/public_links.gd")
const AccountDeletion := preload("res://scripts/account/account_deletion.gd")

var _body: SpriteTextScript
var _confirm: Button
var _cancel: Button
var _retry: Button
var _privacy: Button
var _support: Button
var _busy := false


func _ready() -> void:
	visible = false
	z_index = 40
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0.035294, 0.12549, 0.92)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var panel := ColorRect.new()
	panel.color = Color(0.03, 0.16, 0.28, 1)
	panel.position = Vector2(36, 180)
	panel.size = Vector2(468, 560)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_body = SpriteTextScript.new()
	_body.position = Vector2(52, 200)
	_body.configure("Account", 22, Vector2(436, 280), HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_body)
	_privacy = _word_button("PRIVACY POLICY", Vector2(90, 500), _open_privacy)
	_support = _word_button("SUPPORT", Vector2(90, 548), _open_support)
	_confirm = _word_button("DELETE ACCOUNT", Vector2(90, 620), _confirm_delete)
	_retry = _word_button("TRY AGAIN", Vector2(90, 620), _confirm_delete)
	_cancel = _word_button("CANCEL", Vector2(300, 620), _close)
	_refresh()


func open_sheet() -> void:
	visible = true
	_refresh()


func _word_button(label: String, at: Vector2, handler: Callable) -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.position = at
	button.custom_minimum_size = Vector2(150, 36)
	button.size = Vector2(150, 36)
	button.pressed.connect(handler)
	var text := SpriteTextScript.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.configure(label, 16, Vector2(150, 28), HORIZONTAL_ALIGNMENT_CENTER)
	button.add_child(text)
	add_child(button)
	return button


func _refresh() -> void:
	var phase := str(GameSession.account_deletion_phase)
	var notice := str(GameSession.account_deletion_notice)
	_privacy.visible = Links.privacy_url() != ""
	_support.visible = Links.support_url() != ""
	_confirm.visible = false
	_retry.visible = false
	_cancel.visible = true
	_confirm.disabled = _busy
	_retry.disabled = _busy
	if notice == AccountDeletion.CONFIRMED and phase == AccountDeletion.PHASE_NONE:
		_body.configure("This account is deleted. Scores, the name, ghosts, missions, coins, and cosmetics on this device are gone.", 18, Vector2(436, 280))
		_cancel.get_child(0).configure("CLOSE", 16, Vector2(150, 28))
		return
	if _busy or phase == AccountDeletion.PHASE_DELETING:
		_body.configure("Deleting this account.", 18, Vector2(436, 280))
		_cancel.visible = false
		return
	if phase == AccountDeletion.PHASE_AMBIGUOUS or phase == AccountDeletion.PHASE_WIPE:
		var line := "The connection failed. Nothing on this device was erased."
		if notice == AccountDeletion.REJECTED:
			line = "Deletion was not confirmed. Nothing on this device was erased."
		elif phase == AccountDeletion.PHASE_WIPE:
			line = "The account delete finished, and this device still has to clear the local save."
		_body.configure(line, 18, Vector2(436, 280))
		_retry.visible = true
		_cancel.get_child(0).configure("CLOSE", 16, Vector2(150, 28))
		return
	_body.configure("Delete this account? Scores, the name, ghosts, missions, coins, and cosmetics on this device are erased. This cannot be undone.", 18, Vector2(436, 280))
	_confirm.visible = GameSession.has_established_supabase_id()
	if not _confirm.visible:
		_body.configure("This device has no online account to delete. Privacy and support open here when their pages are published.", 18, Vector2(436, 280))
	_cancel.get_child(0).configure("CANCEL", 16, Vector2(150, 28))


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


func _close() -> void:
	if _busy:
		return
	if str(GameSession.account_deletion_notice) == AccountDeletion.CONFIRMED:
		GameSession.acknowledge_account_deletion_notice()
	visible = false


func _open_privacy() -> void:
	var url := Links.privacy_url()
	if url != "":
		OS.shell_open(url)


func _open_support() -> void:
	var url := Links.support_url()
	if url != "":
		OS.shell_open(url)
