class_name PublicLinks
extends RefCounted

# The site is https://lunarent.gg. These pages are not published yet:
# https://lunarent.gg/privacy and https://lunarent.gg/support both return 404.
# Leave the constants empty until those pages exist. An empty value stays hidden.
const PRIVACY_POLICY_URL := ""
const SUPPORT_URL := ""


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
