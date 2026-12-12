extends SceneTree

const AccountDeletion := preload("res://scripts/account/account_deletion.gd")
const PublicLinks := preload("res://scripts/public_links.gd")


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := false
	failed = _check("transport_is_ambiguous", AccountDeletion.decide(0, {}, true) == AccountDeletion.AMBIGUOUS) or failed
	failed = _check("timeout_is_ambiguous", AccountDeletion.decide(408, {}, false) == AccountDeletion.AMBIGUOUS) or failed
	failed = _check("server_error_is_ambiguous", AccountDeletion.decide(503, {}, false) == AccountDeletion.AMBIGUOUS) or failed
	failed = _check("auth_failure_is_not_success", AccountDeletion.decide(401, {"ok": false, "deleted": false}, false) == AccountDeletion.REJECTED) or failed
	failed = _check("forbidden_is_not_success", AccountDeletion.decide(403, {"ok": true, "deleted": true}, false) == AccountDeletion.REJECTED) or failed
	failed = _check("missing_flag_is_not_success", AccountDeletion.decide(200, {"ok": true}, false) == AccountDeletion.AMBIGUOUS) or failed
	failed = _check("confirmed_body", AccountDeletion.decide(200, {"ok": true, "deleted": true, "already_deleted": true}, false) == AccountDeletion.CONFIRMED) or failed
	failed = _check("crash_during_request_stays_unresolved", AccountDeletion.normalize_loaded_phase(AccountDeletion.PHASE_DELETING) == AccountDeletion.PHASE_AMBIGUOUS) or failed
	failed = _check("wipe_survives_reload", AccountDeletion.normalize_loaded_phase(AccountDeletion.PHASE_WIPE) == AccountDeletion.PHASE_WIPE) or failed
	failed = _check("unresolved_blocks_signup", AccountDeletion.blocks_new_account(AccountDeletion.PHASE_AMBIGUOUS, false)) or failed
	failed = _check("idle_allows_signup", not AccountDeletion.blocks_new_account(AccountDeletion.PHASE_NONE, false)) or failed
	failed = _check("notice_holds_signup", AccountDeletion.blocks_new_account(AccountDeletion.PHASE_NONE, true)) or failed
	failed = _check("published_privacy_and_support", PublicLinks.privacy_url() == "https://lunarent.gg/privacy" and PublicLinks.support_url() == "https://lunarent.gg/support") or failed
	failed = _check("placeholder_is_not_opened", PublicLinks.openable_https("http://example.com") == "" and PublicLinks.openable_https("https://") == "") or failed
	failed = _check("production_links_are_ready", PublicLinks.production_links_ready()) or failed
	var receipt := "ab".repeat(32)
	var first: Dictionary = AccountDeletion.server_plan("valid", "user-a", receipt, "", false)
	var crossed: Dictionary = AccountDeletion.server_plan("valid", "user-b", receipt, "user-a", false)
	var generic_missing: Dictionary = AccountDeletion.server_plan("verified_missing", "user-a", receipt, "", false)
	var matched_missing: Dictionary = AccountDeletion.server_plan("verified_missing", "user-a", receipt, "user-a", true)
	var expired: Dictionary = AccountDeletion.server_plan("expired", "", receipt, "user-a", true)
	var cleared: Dictionary = AccountDeletion.server_plan("expired", "", receipt, "", true)
	var new_session: Dictionary = AccountDeletion.server_plan("valid", "user-b", receipt, "", true)
	var forged: Dictionary = AccountDeletion.server_plan("invalid", "user-a", receipt, "", false)
	var pending_after_expiry: Dictionary = AccountDeletion.server_plan("absent", "", receipt, "user-a", false)
	var short_key: Dictionary = AccountDeletion.server_plan("valid", "user-a", "abcd", "", false)
	failed = _check("receipt_binds_the_signed_in_account", int(first.get("status", 0)) == 200 and str(first.get("action", "")) == "bind_and_delete" and str(first.get("target_user", "")) == "user-a") or failed
	failed = _check("cross_account_receipt_is_refused", int(crossed.get("status", 0)) == 403 and not bool(crossed.get("deleted", true))) or failed
	failed = _check("missing_user_without_receipt_is_not_deletion", int(generic_missing.get("status", 0)) == 401 and not bool(generic_missing.get("deleted", true))) or failed
	failed = _check("matching_receipt_recovers_a_deleted_user", bool(matched_missing.get("deleted", false)) and bool(matched_missing.get("already_deleted", false))) or failed
	failed = _check("expired_token_recovers_from_the_receipt", int(expired.get("status", 0)) == 200 and bool(expired.get("deleted", false))) or failed
	failed = _check("cleared_user_id_still_confirms", int(cleared.get("status", 0)) == 200 and str(cleared.get("action", "")) == "none") or failed
	failed = _check("confirmed_hash_does_not_delete_a_new_account", str(new_session.get("action", "")) == "none" and bool(new_session.get("already_deleted", false))) or failed
	var absent := AccountDeletion.decide(401, {"ok": false, "deleted": false, "reason": "receipt_absent"}, false)
	failed = _check("receipt_absent_is_not_deletion", absent == AccountDeletion.REJECTED) or failed
	failed = _check("device_reset_is_not_server_deletion", AccountDeletion.DEVICE_RESET != AccountDeletion.CONFIRMED) or failed
	failed = _check("forged_token_without_receipt_is_rejected", int(forged.get("status", 0)) == 401 and not bool(forged.get("deleted", true))) or failed
	failed = _check("expired_pending_receipt_finishes_the_same_account", str(pending_after_expiry.get("action", "")) == "finish_receipt" and str(pending_after_expiry.get("target_user", "")) == "user-a") or failed
	failed = _check("short_receipt_is_rejected", int(short_key.get("status", 0)) == 400) or failed
	var session_src := FileAccess.get_file_as_string("res://autoload/game_session.gd")
	var backend_src := FileAccess.get_file_as_string("res://autoload/backend.gd")
	var sheet_src := FileAccess.get_file_as_string("res://scenes/menu/account_sheet.gd")
	var function_src := FileAccess.get_file_as_string("res://supabase/functions/delete-account/index.ts")
	failed = _check("receipt_uses_32_random_bytes", session_src.find("generate_random_bytes(32)") >= 0) or failed
	failed = _check("confirmed_receipts_age_out_without_a_thirty_day_delete", function_src.find("30 * 24") < 0 and function_src.find("180 * 24 * 60 * 60") >= 0 and function_src.find("user_id: null") >= 0) or failed
	failed = _check("missing_receipt_does_not_wipe", backend_src.find("lapsed_receipt_releases_device") < 0 and backend_src.find("receipt_absent") < 0) or failed
	failed = _check("sheet_explains_unconfirmed_deletion", sheet_src.find("may still exist") >= 0 and sheet_src.find("reset_device_without_server_confirmation") >= 0) or failed
	failed = _check("sheet_opens_published_pages", sheet_src.find("PRIVACY POLICY") >= 0 and sheet_src.find("SUPPORT") >= 0 and sheet_src.find("OS.shell_open") >= 0 and sheet_src.find("privacy_url()") >= 0 and sheet_src.find("support_url()") >= 0) or failed
	var session := root.get_node("GameSession")
	session.player_id = "11111111-1111-1111-1111-111111111111"
	session.coins = 40
	session.best_score = 12
	session.account_deletion_phase = AccountDeletion.PHASE_NONE
	session.defer_new_account = false
	var started: bool = session.begin_account_deletion()
	failed = _check("deletion_starts_once", started and session.account_deletion_phase == AccountDeletion.PHASE_DELETING) or failed
	failed = _check("second_start_is_refused", not session.begin_account_deletion()) or failed
	var receipt_key: String = session.account_deletion_receipt
	failed = _check("receipt_is_stored_before_the_request", AccountDeletion.receipt_key_valid(receipt_key)) or failed
	session.account_deletion_receipt = ""
	session.account_deletion_phase = ""
	session._load()
	failed = _check("restart_reloads_the_pending_deletion", session.account_deletion_receipt == receipt_key and session.account_deletion_phase == AccountDeletion.PHASE_DELETING) or failed
	session._settle_account_deletion()
	failed = _check("restart_keeps_the_deletion_unresolved", session.account_deletion_phase == AccountDeletion.PHASE_AMBIGUOUS and session.account_deletion_receipt == receipt_key) or failed
	var recorded: String = session.record_account_deletion_decision(AccountDeletion.AMBIGUOUS)
	failed = _check("ambiguous_keeps_progress", recorded == AccountDeletion.PHASE_AMBIGUOUS and session.coins == 40 and session.player_id.begins_with("1111")) or failed
	failed = _check("ambiguous_blocks_a_new_account", session.deletion_blocks_new_account()) or failed
	var kept_id: String = session.player_id
	failed = _check("stale_identity_is_not_restored", not session.adopt_supabase_id(kept_id) and session.player_id == kept_id) or failed
	session.account_deletion_phase = AccountDeletion.PHASE_DELETING
	session.record_account_deletion_decision(AccountDeletion.CONFIRMED)
	var wiped: bool = session.coins == 0 and session.best_score == 0 and session.player_id == "" and session.account_deletion_phase == AccountDeletion.PHASE_NONE
	failed = _check("confirmed_wipes_local_progress", wiped and session.defer_new_account) or failed
	var cfg := ConfigFile.new()
	var loaded := cfg.load("user://reefrun.cfg") == OK
	var stored_coins := int(cfg.get_value("player", "coins", -1)) if loaded else -1
	var stored_phase := str(cfg.get_value("account", "deletion_phase", "missing")) if loaded else "missing"
	var stored_receipt := str(cfg.get_value("account", "deletion_receipt", "missing")) if loaded else "missing"
	failed = _check("wipe_is_on_disk", stored_coins == 0 and stored_phase == "" and stored_receipt == "") or failed
	session.acknowledge_account_deletion_notice()
	failed = _check("dismiss_allows_a_future_account", not session.deletion_blocks_new_account()) or failed
	session.player_id = "22222222-2222-2222-2222-222222222222"
	session.coins = 40
	session.best_score = 9
	session.account_deletion_phase = AccountDeletion.PHASE_NONE
	session.account_deletion_notice = ""
	session.account_deletion_receipt = receipt_key
	session.defer_new_account = false
	failed = _check("reset_requires_the_unconfirmed_phase", not session.reset_device_without_server_confirmation() and session.coins == 40 and session.player_id.begins_with("2222")) or failed
	session.account_deletion_phase = AccountDeletion.PHASE_AMBIGUOUS
	session.account_deletion_notice = AccountDeletion.REJECTED
	session.defer_new_account = true
	var reset: bool = session.reset_device_without_server_confirmation()
	failed = _check("explicit_reset_clears_the_device", reset and session.coins == 0 and session.player_id == "" and session.account_deletion_phase == AccountDeletion.PHASE_NONE) or failed
	failed = _check("explicit_reset_does_not_claim_server_deletion", session.account_deletion_notice == AccountDeletion.DEVICE_RESET) or failed
	session.acknowledge_account_deletion_notice()
	failed = _check("dismiss_reset_allows_a_future_account", not session.deletion_blocks_new_account()) or failed
	if failed:
		push_error("[account-deletion] FAILED")
	else:
		print("[account-deletion] ok")
	quit(1 if failed else 0)


func _check(name: String, passed: bool) -> bool:
	if passed:
		print("[account-deletion] %s ok" % name)
		return false
	push_error("[account-deletion] %s failed" % name)
	return true
