class_name StoreLinks
extends RefCounted

const PublicLinksScript := preload("res://scripts/public_links.gd")

# Leave these empty until the listings exist. Do not invent an Apple App Store
# numeric ID. The universal page stays off until both store URLs are set and
# the redirect at UNIVERSAL_DOWNLOAD_CANDIDATE has been checked on a phone
# and on a desktop browser. The setup steps are tools/store/wix_play_redirect.md.
const APP_STORE_URL := ""
const PLAY_STORE_URL := ""
const UNIVERSAL_DOWNLOAD_URL := ""
const UNIVERSAL_DOWNLOAD_CANDIDATE := "https://lunarent.gg/play"


static func app_store_url() -> String:
	return PublicLinksScript.openable_https(APP_STORE_URL)


static func play_store_url() -> String:
	return PublicLinksScript.openable_https(PLAY_STORE_URL)


static func stores_ready() -> bool:
	return app_store_url() != "" and play_store_url() != ""


# The link placed in a share. Empty until both listings exist and the
# universal URL has been filled in after the redirect was verified.
static func download_url() -> String:
	if not stores_ready():
		return ""
	var url := PublicLinksScript.openable_https(UNIVERSAL_DOWNLOAD_URL)
	if url == "" or url != UNIVERSAL_DOWNLOAD_CANDIDATE:
		return ""
	return url


# Score, a challenge, and the download link when one is configured.
# Some share targets keep the picture and drop the words. The link is also
# offered on its own by Copy Link. This text has no account id and no token.
static func result_message(score: int, daily: bool) -> String:
	return compose(score, daily, download_url())


static func compose(score: int, daily: bool, download_url: String) -> String:
	var mode := "Daily" if daily else "Unlimited"
	var line := "I scored %d in ReefRun %s! Can you beat me?" % [maxi(score, 0), mode]
	var url := PublicLinksScript.openable_https(download_url)
	if url == "":
		return line
	return line + "\n" + url
