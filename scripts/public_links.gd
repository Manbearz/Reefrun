class_name PublicLinks
extends RefCounted

# Published pages. The Account sheet shows a row only when the value is a
# real https address, and it opens that address with OS.shell_open on iOS,
# Android, and web.
const PRIVACY_POLICY_URL := "https://lunarent.gg/privacy"
const SUPPORT_URL := "https://lunarent.gg/support"


static func openable_https(raw: String) -> String:
	var text := raw.strip_edges()
	if not text.begins_with("https://"):
		return ""
	if text.length() < 12 or text.contains(" "):
		return ""
	if text.find("://", 8) >= 0:
		return ""
	return text


static func privacy_url() -> String:
	return openable_https(PRIVACY_POLICY_URL)


static func support_url() -> String:
	return openable_https(SUPPORT_URL)


static func production_links_ready() -> bool:
	return privacy_url() != "" and support_url() != ""
