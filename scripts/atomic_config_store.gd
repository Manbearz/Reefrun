class_name AtomicConfigStore
extends RefCounted

# Crash-resistant ConfigFile commits. A save lands in a temp file, is checked,
# and only then replaces the live file. The previous live file is copied to
# .bak first. A backup is updated only from a file that already passed verdict.

const SCHEMA_VERSION := 1

# Test seam. Production leaves this empty.
# temp, backup, replace, reenter, busy
static var fault := ""

var last_nested_error := OK
var _busy := false
var _verdict: Callable


func recover(path: String, verdict: Callable) -> Dictionary:
	_verdict = verdict
	var primary := _inspect(path)
	var temp := _inspect(_temp_path(path))
	var backup := _inspect(_backup_path(path))
	var holding := _inspect(_holding_path(path))
	if primary.kind == "future" or backup.kind == "future" or temp.kind == "future" or holding.kind == "future":
		# A newer schema is not loaded and not overwritten, including by an older backup.
		return _blocked("unsupported_version")
	if primary.kind == "ok":
		# A finished temp with a higher generation is a commit whose replace did not land.
		if temp.kind == "ok" and int(temp.generation) > int(primary.generation):
			return _picked(temp, "temp")
		return _picked(primary, "primary")
	var best: Dictionary = {}
	var best_slot := ""
	# Equal generations keep the earlier slot: backup, then the parked live file, then temp.
	for slot in ["backup", "holding", "temp"]:
		var rec: Dictionary = backup if slot == "backup" else holding if slot == "holding" else temp
		if str(rec.get("kind", "")) != "ok":
			continue
		if best.is_empty() or int(rec.generation) > int(best.generation):
			best = rec
			best_slot = slot
	if not best.is_empty():
		return _picked(best, best_slot)
	if primary.kind != "missing" or temp.kind != "missing" or backup.kind != "missing" or holding.kind != "missing":
		return _blocked("unrecoverable")
	return {
		"ok": false,
		"blocked": false,
		"reason": "new_install",
		"source": "",
		"cfg": null,
		"generation": 0,
	}


func commit(path: String, cfg: ConfigFile, verdict: Callable) -> Error:
	if fault == "busy":
		return ERR_BUSY
	if _busy:
		return ERR_BUSY
	_busy = true
	_verdict = verdict
	var err := _commit(path, cfg, verdict)
	_busy = false
	return err


static func profile_verdict(cfg: ConfigFile) -> String:
	if cfg == null or not cfg.has_section("player"):
		return "invalid"
	var schema := _schema_kind(cfg)
	if schema != "ok":
		return schema
	if cfg.has_section_key("player", "coins"):
		var coins: Variant = cfg.get_value("player", "coins")
		if typeof(coins) != TYPE_INT and typeof(coins) != TYPE_FLOAT:
			return "invalid"
		if int(coins) < 0:
			return "invalid"
	if cfg.has_section_key("meta", "generation"):
		var generation: Variant = cfg.get_value("meta", "generation")
		if typeof(generation) != TYPE_INT and typeof(generation) != TYPE_FLOAT:
			return "invalid"
		if int(generation) < 0:
			return "invalid"
	return "ok"


static func session_verdict(cfg: ConfigFile) -> String:
	if cfg == null or not cfg.has_section("session"):
		return "invalid"
	var schema := _schema_kind(cfg)
	if schema != "ok":
		return schema
	var uid := str(cfg.get_value("session", "user_id", "")).strip_edges()
	var refresh := str(cfg.get_value("session", "refresh_token", "")).strip_edges()
	var access := str(cfg.get_value("session", "access_token", "")).strip_edges()
	if uid.is_empty() or uid.begins_with("local_"):
		return "invalid"
	if refresh.is_empty() and access.is_empty():
		return "invalid"
	if cfg.has_section_key("meta", "generation"):
		var generation: Variant = cfg.get_value("meta", "generation")
		if typeof(generation) != TYPE_INT and typeof(generation) != TYPE_FLOAT:
			return "invalid"
		if int(generation) < 0:
			return "invalid"
	return "ok"


static func copy_config(src: ConfigFile) -> ConfigFile:
	var dst := ConfigFile.new()
	if src == null:
		return dst
	for section in src.get_sections():
		for key in src.get_section_keys(section):
			dst.set_value(section, key, src.get_value(section, key))
	return dst


static func generation_of(cfg: ConfigFile) -> int:
	if cfg == null or not cfg.has_section_key("meta", "generation"):
		return 0
	return maxi(0, int(cfg.get_value("meta", "generation", 0)))


func _commit(path: String, cfg: ConfigFile, verdict: Callable) -> Error:
	var live := _inspect(path)
	var backup := _inspect(_backup_path(path))
	var existing_temp := _inspect(_temp_path(path))
	var holding := _inspect(_holding_path(path))
	if live.kind == "future" or backup.kind == "future" or existing_temp.kind == "future" or holding.kind == "future":
		return ERR_UNAVAILABLE
	var settled := _settle_holding(path, verdict)
	if settled != OK:
		return settled
	if fault == "reenter":
		fault = ""
		last_nested_error = commit(path, cfg, verdict)
		if last_nested_error != ERR_BUSY:
			return ERR_BUG
	if fault == "temp":
		return ERR_CANT_CREATE
	var temp_path := _temp_path(path)
	var written := _write_config(temp_path, cfg)
	if written != OK:
		_remove_if_present(temp_path)
		return written
	var temp := _inspect(temp_path)
	if temp.kind != "ok":
		_remove_if_present(temp_path)
		return ERR_FILE_CORRUPT
	if int(temp.generation) != generation_of(cfg) or _schema_kind(temp.cfg) != "ok":
		_remove_if_present(temp_path)
		return ERR_FILE_CORRUPT
	var backed := _backup_live(path, verdict)
	if backed != OK:
		# The temp is not committed. Remove it so a later load keeps the live file.
		_remove_if_present(temp_path)
		return backed
	if fault == "replace":
		return ERR_LOCKED
	# A future backup must stay byte-for-byte. Keep the previous live file on disk too.
	var keep_previous: bool = str(_inspect(_backup_path(path)).get("kind", "")) == "future"
	return _replace(temp_path, path, verdict, not keep_previous)


func _backup_live(path: String, verdict: Callable) -> Error:
	var live := _inspect(path)
	if live.kind != "ok":
		# Never copy a torn or unreadable profile over a good backup.
		return OK
	var backup_path := _backup_path(path)
	var existing := _inspect(backup_path)
	if existing.kind == "future":
		return OK
	if fault == "backup":
		return ERR_CANT_CREATE
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return ERR_FILE_CORRUPT
	var scratch := backup_path + ".tmp"
	var written := _write_bytes(scratch, bytes)
	if written != OK:
		_remove_if_present(scratch)
		return written
	var check := _inspect(scratch)
	if check.kind != "ok":
		_remove_if_present(scratch)
		return ERR_FILE_CORRUPT
	return _replace(scratch, backup_path, verdict)


func _settle_holding(path: String, verdict: Callable) -> Error:
	var holding_path := _holding_path(path)
	var holding := _inspect(holding_path)
	if holding.kind == "missing":
		return OK
	var live := _inspect(path)
	if live.kind == "missing":
		return _rename(holding_path, path)
	if live.kind == "ok":
		return _retire_holding(holding_path, verdict)
	if holding.kind == "ok":
		var parked := _quarantine(path)
		if parked != OK:
			return parked
		return _rename(holding_path, path)
	return OK


func _replace(src: String, dest: String, verdict: Callable, discard_previous: bool = true) -> Error:
	var holding := _holding_path(dest)
	if FileAccess.file_exists(holding) and FileAccess.file_exists(dest):
		var cleared: Error = _quarantine(holding)
		if discard_previous:
			cleared = _retire_holding(holding, verdict)
		if cleared != OK:
			return cleared
	if FileAccess.file_exists(holding) and not FileAccess.file_exists(dest):
		var restored := _rename(holding, dest)
		if restored != OK:
			return restored
	if FileAccess.file_exists(dest):
		var parked := _rename(dest, holding)
		if parked != OK:
			return parked
	var moved := _rename(src, dest)
	if moved != OK:
		if FileAccess.file_exists(holding) and not FileAccess.file_exists(dest):
			_rename(holding, dest)
		return moved
	if FileAccess.file_exists(holding):
		if discard_previous:
			_retire_holding(holding, verdict)
		else:
			_quarantine(holding)
	return OK


func _retire_holding(holding: String, verdict: Callable) -> Error:
	var info := _inspect(holding)
	if info.kind == "ok" or info.kind == "missing":
		return _remove_if_present(holding)
	return _quarantine(holding)


func _quarantine(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return OK
	var dest := path + ".damaged"
	var n := 0
	while FileAccess.file_exists(dest) and n < 8:
		n += 1
		dest = "%s.damaged.%d" % [path, n]
	if FileAccess.file_exists(dest):
		# Leave the extra damaged copy where it is rather than delete it.
		return OK
	return _rename(path, dest)


func _inspect(path: String) -> Dictionary:
	var out := {
		"kind": "missing",
		"generation": 0,
		"cfg": null,
	}
	if not FileAccess.file_exists(path):
		return out
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		out.kind = "unreadable"
		return out
	var kind := "invalid"
	if _verdict.is_valid():
		kind = str(_verdict.call(cfg))
	if kind != "ok" and kind != "future":
		kind = "invalid"
	out.kind = kind
	out.cfg = cfg
	out.generation = generation_of(cfg)
	return out


func _write_config(path: String, cfg: ConfigFile) -> Error:
	var text := cfg.encode_to_text()
	return _write_bytes(path, text.to_utf8_buffer())


func _write_bytes(path: String, bytes: PackedByteArray) -> Error:
	var handle := FileAccess.open(path, FileAccess.WRITE)
	if handle == null:
		return FileAccess.get_open_error()
	handle.store_buffer(bytes)
	var err := handle.get_error()
	if err != OK:
		handle.close()
		return err
	handle.flush()
	err = handle.get_error()
	handle.close()
	return err


func _rename(src: String, dest: String) -> Error:
	if not FileAccess.file_exists(src):
		return ERR_FILE_NOT_FOUND
	var from := ProjectSettings.globalize_path(src)
	var to := ProjectSettings.globalize_path(dest)
	var err := DirAccess.rename_absolute(from, to)
	if err == OK:
		return OK
	# Windows refuses to rename onto an existing file. Park it, then retry once.
	if FileAccess.file_exists(dest):
		var parked := _holding_path(dest) + ".rename"
		var park_err := DirAccess.rename_absolute(to, ProjectSettings.globalize_path(parked))
		if park_err != OK:
			return err
		err = DirAccess.rename_absolute(from, to)
		if err != OK:
			DirAccess.rename_absolute(ProjectSettings.globalize_path(parked), to)
			return err
		_remove_if_present(parked)
	return err


func _remove_if_present(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return OK
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _picked(rec: Dictionary, source: String) -> Dictionary:
	return {
		"ok": true,
		"blocked": false,
		"reason": source,
		"source": source,
		"cfg": rec.get("cfg", null),
		"generation": int(rec.get("generation", 0)),
	}


func _blocked(reason: String) -> Dictionary:
	return {
		"ok": false,
		"blocked": true,
		"reason": reason,
		"source": "",
		"cfg": null,
		"generation": 0,
	}


static func _schema_kind(cfg: ConfigFile) -> String:
	if cfg == null or not cfg.has_section_key("meta", "schema"):
		return "ok"
	var schema: Variant = cfg.get_value("meta", "schema")
	if typeof(schema) != TYPE_INT and typeof(schema) != TYPE_FLOAT:
		return "invalid"
	var number := int(schema)
	if number > SCHEMA_VERSION:
		return "future"
	if number < 1:
		return "invalid"
	return "ok"


func _temp_path(path: String) -> String:
	return path + ".tmp"


func _backup_path(path: String) -> String:
	return path + ".bak"


func _holding_path(path: String) -> String:
	return path + ".holding"
