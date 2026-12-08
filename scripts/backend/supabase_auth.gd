extends RefCounted

# STAGE 2 — anonymous auth.
# Later: link this anonymous user to Apple / Google via supabase.auth.linkIdentity.
# Do not put service-role keys here.

const ConfigScript := preload("res://scripts/backend/supabase_config.gd")
const StoreScript := preload("res://scripts/atomic_config_store.gd")

var access_token := ""
var refresh_token := ""
var user_id := ""
var expires_at := 0
# A refresh token the server has rejected. Kept on disk; not treated as a new install.
var refresh_rejected := false
# The session file exists but no copy could be read. Do not mint a replacement account.
var session_unrecoverable := false
# The loaded session belongs to a different player than the profile. The file is
# left untouched. Online calls stay off until the session user matches.
var identity_held := false
var identity_mismatch := false
var session_source := ""
var _disk_cfg: ConfigFile
var _store


func has_session() -> bool:
	if identity_mismatch or identity_held:
		return false
	return not access_token.is_empty() and not user_id.is_empty()


func has_refresh_token() -> bool:
	return not refresh_token.strip_edges().is_empty()


func access_token_fresh(leeway_sec: int = 30) -> bool:
	if access_token.is_empty() or access_token.begins_with("sb_publishable_"):
		return false
	if expires_at <= 0:
		return false
	return expires_at > int(Time.get_unix_time_from_system()) + leeway_sec


func needs_refresh(leeway_sec: int = 30) -> bool:
	return has_refresh_token() and not access_token_fresh(leeway_sec)


func can_restore() -> bool:
	return not user_id.is_empty() and (not access_token.is_empty() or has_refresh_token())


func load_session() -> bool:
	session_unrecoverable = false
	identity_held = false
	var found: Dictionary = _files().recover(ConfigScript.SESSION_PATH, Callable(StoreScript, "session_verdict"))
	session_source = str(found.get("source", ""))
	if bool(found.get("blocked", false)):
		session_unrecoverable = true
		session_source = str(found.get("reason", ""))
		push_error("[auth] session hold reason=%s" % session_source)
		return false
	if not bool(found.get("ok", false)):
		session_source = "new_install"
		return false
	var cfg: ConfigFile = found.get("cfg", null)
	if cfg == null:
		session_unrecoverable = true
		push_error("[auth] session hold reason=unrecoverable")
		return false
	_disk_cfg = cfg
	if session_source != "primary" and session_source != "":
		# A backup token may already have been rotated. The caller must try it
		# and must not treat a rejection as a brand-new player.
		push_warning("[auth] session recovered source=%s" % session_source)
	access_token = str(cfg.get_value("session", "access_token", ""))
	refresh_token = str(cfg.get_value("session", "refresh_token", ""))
	user_id = str(cfg.get_value("session", "user_id", ""))
	expires_at = int(cfg.get_value("session", "expires_at", 0))
	# Headless tests persist non-JWT placeholders in this same file. Sending one
	# as a Bearer token makes PostgREST return 401 (PGRST301, not a JWT).
	if not _is_user_jwt(access_token):
		access_token = ""
		expires_at = 0
		if not has_refresh_token():
			user_id = ""
	return can_restore()


func save_session() -> bool:
	if session_unrecoverable or identity_held:
		push_error("[auth] session not written reason=%s" % ("unrecoverable" if session_unrecoverable else "identity_held"))
		return false
	var cfg := StoreScript.copy_config(_disk_cfg)
	cfg.set_value("session", "access_token", access_token)
	cfg.set_value("session", "refresh_token", refresh_token)
	cfg.set_value("session", "user_id", user_id)
	cfg.set_value("session", "expires_at", expires_at)
	cfg.set_value("meta", "schema", StoreScript.SCHEMA_VERSION)
	cfg.set_value("meta", "generation", StoreScript.generation_of(_disk_cfg) + 1)
	var err: Error = _files().commit(ConfigScript.SESSION_PATH, cfg, Callable(StoreScript, "session_verdict"))
	if err != OK:
		push_warning("[auth] session write failed code=%d" % err)
		return false
	_disk_cfg = cfg
	session_source = "primary"
	return true


func drop_local_session() -> void:
	access_token = ""
	refresh_token = ""
	user_id = ""
	expires_at = 0
	_disk_cfg = ConfigFile.new()
	for suffix in ["", ".tmp", ".bak", ".holding", ".bak.tmp"]:
		var candidate: String = ConfigScript.SESSION_PATH + str(suffix)
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(candidate))


func hold_credentials() -> void:
	# Drop in-memory secrets only. The session file stays where it is.
	identity_held = true
	access_token = ""
	refresh_token = ""
	expires_at = 0


func _files():
	if _store == null:
		_store = StoreScript.new()
	return _store


func apply_payload(data: Variant, persist: bool = true) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var root: Dictionary = data
	var session: Dictionary = root
	var session_raw: Variant = root.get("session", null)
	if typeof(session_raw) == TYPE_DICTIONARY:
		session = session_raw
	var token := str(session.get("access_token", root.get("access_token", "")))
	var refresh := str(session.get("refresh_token", root.get("refresh_token", "")))
	var uid := _extract_user_id(root, session)
	if token.is_empty():
		return false
	# A refresh for a different account must not be attached to the current user.
	if not uid.is_empty() and not user_id.is_empty() and uid != user_id:
		identity_mismatch = true
		return false
	access_token = token
	if not refresh.is_empty():
		refresh_token = refresh
	if not uid.is_empty() and (user_id.is_empty() or uid == user_id):
		user_id = uid
	var expires_in := int(session.get("expires_in", root.get("expires_in", 3600)))
	var explicit_exp := int(session.get("expires_at", root.get("expires_at", 0)))
	if explicit_exp > 100000:
		expires_at = explicit_exp
	else:
		expires_at = int(Time.get_unix_time_from_system()) + maxi(expires_in, 60)
	refresh_rejected = false
	if persist:
		save_session()
	return not access_token.is_empty() and not user_id.is_empty()


func restore_disk_credentials() -> void:
	# Drop a token that was applied in memory but must not replace the file.
	identity_mismatch = true
	if _disk_cfg == null:
		access_token = ""
		refresh_token = ""
		expires_at = 0
		return
	access_token = str(_disk_cfg.get_value("session", "access_token", ""))
	refresh_token = str(_disk_cfg.get_value("session", "refresh_token", ""))
	user_id = str(_disk_cfg.get_value("session", "user_id", ""))
	expires_at = int(_disk_cfg.get_value("session", "expires_at", 0))
	identity_mismatch = true


func apply_user_id(uid: String) -> bool:
	var clean := uid.strip_edges()
	if clean.is_empty() or clean.begins_with("local_"):
		return false
	user_id = clean
	if has_session():
		save_session()
		return true
	return false


func _extract_user_id(root: Dictionary, session: Dictionary) -> String:
	for block in [root.get("user", null), session.get("user", null)]:
		if typeof(block) == TYPE_DICTIONARY:
			var uid := str(block.get("id", "")).strip_edges()
			if not uid.is_empty():
				return uid
	return ""


func _is_user_jwt(token: String) -> bool:
	var parts := token.strip_edges().split(".", false)
	return (
		parts.size() == 3
		and not parts[0].is_empty()
		and not parts[1].is_empty()
		and not parts[2].is_empty()
	)


func signup_url() -> String:
	return ConfigScript.project_url() + "/auth/v1/signup"


func refresh_url() -> String:
	return ConfigScript.project_url() + "/auth/v1/token?grant_type=refresh_token"


func user_url() -> String:
	return ConfigScript.project_url() + "/auth/v1/user"
