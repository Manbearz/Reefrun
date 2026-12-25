class_name MobileRewardedAds
extends RewardedAdProvider

signal privacy_options_changed(required: bool)
signal availability_changed

const AdCfg := preload("res://scripts/ads/ad_config.gd")
const TrackingPolicy := preload("res://scripts/ads/att_authorization.gd")
const ConsentDebugScript := preload("res://scripts/ads/consent_debug.gd")

var _ad: RewardedAd
var _loader: RewardedAdLoader
var _load_callback: RewardedAdLoadCallback
var _fullscreen: FullScreenContentCallback
var _reward_listener: OnUserEarnedRewardListener
var _loading := false
var _showing := false
var _load_hold := false
var _load_after_hold := false
var _phase_after_hold := false
var _sdk_started := false
var _ads_request_allowed := false
var _privacy_options_required := false
var _load_failures := 0
var _retry_pending := false
var _retry_token := 0
var _last_error_code := -1
var _last_error_domain := ""
var _last_error_detail := ""
var _last_failure_kind := ""
var _load_generation := 0
var _request_serial := 0
var _success_count := 0
var _last_request_unix := 0
var _last_success_unix := 0
var _retry_due_unix := 0
var _last_error_message := ""
var _last_response_id := ""
var _sdk_initialized := false
var _offer_notice := ""
var _block_reason := ""
var _consent_busy := false
var _consent_resolved := false
var _ump_form_presented := false
var _privacy_form_busy := false
var _debug_geography := 0
var _debug_device_id := ""
var _tracking_status := TrackingPolicy.Status.UNAVAILABLE
var _offer_phase := ""
var _presented_ad: RewardedAd
var _runtime_platform := ""
var _retry_delay_scale := 1.0
const _RETRY_DELAYS: Array[float] = [8.0, 16.0, 30.0]
const NO_FILL_NOTICE := "No ads available right now. Please try again later."
const IOS_LOAD_ERROR_DOMAIN := "com.google.admob"
const ANDROID_LOAD_ERROR_DOMAIN := "com.google.android.gms.ads"
# RewardedItem has no ad id. Each show stamps its own session, and a repeat
# of that same session is ignored. Entries are not cleared when a new show
# starts, so a late callback cannot be counted as the new show's reward.
var _rewarded_sessions := {}
var _closed_sessions := {}
var _retained_session := 0


func _ready() -> void:
	if not _native_mobile():
		return
	_log_rewarded_selection("provider ready")
	_request_consent()


func _exit_tree() -> void:
	# A freed provider must not keep a timer that would start another request.
	_cancel_rewarded_retry()
	_loading = false
	_load_generation += 1


func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_RESUMED:
		return
	if not _native_mobile() or _consent_busy or _privacy_form_busy or _showing:
		return
	_request_consent()


func is_available() -> bool:
	return _ads_request_allowed and _native_mobile() and _ad != null and not _showing and not _loading and not _rewarded_unit().is_empty()


func is_show_active() -> bool:
	return _showing


func privacy_options_required() -> bool:
	return _privacy_options_required


func show_privacy_options() -> void:
	if not _privacy_options_required or not Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		return
	if _consent_busy or _privacy_form_busy:
		_log("privacy choices ignored while a consent form is already open")
		return
	_privacy_form_busy = true
	UserMessagingPlatform.show_privacy_options_form(_on_privacy_options_dismissed)


static func npa_extra(platform: String) -> Variant:
	# Android GMA Next-Gen 1.4.0 stores this with Bundle.putInt and the official
	# request sample uses the integer 1. iOS GADExtras.additionalParameters uses
	# the string "1". A string on Android is not the integer the SDK reads.
	if platform == "android":
		return 1
	return "1"


static func drop_preloaded_ad(showing: bool) -> bool:
	return not showing


func configure_diagnostic_consent(geography: int, device_id: String) -> bool:
	if not ConsentDebugScript.enabled(AdCfg.monetization_mode()):
		return false
	_debug_geography = geography
	_debug_device_id = device_id.strip_edges()
	_ump_form_presented = false
	_consent_busy = false
	_privacy_form_busy = false
	if Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		UserMessagingPlatform.consent_information.reset()
	_log("diagnostic consent geography=%s" % ConsentDebugScript.geography_name(geography))
	_drop_preloaded_rewarded("diagnostic_consent")
	_request_consent()
	return true


func show_session(session_id: int) -> void:
	if not _arm_presentation(session_id):
		return
	# The loaded object is consumed above. A second show cannot present it.
	_presented_ad.show(_reward_listener)


func _arm_presentation(session_id: int) -> bool:
	if not is_available():
		_log("show skipped. stage=presentation %s" % _readiness_label())
		_emit_unavailable(session_id)
		return false
	_presented_ad = _ad
	_ad = null
	_showing = true
	_reward_listener = OnUserEarnedRewardListener.new()
	# The native listener receives only RewardedItem. RewardedAd.gd drops the
	# plugin uid before this runs, and the reward dictionary has no response id.
	# bind() keeps this show's session even if a later show replaces the ad.
	_reward_listener.on_user_earned_reward = _on_user_earned_reward.bind(session_id)
	if _fullscreen != null:
		_fullscreen.on_ad_dismissed_full_screen_content = _on_ad_dismissed.bind(session_id)
		_fullscreen.on_ad_failed_to_show_full_screen_content = _on_ad_failed_to_show.bind(session_id)
	_log("showing rewarded ad. stage=presentation session=%d %s" % [session_id, _readiness_label()])
	return true


func _platform_name() -> String:
	if _runtime_platform == "ios" or _runtime_platform == "android":
		return _runtime_platform
	if OS.has_feature("ios"):
		return "ios"
	if OS.has_feature("android"):
		return "android"
	return ""


func _native_mobile() -> bool:
	var name := _platform_name()
	return name == "ios" or name == "android"


func _rewarded_unit() -> String:
	var name := _platform_name()
	if name.is_empty():
		return ""
	return AdCfg.rewarded_unit_for(name, AdCfg.mode_for_platform(name))


static func ump_status_name(status: int) -> String:
	match status:
		ConsentInformation.ConsentStatus.NOT_REQUIRED:
			return "not_required"
		ConsentInformation.ConsentStatus.REQUIRED:
			return "required"
		ConsentInformation.ConsentStatus.OBTAINED:
			return "obtained"
		_:
			return "unknown"


static func classify_offer(native_mobile: bool, unit_ready: bool, ad_ready: bool, consent_resolved: bool, consent_busy: bool, ads_allowed: bool, loading: bool, load_failures: int, sdk_present: bool, retry_pending: bool = false, blocked: bool = false) -> String:
	if ad_ready:
		return "ready"
	if not native_mobile or not unit_ready:
		return "hidden"
	if not consent_resolved or consent_busy:
		return "loading"
	if not ads_allowed or not sdk_present or blocked:
		return "unavailable"
	# A failed response stays in the loading state while another request is
	# queued. Two failures do not retire the placement for the rest of the session.
	if loading or retry_pending or load_failures == 0:
		return "loading"
	return "unavailable"


static func load_failure_kind(code: int, domain: String = "") -> String:
	# The same integer is a different error on each platform. iOS GADErrorNoFill
	# is 1 and GADErrorServerError is 3. Android ERROR_CODE_NO_FILL is 3.
	# A code without one of those domains is an internal miss, not no-fill.
	var which := domain.strip_edges()
	if which == IOS_LOAD_ERROR_DOMAIN:
		match code:
			0:
				return "invalid_request"
			1:
				return "no_fill"
			2:
				return "network"
			3:
				return "server"
			_:
				return "other"
	if which == ANDROID_LOAD_ERROR_DOMAIN:
		match code:
			1:
				return "invalid_request"
			2:
				return "network"
			3:
				return "no_fill"
			_:
				return "other"
	return "other"


static func status_text(phase: String, failure_kind: String, request_in_flight: bool) -> String:
	if phase == "ready" or phase == "hidden":
		return ""
	if request_in_flight:
		return "AD LOADING"
	match failure_kind:
		"no_fill":
			return NO_FILL_NOTICE
		"network":
			return "NO NETWORK"
		"invalid_request":
			return "INVALID REQUEST"
		"server":
			return "SERVER ERROR"
		_:
			if phase == "loading":
				return "AD LOADING"
			return "NO AD AVAILABLE"


static func retry_delay_for_failure(load_failures: int) -> float:
	var index := maxi(load_failures - 1, 0)
	if index >= _RETRY_DELAYS.size():
		index = _RETRY_DELAYS.size() - 1
	return _RETRY_DELAYS[index]


static func _field(source, key: String):
	if source == null:
		return null
	if source is Dictionary:
		return source.get(key, null)
	return source.get(key)


static func _redact(text: String) -> String:
	# Advertising identifiers are UUIDs. Response ids and placement ids are not.
	var pattern := RegEx.new()
	if pattern.compile("(?i)\\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\b") != OK:
		return text
	return pattern.sub(text, "[redacted]", true)


static func _text_field(source, key: String) -> String:
	var value = _field(source, key)
	if value == null:
		return ""
	return _redact(str(value))


static func describe_response_info(info) -> String:
	if info == null:
		return "response_id= adapter="
	var response_id := _text_field(info, "response_id")
	var adapter := _text_field(info, "mediation_adapter_class_name")
	var adapter_errors := ""
	var responses = _field(info, "adapter_responses")
	if responses != null:
		for item in responses:
			if item == null:
				continue
			var item_error = _field(item, "ad_error")
			var item_code := "" if item_error == null else str(_field(item_error, "code"))
			var item_domain := "" if item_error == null else _text_field(item_error, "domain")
			var item_message := "" if item_error == null else _text_field(item_error, "message")
			# Source name and adapter class only. Source ids and extras can identify a device.
			adapter_errors += " source=%s adapter=%s code=%s domain=%s message=%s" % [
				_text_field(item, "ad_source_name"),
				_text_field(item, "adapter_class_name"),
				item_code,
				item_domain,
				item_message,
			]
	return "response_id=%s adapter=%s%s" % [response_id, adapter, adapter_errors]


static func _cause_text(error, depth: int = 0) -> String:
	if error == null or depth >= 3:
		return ""
	var cause = _field(error, "cause")
	if cause == null:
		return ""
	return " cause_code=%s cause_domain=%s cause_message=%s%s" % [
		_field(cause, "code"),
		_text_field(cause, "domain"),
		_text_field(cause, "message"),
		_cause_text(cause, depth + 1),
	]


static func describe_load_error(error) -> String:
	if error == null:
		return "code=unknown domain= message=unknown kind=unknown response_id= adapter="
	var code_value = _field(error, "code")
	if code_value == null:
		code_value = "unknown"
	var code := int(code_value) if str(code_value).is_valid_int() else -1
	var domain := _text_field(error, "domain")
	var message := _text_field(error, "message")
	if message.is_empty():
		message = "unknown"
	var info = _field(error, "response_info")
	return "code=%s domain=%s message=%s kind=%s %s%s" % [
		code_value,
		domain,
		message,
		load_failure_kind(code, domain),
		describe_response_info(info),
		_cause_text(error),
	]


static func describe_form_error(error) -> String:
	if error == null:
		return "code=unknown message=unknown"
	var code = _field(error, "error_code")
	var message = _field(error, "message")
	if code == null:
		code = "unknown"
	if message == null:
		message = ""
	return "code=%s message=%s" % [code, message]


static func consent_status_allows(status: int) -> bool:
	# The installed Poing plugin does not expose native canRequestAds.
	# Google's documented rule is the same status gate: only a finished
	# "not required" or "obtained" state may request ads.
	return (
		status == ConsentInformation.ConsentStatus.NOT_REQUIRED
		or status == ConsentInformation.ConsentStatus.OBTAINED
	)


func _request_consent() -> void:
	if _consent_busy or _privacy_form_busy:
		return
	if not Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		_log("consent plugin is missing. Ads will not be requested.")
		_tracking_status = TrackingPolicy.Status.UNAVAILABLE
		_apply_consent_gate()
		return
	_consent_busy = true
	_log("requesting consent info")
	var request := ConsentRequestParameters.new()
	request.tag_for_under_age_of_consent = false
	var debug_settings: ConsentDebugSettings = ConsentDebugScript.settings(AdCfg.monetization_mode(), _debug_geography, _debug_device_id)
	if debug_settings != null:
		request.consent_debug_settings = debug_settings
	UserMessagingPlatform.consent_information.update(request, _on_consent_success, _on_consent_failure)


func _on_consent_success() -> void:
	var info := UserMessagingPlatform.consent_information
	var form_available := info.get_is_consent_form_available()
	var status := int(info.get_consent_status())
	var consent_required := status == ConsentInformation.ConsentStatus.REQUIRED
	# A finished form from an earlier launch must not block a later Google renewal.
	if not consent_required:
		_ump_form_presented = false
	var present_form := TrackingPolicy.should_present_ump_form(status, form_available, _ump_form_presented)
	_log("consent updated. ump_status=%s form_available=%s form_required=%s form_presented=%s can_request=%s tracking=%s" % [
		ump_status_name(status),
		form_available,
		consent_required,
		_ump_form_presented,
		_consent_allows_request(),
		TrackingPolicy.status_name(_tracking_status),
	])
	# The plugin has no loadAndShowConsentFormIfRequired binding. This is the
	# same condition: present only when the refreshed status is required.
	# Form availability alone does not show the form again.
	# UMP 3.1.0 calls Apple's tracking request only while presenting a published
	# IDFA explainer, and only while the system status is not determined.
	if present_form:
		# The ATT answer is recorded before the rewarded request. Declining
		# tracking still allows a non-personalized ad after the form closes.
		_log("loading required consent form before the rewarded request")
		UserMessagingPlatform.load_consent_form(_on_consent_form_loaded, _on_consent_form_failed)
		if not _consent_allows_request():
			_note_offer_phase()
		return
	_consent_busy = false
	_apply_consent_gate()


func _on_consent_failure(error: FormError) -> void:
	_consent_busy = false
	_log("consent update failed: %s" % describe_form_error(error))
	# A previous session can still leave status as obtained or not required.
	# The error itself does not grant consent or tracking permission.
	_tracking_status = TrackingPolicy.Status.UNAVAILABLE
	_apply_consent_gate()


func _on_consent_form_loaded(form: ConsentForm) -> void:
	var status := int(UserMessagingPlatform.consent_information.get_consent_status())
	var form_available := UserMessagingPlatform.consent_information.get_is_consent_form_available()
	if not TrackingPolicy.should_present_ump_form(status, form_available, _ump_form_presented):
		_consent_busy = false
		_apply_consent_gate()
		return
	_ump_form_presented = true
	_log("consent form presented. ump_status=%s" % ump_status_name(status))
	_note_offer_phase()
	form.show(_on_consent_form_dismissed)


func _on_consent_form_failed(error: FormError) -> void:
	_consent_busy = false
	_log("consent form failed to load: %s" % describe_form_error(error))
	_tracking_status = TrackingPolicy.Status.UNAVAILABLE
	_apply_consent_gate()


func _on_consent_form_dismissed(error: FormError) -> void:
	_consent_busy = false
	# The form is closed. A later update may present it again only if Google
	# still reports consent required.
	_ump_form_presented = false
	if error != null:
		_log("consent form dismissed with error: %s" % describe_form_error(error))
		_tracking_status = TrackingPolicy.Status.UNAVAILABLE
	else:
		_log("consent form dismissed. status=%s" % UserMessagingPlatform.consent_information.get_consent_status())
		# The form result is UMP consent, not Apple's tracking decision.
		_tracking_status = TrackingPolicy.Status.UNAVAILABLE
	_apply_consent_gate()


func _on_privacy_options_dismissed(error: FormError) -> void:
	_privacy_form_busy = false
	if error != null:
		_log("privacy options dismissed with error: %s" % error.message)
	# The preloaded request was built with the previous consent and GPP values.
	# Drop it unless it is already on screen, then request again if UMP allows.
	_drop_preloaded_rewarded("privacy_options")
	_apply_consent_gate()


func _drop_preloaded_rewarded(reason: String) -> void:
	if not drop_preloaded_ad(_showing):
		_log("kept the rewarded ad already on screen. reason=%s" % reason)
		return
	_load_generation += 1
	_loading = false
	_cancel_rewarded_retry()
	_release_ad()
	_log("dropped preloaded rewarded ad. reason=%s" % reason)


func _consent_allows_request() -> bool:
	if not Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		return false
	var native = _native_can_request_ads()
	if native != null:
		return bool(native)
	var info := UserMessagingPlatform.consent_information
	return consent_status_allows(int(info.get_consent_status()))


func _native_can_request_ads() -> Variant:
	# Prefer the native property when a future plugin build exposes it.
	var plugin := Engine.get_singleton("PoingGodotAdMobConsentInformation")
	if plugin == null:
		return null
	if plugin.has_method("can_request_ads"):
		return bool(plugin.call("can_request_ads"))
	if plugin.has_method("get_can_request_ads"):
		return bool(plugin.call("get_can_request_ads"))
	if plugin.has_method("canRequestAds"):
		return bool(plugin.call("canRequestAds"))
	return null


func _refresh_privacy_options() -> void:
	var required := false
	if Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		var info := UserMessagingPlatform.consent_information
		required = (
			int(info.get_privacy_options_requirement_status())
			== int(info.PrivacyOptionsRequirementStatus.REQUIRED)
		)
	if required == _privacy_options_required:
		return
	_privacy_options_required = required
	privacy_options_changed.emit(required)


func offer_phase() -> String:
	return classify_offer(
		_native_mobile(),
		not _rewarded_unit().is_empty() and _block_reason != "unit",
		is_available(),
		_consent_resolved,
		_consent_busy,
		_ads_request_allowed,
		_loading,
		_load_failures,
		Engine.has_singleton("PoingGodotAdMob") and _block_reason != "plugin",
		_retry_pending,
		_block_reason != ""
	)


func offer_status_text() -> String:
	# The no-fill sentence is only the classified SDK result. A request that
	# is still inside the SDK says "AD LOADING". The backoff between those
	# requests keeps the SDK result so a no-fill is not relabeled as a local miss.
	return status_text(offer_phase(), _last_failure_kind, _loading)


func log_unready_press() -> void:
	_log("yes pressed with no ad to show. own_message=ad_not_ready sdk_no_fill=%s sdk_initialized=%s %s detail=%s" % [
		_last_failure_kind == "no_fill",
		_sdk_initialized,
		_readiness_label(),
		_last_error_detail,
	])


func _note_offer_phase() -> void:
	var phase := offer_phase()
	var notice := offer_status_text()
	if phase == _offer_phase and notice == _offer_notice:
		return
	_offer_phase = phase
	_offer_notice = notice
	_log("rewarded readiness=%s notice=%s sdk_initialized=%s %s detail=%s" % [
		phase,
		notice,
		_sdk_initialized,
		_readiness_label(),
		_last_error_detail,
	])
	availability_changed.emit()


func offer_failure_code() -> String:
	var phase := offer_phase()
	if phase == "ready" or phase == "hidden":
		return ""
	if _block_reason == "plugin":
		return "plugin"
	if _consent_resolved and not _consent_busy and not _ads_request_allowed:
		return "consent"
	if _last_error_code >= 0:
		return str(_last_error_code)
	return ""


func set_load_hold(hold: bool) -> void:
	# The death tumble is a few tenths of a second. A retry or the reload
	# started when the previous ad closed can call into AdMob on that exact
	# frame. Keep the loaded ad, and start the next request once the card is up.
	if _load_hold == hold:
		return
	_load_hold = hold
	_note_death("load_hold_%s" % ("on" if hold else "off"))
	if hold:
		return
	if _phase_after_hold:
		_phase_after_hold = false
		_note_offer_phase()
	if _load_after_hold:
		_load_after_hold = false
		_load_rewarded()


func nudge_offer_load() -> void:
	# The card is on screen. Start the first request when consent allows it
	# and nothing is loaded. A no-fill or network backoff keeps its timer.
	if not _ads_request_allowed or not _native_mobile() or _showing:
		return
	if _loading or _ad != null or _retry_pending:
		var skip := "inflight" if _loading else ("loaded" if _ad != null else "retry")
		_log("rewarded nudge skipped. reason=%s t=%d mode=%s %s" % [skip, int(Time.get_unix_time_from_system()), _active_mode(), _readiness_label()])
		return
	if not _sdk_started or not _sdk_initialized:
		_start_sdk()
		return
	_load_rewarded()


func _apply_consent_gate() -> void:
	_consent_resolved = true
	_refresh_privacy_options()
	var consent_allows := _consent_allows_request()
	if TrackingPolicy.ads_allowed(consent_allows, _tracking_status):
		_block_reason = ""
		if _last_failure_kind == "consent":
			_last_failure_kind = ""
		_ads_request_allowed = true
		if OS.has_feature("ios") and not TrackingPolicy.idfa_allowed(_tracking_status):
			_log("this process did not confirm IDFA access. Mobile Ads includes it only after Apple authorizes tracking.")
		_start_sdk()
		_note_offer_phase()
		return
	_ads_request_allowed = false
	_block_reason = "consent"
	_last_failure_kind = "consent"
	_loading = false
	_cancel_rewarded_retry()
	if _showing:
		_log("consent no longer allows a new ad. The ad already on screen can finish.")
		return
	_release_ad()
	_log("ads will not be requested until consent allows them")
	_note_offer_phase()


func _start_sdk() -> void:
	if not _ads_request_allowed:
		return
	if _sdk_started:
		_log("sdk init skipped. t=%d initialized=%s mode=%s" % [int(Time.get_unix_time_from_system()), _sdk_initialized, _active_mode()])
		if _sdk_initialized and _ad == null and not _loading and not _showing and not _retry_pending:
			_load_rewarded()
		return
	if not Engine.has_singleton("PoingGodotAdMob"):
		_block_reason = "plugin"
		_last_failure_kind = "plugin"
		_log("Mobile Ads native plugin is missing. Rewarded ads stay unavailable.")
		_note_offer_phase()
		return
	_block_reason = ""
	_sdk_started = true
	_log_rewarded_selection("initializing Mobile Ads SDK")
	# An empty list adds no programmatic test devices and does not remove
	# devices registered in the AdMob console.
	_log("request configuration does not add test-device identifiers")
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = _on_sdk_initialized
	MobileAds.set_request_configuration(RequestConfiguration.new())
	MobileAds.initialize(listener)


func _on_sdk_initialized(status: InitializationStatus) -> void:
	var adapters := PackedStringArray()
	if status != null:
		for key in status.adapter_status_map.keys():
			var adapter = status.adapter_status_map[key]
			var state := -1
			if adapter != null:
				state = int(adapter.initialization_state)
			adapters.append("%s:%s" % [str(key), state])
	_sdk_initialized = true
	_log("Mobile Ads SDK initialized. adapters=%s" % ",".join(adapters))
	_load_rewarded()


func _load_rewarded() -> void:
	if _load_hold:
		_load_after_hold = true
		_note_death("load_deferred")
		return
	if _loading:
		_log("rewarded request skipped. reason=inflight t=%d n=%d mode=%s generation=%d" % [int(Time.get_unix_time_from_system()), _request_serial, _active_mode(), _load_generation])
		return
	if not _ads_request_allowed or not _native_mobile() or _showing or _ad != null:
		return
	if not _sdk_initialized:
		return
	var unit := _rewarded_unit()
	if unit.is_empty():
		_block_reason = "unit"
		_log("rewarded load skipped because no unit id is allowed")
		_note_offer_phase()
		return
	if not Engine.has_singleton("PoingGodotAdMobRewardedAd"):
		_block_reason = "plugin"
		_last_failure_kind = "plugin"
		_log("rewarded ad plugin is missing. Rewarded ads stay unavailable.")
		_note_offer_phase()
		return
	if not AdCfg.is_production_ads() and not AdCfg.is_google_test_rewarded_unit(unit):
		_block_reason = "unit"
		_log("blocked a non-test unit while test ads are required")
		_note_offer_phase()
		return
	if AdCfg.is_production_ads() and AdCfg.is_google_test_rewarded_unit(unit):
		_block_reason = "unit"
		_log("blocked a Google test unit while production ads are required")
		_note_offer_phase()
		return
	_block_reason = ""
	# Drop any backoff timer before this request. A late timer must not start
	# a second load, and a late callback from an older request is ignored.
	_cancel_rewarded_retry()
	_load_generation += 1
	var generation := _load_generation
	_loading = true
	_request_serial += 1
	_last_request_unix = int(Time.get_unix_time_from_system())
	_log("rewarded request started. t=%d n=%d mode=%s generation=%d inflight=1" % [_last_request_unix, _request_serial, _active_mode(), generation])
	_log_rewarded_selection("rewarded request started")
	_mark_timing("ad_request_started")
	_note_offer_phase()
	_load_callback = RewardedAdLoadCallback.new()
	_load_callback.on_ad_loaded = _on_ad_loaded.bind(generation)
	_load_callback.on_ad_failed_to_load = _on_ad_failed_to_load.bind(generation)
	_loader = RewardedAdLoader.new()
	_loader.load(unit, _rewarded_request(), _load_callback)


func _rewarded_request() -> AdRequest:
	var request := AdRequest.new()
	# Poing forwards this dictionary to Google. On iOS that is GADExtras
	# additional parameters. On Android Next-Gen it is setGoogleExtrasBundle.
	# npa asks for a non-personalized ad. It is not restricted data processing.
	# UMP writes the US GPP string, and the Mobile Ads SDK reads that itself.
	# Do not also write a restricted-data-processing flag. Google can still use an advertising identifier
	# for frequency capping and aggregated reporting when tracking is allowed,
	# so the privacy manifest stays a tracking declaration.
	request.extras = {"npa": npa_extra(_platform_name())}
	return request


func _on_ad_loaded(ad: RewardedAd, generation: int = -1) -> void:
	if generation >= 0 and generation != _load_generation:
		_log("ignored late rewarded load. generation=%d current=%d" % [generation, _load_generation])
		if ad != null:
			ad.destroy()
		return
	_loading = false
	_load_failures = 0
	_last_error_code = -1
	_last_error_domain = ""
	_last_error_detail = ""
	_last_failure_kind = ""
	_last_error_message = ""
	_success_count += 1
	_last_success_unix = int(Time.get_unix_time_from_system())
	_retry_due_unix = 0
	_cancel_rewarded_retry()
	if _ad != null and _ad != ad:
		_log("rewarded ad disposed. t=%d mode=%s reason=replaced n=%d" % [int(Time.get_unix_time_from_system()), _active_mode(), _request_serial])
		_ad.destroy()
	_ad = ad
	_fullscreen = FullScreenContentCallback.new()
	_fullscreen.on_ad_showed_full_screen_content = func() -> void: _log("rewarded ad showed")
	_fullscreen.on_ad_impression = func() -> void: _log("rewarded impression")
	_fullscreen.on_ad_clicked = func() -> void: _log("rewarded ad clicked")
	# Show replaces these with session-bound callables. A dismiss before show
	# has no reward session and must not grant anything.
	_fullscreen.on_ad_dismissed_full_screen_content = func() -> void:
		_log("rewarded ad dismissed before show")
	_fullscreen.on_ad_failed_to_show_full_screen_content = func(error: AdError) -> void:
		var message := error.message if error != null else "show_failed"
		_log("rewarded ad failed before show: %s" % message)
	_ad.full_screen_content_callback = _fullscreen
	var loaded_info := ""
	if ad != null and ad.has_method("get_response_info"):
		var info = ad.get_response_info()
		_remember_response_id(info)
		loaded_info = describe_response_info(info)
	_log("rewarded ad loaded. t=%d n=%d mode=%s %s" % [int(Time.get_unix_time_from_system()), _request_serial, _active_mode(), loaded_info])
	_mark_timing("ad_load_callback")
	_note_death("ad_loaded")
	if _load_hold:
		_phase_after_hold = true
		return
	_note_offer_phase()


func _on_ad_failed_to_load(error, generation: int = -1) -> void:
	if generation >= 0 and generation != _load_generation:
		_log("ignored late rewarded load failure. %s" % describe_load_error(error))
		return
	_loading = false
	_load_failures += 1
	_remember_ad_error(error)
	_log("rewarded load failed. t=%d n=%d mode=%s stage=load sdk_initialized=%s %s %s" % [int(Time.get_unix_time_from_system()), _request_serial, _active_mode(), _sdk_initialized, describe_load_error(error), _readiness_label()])
	_mark_timing("ad_load_callback")
	_note_death("ad_failed")
	_schedule_rewarded_retry()
	if _load_hold:
		_phase_after_hold = true
		return
	_note_offer_phase()


func _remember_ad_error(error) -> void:
	var domain := ""
	var code := -1
	if error != null:
		domain = _text_field(error, "domain")
		if str(_field(error, "code")).is_valid_int():
			code = int(_field(error, "code"))
	_last_error_code = code
	_last_error_domain = domain
	_last_failure_kind = load_failure_kind(code, domain)
	_last_error_message = _text_field(error, "message") if error != null else ""
	_remember_response_id(_field(error, "response_info") if error != null else null)
	_last_error_detail = describe_load_error(error)


func _cancel_rewarded_retry() -> void:
	_retry_token += 1
	_retry_pending = false
	_retry_due_unix = 0


func _schedule_rewarded_retry() -> void:
	if not is_inside_tree() or not _ads_request_allowed:
		_retry_pending = false
		return
	_retry_pending = true
	_retry_token += 1
	var token := _retry_token
	var delay := retry_delay_for_failure(_load_failures) * maxf(_retry_delay_scale, 0.0)
	var now := int(Time.get_unix_time_from_system())
	_retry_due_unix = now + int(ceil(delay))
	_log("retrying rewarded load in %.0fs. t=%d failures=%d kind=%s token=%d mode=%s" % [delay, now, _load_failures, _last_failure_kind, token, _active_mode()])
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_inside_tree() or token != _retry_token:
			return
		_retry_pending = false
		_load_rewarded()
	)


func _on_user_earned_reward(item: RewardedItem, session_id: int) -> void:
	if session_id <= 0 or _rewarded_sessions.has(session_id):
		_log("duplicate reward callback ignored")
		return
	_rewarded_sessions[session_id] = true
	var amount := item.amount if item != null else 0
	var kind := item.type if item != null else ""
	_log("reward earned. session=%d amount=%s type=%s" % [session_id, amount, kind])
	_emit_reward(session_id)


# Retain the RewardedAd. Its uid filter is the only native attribution, and
# destroying it on dismiss would drop an earned callback that arrives later.
func _on_ad_dismissed(session_id: int) -> void:
	if session_id > 0 and _closed_sessions.has(session_id):
		return
	if session_id > 0:
		_closed_sessions[session_id] = true
	_showing = false
	if _rewarded_sessions.has(session_id):
		release_reward_session(session_id)
	else:
		_retained_session = session_id
	_emit_closed(session_id)
	_load_rewarded()


func _on_ad_failed_to_show(error, session_id: int) -> void:
	_remember_ad_error(error)
	var message := "show_failed"
	if error != null:
		message = str(error.message)
	_log("rewarded show failed. stage=presentation %s %s" % [describe_load_error(error), _readiness_label()])
	_release_ad()
	_emit_failed(message, session_id)
	_load_rewarded()


func release_reward_session(session_id: int) -> void:
	if _retained_session != 0 and session_id != 0 and session_id != _retained_session:
		return
	_retained_session = 0
	if _presented_ad != null:
		_presented_ad.destroy()
		_presented_ad = null
	_fullscreen = null
	_reward_listener = null


func _release_ad() -> void:
	if _ad != null or _presented_ad != null:
		_log("rewarded ad disposed. t=%d mode=%s reason=release had_loaded=%s had_presented=%s n=%d" % [int(Time.get_unix_time_from_system()), _active_mode(), _ad != null, _presented_ad != null, _request_serial])
	_showing = false
	if _presented_ad != null and _presented_ad != _ad:
		_presented_ad.destroy()
	_presented_ad = null
	if _ad != null:
		_ad.destroy()
		_ad = null
	_fullscreen = null
	_reward_listener = null


func _consent_label() -> String:
	if not Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		return "plugin_missing allowed=%s" % _ads_request_allowed
	var status := int(UserMessagingPlatform.consent_information.get_consent_status())
	return "%s allowed=%s" % [ump_status_name(status), _ads_request_allowed]


func diagnostic_report() -> String:
	# Placement and consent state only. No player id, auth token, or advertising id.
	var now := int(Time.get_unix_time_from_system())
	var countdown := 0
	if _retry_pending and _retry_due_unix > now:
		countdown = _retry_due_unix - now
	var consent := "plugin_missing"
	if Engine.has_singleton("PoingGodotAdMobConsentInformation"):
		consent = ump_status_name(int(UserMessagingPlatform.consent_information.get_consent_status()))
	var sdk := "initialized" if _sdk_initialized else ("started" if _sdk_started else "not_started")
	var code := "none" if _last_error_code < 0 else str(_last_error_code)
	var domain := "none" if _last_error_domain.is_empty() else _last_error_domain
	var message := "none" if _last_error_message.is_empty() else _redact(_last_error_message)
	var response_id := "none" if _last_response_id.is_empty() else _last_response_id
	return "\n".join(PackedStringArray([
		"ReefRun ad diagnostics",
		"mode=%s" % _active_mode(),
		"readiness=%s" % offer_phase(),
		"sdk=%s" % sdk,
		"consent=%s" % consent,
		"can_request=%s" % _ads_request_allowed,
		"requests=%d" % _request_serial,
		"loads=%d" % _success_count,
		"last_request=%s" % _unix_label(_last_request_unix),
		"last_load=%s" % _unix_label(_last_success_unix),
		"retry_seconds=%d" % countdown,
		"error_code=%s" % code,
		"error_domain=%s" % domain,
		"error_message=%s" % message,
		"response_id=%s" % response_id,
	]))


func _remember_response_id(info) -> void:
	var found := _text_field(info, "response_id") if info != null else ""
	if not found.is_empty():
		_last_response_id = found


func _unix_label(stamp: int) -> String:
	if stamp <= 0:
		return "none"
	return str(stamp)


func _active_mode() -> String:
	if not is_inside_tree():
		return "none"
	var session := get_node_or_null("/root/GameSession")
	if session == null:
		return "none"
	var mode := str(session.get("match_mode")).strip_edges()
	if mode.is_empty():
		return "menu"
	return mode


func _readiness_label() -> String:
	# Placement id, consent, and load state only. No advertising id or device id.
	return "unit=%s consent=%s consent_satisfied=%s sdk_initialized=%s loaded=%s loading=%s retry=%s showing=%s failures=%d code=%s domain=%s kind=%s phase=%s" % [
		_rewarded_unit(),
		_consent_label(),
		_ads_request_allowed,
		_sdk_initialized,
		_ad != null,
		_loading,
		_retry_pending,
		_showing,
		_load_failures,
		_last_error_code,
		_last_error_domain,
		_last_failure_kind,
		offer_phase(),
	]


func _note_death(what: String) -> void:
	var host = get_parent()
	if host != null and host.has_method("note_death"):
		host.note_death(what)


func _mark_timing(event: String) -> void:
	var host = get_parent()
	if host != null and host.has_method("mark_timing"):
		host.mark_timing(event)


func _log_rewarded_selection(where: String) -> void:
	var name := _platform_name()
	var mode := AdCfg.mode_for_platform(name) if not name.is_empty() else AdCfg.monetization_mode()
	var unit := _rewarded_unit()
	_log("%s. %s" % [where, AdCfg.describe_rewarded_selection(mode, unit)])
	var note := AdCfg.rewarded_selection_note(mode, unit)
	if not note.is_empty():
		_log(note)
	if name == "ios" and AdCfg.normalize_mode(mode) == "production" and not TrackingPolicy.idfa_allowed(_tracking_status):
		_log("test_device_match=unconfirmed tracking=%s. A console test device matches only after the system allows tracking. This request does not include an advertising identifier." % TrackingPolicy.status_name(_tracking_status))


func _log(message: String) -> void:
	print("[ReefRun ads] " + message)
