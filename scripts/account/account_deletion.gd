class_name AccountDeletion
extends RefCounted

# Local state for deleting the signed-in account. The server function is the
# only thing that can delete the auth user. A lost response is not success.

const PHASE_NONE := ""
const PHASE_DELETING := "deleting"
const PHASE_AMBIGUOUS := "ambiguous"
const PHASE_WIPE := "wipe"

const CONFIRMED := "confirmed"
const AMBIGUOUS := "ambiguous"
const REJECTED := "rejected"
# The player cleared this device. The server account was not confirmed deleted.
const DEVICE_RESET := "device_reset"


static func normalize_loaded_phase(phase: String) -> String:
	# A crash during the request leaves the outcome unknown.
	if phase == PHASE_DELETING:
		return PHASE_AMBIGUOUS
	if phase == PHASE_AMBIGUOUS or phase == PHASE_WIPE:
		return phase
	return PHASE_NONE


static func blocks_new_account(phase: String, defer_signup: bool) -> bool:
	return defer_signup or phase == PHASE_DELETING or phase == PHASE_AMBIGUOUS or phase == PHASE_WIPE


static func decide(status: int, body: Dictionary, transport_failed: bool) -> String:
	if transport_failed or status == 0 or status == 408 or status == 429 or status >= 500:
		return AMBIGUOUS
	if status == 200 and bool(body.get("ok", false)) and bool(body.get("deleted", false)):
		return CONFIRMED
	if status == 400 or status == 401 or status == 403 or status == 404:
		return REJECTED
	return AMBIGUOUS


static func phase_for_decision(decision: String) -> String:
	if decision == CONFIRMED:
		return PHASE_WIPE
	return PHASE_AMBIGUOUS


static func receipt_key_valid(key: String) -> bool:
	if key.length() != 64:
		return false
	var hex := "0123456789abcdef"
	for i in key.length():
		if hex.find(key.substr(i, 1)) < 0:
			return false
	return true


# Mirrors supabase/functions/delete-account/index.ts. A confirmed response
# requires a receipt this device created. A missing auth user, an expired
# token, or a forged token is not confirmation by itself.
static func server_plan(identity: String, user_id: String, receipt_key: String, receipt_user: String, receipt_confirmed: bool) -> Dictionary:
	var rejected := {
		"status": 401,
		"deleted": false,
		"already_deleted": false,
		"action": "none",
		"target_user": "",
	}
	if not receipt_key_valid(receipt_key):
		rejected["status"] = 400
		return rejected
	# A confirmed row may have had its user id cleared. Confirmation alone
	# means the hash is still on file.
	var has_receipt := receipt_user != "" or receipt_confirmed
	if identity == "valid":
		if has_receipt and receipt_user != "" and receipt_user != user_id:
			rejected["status"] = 403
			return rejected
		if has_receipt and receipt_confirmed:
			return {
				"status": 200,
				"deleted": true,
				"already_deleted": true,
				"action": "none",
				"target_user": user_id,
			}
		if has_receipt:
			var finish_user := receipt_user
			if finish_user == "":
				finish_user = user_id
			return {
				"status": 200,
				"deleted": true,
				"already_deleted": false,
				"action": "finish_receipt",
				"target_user": finish_user,
			}
		return {
			"status": 200,
			"deleted": true,
			"already_deleted": false,
			"action": "bind_and_delete",
			"target_user": user_id,
		}
	if identity == "verified_missing":
		if has_receipt and receipt_confirmed:
			return {
				"status": 200,
				"deleted": true,
				"already_deleted": true,
				"action": "none",
				"target_user": "",
			}
		if has_receipt and receipt_user == user_id:
			return {
				"status": 200,
				"deleted": true,
				"already_deleted": false,
				"action": "finish_receipt",
				"target_user": user_id,
			}
		return rejected
	if has_receipt and receipt_confirmed:
		return {
			"status": 200,
			"deleted": true,
			"already_deleted": true,
			"action": "none",
			"target_user": "",
		}
	if has_receipt and receipt_user != "":
		return {
			"status": 200,
			"deleted": true,
			"already_deleted": false,
			"action": "finish_receipt",
			"target_user": receipt_user,
		}
	return rejected
