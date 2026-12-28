extends Node2D

const HarpoonScript := preload("res://scenes/game/harpoon.gd")
const SpriteTextScript := preload("res://scripts/sprite_text.gd")
const GhostRunScript := preload("res://scripts/ghost_run.gd")
const GhostMatchScript := preload("res://scripts/ghost_match.gd")
const FallbackGhostScript := preload("res://scripts/fallback_ghost_factory.gd")
const CourseBuilderScript := preload("res://scripts/course_builder.gd")
const ShareServiceScript := preload("res://scripts/share/share_service.gd")
const ReferralRulesScript := preload("res://scripts/share/referral_rules.gd")
const StoreLinksScript := preload("res://scripts/share/store_links.gd")
const MissionOverlayScript := preload("res://scripts/daily_missions_overlay.gd")
const ButtonFeedbackScript := preload("res://scripts/button_feedback.gd")
const PhysicsStepBudgetScript := preload("res://scripts/physics_step_budget.gd")
const SwimProbeScript := preload("res://scripts/swim_speed_probe.gd")
const SwimLogScript := preload("res://scripts/swim_speed_log.gd")
const RunCelebrationsScript := preload("res://scripts/run_celebrations.gd")
const SharkFieldScript := preload("res://scripts/events/shark_field.gd")
const CoralFieldScript := preload("res://scripts/events/coral_field.gd")
const EventLabPanelScript := preload("res://scripts/events/event_lab_panel.gd")
const MissionDiagScript := preload("res://scripts/mission_diagnostics.gd")

const SHARE_CARD_CROP_H := 798
const SHARE_PLACE_RECT := Rect2(700, 398, 300, 100)
const SHARE_CHECK_RECT := Rect2(700, 528, 300, 100)
const SHARE_CLOSE_RECT := Rect2(190, 798, 400, 165)
const SHARE_SHARE_RECT := Rect2(575, 798, 500, 170)
const SHARE_REWARD_RECT := Rect2(250, 762, 653, 32)
const DEATH_SAND_BOTTOM := 1448.0
# Long enough for the splash and the fish to tip. The old 0.85s hold was the
# pause before the double-coins card, after the death frame had already stalled
# on disk writes.
const DEATH_CARD_DELAY := 0.22

var world: ReefWorld
var hud: GameHUD
var _celebrations: Node
var player: ReefFish
var ghosts: Array[ReefFish] = []
var pipes: Array[PipePair] = []
var layout: Array[Dictionary] = []
var cosmetic_rng := RandomNumberGenerator.new()
var started := false
var finished := false
var paused := false
var scroll := 0.0
var spawn_index := 0
var score := 0
var _swim_pipes := 0
var overlay: CanvasLayer
var _mission_layer: CanvasLayer
var pause_layer: CanvasLayer
var _pause_dim: ColorRect
var _pause_title: SpriteText
var _pause_resume: TextureButton
var _pause_leave: TextureButton
var _privacy_button: Button
var swimming := 100
# Participant id -> 1-based elimination order. One entry per person, never repeated.
var _eliminated: Dictionary = {}
var _elimination_count := 0
var _final_rank := -1
var _final_remaining := -1
var _feed_wait := 0.0
var school: Node2D
var course: Node2D
var course_draw: Node2D
var _pipe_pool: Array[PipePair] = []
var _warmup: Node2D
var _warmup_frames := 8
const PIPE_SPIKE_PROFILE := true
var _spike_phase := "idle"
var _spike_worst := {
	"start": 0.0,
	"pipe1_approach": 0.0,
	"score1": 0.0,
	"pipe2_approach": 0.0,
	"score2": 0.0,
}
var _spike_reported := false
var phantoms: PackedInt32Array = PackedInt32Array()
# Last physics step of scroll. Rendering blends only this step, so a hitch
# cannot leave the art permanently ahead of the hitboxes.
var _scroll_step := 0.0
var _ground_scroll := 0.0
var _world_bias := 0.0
var _run_ground_locked := false
var _record_next_integration := false
var _ghost_write_pending := false
var _leaving_tree := false
var _app_inactive := false
var _suppress_flap_frames := 0
var _drop_resume_backlog := false
var _restore_step_cap := false
var _step_hold := 0
var _physics_step_cap := 8
var _swim_probe = null
var _death_textures_warm := false
var _harpoons: Array = []
var _pipes_until_harpoon := RR.HARPOON_EVERY
var _harpoon_beat := 0
var _warn_t := 0.0
var _safe_lane := 1
var _harpoon_checked := false
var _harpoon_round := 0
var _harpoon_lanes := PackedInt32Array()
var _harpoon_lane_i := 0
# Layout size whose harpoon lanes have already been generated. A timed volley
# can spend lanes faster than pipes are added, so a refill may generate the
# next chunk early. Course extension must not append that chunk again.
var _harpoon_lane_cursor := 0
var _harpoon_stall := 0.0
var _harpoon_clock := 0.0
var _harpoon_event := false
var _harpoon_coin_base := 0
var _harpoon_number := 0
var _course_extend_warned := false
# Headless course tests set this before the node enters the tree.
# Release builds ignore it, and it never starts a run or touches an attempt.
var debug_skip_ready := false
var _start_t := RR.COUNTDOWN
var _go_t := 0.0
var _in_lobby := true
var _lobby_t := 0.0
var _lobby_len := 5.0
var _shown_ghosts := 0
var match_tick := 0
var _recorded_flaps := PackedInt32Array()
var logical_death := PackedInt32Array()
var logical_alive := PackedByteArray()
var logical_names := PackedStringArray()
var _perf_n := 0
var _perf_sum := 0.0
var _perf_worst := 0.0
var _perf_phys_sum := 0.0
var _perf_phys_worst := 0.0
var _ghost_match
var _coins: Array[Sprite2D] = []
var _coin_pool: Array[Sprite2D] = []
var _run_coins := 0
var _standing_paid := false
# Rank coins go to the wallet, never to mission coin totals.
var _standing_bonus_coins := 0
var _coin_reward: CanvasLayer
var _coin_reward_handed := false
var _coin_warm_usec := -1
var _reward_preload_when_clear := false
var _mission_run_id := ""
var _mission_seconds := 0.0
var _mission_track := false
var _mission_dive_seconds := 0.0
var _mission_dives_entered := 0
var _mission_dives_completed := 0
var _mission_lanes := 0
var _mission_lanes_left := 0
var _mission_lanes_right := 0
var _mission_obstacles := 0
var _mission_mines := 0
var _mission_sharks_started := 0
var _mission_sharks_completed := 0
var _mission_sharks_dodged := 0
var _mission_shark_coins := 0
var _mission_harpoons_started := 0
var _mission_harpoons_completed := 0
var _mission_harpoons_dodged := 0
var _mission_harpoon_coins := 0
var _mission_corals_started := 0
var _mission_corals_completed := 0
var _mission_coral_seconds := 0.0
var _mission_coral_coins := 0
var _mission_dive_coins := 0
var _mission_events_mask := 0
var _harpoon_shot_fired := 0
var _mission_folded := false
var _mission_display_armed := false
var _mission_display_ready := false
var _mission_wait := 0.0
var _over_rank := 0
var _over_remaining := 0
var _death_mark_usec := 0
var _death_sampling := false
var _death_sample_left := 0
var _death_card_ms := 0.0
var _death_frame_i := 0
var _death_longest_ms := 0.0
var _death_longest_i := 0
var _death_tumble := false
var _plate_quiet_frames := 0
var _coin_prebuild_after := 0
var _coin_shell: CanvasLayer
var _coin_dim: ColorRect
var _overlay_build_usec := 0
var _overlay_reveal_usec := 0
var _death_plate_serial := 0
var _death_resources := 0
var _death_assets_ready := false
var _death_hold := false
var _death_dive := ""
var _mission_refresh_waiting := false
var _offer_nudge_when_clear := false
var _death_followup_armed := false
var _death_persist_pending := false
var _death_persist_rank := 0
var _death_persist_remaining := 0
var _death_flush_armed := false
var _death_flush_usec := 0
static var _deaths := 0
static var _reward_binds := 0
static var _last_exit_nodes := -1
# True only when this swim beat the saved personal best. Cleared when the next swim starts.
var _wipe_new_best := false
var _coin_reward_claimed := false
var _reward_grant_key := ""
var _reward_request_active := false
var _coin_offer_open := false
var _offer_nudge_token := 0
# 0 means this offer is not eligible for a reward. A new show replaces it.
# Close keeps the id so the same show can still pay. Abandon, failure, a new
# offer, and a completed grant clear it.
var _reward_session := 0
var _watchdog_session := 0
var _watchdog_token := 0
var _reward_watch_msec := 0
# The ad is already loaded before Yes. Rewarded videos are usually 15–30s.
# 45s returns a show that never calls back. While the native ad is still
# active, Yes stays disabled and this session can still be paid. 180s is the
# point where the player can leave a show that never calls back.
var _reward_show_timeout := 45.0
var _reward_hard_cap := 180.0
# After the ad leaves the screen, a late earned callback can still belong to
# this offer. Foreground time only: a suspension does not consume the window.
var _reward_reconcile_msec := 15000
var _reconcile_session := 0
var _reconcile_bonus := 0
var _reconcile_key := ""
var _reconcile_player := ""
var _reconcile_until_msec := 0
var _reconcile_left_msec := 0
var _reconcile_mark_msec := 0
var _reconcile_token := 0
var _reconcile_timer_token := 0
var _coin_ad_watch: Button
var _coin_ad_note: SpriteTextScript
var _eat_emulated_mouse := false
var _pending_start_flap := false
var _share_service: Node
var _share_layer: CanvasLayer
var _share_share_btn: Button
var _share_progress: SpriteText
var _share_note: SpriteText
var _wipe_again: Button
var _wipe_share: TextureButton
var _wipe_menu: TextureButton
var _share_busy := false
var _roster_ready := false
var _events: GameplayEvents
var _motion := DiveMotion.new()
var _dive_field: DiveField
var _dive_overlay: DiveOverlay
var _dive_origin := Vector2.ZERO
var _dive_leave_from := Vector2.ZERO
var _swim_home := Vector2(RR.PLAYER_X, RR.VIEW_H * 0.42)
var _synced_state := 0
var _count_cue := 0
var _whoosh_dive := -1
var _survived_cue := false
var _dive_ghosts_hidden := false
var _dive_panel: DiveTestPanel
var _shark_field: SharkField
var _shark_coins: SharkCoins
var _dive_coins: DiveCoins
var _dive_rings: DiveRings
var _dive_near_ids: Dictionary = {}
var _dive_enter_fired := false
var _dive_exit_fired := false
var _shark_build: SharkBuild
var _coral_field: CoralField
var _event_panel: EventLabPanel
# Whether the screen is held down right now, from every press and release in
# every mode. The cave thrust follows this, so a finger that was already down
# when the controls changed over counts without a release and a new press.
var _pointer_down := false
var _coral_scored := 0
var _coral_course: Dictionary = {}
var _coral_course_key := ""
var _hold_spans := PackedInt32Array()
var _hold_open := -1
var _special_coin := false


func _ready() -> void:
	if debug_skip_ready and _dev_diag():
		set_process(false)
		set_physics_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	# A background or rewarded ad can leave catch-up at one step. Adopting that
	# value makes every later heavy frame run the reef slightly slow, because
	# the sim can no longer catch the wall clock. The floor stays at 8.
	_adopt_step_budget()
	if SwimProbeScript.wanted():
		_swim_probe = SwimProbeScript.new()
	if GameSession.has_method("set_swim_save_hold"):
		GameSession.set_swim_save_hold(true)
	# The loading screen already built these. A direct launch finishes the
	# same cache here, before the first dive frame.
	DiveObstacle.finish_mask_warm()
	# The previous scene's plate bake must not run on the load frame.
	_plate_quiet_frames = 20
	ButtonFeedbackScript.defer_heavy_plates = true
	# The boot screen normally starts this. A direct scene run still has to
	# stream the death card during the lobby, not on the death frame.
	var sprites := get_node_or_null("/root/Sprites")
	if sprites and sprites.has_method("start_gameplay"):
		sprites.start_gameplay()
	cosmetic_rng.randomize()
	if DiveTestMode.engaged():
		GameSession.prepare_dive_test(DiveTestMode.seed)
	GameSession.ensure_challenge()
	_ghost_match = GhostMatchScript.new()
	world = ReefWorld.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	course = Node2D.new()
	course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(course)
	course_draw = Node2D.new()
	course_draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	course_draw.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	course_draw.z_index = 6
	add_child(course_draw)
	school = Node2D.new()
	school.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	add_child(school)
	_build_layout()
	if GameSession.match_mode == GameSession.MODE_DAILY:
		print("[daily] gameplay mode=daily seed=%d pipes=%d harpoons=%d attempt_id=%s" % [
			GameSession.course_seed,
			layout.size(),
			_harpoon_lanes.size(),
			str(GameSession.current_challenge().get("attempt_id", "")),
		])
	_spawn_player()
	var backend: Node = get_node_or_null("/root/Backend")
	if backend and backend.has_method("cancel_pre_match_requests"):
		backend.cancel_pre_match_requests()
	hud = GameHUD.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(hud)
	_celebrations = RunCelebrationsScript.new()
	_celebrations.name = "Celebrations"
	add_child(_celebrations)
	_celebrations.setup(self)
	_ensure_coin_reward()
	if not get_viewport().size_changed.is_connected(_sync_screen_layout):
		get_viewport().size_changed.connect(_sync_screen_layout)
	_build_pause()
	_prewarm_pipes()
	if DiveTestMode.engaged():
		_apply_dive_test_course()
	_prime_opening_pipes()
	_sync_screen_layout()
	_setup_harpoons()
	_prewarm_gameplay_draw()
	# The coin celebration is built with the rest of the scene, before the
	# lobby countdown draws. Death only plays the sequence.
	if _coin_reward and _coin_reward.has_method("prewarm"):
		var warm_at := Time.get_ticks_usec()
		_coin_reward.call("prewarm")
		_coin_warm_usec = int(Time.get_ticks_usec() - warm_at)
	_bind_rewarded_ads()
	_log_scene_boundary("enter")
	_configure_web_touch()
	_share_service = ShareServiceScript.new()
	add_child(_share_service)
	_share_service.share_finished.connect(_on_share_finished)
	_begin_lobby()
	if DiveTestMode.engaged():
		_mount_dive_test_panel()
	var vp := get_viewport()
	vp.snap_2d_transforms_to_pixel = false
	vp.snap_2d_vertices_to_pixel = false
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	if EventLab.allowed():
		_mount_event_lab()
		if _event_panel:
			_event_panel.visible = true
			_event_panel.collapse()
	if DiveTestMode.engaged() or EventLab.engaged():
		_attach_ghosts([])
		_roster_ready = true
		_in_lobby = false
		if hud:
			hud.set_lobby(false, 0)
		_begin_run()
		return
	var runs: Array = await _load_roster()
	if not is_inside_tree():
		return
	_attach_ghosts(runs)
	_roster_ready = true


func _sync_screen_layout() -> void:
	if world:
		world.apply_screen_layout()
	if hud:
		hud.apply_screen_layout()
	if _event_panel:
		_event_panel.place()
	if _mission_layer and _mission_layer.has_method("layout_to_screen"):
		_mission_layer.layout_to_screen()
	if pause_layer and pause_layer.visible:
		_layout_pause_controls(_mission_allowed() and not finished)
	if _coin_reward and _coin_reward.has_method("layout"):
		_coin_reward.layout()
	for pair in pipes:
		pair.sync_screen()
	for pair in _pipe_pool:
		pair.sync_screen()


func _pipe_placement() -> int:
	# A published layout 5 Daily keeps the openings that challenge was issued with.
	if GameSession.match_mode == GameSession.MODE_DAILY:
		var published := DailyChallenge.published_layout_version(GameSession.current_challenge())
		if published < DailyChallenge.WIDE_LAYOUT_VERSION:
			return CourseBuilderScript.PLACEMENT_LEGACY
	return CourseBuilderScript.PLACEMENT_WIDE


func _build_layout() -> void:
	var built: Dictionary = CourseBuilderScript.generate(_active_course_seed(), RR.PIPE_COUNT, 0, _pipe_placement())
	layout.clear()
	for spec in built["layout"]:
		layout.append(spec)
	_harpoon_lanes = built["harpoon_lanes"]
	_harpoon_lane_i = 0
	_harpoon_lane_cursor = layout.size()


func _spawn_player() -> void:
	player = _make_fish(GameSession.selected_fish(), true, Vector2(RR.PLAYER_X, RR.VIEW_H * 0.42), _player_label())
	player.control = ReefFish.CTRL_PLAYER
	player.died.connect(_on_player_died)
	_setup_deep_dive()
	swimming = 1


func _active_course_seed() -> int:
	if EventLab.engaged():
		return EventLab.seed if EventLab.seed != 0 else 1
	return GameSession.course_seed


func _load_roster() -> Array:
	if EventLab.engaged():
		return []
	var daily := GameSession.match_mode == GameSession.MODE_DAILY
	var challenge: Dictionary = GameSession.current_challenge() if daily else {}
	var backend := get_node_or_null("/root/Backend")
	if daily and backend and backend.has_method("prepared_roster"):
		var ready: Array = backend.prepared_roster(challenge)
		if ready.size() >= RR.GHOST_COUNT:
			return ready
	var challenge_id := str(challenge.get("challenge_id", "")) if daily else ""
	return await _ghost_match.fill_spread(
		get_tree(),
		GameSession.course_seed,
		layout,
		GameSession.player_id,
		"",
		challenge_id
	)


func _attach_ghosts(runs: Array) -> void:
	var vis_n := mini(runs.size(), RR.GHOST_DRAW)
	var real_n := 0
	var fallback_n := 0
	var replaced_n := 0
	var field: Array = []
	for i in runs.size():
		var run = runs[i]
		# Never drop a competitor. The field is counted as a full 100, so a fish
		# that was not attached could never be eliminated and would stay
		# "surviving" for the whole run, with no silver or gold crown.
		if _events_on() and _events.rotation_layout >= EventRotation.LAYOUT_EVENTS:
			var expect_course := GhostRunScript.COURSE_VERSION_WIDE if _events.rotation_layout >= GhostRunScript.LAYOUT_WIDE else GhostRunScript.COURSE_VERSION_EVENTS
			if run == null or int(run.course_version) != expect_course or int(run.layout_version) != _events.rotation_layout:
				run = _stand_in_ghost(i)
				replaced_n += 1
		field.append([run, i])
	# Only GHOST_DRAW fish get a sprite. Give them to recorded players, then to
	# the fish that last longest, so the last survivors are always on screen.
	field.sort_custom(_drawn_first)
	for i in field.size():
		var run = field[i][0]
		if run.source == GhostRunScript.SOURCE_REAL:
			real_n += 1
		else:
			fallback_n += 1
		if i < vis_n:
			var skin: String = run.fish_id if run.fish_id != "" else "fish_blue"
			var origin := Vector2(RR.PLAYER_X + float(i % 5) * 3.0, RR.VIEW_H * 0.42)
			var ghost := _make_fish(skin, false, origin, run.label())
			ghost.control = ReefFish.CTRL_PLAYBACK
			ghost.ghost_run = run
			ghost.apply_hat(run.hat_id)
			ghost.died.connect(_on_ghost_died.bind(ghost))
			ghost.visible = false
			ghosts.append(ghost)
		else:
			logical_death.append(run.death_tick)
			logical_alive.append(1)
			logical_names.append(run.label())
	MissionDiagScript.ghosts_spawned(real_n, fallback_n, ghosts.size(), replaced_n)
	if _dev_diag():
		print(
			"[ghosts] seed=%d challenge=%s total=%d vis=%d logical=%d real=%d fallback=%d"
			% [
				GameSession.course_seed,
				GameSession.current_challenge_id(),
				runs.size(),
				ghosts.size(),
				logical_death.size(),
				real_n,
				fallback_n,
			]
		)


func _drawn_first(a: Array, b: Array) -> bool:
	var real_a: bool = a[0].source == GhostRunScript.SOURCE_REAL
	var real_b: bool = b[0].source == GhostRunScript.SOURCE_REAL
	if real_a != real_b:
		return real_a
	if a[0].death_tick != b[0].death_tick:
		return a[0].death_tick > b[0].death_tick
	return int(a[1]) < int(b[1])


func _stand_in_ghost(slot: int):
	# Takes the place of a ghost recorded for another course. Seeded by the
	# course and slot, so the same Daily gets the same stand-ins.
	var daily := GameSession.match_mode == GameSession.MODE_DAILY
	var challenge_id := GameSession.current_challenge_id() if daily else ""
	return FallbackGhostScript.make(_active_course_seed(), slot, layout, challenge_id, _events.rotation_layout)


func _make_fish(skin: String, is_player: bool, origin: Vector2, p_name: String) -> ReefFish:
	var fish := ReefFish.new()
	fish.setup(skin, is_player, origin, p_name)
	fish.process_mode = Node.PROCESS_MODE_PAUSABLE
	school.add_child(fish)
	return fish


func _ghost_name(i: int) -> String:
	return "%s %d" % [RR.GHOST_NAMES[i % RR.GHOST_NAMES.size()], i / RR.GHOST_NAMES.size() + 1]


func _player_label() -> String:
	return GameSession.visible_player_name()


func _roll_death_pipe() -> int:
	var u := cosmetic_rng.randf()
	if u < 0.20:
		return 0
	if u < 0.45:
		return 1
	if u < 0.66:
		return 2
	if u < 0.80:
		return 3
	if u < 0.90:
		return 4
	if u < 0.96:
		return cosmetic_rng.randi_range(5, 8)
	return cosmetic_rng.randi_range(9, 28)


func _configure_web_touch() -> void:
	if not OS.has_feature("web"):
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var js := Engine.get_singleton("JavaScriptBridge")
	js.eval(
		"""
		(function(){
			var c = document.getElementById('canvas');
			if (!c) return;
			c.style.touchAction = 'none';
			c.style.userSelect = 'none';
			c.style.webkitUserSelect = 'none';
			c.style.webkitTouchCallout = 'none';
		})();
		"""
	)


func _notification(what: int) -> void:
	# Headless runs have no window focus. A device still pauses on the notifications below.
	if DisplayServer.get_name() == "headless":
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_on_app_inactive()
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_on_app_active()


func _reward_showing() -> bool:
	var ads := get_node_or_null("/root/RewardedAds")
	return ads != null and ads.has_method("is_show_active") and bool(ads.is_show_active())


func _on_app_inactive() -> void:
	if _app_inactive:
		return
	_pause_reward_reconcile()
	_app_inactive = true
	# The resume tap is for the pause button, not another flap.
	_suppress_flap_frames = 3
	_drop_resume_backlog = true
	_arm_step_hold()
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("set_suspended") and not _reward_showing():
		sfx.set_suspended(true)
	if GameSession.has_method("flush_pending_save"):
		GameSession.flush_pending_save()
	# A rewarded ad owns the tree until it closes. Daily attempt state is left as it is.
	if finished or _reward_showing() or _coin_reward_blocking():
		return
	if not paused:
		_set_paused(true)


func _on_app_active() -> void:
	if not _app_inactive:
		return
	_app_inactive = false
	_resume_reward_reconcile()
	_suppress_flap_frames = 3
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("set_suspended"):
		sfx.set_suspended(false)
	# The frame that absorbed the background still has to run at one step.
	# Raising the cap before that physics frame replays up to eight ticks.
	_arm_step_hold()


func _adopt_step_budget() -> void:
	_physics_step_cap = PhysicsStepBudgetScript.adopt(Engine.max_physics_steps_per_frame)
	Engine.max_physics_steps_per_frame = _physics_step_cap
	_step_hold = 0
	_restore_step_cap = false


func _arm_step_hold() -> void:
	Engine.max_physics_steps_per_frame = 1
	_step_hold = 1
	_restore_step_cap = false


func _note_step_hold_frame() -> void:
	if _app_inactive or paused or _reward_showing():
		_arm_step_hold()
		return
	if _step_hold > 0:
		_step_hold -= 1
		_restore_step_cap = _step_hold == 0


func _service_step_budget() -> void:
	if _app_inactive or paused or _reward_showing() or _step_hold > 0:
		Engine.max_physics_steps_per_frame = 1
		if _step_hold < 1:
			_step_hold = 1
		_restore_step_cap = false
		return
	if Engine.max_physics_steps_per_frame < _physics_step_cap:
		if _restore_step_cap:
			_restore_step_cap = false
			Engine.max_physics_steps_per_frame = _physics_step_cap
		else:
			_arm_step_hold()
		return
	_restore_step_cap = false


func _note_swim_frame(delta: float) -> void:
	if _swim_probe == null or not _swim_probe.is_open():
		return
	var fraction := 0.0
	if is_inside_tree():
		fraction = Engine.get_physics_interpolation_fraction()
	_swim_probe.note_frame(delta, fraction, Performance.get_monitor(Performance.TIME_PROCESS))
	if finished:
		_swim_probe.close_if_open("ended")


func _note_swim_probe(delta: float, scrolled: bool) -> void:
	if _swim_probe == null or not _swim_probe.is_open() or not scrolled:
		return
	var fish_speed := 0.0
	if player:
		fish_speed = player.velocity.length()
	_swim_probe.note_tick(
		delta,
		_scroll_step,
		fish_speed,
		Engine.time_scale,
		Engine.max_physics_steps_per_frame,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	)


func _note_swim_window(prev: int) -> void:
	if _swim_probe == null:
		return
	if prev == GameplayEvents.State.HARPOON_CLEANUP:
		_swim_probe.begin("after_harpoon")
	elif prev == GameplayEvents.State.RESUME_SWIMMING:
		_swim_probe.begin("after_dive")


func _input(event: InputEvent) -> void:
	_pointer_down = EventInput.pointer_down(event, _pointer_down)
	if _event_lab_input(event):
		return
	if _dive_test_input(event):
		return
	if _coral_pointer(event):
		return
	if RewardedAds.is_show_active():
		return
	if _coin_reward_blocking():
		var reveal := false
		if event is InputEventScreenTouch:
			reveal = event.pressed
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			reveal = event.pressed
		if reveal:
			_coin_reward.skip()
		_mark_input_handled()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if _route_dive_pointer(event):
			return
		if event is InputEventScreenTouch and event.pressed:
			_play_press(event.position, true)
		_mark_input_handled()
		return
	if finished:
		return
	if event.is_action_pressed("pause") and event is InputEventKey:
		_set_paused(not paused)
		_mark_input_handled()
		return
	if paused:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_F6 or event.physical_keycode == KEY_F6):
		if OS.has_feature("editor") and _events_on():
			_events.debug_queue_dive()
			_mark_input_handled()
			return
	if _route_dive_pointer(event):
		return
	if _events_on() and _events.steer_active() and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_LEFT or event.keycode == KEY_A or event.physical_keycode == KEY_LEFT or event.physical_keycode == KEY_A:
			_cue_lane_swim(_motion.nudge(-1.0))
			_mark_input_handled()
			return
		if event.keycode == KEY_RIGHT or event.keycode == KEY_D or event.physical_keycode == KEY_RIGHT or event.physical_keycode == KEY_D:
			_cue_lane_swim(_motion.nudge(1.0))
			_mark_input_handled()
			return
	if _flap_suppressed() and event is InputEventKey and event.pressed and event.is_action("flap"):
		_mark_input_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _eat_emulated_mouse:
			_eat_emulated_mouse = false
			_mark_input_handled()
			return
		_play_press(event.position, false)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.is_action("flap"):
		_try_player_flap()
		_mark_input_handled()


func _mark_input_handled() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp:
		vp.set_input_as_handled()


func _play_press(pos: Vector2, from_touch: bool) -> void:
	if from_touch:
		_eat_emulated_mouse = true
	if _button_node_at(pos):
		if from_touch:
			_press_button_at(pos)
			_mark_input_handled()
		return
	_try_player_flap()
	_mark_input_handled()


func _button_node_at(pos: Vector2) -> BaseButton:
	var speed_log := get_node_or_null("SwimSpeedLog")
	if speed_log:
		var log_btn := _find_button_at(speed_log, pos)
		if log_btn:
			return log_btn
	if _mission_layer and is_instance_valid(_mission_layer) and _mission_layer.visible:
		var mission_btn := _find_button_at(_mission_layer, pos)
		if mission_btn:
			return mission_btn
	if _share_layer and is_instance_valid(_share_layer) and _share_layer.visible:
		return _find_button_at(_share_layer, pos)
	if pause_layer and pause_layer.visible:
		var pause_btn := _find_button_at(pause_layer, pos)
		if pause_btn:
			return pause_btn
	if overlay and is_instance_valid(overlay) and overlay.visible:
		return _find_button_at(overlay, pos)
	if _event_panel and is_instance_valid(_event_panel) and _event_panel.visible:
		return _find_button_at(_event_panel, pos)
	return null


func _find_button_at(node: Node, pos: Vector2) -> BaseButton:
	var children := node.get_children()
	for i in range(children.size() - 1, -1, -1):
		var found := _find_button_at(children[i], pos)
		if found:
			return found
	if node is BaseButton:
		var btn := node as BaseButton
		if btn.visible and not btn.disabled and btn.is_visible_in_tree() and btn.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			if btn.get_global_rect().has_point(pos):
				return btn
	return null


func _press_button_at(pos: Vector2) -> void:
	var speed_log := get_node_or_null("SwimSpeedLog")
	if speed_log:
		_press_button_in(speed_log, pos)
		return
	if _mission_layer and is_instance_valid(_mission_layer) and _mission_layer.visible:
		if _press_button_in(_mission_layer, pos):
			return
	if _share_layer and is_instance_valid(_share_layer) and _share_layer.visible:
		_press_button_in(_share_layer, pos)
		return
	if overlay and is_instance_valid(overlay) and overlay.visible:
		if _press_button_in(overlay, pos):
			return
	if pause_layer and pause_layer.visible:
		_press_button_in(pause_layer, pos)


func _press_button_in(node: Node, pos: Vector2) -> bool:
	var children := node.get_children()
	for i in range(children.size() - 1, -1, -1):
		if _press_button_in(children[i], pos):
			return true
	if node is BaseButton:
		var btn := node as BaseButton
		if btn.visible and not btn.disabled and btn.is_visible_in_tree() and btn.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			if btn.get_global_rect().has_point(pos):
				btn.pressed.emit()
				return true
	return false


func _try_player_flap() -> void:
	if _suppress_flap_frames > 0:
		return
	if finished or paused:
		return
	if _flap_suppressed():
		_pending_start_flap = false
		return
	if player == null or not player.alive:
		return
	if not started:
		_pending_start_flap = true
		return
	player.flap(not _coral_swim_silent())
	# The opening flap is applied before the first tick. Later flaps are
	# integrated on the next physics step, so record that step.
	var recorded := match_tick
	if _record_next_integration:
		recorded = match_tick + 1
	_recorded_flaps.append(recorded)


func _begin_run() -> void:
	if started or finished:
		return
	_wipe_new_best = false
	if _celebrations:
		_celebrations.on_run_started()
	_standing_paid = false
	_standing_bonus_coins = 0
	_coin_reward_handed = false
	if _coin_reward and is_instance_valid(_coin_reward):
		_coin_reward.reset()
	started = true
	if world:
		world.clear_bubbles()
		world.set_ambient_bubbles(true)
	# Locked for this swim. Practice and diagnostic swims stay out of mission
	# progress. Daily and Unlimited both record a legitimate swim.
	_mission_track = _mission_run_allowed()
	_mission_run_id = ""
	_mission_seconds = 0.0
	_mission_dive_seconds = 0.0
	_mission_dives_entered = 0
	_mission_dives_completed = 0
	_mission_lanes = 0
	_mission_lanes_left = 0
	_mission_lanes_right = 0
	_mission_obstacles = 0
	_mission_mines = 0
	_reset_mission_events()
	if _mission_track:
		_mission_run_id = "%d-%d" % [Time.get_ticks_usec(), randi()]
		# The board already folded at 3 seconds. Starting the swim only keeps the widget.
		if not _mission_folded:
			_mission_folded = true
			_set_mission_presentation("widget")
	else:
		_set_mission_presentation("hidden")
	MissionDiagScript.run_started(_mission_run_id, _mission_track, GameSession.match_mode, GameSession.mission_board)
	if GameSession.match_mode == GameSession.MODE_DAILY:
		print("[daily] gameplay run_started seed=%d pipes=%d" % [GameSession.course_seed, layout.size()])
	match_tick = 0
	_record_next_integration = false
	_eat_emulated_mouse = false
	_world_bias = _ground_scroll - scroll
	_run_ground_locked = true
	_scroll_step = 0.0
	player.reset_for_match()
	player.started = true
	for ghost in ghosts:
		ghost.reset_for_match()
		ghost.started = true
		ghost.rest_y = ghost.position.y
	# The lobby fill is cosmetic. The match starts from a full field, then
	# scripted deaths at tick 0 join the elimination order.
	_reset_elimination_state()
	MissionDiagScript.standing_started(_field_size(), ghosts.size() + logical_death.size(), "practice" if GameSession.practice_daily else GameSession.match_mode)
	_advance_playback()
	if _pending_start_flap:
		_pending_start_flap = false
		_try_player_flap()
	_spike_phase = "start"
	_spike_reported = false
	for key in _spike_worst.keys():
		_spike_worst[key] = 0.0
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.prewarm()
	if _swim_probe != null:
		_swim_probe.begin("baseline")
	if _event_panel:
		_event_panel.collapse()
	if EventLab.engaged() and _events_on():
		_events.schedule_seed = _active_course_seed()
		_events.lab_begin(EventLab.kind)
		if _events.state == GameplayEvents.State.HARPOON_PENDING:
			_harpoon_lane_i = mini(EventLab.difficulty, maxi(_harpoon_lanes.size() - 1, 0))
		_clear_corridor_for_lab()


func _begin_lobby() -> void:
	_in_lobby = true
	_lobby_t = 0.0
	_mission_folded = false
	_mission_display_armed = false
	_mission_display_ready = false
	_mission_wait = 0.0
	_lobby_len = RR.lobby_length(_mission_allowed())
	if EventLab.engaged() and EventLab.instant:
		_lobby_len = 0.35
	_shown_ghosts = 0
	swimming = 1
	if _mission_allowed():
		_set_mission_presentation("board", true)
	else:
		_set_mission_presentation("hidden")
	hud.set_lobby(true, ceili(_lobby_len))
	hud.set_coins(0)


func _mission_run_allowed() -> bool:
	return (
		(GameSession.match_mode == GameSession.MODE_UNLIMITED or GameSession.match_mode == GameSession.MODE_DAILY)
		and not GameSession.practice_daily
		and not GameSession.diagnostic_daily_active()
		and not GameSession.editor_daily_test_enabled()
		and not DiveTestMode.engaged()
		and not EventLab.engaged()
	)


func _mission_allowed() -> bool:
	# Daily and Unlimited both open the challenge board in the lobby. Practice
	# and diagnostic swims stay on the short lobby with the board hidden.
	return _mission_run_allowed()


func _reset_mission_events() -> void:
	_mission_sharks_started = 0
	_mission_sharks_completed = 0
	_mission_sharks_dodged = 0
	_mission_shark_coins = 0
	_mission_harpoons_started = 0
	_mission_harpoons_completed = 0
	_mission_harpoons_dodged = 0
	_mission_harpoon_coins = 0
	_mission_corals_started = 0
	_mission_corals_completed = 0
	_mission_coral_seconds = 0.0
	_mission_coral_coins = 0
	_mission_dive_coins = 0
	_mission_events_mask = 0
	_harpoon_shot_fired = 0


func _set_mission_presentation(mode: String, immediate := false) -> void:
	if not _mission_allowed():
		mode = "hidden"
	elif mode == "board" and started and not paused and not finished:
		mode = "widget"
	if hud:
		var show_board := mode == "board" and not started
		var reveal := 0.0
		var was_board: bool = _mission_layer != null and is_instance_valid(_mission_layer) and _mission_layer.mode() == "board"
		if not show_board and not started and was_board and mode == "widget" and not immediate:
			reveal = MissionOverlayScript.LOBBY_FADE_SECS
		hud.set_mission_card(show_board, reveal)
	if mode == "hidden":
		if _mission_layer and is_instance_valid(_mission_layer) and _mission_layer.has_method("present"):
			_mission_layer.present("hidden")
		elif _mission_layer and is_instance_valid(_mission_layer):
			_mission_layer.visible = false
		return
	_ensure_mission_layer()
	if _mission_layer.has_method("refresh_from_session"):
		_mission_layer.refresh_from_session()
	if _mission_layer.has_method("present"):
		_mission_layer.present(mode, immediate)
	else:
		_mission_layer.visible = true
	if mode == "board" and not started:
		var backend_node := get_node_or_null("/root/Backend")
		if backend_node and backend_node.has_method("refresh_daily_missions"):
			backend_node.refresh_daily_missions()


func _ensure_mission_layer() -> void:
	if _mission_layer != null and is_instance_valid(_mission_layer):
		return
	_mission_layer = MissionOverlayScript.new()
	_mission_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	if _mission_layer.has_method("set_fold_duration"):
		_mission_layer.set_fold_duration(MissionOverlayScript.LOBBY_FADE_SECS)
	add_child(_mission_layer)
	var backend := get_node_or_null("/root/Backend")
	if backend == null:
		return
	if backend.has_signal("daily_missions_changed") and not backend.daily_missions_changed.is_connected(_on_daily_missions_changed):
		backend.daily_missions_changed.connect(_on_daily_missions_changed)
	if backend.has_signal("mission_reward_granted") and not backend.mission_reward_granted.is_connected(_on_mission_reward_granted):
		backend.mission_reward_granted.connect(_on_mission_reward_granted)


func _on_daily_missions_changed() -> void:
	if _death_hold:
		_mission_refresh_waiting = true
		if RewardedAds.has_method("note_death"):
			RewardedAds.note_death("mission_ui")
		return
	if _mission_layer and is_instance_valid(_mission_layer) and _mission_layer.has_method("refresh_from_session"):
		_mission_layer.refresh_from_session()


func _on_mission_reward_granted(slot: String, coins: int, mission_date: String) -> void:
	if not _mission_allowed():
		return
	if _mission_layer == null or not is_instance_valid(_mission_layer):
		return
	if _mission_layer.has_method("announce_reward"):
		_mission_layer.announce_reward(slot, coins, mission_date)


func _mission_objectives_visible() -> bool:
	return (
		_mission_layer != null
		and is_instance_valid(_mission_layer)
		and _mission_layer.has_method("objectives_visible")
		and bool(_mission_layer.objectives_visible())
	)


func _tick_lobby(delta: float) -> void:
	# One stalled frame must not skip the board or the lobby countdown.
	var step := minf(delta, 1.0 / 20.0)
	if _mission_allowed() and not _mission_folded and not _mission_display_ready:
		if _mission_objectives_visible():
			if not _mission_display_armed:
				_mission_display_armed = true
				hud.set_lobby(true, ceili(_lobby_len))
				return
			_mission_display_ready = true
		elif _mission_wait < 4.0:
			_mission_wait += step
			if _mission_layer == null or not is_instance_valid(_mission_layer) or _mission_layer.mode() != "board":
				_set_mission_presentation("board", true)
			hud.set_lobby(true, ceili(_lobby_len))
			return
		else:
			_mission_display_ready = true
	_lobby_t += step
	if not _mission_folded and RR.lobby_fold_due(_lobby_t, _mission_allowed()):
		_mission_folded = true
		_set_mission_presentation("widget")
	var u := clampf(_lobby_t / _lobby_len, 0.0, 1.0)
	var filled := 1 + int(round(float(RR.GHOST_COUNT) * (1.0 - pow(1.0 - u, 2.15))))
	if u >= 1.0:
		filled = 1 + RR.GHOST_COUNT
	swimming = filled
	_reveal_ghosts(mini(ghosts.size(), filled - 1))
	hud.set_lobby(true, maxi(1, ceili(_lobby_len - _lobby_t)))
	if not RR.lobby_finished(_lobby_t, _lobby_len) or not _roster_ready:
		if _lobby_t >= _lobby_len and not _roster_ready:
			hud.set_lobby(true, 1)
		return
	_in_lobby = false
	swimming = 1 + RR.GHOST_COUNT
	_reveal_ghosts(ghosts.size())
	hud.set_lobby(false, 0)
	hud.set_countdown("GO")
	_go_t = 0.55
	_begin_run()


func _reveal_ghosts(count: int) -> void:
	var n := mini(count, ghosts.size())
	while _shown_ghosts < n:
		ghosts[_shown_ghosts].visible = true
		_shown_ghosts += 1


func _tick_countdown(delta: float) -> void:
	if finished:
		return
	if started:
		if _go_t > 0.0:
			_go_t -= delta
			if _go_t <= 0.0:
				hud.set_countdown("")
		return
	if _start_t > 0.0:
		hud.set_countdown(str(maxi(1, ceili(_start_t))))
		_start_t -= delta
		return
	hud.set_countdown("GO")
	_go_t = 0.55
	_begin_run()


func _physics_process(delta: float) -> void:
	_note_step_hold_frame()
	if RewardedAds.is_show_active():
		return
	if paused:
		return
	var scrolled := false
	# The fish keeps tipping with the reef. Spawns, scoring, ghosts, and the
	# dive sim wait so the tumble frame is not also a simulation frame.
	if _death_tumble:
		if started and not finished:
			_advance_course_scroll(delta)
			scrolled = true
			if _harpoon_live() or _harpoon_beat != 0:
				_tick_harpoons(delta)
		if not scrolled:
			_scroll_step = 0.0
		if player:
			player.tick(delta)
		return
	if _events_on():
		_step_coral_prepare()
		_events.set_coral_ready(_coral_prepare_ready())
		_events.set_corridor_clear(_corridor_clear())
		_step_shark_prepare()
		_events.tick(delta)
		if _harpoon_live():
			_tick_harpoons(delta)
		_sync_events()
		_tick_special_fields(delta)
		_score_coral_progress()
	var diving := _dive_holding()
	if started and not finished:
		if _mission_track and player != null and player.alive:
			_mission_seconds += delta
			if _events_on() and _events.state == GameplayEvents.State.DEEP_DIVE:
				_mission_dive_seconds += delta
			if _events_on() and _events.state == GameplayEvents.State.CORAL_ACTIVE:
				_mission_coral_seconds += delta
		if not diving:
			match_tick += 1
			_record_next_integration = true
			_advance_playback()
			# The reef keeps scrolling through Coral Caverns. Pipes stay off
			# until the event ends, and the cave has its own faster scroll.
			_advance_course_scroll(delta)
			scrolled = true
			_note_coral_hold()
		if _can_spawn_pipes():
			_spawn_pipes()
		_cull_pipes()
		if not _events_on() and _harpoon_beat != 0:
			_tick_harpoons(delta)
			_recover_daily_harpoon(delta)
		if diving:
			_update_dive_actor(delta)
		if _events_on():
			_tick_dive_rings(delta)
		if not diving:
			_guide_ghosts()
			_collect_coins()
			_note_swim_probe(delta, scrolled)
			if _scoring_open():
				_score_pipes()
		_sample_perf()
	if not scrolled:
		_scroll_step = 0.0
	if diving:
		_present_dive()
	player.tick(delta)
	if not finished and not (_events_on() and _events.ghosts_frozen()):
		for ghost in ghosts:
			if ghost.alive:
				ghost.tick(delta)
	_debug_ghost_playback()
	_note_celebrations()


func _dive_holding() -> bool:
	return _events_on() and _events.blocks_swim()


func _advance_course_scroll(delta: float) -> void:
	var step := RR.PIPE_SPEED * delta
	scroll += step
	_scroll_step = step
	if course:
		course.position.x = -scroll


func _present_course() -> void:
	var moving := started and not finished and not paused and not _dive_holding()
	var fraction := 0.0
	if moving and is_inside_tree():
		fraction = Engine.get_physics_interpolation_fraction()
	var shown := RR.presented_course_scroll(scroll, _scroll_step, fraction, moving)
	if course_draw:
		course_draw.position.x = -shown
	if world:
		world.follow(shown + _world_bias if _run_ground_locked else _ground_scroll)


func _process(delta: float) -> void:
	# Runs while the tree is paused, so a background resume keeps preparing
	# profiles without advancing the swim or the dive clock.
	if not DiveCourse.profiles_ready():
		DiveCourse.service_profile_warm(delta)
	elif _events_on() and _events.state == GameplayEvents.State.DIVE_TRANSITION_IN:
		var dive_n := maxi(_events.dive_number, 1)
		DiveCourse.prepare_dive(dive_n, CourseBuilderScript.dive_seed(_active_course_seed(), dive_n))
	_sample_death_frame(delta)
	_tick_plate_hold()
	ButtonFeedbackScript.service_plates()
	_prepare_death_assets()
	if PIPE_SPIKE_PROFILE and _dev_diag():
		_sample_pipe_spike(delta)
	if _warmup_frames > 0:
		_warmup_frames -= 1
		if _warmup_frames <= 0 and _warmup:
			_warmup.visible = false
			if hud:
				hud.hide_prewarm()
	var dive_hold := _dive_holding()
	if world:
		var fall := 0.0
		if dive_hold and _dive_field:
			fall = _dive_field.fall_speed()
		world.set_dive_fall(fall)
	if not _run_ground_locked and not finished and not paused and not dive_hold:
		_ground_scroll += RR.PIPE_SPEED * delta
	if _suppress_flap_frames > 0:
		_suppress_flap_frames -= 1
	_service_step_budget()
	_note_swim_frame(delta)
	if started and not finished and not paused and not dive_hold and _harpoon_beat == 2:
		for spear in _harpoons:
			spear.tick_warn(delta)
	_present_course()
	if paused:
		return
	if world:
		world.tick_decor(delta)
	_feed_wait = maxf(_feed_wait - delta, 0.0)
	if _in_lobby:
		_tick_lobby(delta)
		if _in_lobby and _lobby_len - _lobby_t > 1.0 / 60.0:
			_pending_start_flap = false
		hud.refresh(swimming, 0, false, player.alive)
		return
	_tick_countdown(delta)
	if not started:
		hud.refresh(swimming, 0, false, player.alive)
		return
	hud.refresh(swimming, score, true, player.alive)


func _spawn_pipes() -> void:
	_ensure_course_ahead()
	var lead := RR.VIEW_W + 80.0
	while spawn_index < layout.size() and layout[spawn_index]["x"] <= scroll + lead:
		_take_pipe_from_layout()
		if _harpoon_beat != 0:
			break


func _prime_opening_pipes() -> void:
	var ready := mini(4, layout.size())
	while spawn_index < ready:
		_take_pipe_from_layout()


func _take_pipe_from_layout() -> void:
	var spec: Dictionary = layout[spawn_index]
	var pair: PipePair
	if _pipe_pool.is_empty():
		pair = _make_pooled_pipe()
	else:
		pair = _pipe_pool.pop_back()
	pair.position = Vector2(spec["x"] + RR.PLAYER_X, 0)
	pair.visual.position = pair.position
	pair.rebuild(spec["style"], spec["gap_y"], spec["gap_h"])
	pair.activate()
	pipes.append(pair)
	spawn_index += 1
	if spawn_index % RR.COIN_EVERY == 0:
		_spawn_coin_after_pipe(spawn_index - 1)
	if _events_on():
		_events.note_pipe_spawned()
		return
	_pipes_until_harpoon -= 1
	if _pipes_until_harpoon <= 0:
		_harpoon_beat = 1


func _cull_pipes() -> void:
	var cutoff := scroll - 120.0
	for i in range(pipes.size() - 1, -1, -1):
		var pair := pipes[i]
		if pair.position.x < cutoff:
			pipes.remove_at(i)
			_retire_pipe(pair)
	_sweep_stale_pipe_visuals()


func _retire_pipe(pair: PipePair) -> void:
	if pair == null:
		return
	if pair.visual:
		pair.visual.position = pair.position
	pair.deactivate()
	if not _pipe_pool.has(pair):
		_pipe_pool.append(pair)


func _sweep_stale_pipe_visuals() -> void:
	var live := {}
	for pair in pipes:
		live[pair.get_instance_id()] = true
		if pair.visual and pair.visual.position != pair.position:
			pair.visual.position = pair.position
	for pair in _pipe_pool:
		if pair == null or live.has(pair.get_instance_id()):
			continue
		if pair.active or (pair.visual != null and pair.visual.visible):
			pair.deactivate()


func _guide_ghosts() -> void:
	pass


func _upcoming_gap() -> float:
	for pair in pipes:
		if pair.position.x > RR.PLAYER_X + scroll - 20.0:
			return pair.gap_y
	return (RR.PLAY_TOP + RR.PLAY_BOTTOM) * 0.5


func _spawn_coin_after_pipe(pipe_i: int) -> void:
	if pipe_i + 1 >= layout.size():
		return
	var a: Dictionary = layout[pipe_i]
	var b: Dictionary = layout[pipe_i + 1]
	var spr := _take_coin()
	spr.position = Vector2((float(a["x"]) + float(b["x"])) * 0.5 + RR.PLAYER_X, (float(a["gap_y"]) + float(b["gap_y"])) * 0.5)
	_coins.append(spr)


func _take_coin() -> Sprite2D:
	var spr: Sprite2D
	if _coin_pool.is_empty():
		spr = Sprite2D.new()
		spr.texture = Sprites.tex("coin")
		spr.centered = true
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		spr.z_index = 7
		spr.scale = Vector2.ONE * 0.58
		course_draw.add_child(spr)
	else:
		spr = _coin_pool.pop_back()
	spr.visible = true
	return spr


func _release_coin(spr: Sprite2D) -> void:
	spr.visible = false
	if not _coin_pool.has(spr):
		_coin_pool.append(spr)


func _collect_coins() -> void:
	# Walk backward so releasing a coin cannot skip the next one.
	var alive := player != null and player.alive
	var i := _coins.size() - 1
	while i >= 0:
		var spr := _coins[i]
		if spr == null or not is_instance_valid(spr):
			_coins.remove_at(i)
			i -= 1
			continue
		var sx := spr.position.x - scroll
		if sx > RR.PLAYER_X + 24.0:
			i -= 1
			continue
		var passed := sx < RR.PLAYER_X - 48.0
		var collected := alive and not passed and absf(player.position.y - spr.position.y) <= 58.0
		if not passed and not collected:
			i -= 1
			continue
		_coins.remove_at(i)
		_release_coin(spr)
		if collected:
			_run_coins += 1
			_note_mission_diag("pipe coin")
			if not GameSession.practice_daily and not GameSession.diagnostic_daily_active() and not EventLab.engaged():
				GameSession.add_coins(1)
			Sfx.play("coin", -10.0)
			if hud:
				hud.set_coins(_run_coins)
		i -= 1


func _score_pipes() -> void:
	for pair in pipes:
		if pair.scored:
			continue
		if pair.position.x < RR.PLAYER_X + scroll:
			pair.scored = true
			if player.alive:
				score += 1
				_swim_pipes += 1
				_note_mission_diag("pipe passed")
				player.pipes_cleared = score
				Sfx.play("checkpoint", -10.0)
				if _events_on():
					# Event score is not a pipe. The scheduler counts scored pipes only.
					_events.note_pipes_passed(_swim_pipes)
				if _swim_probe != null:
					_swim_probe.note_pipe()


func _note_celebrations() -> void:
	# Announcements and the bursts are cosmetic. Score and swimming
	# stay on the same path they already used.
	if _celebrations == null or not started or finished or player == null:
		return
	_celebrations.observe(score, swimming, player.alive)


func _alive_count() -> int:
	return swimming


func _field_size() -> int:
	return RR.GHOST_COUNT + 1


func _reset_elimination_state() -> void:
	_eliminated.clear()
	_elimination_count = 0
	_final_rank = -1
	_final_remaining = -1
	swimming = _field_size()


func _death_due(death_tick: int, tick: int) -> bool:
	# A run with no recorded death (death_tick < 0) is still swimming.
	return death_tick >= 0 and tick >= death_tick


func _eliminate_participant(id: String) -> bool:
	if id == "" or _eliminated.has(id):
		return false
	if _elimination_count >= _field_size():
		return false
	_elimination_count += 1
	_eliminated[id] = _elimination_count
	swimming = clampi(_field_size() - _elimination_count, 0, _field_size())
	if id != "player" and _final_rank < 0 and hud != null and MissionDiagScript.enabled():
		MissionDiagScript.standing_count(swimming, hud._crown_for(swimming, true, true))
	return true


func _rank_for_order(order: int) -> int:
	return _field_size() + 1 - order


func _freeze_player_rank() -> bool:
	if _final_rank >= 0 or not _eliminate_participant("player"):
		return false
	_final_rank = _rank_for_order(int(_eliminated["player"]))
	_final_remaining = swimming
	return true


func _on_ghost_died(ghost: ReefFish) -> void:
	if ghost.alive:
		return
	if not _eliminate_participant("g:%d" % ghost.get_instance_id()):
		return
	ghost.visible = false
	if finished:
		return
	if _feed_wait > 0.0:
		return
	_feed_wait = 0.45
	hud.show_elimination(ghost.display_name)


func _grant_standing_bonus(remaining: int) -> void:
	# remaining is the field after this fish is gone. Pay once, with the
	# coins already picked up, so a doubled ad includes the same bonus.
	if _standing_paid:
		return
	_standing_paid = true
	if GameSession.practice_daily or GameSession.diagnostic_daily_active() or DiveTestMode.engaged() or EventLab.engaged() or hud == null:
		if (EventLab.engaged() or GameSession.diagnostic_daily_active()) and hud != null:
			var preview := int(hud.standing_bonus(remaining + 1))
			if preview > 0:
				_run_coins += preview
				hud.set_coins(_run_coins)
		return
	var bonus := int(hud.standing_bonus(remaining + 1))
	if bonus <= 0:
		return
	_run_coins += bonus
	_standing_bonus_coins = bonus
	GameSession.add_coins(bonus)
	hud.set_coins(_run_coins)


func _note_personal_best() -> void:
	# Practice runs never record. Compare before record_run stores the new best.
	if GameSession.practice_daily or GameSession.diagnostic_daily_active() or DiveTestMode.engaged() or EventLab.engaged():
		_wipe_new_best = false
		return
	_wipe_new_best = score > GameSession.best_score


func _on_player_died() -> void:
	if finished:
		return
	if player.alive:
		return
	if _death_flush_armed:
		return
	var death_usec := Time.get_ticks_usec()
	_death_mark_usec = death_usec
	_death_tumble = true
	_plate_quiet_frames = 0
	ButtonFeedbackScript.defer_heavy_plates = true
	_begin_death_watch()
	if _events_on():
		_events.notify_death()
		_synced_state = _events.state
		_halt_dive()
		_end_special_fields()
	if world:
		world.set_ambient_bubbles(false)
	_death_log("halt", death_usec)
	Sfx.play_death(-10.0)
	RewardedAds.mark_timing("death")
	_death_log("sound", death_usec)
	if not _freeze_player_rank():
		_death_log("rank_aborted", death_usec)
		_death_tumble = false
		ButtonFeedbackScript.defer_heavy_plates = false
		_end_death_hold()
		_death_sample_left = 1
		return
	var rank := _final_rank
	var remaining := _final_remaining
	_note_personal_best()
	_grant_standing_bonus(remaining)
	if hud != null and MissionDiagScript.enabled():
		MissionDiagScript.standing_finished(remaining + 1, hud._crown_for(remaining + 1, true, true), int(hud.standing_bonus(remaining + 1)), _standing_bonus_coins)
	# Disk, mission refresh, and the next ad request stay out of the tumble.
	# The card still appears after DEATH_CARD_DELAY. The save runs once the
	# card has been drawn, so quitting on the menu button cannot skip it.
	if not GameSession.practice_daily and not GameSession.diagnostic_daily_active() and not DiveTestMode.engaged() and not EventLab.engaged():
		_death_persist_rank = rank
		_death_persist_remaining = remaining
		_death_persist_pending = true
		GameSession.pin_result_identity()
		# The score is final. Write it on the next idle frame, not in this
		# physics step and not after the tumble. Ghost and network stay later.
		_death_flush_armed = true
		call_deferred("_flush_captured_death")
	_death_log("scheduled", death_usec)
	_log_perf()
	get_tree().create_timer(DEATH_CARD_DELAY).timeout.connect(_after_death.bind(rank, remaining), CONNECT_ONE_SHOT)


func _persist_death_result() -> void:
	if not _death_persist_pending:
		return
	_death_persist_pending = false
	var started := Time.get_ticks_usec()
	GameSession.begin_save_batch()
	# The ghost file is the heavy write. The score and the coins land first.
	_ghost_write_pending = true
	_death_log("ghost_deferred", started)
	if _mission_track:
		GameSession.remember_mission_run(_mission_run_id, _swim_pipes, int(_mission_seconds), _mission_coins(), _mission_dive_facts())
	_death_log("missions", started)
	GameSession.record_run(score, _death_persist_rank, _death_persist_remaining, true, _mission_run_id if _mission_track else "")
	_death_log("record", started)
	GameSession.end_save_batch()
	_death_log("save", started)
	if RewardedAds.has_method("note_death"):
		RewardedAds.note_death("persist")
	if _leaving_tree or not is_inside_tree():
		_flush_ghost_write()
		return
	get_tree().process_frame.connect(_flush_ghost_write, CONNECT_ONE_SHOT)


func _flush_captured_death() -> void:
	if not _death_persist_pending or not _death_flush_armed:
		return
	var started := Time.get_ticks_usec()
	GameSession.begin_save_batch()
	if _mission_track:
		GameSession.stage_mission_run(_mission_run_id, _swim_pipes, int(_mission_seconds), _mission_coins(), _mission_dive_facts())
	GameSession.record_run(score, _death_persist_rank, _death_persist_remaining, false, _mission_run_id if _mission_track else "")
	GameSession.end_save_batch()
	_death_flush_usec = Time.get_ticks_usec() - started


func _flush_ghost_write() -> void:
	if not _ghost_write_pending:
		return
	_ghost_write_pending = false
	var started := Time.get_ticks_usec()
	_save_ghost_run()
	_death_log("ghost", started)


func _death_log(stage: String, origin_usec: int) -> void:
	print("[death] %s +%d us" % [stage, Time.get_ticks_usec() - origin_usec])


func _coin_plate_rect(src: Rect2) -> Rect2:
	return Rect2(src.position + Vector2(30, 24), src.size - Vector2(60, 48))


func _prepare_death_assets() -> void:
	if _death_tumble or _coin_offer_open or finished:
		return
	var sprites := get_node_or_null("/root/Sprites")
	if sprites == null:
		return
	if not _death_textures_warm and (_in_lobby or not started):
		for id in ["splash_b", "death_overlay", "btn_main_menu", "btn_share_small", "coin_ad_overlay", "alpha_slash"]:
			sprites.tex(id)
		for digit in 10:
			sprites.tex("num_white_%d" % digit)
		_death_textures_warm = true
		if hud and hud.has_method("prewarm_results_glyphs"):
			hud.prewarm_results_glyphs()
	if not _death_assets_ready and (_in_lobby or not started):
		if sprites.peek("splash_b") == null:
			sprites.tex("splash_b")
	if not _death_assets_ready:
		var overlay_tex: Texture2D = sprites.peek("coin_ad_overlay")
		if overlay_tex == null:
			return
		ButtonFeedbackScript.warm_plate(overlay_tex, _coin_plate_rect(Rect2(400, 720, 360, 220)), "auto")
		ButtonFeedbackScript.warm_plate(overlay_tex, _coin_plate_rect(Rect2(780, 720, 420, 220)), "auto")
		var death_tex: Texture2D = sprites.peek("death_overlay")
		if death_tex != null:
			ButtonFeedbackScript.warm_plate(death_tex, Rect2(316, 1181, 418, 138), "green")
		_death_assets_ready = true
		# Let the image decode land on its own lobby frame, then build the card.
		_coin_prebuild_after = Engine.get_process_frames() + 3
	if _coin_shell == null and _plate_quiet_frames == 0 and Engine.get_process_frames() >= _coin_prebuild_after:
		_ensure_coin_shell()


func _tick_plate_hold() -> void:
	# Plate scans stay off the tumble, the double-coins card, and the results card.
	# A short quiet period also keeps the next scene's first frames clear.
	if _death_tumble or _coin_offer_open or (finished and overlay != null and is_instance_valid(overlay)):
		ButtonFeedbackScript.defer_heavy_plates = true
		return
	if _plate_quiet_frames > 0:
		_plate_quiet_frames -= 1
		ButtonFeedbackScript.defer_heavy_plates = true
		if _plate_quiet_frames == 0:
			_coin_prebuild_after = maxi(_coin_prebuild_after, Engine.get_process_frames() + 3)
		return
	ButtonFeedbackScript.defer_heavy_plates = false


func _sample_death_frame(delta: float) -> void:
	if not _death_sampling:
		return
	_death_frame_i += 1
	var frame_ms := delta * 1000.0
	if frame_ms > _death_longest_ms:
		_death_longest_ms = frame_ms
		_death_longest_i = _death_frame_i
	if _death_tumble or _death_sample_left <= 0:
		return
	_death_sample_left -= 1
	if _death_sample_left == 0:
		_emit_death_summary()


func _emit_death_summary() -> void:
	if not _death_sampling:
		return
	_death_sampling = false
	print("[death] frame n=%d frames=%d longest=%.2f ms at=%d to_card=%.2f ms nodes=%d pipes=%d pool=%d ghosts=%d ad=%s plate=%s pump=%d us dive=%s binds=%d build=%d us reveal=%d us plate_work=%d resources=%d orphans=%d %s" % [
		_deaths,
		_death_frame_i,
		_death_longest_ms,
		_death_longest_i,
		_death_card_ms,
		_death_node_count(),
		pipes.size(),
		_pipe_pool.size(),
		ghosts.size(),
		_death_ad_label(),
		ButtonFeedbackScript.cache_label(),
		ButtonFeedbackScript.last_pump_usec,
		_death_dive,
		_reward_binds,
		_overlay_build_usec,
		_overlay_reveal_usec,
		ButtonFeedbackScript.work_serial - _death_plate_serial,
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		ButtonFeedbackScript.plate_diag(),
	])


func _begin_death_watch() -> void:
	_deaths += 1
	_death_sampling = true
	_death_sample_left = 0
	_death_card_ms = 0.0
	_death_frame_i = 0
	_death_longest_ms = 0.0
	_death_longest_i = 0
	_death_hold = true
	_death_dive = "none"
	if _events_on():
		_death_dive = str(_events.state)
	var between := ""
	if RewardedAds.has_method("take_death_notes"):
		between = str(RewardedAds.take_death_notes())
	if RewardedAds.has_method("set_load_hold"):
		RewardedAds.set_load_hold(true)
	_death_plate_serial = ButtonFeedbackScript.work_serial
	_death_resources = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	print("[death] begin n=%d mode=%s dive=%s ad=%s nodes=%d pipes=%d pool=%d ghosts=%d binds=%d last_exit=%d between=%s resources=%d shell=%d" % [
		_deaths,
		GameSession.match_mode,
		_death_dive,
		_death_ad_label(),
		_death_node_count(),
		pipes.size(),
		_pipe_pool.size(),
		ghosts.size(),
		_reward_binds,
		_last_exit_nodes,
		between,
		_death_resources,
		1 if _coin_shell != null and is_instance_valid(_coin_shell) else 0,
	])


func _end_death_hold() -> void:
	if not _death_hold:
		return
	_death_hold = false
	if RewardedAds.has_method("set_load_hold"):
		RewardedAds.set_load_hold(false)
	if _mission_refresh_waiting:
		_mission_refresh_waiting = false
		_on_daily_missions_changed()


func _death_ad_label() -> String:
	var ready := 0
	if RewardedAds.has_method("is_rewarded_ad_available") and RewardedAds.is_rewarded_ad_available():
		ready = 1
	var phase := "hidden"
	if RewardedAds.has_method("offer_phase"):
		phase = str(RewardedAds.offer_phase())
	return "%s ready=%d" % [phase, ready]


func _death_inflight() -> String:
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("inflight_label"):
		return str(backend.inflight_label())
	return "mission=0 finalize=0 boards=0"


func _death_node_count() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))


func _log_scene_boundary(kind: String) -> void:
	var nodes := _death_node_count()
	if kind == "exit":
		_last_exit_nodes = nodes
	print("[death] scene_%s nodes=%d last_exit=%d binds=%d" % [kind, nodes, _last_exit_nodes, _reward_binds])


func _exit_tree() -> void:
	_leaving_tree = true
	_death_tumble = false
	# Keep the static baker paused across the scene change. The next scene
	# releases it after its own quiet frames.
	ButtonFeedbackScript.defer_heavy_plates = true
	ButtonFeedbackScript.drop_dead_hosts()
	# A menu tap on the first card frame is deferred until after this save.
	if _death_persist_pending:
		_persist_death_result()
	_flush_ghost_write()
	if GameSession.has_method("set_swim_save_hold"):
		GameSession.set_swim_save_hold(false)
	if _death_hold:
		_end_death_hold()
	if debug_skip_ready:
		return
	_log_scene_boundary("exit")


func _after_death(rank: int, remaining: int) -> void:
	_death_tumble = false
	if _death_mark_usec > 0:
		_death_card_ms = float(Time.get_ticks_usec() - _death_mark_usec) / 1000.0
	# The card stays up with plate work paused. Quiet frames used to release
	# the baker onto the overlay; that was the second-run hitch window.
	_plate_quiet_frames = 0
	_death_sample_left = 3
	RewardedAds.mark_timing("death_animation_done")
	_death_log("card", _death_mark_usec)
	if overlay and is_instance_valid(overlay):
		_schedule_death_persist()
		return
	_over_rank = rank
	_over_remaining = remaining
	if GameSession.practice_daily or GameSession.diagnostic_daily_active():
		_run_coins = 0
		_show_over(rank, remaining)
	else:
		_begin_coin_reward()
	_schedule_death_persist()


func _coin_reward_blocking() -> bool:
	return _coin_reward != null and is_instance_valid(_coin_reward) and bool(_coin_reward.call("is_open"))


func _ensure_coin_reward() -> void:
	if _coin_reward != null and is_instance_valid(_coin_reward):
		return
	_coin_reward = preload("res://scripts/coin_reward_overlay.gd").new()
	_coin_reward.name = "CoinReward"
	add_child(_coin_reward)
	_coin_reward.call("bind_host", self)


func _standing_shown() -> int:
	if not _standing_paid or hud == null:
		return 0
	return maxi(int(hud.standing_bonus(_over_remaining + 1)), 0)


func _begin_coin_reward() -> void:
	# The wallet already has the pickup coins and any standing bonus.
	# This sequence only shows those totals. finished stops the swim
	# the same way the double-coin card did.
	if _coin_reward_handed:
		return
	finished = true
	var total := maxi(_run_coins, 0)
	var bonus := mini(_standing_shown(), total)
	var collected := total - bonus
	_ensure_coin_reward()
	if total > 0 and RewardedAds.offer_phase() != "hidden" and _lab_allows_reward_ad():
		_arm_reward_preload()
	_coin_reward.call("open_reward", collected, bonus, total, _present_coin_reward_result)


func _arm_reward_preload() -> void:
	if _death_hold:
		_reward_preload_when_clear = true
		return
	if RewardedAds.has_method("nudge_offer_load"):
		RewardedAds.nudge_offer_load()


func _present_coin_reward_result() -> void:
	if _coin_reward_handed:
		return
	_coin_reward_handed = true
	if _run_coins > 0 and RewardedAds.offer_phase() != "hidden" and _lab_allows_reward_ad():
		print("[ReefRun ads] double-coin offer phase=%s" % RewardedAds.offer_phase())
		_show_coin_ad()
		return
	# Coins picked up during the swim stay in the wallet. The extra payout
	# still requires the rewarded completion callback.
	print("[ReefRun ads] double-coin offer hidden. phase=%s coins=%d" % [RewardedAds.offer_phase(), _run_coins])
	_show_over(_over_rank, _over_remaining)


func _bind_rewarded_ads() -> void:
	if RewardedAds.reward_earned.is_connected(_on_rewarded_ad_earned):
		return
	_reward_binds += 1
	RewardedAds.reward_earned.connect(_on_rewarded_ad_earned)
	RewardedAds.ad_closed.connect(_on_rewarded_ad_closed)
	RewardedAds.ad_failed.connect(_on_rewarded_ad_failed)
	RewardedAds.ad_unavailable.connect(_on_rewarded_ad_unavailable)
	if not RewardedAds.availability_changed.is_connected(_on_reward_availability_changed):
		RewardedAds.availability_changed.connect(_on_reward_availability_changed)
	if not tree_exiting.is_connected(_unbind_rewarded_ads):
		tree_exiting.connect(_unbind_rewarded_ads)


func _unbind_rewarded_ads() -> void:
	if RewardedAds.reward_earned.is_connected(_on_rewarded_ad_earned):
		RewardedAds.reward_earned.disconnect(_on_rewarded_ad_earned)
	if RewardedAds.ad_closed.is_connected(_on_rewarded_ad_closed):
		RewardedAds.ad_closed.disconnect(_on_rewarded_ad_closed)
	if RewardedAds.ad_failed.is_connected(_on_rewarded_ad_failed):
		RewardedAds.ad_failed.disconnect(_on_rewarded_ad_failed)
	if RewardedAds.ad_unavailable.is_connected(_on_rewarded_ad_unavailable):
		RewardedAds.ad_unavailable.disconnect(_on_rewarded_ad_unavailable)
	if RewardedAds.availability_changed.is_connected(_on_reward_availability_changed):
		RewardedAds.availability_changed.disconnect(_on_reward_availability_changed)
	_reward_binds = maxi(0, _reward_binds - 1)


func _clear_overlay() -> void:
	_close_share_overlay(false)
	if overlay and is_instance_valid(overlay):
		if overlay == _coin_shell:
			_coin_shell = null
			_coin_dim = null
		overlay.queue_free()
	overlay = null
	_wipe_again = null
	_wipe_share = null
	_wipe_menu = null


func _ensure_coin_shell() -> void:
	if _coin_shell != null and is_instance_valid(_coin_shell):
		return
	var started := Time.get_ticks_usec()
	var shell := CanvasLayer.new()
	shell.name = "CoinAdShell"
	shell.layer = 40
	shell.visible = false
	shell.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(shell)
	var dim := ColorRect.new()
	dim.color = Palette.SHADOW
	dim.size = RR.screen_size()
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(dim)
	var tex := Sprites.peek("coin_ad_overlay")
	var src := Vector2(1536, 1024)
	if tex:
		src = Vector2(tex.get_width(), tex.get_height())
	var scale := minf(RR.VIEW_W / src.x, RR.VIEW_H / src.y) * 0.96
	var card_size := src * scale
	var card_pos := (Vector2(RR.VIEW_W, RR.VIEW_H) - card_size) * 0.5
	var card := TextureRect.new()
	card.texture = tex
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.position = card_pos
	card.size = card_size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(card)
	if tex == null:
		var card_ref: WeakRef = weakref(card)
		get_tree().process_frame.connect(func() -> void:
			var shown: Node = card_ref.get_ref()
			if shown != null:
				shown.texture = Sprites.tex("coin_ad_overlay")
		, CONNECT_ONE_SHOT)
	if preload("res://scenes/menu/ad_diagnostics_panel.gd").offered():
		var diagnostics := Button.new()
		diagnostics.name = "AdDiagnosticsButton"
		diagnostics.text = "AD DIAGNOSTICS"
		diagnostics.focus_mode = Control.FOCUS_NONE
		diagnostics.position = Vector2(24.0, 16.0)
		diagnostics.size = Vector2(220.0, 44.0)
		diagnostics.pressed.connect(func() -> void:
			preload("res://scenes/menu/ad_diagnostics_panel.gd").open_on(shell)
		)
		shell.add_child(diagnostics)
	shell.add_child(_coin_ad_hotspot(card_pos, scale, Rect2(400, 720, 360, 220), _skip_coin_ad, tex))
	_coin_ad_watch = _coin_ad_hotspot(card_pos, scale, Rect2(780, 720, 420, 220), _watch_coin_ad, tex)
	shell.add_child(_coin_ad_watch)
	_coin_ad_note = SpriteTextScript.new()
	_coin_ad_note.position = Vector2(24, RR.VIEW_H - 70)
	_coin_ad_note.configure("", 16, Vector2(RR.VIEW_W - 48, 28), HORIZONTAL_ALIGNMENT_CENTER)
	shell.add_child(_coin_ad_note)
	_coin_shell = shell
	_coin_dim = dim
	_overlay_build_usec = Time.get_ticks_usec() - started
	print("[death] overlay_build %d us" % _overlay_build_usec)


func _show_coin_ad() -> void:
	var started := Time.get_ticks_usec()
	RewardedAds.mark_timing("offer_requested")
	finished = true
	_invalidate_reward_session()
	_clear_reward_reconcile()
	_coin_offer_open = true
	_coin_reward_claimed = false
	_reward_grant_key = ""
	_reward_request_active = false
	if _coin_shell == null or not is_instance_valid(_coin_shell):
		if overlay != null:
			_clear_overlay()
		_ensure_coin_shell()
	elif overlay != null and overlay != _coin_shell:
		_clear_overlay()
	overlay = _coin_shell
	overlay.visible = true
	if _coin_dim != null and is_instance_valid(_coin_dim):
		_coin_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_offer_phase()
	_set_mission_presentation("aside")
	RewardedAds.mark_timing("offer_visible")
	_schedule_offer_load()
	_overlay_reveal_usec = Time.get_ticks_usec() - started


func _schedule_offer_load() -> void:
	# The card is already in the tree. During the death hold the nudge waits
	# until the save has finished, so the tumble and the save do not also
	# call into Mobile Ads. A direct offer outside that hold still requests
	# on the next frame.
	if _death_hold:
		_offer_nudge_when_clear = true
		return
	_offer_nudge_token += 1
	var token := _offer_nudge_token
	var host: WeakRef = weakref(self)
	get_tree().process_frame.connect(func() -> void:
		var game: Node = host.get_ref()
		if game == null or token != game._offer_nudge_token or not game._coin_offer_open:
			return
		RewardedAds.mark_timing("offer_load_nudge")
		RewardedAds.nudge_offer_load()
	, CONNECT_ONE_SHOT)


func _schedule_death_persist() -> void:
	if _death_followup_armed:
		return
	_death_followup_armed = true
	if not is_inside_tree():
		_persist_death_result()
		_end_death_hold()
		return
	get_tree().process_frame.connect(_run_death_persist, CONNECT_ONE_SHOT)


func _run_death_persist() -> void:
	_persist_death_result()
	if not is_inside_tree():
		_end_death_hold()
		return
	get_tree().process_frame.connect(_release_death_and_nudge, CONNECT_ONE_SHOT)


func _release_death_and_nudge() -> void:
	var nudge := _offer_nudge_when_clear and _coin_offer_open
	var preload_ad := _reward_preload_when_clear
	_offer_nudge_when_clear = false
	_reward_preload_when_clear = false
	_end_death_hold()
	if not is_instance_valid(self):
		return
	if not nudge and not preload_ad:
		return
	if nudge:
		RewardedAds.mark_timing("offer_load_nudge")
	RewardedAds.nudge_offer_load()


func _coin_ad_hotspot(origin: Vector2, scale: float, src: Rect2, pressed: Callable, texture: Texture2D) -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.position = origin + src.position * scale
	btn.size = src.size * scale
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(pressed)
	var plate := _coin_plate_rect(src)
	ButtonFeedbackScript.use_plate(btn, texture, src, plate, 0.4)
	return btn


func _skip_coin_ad() -> void:
	if _reward_blocks_leave():
		return
	_abandon_coin_offer()


func _reward_blocks_leave() -> bool:
	if not _reward_request_active:
		return false
	if not RewardedAds.is_show_active():
		return true
	return _reward_elapsed() < _reward_hard_cap


func _reward_elapsed() -> float:
	if _reward_watch_msec <= 0:
		return 0.0
	return (Time.get_ticks_msec() - _reward_watch_msec) / 1000.0


func _watch_coin_ad() -> void:
	if GameSession.profile_save_blocked():
		_set_coin_ad_note("SAVE NOT READ")
		return
	if _reward_request_active or _coin_reward_claimed or RewardedAds.blocks_new_show():
		return
	if not _coin_offer_open:
		return
	# The drawn checkmark is not a loaded ad. Present only when the provider
	# says this show would hand a loaded object to the native SDK.
	if RewardedAds.offer_phase() != "ready" or not RewardedAds.is_rewarded_ad_available():
		_reward_request_active = false
		RewardedAds.log_unready_press()
		_apply_offer_phase()
		return
	_reward_request_active = true
	_set_watch_enabled(false)
	_set_coin_ad_note("")
	# Store the id before show so a callback that returns immediately still
	# belongs to this offer, not to whatever show happens next.
	var session_id := RewardedAds.begin_show_session()
	if not _open_reward_offer(session_id):
		_reward_request_active = false
		return
	if overlay:
		overlay.visible = false
	_arm_reward_watchdog(session_id)
	RewardedAds.show_session(session_id)


func _finish_coin_ad() -> void:
	if _coin_reward_claimed:
		# A repeated callback retries the same grant and cannot add coins again.
		if _reward_grant_key != "":
			GameSession.confirm_reward_save()
		return
	_offer_nudge_token += 1
	_coin_reward_claimed = true
	_reward_request_active = false
	_coin_offer_open = false
	if _reconcile_bonus > 0:
		_run_coins = _reconcile_bonus
	_clear_reward_reconcile()
	_invalidate_reward_session()
	var bonus := _run_coins
	if GameSession.practice_daily or GameSession.diagnostic_daily_active() or GameSession.profile_save_blocked():
		_run_coins = 0
		bonus = 0
	if bonus > 0:
		if _reward_grant_key == "":
			_reward_grant_key = GameSession.mint_reward_grant_key()
		if GameSession.accept_reward_grant(_reward_grant_key):
			GameSession.add_coins(bonus)
		var saved: bool = GameSession.confirm_reward_save()
		_run_coins = 0
		if hud:
			hud.set_coins(GameSession.coins)
		if saved:
			print("[ReefRun ads] bonus saved %d. wallet %d" % [bonus, GameSession.coins])
		else:
			print("[ReefRun ads] bonus pending save %d. wallet %d" % [bonus, GameSession.coins])
	_show_over(_over_rank, _over_remaining)


func _abandon_coin_offer() -> void:
	_offer_nudge_token += 1
	_coin_offer_open = false
	_reward_request_active = false
	# Skip leaves the results screen immediately. The original offer stays
	# payable only until the reconciliation window ends.
	_arm_reconcile_window(true)
	_invalidate_reward_session()
	_run_coins = 0
	_show_over(_over_rank, _over_remaining)


func _restore_coin_ad(message: String) -> void:
	var reason := message if not message.is_empty() else "closed before the reward"
	print("[ReefRun ads] bonus not granted. %s" % reason)
	var still_showing := RewardedAds.is_show_active()
	_reward_request_active = still_showing
	if not _coin_offer_open or _coin_reward_claimed:
		return
	if overlay and is_instance_valid(overlay):
		overlay.visible = true
	if still_showing:
		_set_watch_enabled(false)
		_set_coin_ad_note(message)
		return
	# A failed show or a closed ad leaves no loaded object. The checkmark
	# stays off until the provider reports ready again. A provider that still
	# has a loaded ad can be tried again, and keeps this message.
	if RewardedAds.offer_phase() == "ready" and RewardedAds.is_rewarded_ad_available():
		_set_watch_enabled(true)
		_set_coin_ad_note(message)
		return
	_set_watch_enabled(false)
	_apply_offer_phase()


func _set_watch_enabled(enabled: bool) -> void:
	if _coin_ad_watch == null:
		return
	_coin_ad_watch.disabled = not enabled
	_coin_ad_watch.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE


func _apply_offer_phase() -> void:
	if not _coin_offer_open or _coin_reward_claimed or _reward_request_active:
		return
	var phase := RewardedAds.offer_phase()
	print("[ReefRun ads] double-coin offer visibility=%s" % phase)
	if phase == "ready" and RewardedAds.is_rewarded_ad_available():
		_set_watch_enabled(true)
		_set_coin_ad_note("")
		RewardedAds.mark_timing("checkmark_enabled")
		return
	_set_watch_enabled(false)
	var notice := RewardedAds.offer_status_text()
	if notice.is_empty():
		notice = "AD LOADING" if phase == "loading" else "NO AD AVAILABLE"
	_set_coin_ad_note(notice)


func _on_reward_availability_changed() -> void:
	_apply_offer_phase()


func _set_coin_ad_note(message: String) -> void:
	if _coin_ad_note:
		var height := _coin_ad_note.configure_block(message, 14.0, RR.VIEW_W - 48.0)
		_coin_ad_note.position = Vector2(24.0, RR.VIEW_H - 16.0 - height)
	elif hud and not message.is_empty():
		hud.show_feed(message)


func _invalidate_reward_session() -> void:
	_reward_session = 0
	_reward_watch_msec = 0
	_cancel_reward_watchdog()


func _cancel_reward_watchdog() -> void:
	_watchdog_token += 1
	_watchdog_session = 0


func _arm_reward_watchdog(session_id: int) -> void:
	_watchdog_token += 1
	var token := _watchdog_token
	_watchdog_session = session_id
	if _reward_watch_msec <= 0:
		_reward_watch_msec = Time.get_ticks_msec()
	var timer := get_tree().create_timer(_reward_show_timeout, true)
	timer.timeout.connect(_on_reward_watchdog.bind(session_id, token), CONNECT_ONE_SHOT)


func _on_reward_watchdog(session_id: int, token: int) -> void:
	# Pause and resume do not grant coins or change the session. An old timer
	# no longer matches after a new offer, a new Yes, or a terminal callback.
	if token != _watchdog_token:
		return
	if session_id <= 0 or session_id != _watchdog_session or session_id != _reward_session:
		return
	if _coin_reward_claimed or not _coin_offer_open:
		return
	if RewardedAds.is_show_active() and _reward_elapsed() < _reward_hard_cap:
		_arm_reward_watchdog(session_id)
		return
	if RewardedAds.is_show_active():
		if _coin_ad_watch:
			_coin_ad_watch.disabled = true
		_reward_request_active = true
		_set_coin_ad_note("Ad still playing")
		return
	_cancel_reward_watchdog()
	_arm_reconcile_window()
	_restore_coin_ad("Ad timed out")


func _reward_session_matches(session_id: int) -> bool:
	return session_id > 0 and session_id == _reward_session


func _open_reward_offer(session_id: int) -> bool:
	# The autoload keeps this snapshot after the results scene is gone.
	# A still-unresolved offer refuses the new show instead of being replaced.
	if RewardedAds.blocks_new_show():
		return false
	_clear_reward_reconcile()
	_reward_grant_key = ""
	_reward_session = session_id
	_reconcile_session = session_id
	_reconcile_bonus = maxi(_run_coins, 0)
	_reconcile_player = GameSession.player_id.strip_edges()
	_reward_grant_key = GameSession.mint_reward_grant_key()
	_reconcile_key = _reward_grant_key
	_reconcile_until_msec = 0
	return RewardedAds.open_pending(session_id, _reconcile_bonus, _reconcile_player, _reward_grant_key, _reward_reconcile_msec, _reward_show_timeout, _reward_hard_cap)


func _clear_reward_reconcile() -> void:
	_reconcile_token += 1
	_reconcile_timer_token += 1
	_reconcile_session = 0
	_reconcile_bonus = 0
	_reconcile_key = ""
	_reconcile_player = ""
	_reconcile_until_msec = 0
	_reconcile_left_msec = 0
	_reconcile_mark_msec = 0


func _reward_identity_matches() -> bool:
	# An empty snapshot means this offer had no established account yet.
	# A different non-empty id is another player and cannot take the bonus.
	if _reconcile_player == "":
		return true
	return GameSession.player_id.strip_edges() == _reconcile_player


func _reconcile_current(session_id: int) -> bool:
	return session_id == _reconcile_session and RewardedAds.pending_matches(session_id)


func _arm_reconcile_window(force := false) -> void:
	if _reconcile_session <= 0 or _coin_reward_claimed:
		return
	# Closing the offer does not dismiss a native ad that is still on screen.
	if not force and RewardedAds.is_show_active():
		return
	RewardedAds.arm_pending(_reconcile_session, _reward_reconcile_msec, force)
	_reconcile_until_msec = Time.get_ticks_msec()


func _schedule_reconcile_timer() -> void:
	_reconcile_timer_token += 1
	var token := _reconcile_timer_token
	var session_id := _reconcile_session
	var wait := maxf(float(_reconcile_left_msec) / 1000.0, 0.05)
	var timer := get_tree().create_timer(wait, true)
	timer.timeout.connect(_on_reconcile_timer.bind(session_id, token), CONNECT_ONE_SHOT)


func _on_reconcile_timer(session_id: int, token: int) -> void:
	if token != _reconcile_timer_token or session_id != _reconcile_session or _coin_reward_claimed:
		return
	if _app_inactive:
		return
	_settle_reconcile_clock()
	if _reconcile_left_msec > 0:
		_schedule_reconcile_timer()
		return
	_expire_reward_reconcile(session_id, _reconcile_token)


func _settle_reconcile_clock() -> void:
	if _reconcile_until_msec <= 0 or _app_inactive:
		return
	var now := Time.get_ticks_msec()
	var elapsed := maxi(now - _reconcile_mark_msec, 0)
	_reconcile_mark_msec = now
	_reconcile_left_msec = maxi(_reconcile_left_msec - elapsed, 0)


func _pause_reward_reconcile() -> void:
	RewardedAds.pause_reward_clock()
	_reconcile_timer_token += 1


func _resume_reward_reconcile() -> void:
	RewardedAds.resume_reward_clock()


func _expire_reward_reconcile(session_id: int, token: int) -> void:
	if token != _reconcile_token or session_id != _reconcile_session or _coin_reward_claimed:
		return
	if _reward_session == session_id:
		_reward_session = 0
	_reconcile_session = 0
	_reconcile_bonus = 0
	_reconcile_until_msec = 0
	_reconcile_left_msec = 0
	_reconcile_mark_msec = 0


func _finish_reconciled_reward() -> void:
	if _coin_reward_claimed:
		if _reward_grant_key != "":
			GameSession.confirm_reward_save()
		return
	_offer_nudge_token += 1
	_coin_reward_claimed = true
	_reward_request_active = false
	_coin_offer_open = false
	var bonus := _reconcile_bonus
	var key := _reconcile_key
	_clear_reward_reconcile()
	_invalidate_reward_session()
	if GameSession.practice_daily or GameSession.diagnostic_daily_active() or GameSession.profile_save_blocked():
		bonus = 0
	if bonus > 0 and key != "":
		_reward_grant_key = key
		if GameSession.accept_reward_grant(key):
			GameSession.add_coins(bonus)
		var saved: bool = GameSession.confirm_reward_save()
		_run_coins = 0
		if hud:
			hud.set_coins(GameSession.coins)
		if saved:
			print("[ReefRun ads] bonus saved %d. wallet %d" % [bonus, GameSession.coins])
		else:
			print("[ReefRun ads] bonus pending save %d. wallet %d" % [bonus, GameSession.coins])
	else:
		_run_coins = 0
	if _wipe_again == null:
		_show_over(_over_rank, _over_remaining)


func _on_rewarded_ad_earned(session_id: int) -> void:
	if session_id != _reward_session and session_id != _reconcile_session:
		if hud:
			hud.set_coins(GameSession.coins)
		return
	if _coin_reward_claimed:
		if _reward_grant_key != "":
			GameSession.confirm_reward_save()
		return
	if not RewardedAds.last_reward_applied(session_id):
		return
	_cancel_reward_watchdog()
	if _reward_session_matches(session_id) and _coin_offer_open:
		_finish_coin_ad()
		return
	_finish_reconciled_reward()


func _on_rewarded_ad_closed(session_id: int) -> void:
	if not _reward_session_matches(session_id) and session_id != _reconcile_session:
		return
	if _coin_reward_claimed or not _coin_offer_open:
		return
	_cancel_reward_watchdog()
	_arm_reconcile_window()
	_restore_coin_ad("")


func _on_rewarded_ad_failed(_reason: String, session_id: int) -> void:
	if session_id != 0 and not _reward_session_matches(session_id):
		return
	if _coin_reward_claimed:
		return
	_clear_reward_reconcile()
	_invalidate_reward_session()
	_restore_coin_ad("No ad available")


func _on_rewarded_ad_unavailable(session_id: int = 0) -> void:
	if session_id != 0 and not _reward_session_matches(session_id) and session_id != _reconcile_session:
		return
	if _coin_reward_claimed:
		return
	_clear_reward_reconcile()
	_invalidate_reward_session()
	_restore_coin_ad("No ad available")


func _show_over(rank: int, remaining: int) -> void:
	finished = true
	_over_rank = rank
	_over_remaining = remaining
	_clear_overlay()
	overlay = CanvasLayer.new()
	overlay.layer = 40
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Palette.SHADOW
	dim.size = RR.screen_size()
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)
	_set_mission_presentation("aside")
	var tex := Sprites.tex("death_overlay")
	var src_w := 1024.0
	var src_h := 1536.0
	if tex:
		src_w = float(tex.get_width())
		src_h = float(tex.get_height())
	var menu_tex := Sprites.tex("btn_main_menu")
	var menu_src := Vector2(1821, 864)
	if menu_tex:
		menu_src = Vector2(menu_tex.get_width(), menu_tex.get_height())
	var share_tex := Sprites.tex("btn_share_small")
	var share_src := Vector2(335, 377)
	if share_tex:
		share_src = Vector2(share_tex.get_width(), share_tex.get_height())
	var gap := 6.0
	var card_scale := RR.VIEW_W / src_w
	var menu_w := RR.VIEW_W * 0.92
	var menu_h := menu_w * (menu_src.y / menu_src.x)
	var card_h := src_h * card_scale
	if card_h + gap + menu_h > RR.VIEW_H - 8.0:
		card_scale *= (RR.VIEW_H - 8.0 - gap - menu_h) / card_h
		card_h = src_h * card_scale
	var card_size := Vector2(src_w, src_h) * card_scale
	var stack_h := card_h + gap + menu_h
	var stack_y := (RR.VIEW_H - stack_h) * 0.5
	var card_pos := Vector2((RR.VIEW_W - card_size.x) * 0.5, stack_y)
	var card := TextureRect.new()
	card.texture = tex
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.position = card_pos
	card.size = card_size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(card)
	overlay.add_child(_over_digits(card_pos, card_scale, Rect2(541, 652, 318, 118), [
		["num_gold", rank],
		["glyph", "/"],
		["num_white", RR.GHOST_COUNT + 1],
	]))
	var score_box := _over_digits(card_pos, card_scale, Rect2(541, 824, 317, 117), [
		["num_gold", score],
	], "NEW" if _wipe_new_best else "")
	score_box.name = "ScoreDigits"
	overlay.add_child(score_box)
	overlay.add_child(_over_digits(card_pos, card_scale, Rect2(559, 991, 296, 119), [
		["num_white", remaining],
	]))
	_wipe_again = Button.new()
	_wipe_again.flat = true
	_wipe_again.position = card_pos + Vector2(310, 1175) * card_scale
	_wipe_again.size = Vector2(430, 150) * card_scale
	_wipe_again.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_wipe_again.pressed.connect(_retry)
	ButtonFeedbackScript.use_plate(_wipe_again, tex, Rect2(310, 1175, 430, 150), Rect2(316, 1181, 418, 138), 0.46, "green")
	overlay.add_child(_wipe_again)
	_wipe_menu = TextureButton.new()
	_wipe_menu.texture_normal = menu_tex
	_wipe_menu.ignore_texture_size = true
	_wipe_menu.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_wipe_menu.position = Vector2((RR.VIEW_W - menu_w) * 0.5, stack_y + card_h + gap)
	_wipe_menu.size = Vector2(menu_w, menu_h)
	_wipe_menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_wipe_menu.pressed.connect(_menu)
	overlay.add_child(_wipe_menu)
	if not GameSession.practice_daily and not GameSession.diagnostic_daily_active():
		var share_h := 124.0
		var share_w := share_h * (share_src.x / share_src.y)
		_wipe_share = TextureButton.new()
		_wipe_share.texture_normal = share_tex
		_wipe_share.ignore_texture_size = true
		_wipe_share.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		_wipe_share.position = Vector2((RR.VIEW_W - share_w) * 0.5, card_pos.y + DEATH_SAND_BOTTOM * card_scale + 2.0)
		_wipe_share.size = Vector2(share_w, share_h)
		_wipe_share.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_wipe_share.pressed.connect(_open_share_overlay)
		overlay.add_child(_wipe_share)
	_add_speed_log_button(overlay)
	if _celebrations:
		var gap_top := card_pos.y + 941.0 * card_scale + 1.0
		var gap_height := card_pos.y + 991.0 * card_scale - 1.0 - gap_top
		_celebrations.mount_result(overlay, card_pos.x, gap_top, card_size.x, gap_height, _wipe_new_best)


func _add_speed_log_button(host: Node) -> void:
	if host == null or _swim_probe == null or host.get_node_or_null("SpeedLogButton") != null:
		return
	var button := Button.new()
	button.name = "SpeedLogButton"
	button.text = "Speed log"
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void: SwimLogScript.present(self))
	host.add_child(button)
	_place_speed_log_button(host)


func _place_speed_log_button(host: Node) -> void:
	if host == null:
		return
	var button := host.get_node_or_null("SpeedLogButton") as Control
	if button == null:
		return
	var screen := RR.screen_size()
	var insets := RR.display_insets(screen)
	button.position = Vector2(screen.x - insets.z - 156.0, insets.y + 8.0)
	button.size = Vector2(144.0, 36.0)


func _over_digits(card_pos: Vector2, card_scale: float, src: Rect2, parts: Array, mark := "") -> Control:
	var box := Control.new()
	box.position = card_pos + src.position * card_scale
	box.size = src.size * card_scale
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var groups: Array = []
	var max_h := 1.0
	for part in parts:
		var prefix: String = part[0]
		var glyphs: Array = []
		for ch in str(part[1]):
			var glyph_tex: Texture2D
			if prefix == "glyph":
				glyph_tex = Sprites.glyph(ch)
			else:
				glyph_tex = Sprites.tex("%s_%s" % [prefix, ch])
			glyphs.append(glyph_tex)
			if glyph_tex:
				max_h = maxf(max_h, float(glyph_tex.get_height()))
		groups.append(glyphs)
	var pad := box.size.y * 0.14
	var target_h := maxf(8.0, box.size.y - pad * 2.0)
	var scale := target_h / max_h * 0.88
	var kern := 1.08
	var group_gap := target_h * 0.05
	var x_pad := box.size.x * 0.08
	var total_w := 0.0
	var group_widths: PackedFloat32Array = PackedFloat32Array()
	for glyphs in groups:
		var gw := _digit_width(glyphs, scale, kern)
		group_widths.append(gw)
		if group_widths.size() > 1:
			total_w += group_gap
		total_w += gw
	var usable := box.size.x - x_pad * 2.0
	if total_w > usable:
		scale *= usable / maxf(total_w, 1.0)
		total_w = 0.0
		group_gap = target_h * 0.05 * (scale / (target_h / max_h))
		for g in groups.size():
			group_widths[g] = _digit_width(groups[g], scale, kern)
			if g > 0:
				total_w += group_gap
			total_w += group_widths[g]
	var mark_glyphs: Array = []
	var mark_scale := 1.0
	var mark_gap := 0.0
	var mark_w := 0.0
	var mark_h := 0.0
	if mark != "":
		var mark_max_h := 1.0
		for ch in mark.to_upper():
			var glyph_tex := Sprites.glyph(ch)
			mark_glyphs.append(glyph_tex)
			if glyph_tex:
				mark_max_h = maxf(mark_max_h, float(glyph_tex.get_height()))
		mark_scale = scale * max_h * 0.46 / mark_max_h
		mark_gap = max_h * scale * 0.16
		mark_w = _digit_width(mark_glyphs, mark_scale, 1.0)
		var combined := total_w + mark_gap + mark_w
		if combined > usable and combined > 0.0:
			var factor := usable / combined
			scale *= factor
			group_gap = target_h * 0.05 * (scale / (target_h / max_h))
			total_w = 0.0
			for g in groups.size():
				group_widths[g] = _digit_width(groups[g], scale, kern)
				if g > 0:
					total_w += group_gap
				total_w += group_widths[g]
			mark_scale = scale * max_h * 0.46 / mark_max_h
			mark_gap = max_h * scale * 0.16
			mark_w = _digit_width(mark_glyphs, mark_scale, 1.0)
		mark_h = mark_max_h * mark_scale
	var shown_w := total_w + (mark_gap + mark_w if mark != "" else 0.0)
	var x := (box.size.x - shown_w) * 0.5
	for g in groups.size():
		if g > 0:
			x += group_gap
		_place_digit_group(box, groups[g], x, scale, kern)
		x += group_widths[g]
	if mark != "":
		x += mark_gap
		var tag := Control.new()
		tag.name = "ScoreNew"
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.modulate = Palette.GOLD
		tag.position = Vector2(x, (box.size.y - mark_h) * 0.5)
		tag.size = Vector2(mark_w, mark_h)
		_place_digit_group(tag, mark_glyphs, 0.0, mark_scale, 1.0)
		box.add_child(tag)
	return box


func _digit_width(glyphs: Array, scale: float, kern: float) -> float:
	var gw := 0.0
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		if tex == null:
			continue
		var dw := float(tex.get_width()) * scale
		gw += dw if gw == 0.0 else dw * kern
	return gw


func _place_digit_group(box: Control, glyphs: Array, x: float, scale: float, kern: float) -> void:
	for i in glyphs.size():
		var tex: Texture2D = glyphs[i]
		if tex == null:
			continue
		var dw := float(tex.get_width()) * scale
		var dh := float(tex.get_height()) * scale
		if i > 0:
			x -= dw * (1.0 - kern)
		var digit := TextureRect.new()
		digit.texture = tex
		digit.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		digit.stretch_mode = TextureRect.STRETCH_SCALE
		digit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		digit.size = Vector2(dw, dh)
		digit.position = Vector2(x, (box.size.y - dh) * 0.5)
		box.add_child(digit)
		x += dw


func _share_open() -> bool:
	return _share_layer != null and is_instance_valid(_share_layer) and _share_layer.visible


func _set_wipe_controls_enabled(enabled: bool) -> void:
	for btn in [_wipe_again, _wipe_share, _wipe_menu]:
		if btn == null or not is_instance_valid(btn):
			continue
		btn.disabled = not enabled
		btn.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE


func _share_value_parts() -> Array:
	return [
		[["num_gold", _over_rank]],
		[["num_gold", score]],
	]


func _open_share_overlay() -> void:
	if not finished:
		return
	if _share_open():
		return
	_set_wipe_controls_enabled(false)
	_share_busy = false
	if _share_layer and is_instance_valid(_share_layer):
		_share_layer.queue_free()
	_share_layer = CanvasLayer.new()
	_share_layer.layer = 50
	_share_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_share_layer)
	var dim := ColorRect.new()
	dim.color = Palette.SHADOW
	dim.size = RR.screen_size()
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_share_layer.add_child(dim)
	var tex := Sprites.tex("share_overlay")
	var src := Vector2(1153, 985)
	if tex:
		src = Vector2(tex.get_width(), tex.get_height())
	var card_scale := minf(RR.VIEW_W / src.x, RR.VIEW_H / src.y) * 0.96
	var card_size := src * card_scale
	var card_pos := (Vector2(RR.VIEW_W, RR.VIEW_H) - card_size) * 0.5
	var card := TextureRect.new()
	card.texture = tex
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.position = card_pos
	card.size = card_size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_share_layer.add_child(card)
	var parts: Array = _share_value_parts()
	_share_layer.add_child(_over_digits(card_pos, card_scale, SHARE_PLACE_RECT, parts[0]))
	_share_layer.add_child(_over_digits(card_pos, card_scale, SHARE_CHECK_RECT, parts[1]))
	var close_btn := Button.new()
	close_btn.flat = true
	close_btn.position = card_pos + SHARE_CLOSE_RECT.position * card_scale
	close_btn.size = SHARE_CLOSE_RECT.size * card_scale
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.pressed.connect(_close_share_overlay.bind(true))
	ButtonFeedbackScript.use_plate(close_btn, tex, SHARE_CLOSE_RECT, Rect2(198, 806, 384, 149), 0.45, "red")
	_share_layer.add_child(close_btn)
	_share_share_btn = Button.new()
	_share_share_btn.flat = true
	_share_share_btn.position = card_pos + SHARE_SHARE_RECT.position * card_scale
	_share_share_btn.size = SHARE_SHARE_RECT.size * card_scale
	_share_share_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_share_share_btn.pressed.connect(_share_card_pressed)
	if _share_service and _share_service.is_busy():
		_share_busy = true
		_share_share_btn.disabled = true
	ButtonFeedbackScript.use_plate(_share_share_btn, tex, SHARE_SHARE_RECT, Rect2(583, 806, 484, 154), 0.45)
	_share_layer.add_child(_share_share_btn)
	_share_progress = SpriteTextScript.new()
	_share_progress.z_index = 2
	_share_progress.position = card_pos + SHARE_REWARD_RECT.position * card_scale
	_share_progress.configure(
		ReferralRulesScript.progress_label(GameSession.share_reward_qualified),
		SHARE_REWARD_RECT.size.y * card_scale,
		SHARE_REWARD_RECT.size * card_scale,
		HORIZONTAL_ALIGNMENT_CENTER,
		false,
		true
	)
	_share_layer.add_child(_share_progress)
	_add_share_tools(card_pos.y + card_size.y)
	_bind_share_rewards()
	if _share_service and _share_service.has_signal("utility_finished") and not _share_service.utility_finished.is_connected(_on_share_utility):
		_share_service.utility_finished.connect(_on_share_utility)
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_method("refresh_share_rewards") and not DiveTestMode.engaged():
		backend.refresh_share_rewards()


func _close_share_overlay(restore_wipe := true) -> void:
	_share_busy = false
	_share_share_btn = null
	_share_progress = null
	_share_note = null
	_unbind_share_rewards()
	if _share_service and _share_service.has_signal("utility_finished") and _share_service.utility_finished.is_connected(_on_share_utility):
		_share_service.utility_finished.disconnect(_on_share_utility)
	if _share_layer and is_instance_valid(_share_layer):
		_share_layer.queue_free()
	_share_layer = null
	if restore_wipe:
		_set_wipe_controls_enabled(true)


func _texture_image(tex: Texture2D) -> Image:
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		var path := tex.resource_path
		if path.is_empty():
			return null
		img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


func _capture_share_card_png() -> PackedByteArray:
	var tex := Sprites.tex("share_overlay")
	var src := _texture_image(tex)
	if src == null:
		return PackedByteArray()
	var crop_h := mini(SHARE_CARD_CROP_H, src.get_height())
	var card := src.get_region(Rect2i(0, 0, src.get_width(), crop_h))
	if card.get_format() != Image.FORMAT_RGBA8:
		card.convert(Image.FORMAT_RGBA8)
	var parts: Array = _share_value_parts()
	_blit_share_digits(card, SHARE_PLACE_RECT, parts[0])
	_blit_share_digits(card, SHARE_CHECK_RECT, parts[1])
	return card.save_png_to_buffer()


func _blit_share_digits(dest: Image, src: Rect2, parts: Array) -> void:
	var box := src.size
	var groups: Array = []
	var max_h := 1.0
	for part in parts:
		var prefix: String = part[0]
		var glyphs: Array = []
		for ch in str(part[1]):
			var glyph_tex: Texture2D
			if prefix == "glyph":
				glyph_tex = Sprites.glyph(ch)
			else:
				glyph_tex = Sprites.tex("%s_%s" % [prefix, ch])
			glyphs.append(glyph_tex)
			if glyph_tex:
				max_h = maxf(max_h, float(glyph_tex.get_height()))
		groups.append(glyphs)
	var pad := box.y * 0.14
	var target_h := maxf(8.0, box.y - pad * 2.0)
	var scale := target_h / max_h * 0.88
	var kern := 1.08
	var group_gap := target_h * 0.05
	var x_pad := box.x * 0.08
	var total_w := 0.0
	var group_widths: PackedFloat32Array = PackedFloat32Array()
	for glyphs in groups:
		var gw := _digit_width(glyphs, scale, kern)
		group_widths.append(gw)
		if group_widths.size() > 1:
			total_w += group_gap
		total_w += gw
	if total_w > box.x - x_pad * 2.0:
		scale *= (box.x - x_pad * 2.0) / maxf(total_w, 1.0)
		total_w = 0.0
		group_gap = target_h * 0.05 * (scale / (target_h / max_h))
		for g in groups.size():
			group_widths[g] = _digit_width(groups[g], scale, kern)
			if g > 0:
				total_w += group_gap
			total_w += group_widths[g]
	var x := src.position.x + (box.x - total_w) * 0.5
	for g in groups.size():
		if g > 0:
			x += group_gap
		var gx := x
		for i in groups[g].size():
			var glyph_tex: Texture2D = groups[g][i]
			if glyph_tex == null:
				continue
			var dw := float(glyph_tex.get_width()) * scale
			var dh := float(glyph_tex.get_height()) * scale
			if i > 0:
				gx -= dw * (1.0 - kern)
			var gimg := _texture_image(glyph_tex)
			if gimg:
				gimg.resize(maxi(1, int(round(dw))), maxi(1, int(round(dh))), Image.INTERPOLATE_LANCZOS)
				var px := int(round(gx))
				var py := int(round(src.position.y + (box.y - dh) * 0.5))
				dest.blend_rect(gimg, Rect2i(Vector2i.ZERO, gimg.get_size()), Vector2i(px, py))
			gx += dw
		x += group_widths[g]


func _share_card_pressed() -> void:
	if not _share_open():
		return
	if _share_busy or (_share_service and _share_service.is_busy()):
		return
	_share_busy = true
	if _share_share_btn:
		_share_share_btn.disabled = true
	var png := _capture_share_card_png()
	if png.is_empty():
		_on_share_finished("failed")
		return
	if _share_service == null:
		_on_share_finished("failed")
		return
	var message := StoreLinksScript.result_message(score, GameSession.match_mode == GameSession.MODE_DAILY)
	var status := str(_share_service.share_image(png, message))
	if status == "busy" or status.is_empty():
		_on_share_finished(status)


func _bind_share_rewards() -> void:
	var backend := get_node_or_null("/root/Backend")
	if backend == null or not backend.has_signal("share_rewards_changed"):
		return
	if not backend.share_rewards_changed.is_connected(_on_share_rewards_changed):
		backend.share_rewards_changed.connect(_on_share_rewards_changed)


func _unbind_share_rewards() -> void:
	var backend := get_node_or_null("/root/Backend")
	if backend and backend.has_signal("share_rewards_changed") and backend.share_rewards_changed.is_connected(_on_share_rewards_changed):
		backend.share_rewards_changed.disconnect(_on_share_rewards_changed)


func _on_share_rewards_changed() -> void:
	if _share_progress and is_instance_valid(_share_progress):
		_share_progress.set_value(ReferralRulesScript.progress_label(GameSession.share_reward_qualified))


func _add_share_tools(card_bottom: float) -> void:
	_share_note = SpriteTextScript.new()
	_share_note.position = Vector2(16, card_bottom + 6)
	_share_note.configure("", 14, Vector2(RR.VIEW_W - 32, 22), HORIZONTAL_ALIGNMENT_CENTER, false, true)
	_share_layer.add_child(_share_note)
	var labels: PackedStringArray = PackedStringArray(["COPY IMAGE", "SAVE"])
	if StoreLinksScript.download_url() != "":
		labels.insert(1, "COPY LINK")
	var width := 156.0
	var gap := 8.0
	var row := labels.size() * width + maxf(0, labels.size() - 1) * gap
	var x := (RR.VIEW_W - row) * 0.5
	var y := card_bottom + 32
	for label in labels:
		var handler := _copy_share_image
		if label == "COPY LINK":
			handler = _copy_download_link
		elif label == "SAVE":
			handler = _save_share_image
		var button := _share_tool_button(label, Vector2(x, y), handler)
		_share_layer.add_child(button)
		x += width + gap


func _share_tool_button(label: String, at: Vector2, handler: Callable) -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.position = at
	button.size = Vector2(156, 32)
	button.pressed.connect(handler)
	var text := SpriteTextScript.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.configure(label, 13, Vector2(156, 24), HORIZONTAL_ALIGNMENT_CENTER, false, true)
	button.add_child(text)
	return button


func _share_tools_allowed() -> bool:
	return _share_open() and not _share_busy and (_share_service == null or not _share_service.is_busy())


func _set_share_note(line: String) -> void:
	if _share_note and is_instance_valid(_share_note):
		_share_note.set_value(line)


func _copy_share_image() -> void:
	if not _share_tools_allowed() or _share_service == null:
		return
	var png := _capture_share_card_png()
	var status := str(_share_service.copy_image(png))
	var unavailable := "IMAGE COPY IS NOT AVAILABLE HERE"
	if OS.has_feature("ios") or OS.has_feature("android"):
		unavailable = "USE THE SHARE SHEET TO COPY THE IMAGE"
	_note_for_tool(status, "IMAGE COPIED", "COULD NOT COPY THE IMAGE", unavailable)


func _copy_download_link() -> void:
	if not _share_tools_allowed() or _share_service == null:
		return
	var url := StoreLinksScript.download_url()
	if url == "":
		_set_share_note("NO DOWNLOAD LINK")
		return
	var status := str(_share_service.copy_text(url))
	_note_for_tool(status, "LINK COPIED", "COULD NOT COPY THE LINK", "COULD NOT COPY THE LINK")


func _save_share_image() -> void:
	if not _share_tools_allowed() or _share_service == null:
		return
	var png := _capture_share_card_png()
	var status := str(_share_service.save_image(png))
	if status == "unavailable" and OS.has_feature("ios"):
		_set_share_note("CHOOSE SAVE IMAGE IN THE SHARE SHEET")
		_share_card_pressed()
		return
	_note_for_tool(status, "IMAGE SAVED", "COULD NOT SAVE THE IMAGE", "CHOOSE SAVE IMAGE IN THE SHARE SHEET")


func _note_for_tool(status: String, ok_line: String, fail_line: String, unavailable_line: String) -> void:
	if status == "busy":
		return
	if status == "copied" or status == "saved":
		_set_share_note(ok_line)
	elif status == "unavailable":
		_set_share_note(unavailable_line)
	elif status == "started":
		_set_share_note("")
	else:
		_set_share_note(fail_line)


func _on_share_utility(status: String) -> void:
	if status == "copied":
		_set_share_note("IMAGE COPIED")
	elif status == "saved":
		_set_share_note("IMAGE SAVED")
	elif status == "failed":
		_set_share_note("COULD NOT FINISH")


func _on_share_finished(_status: String) -> void:
	_share_busy = false
	if _share_share_btn and is_instance_valid(_share_share_btn):
		_share_share_btn.disabled = false


func _retry() -> void:
	if _event_panel:
		_event_panel.collapse()
	get_tree().paused = false
	if DiveTestMode.engaged() or EventLab.engaged():
		get_tree().reload_current_scene.call_deferred()
		return
	if GameSession.editor_daily_test_enabled():
		if GameSession.editor_daily_test_lives <= 0:
			_menu()
			return
		var left := GameSession.consume_editor_daily_test_life()
		print("[DAILY DEBUG] Local test retry. Lives left: %d" % left)
		get_tree().reload_current_scene.call_deferred()
		return
	if GameSession.diagnostic_daily_active():
		get_tree().reload_current_scene.call_deferred()
		return
	if GameSession.practice_daily:
		get_tree().reload_current_scene.call_deferred()
		return
	if GameSession.match_mode == GameSession.MODE_DAILY:
		# The attempt was consumed at start. Another swim would be a second attempt.
		_menu()
		return
	GameSession.start_match(GameSession.MODE_UNLIMITED)
	get_tree().reload_current_scene.call_deferred()


func _dive_test_input(event: InputEvent) -> bool:
	if not DiveTestMode.allowed():
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		var code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		if key.ctrl_pressed and key.shift_pressed and code == KEY_8 and DiveTestMode.engaged() and _dive_panel:
			_dive_panel.visible = not _dive_panel.visible
			_mark_input_handled()
			return true
	if _dive_panel == null or not _dive_panel.visible:
		return false
	var point := Vector2.ZERO
	var pointed := false
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		point = event.position
		pointed = true
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		point = event.position
		pointed = true
	if pointed and _dive_panel.covers(point):
		# Leave the event unhandled so the panel button receives it.
		return true
	return false


func _mount_dive_test_panel() -> void:
	if not DiveTestMode.engaged() or _dive_panel != null:
		return
	_dive_panel = DiveTestPanel.new()
	add_child(_dive_panel)
	_dive_panel.bind(self)


func _apply_dive_test_course() -> void:
	if not DiveTestMode.engaged():
		return
	var pipe := DiveTestMode.pipe_for_level(DiveTestMode.level)
	var guard := 0
	while layout.size() <= pipe + 3 and guard < 8:
		guard += 1
		var before := layout.size()
		_ensure_course_ahead()
		if layout.size() == before:
			break
	spawn_index = mini(pipe, layout.size())
	if spawn_index < layout.size():
		scroll = maxf(0.0, float(layout[spawn_index]["x"]) - RR.VIEW_W - 160.0)
	score = pipe
	_swim_pipes = pipe
	if player:
		player.pipes_cleared = score
	if _events:
		_events.editor_arm_dive(DiveTestMode.level)


func dive_test_pause() -> void:
	if not DiveTestMode.engaged():
		return
	_set_paused(not paused)
	if _dive_panel:
		_dive_panel._refresh()


func dive_test_restart() -> void:
	if not DiveTestMode.engaged():
		return
	get_tree().paused = false
	paused = false
	get_tree().reload_current_scene.call_deferred()


func dive_test_leave() -> void:
	_menu()


func dive_test_redraw() -> void:
	if _dive_field and _dive_field.has_method("refresh_debug"):
		if _motion:
			_dive_field.set_debug_fish(_motion.x, DeepDiveConfig.FISH_Y)
		_dive_field.refresh_debug()


func dive_test_show(item: Dictionary) -> void:
	if not DiveTestMode.engaged() or _dive_field == null:
		return
	var spec: Dictionary = item.get("spec", {})
	if spec.is_empty():
		return
	_dive_field.editor_present(spec)
	if DeepDiveConfig.show_bodies:
		_dive_field.queue_redraw()


func _menu() -> void:
	get_tree().paused = false
	if DiveTestMode.engaged():
		DiveTestMode.disarm()
	if EventLab.engaged():
		EventLab.disarm()
	if GameSession.editor_daily_test_enabled():
		GameSession.editor_daily_test_show_modes = true
	if GameSession.practice_daily:
		GameSession.end_practice_daily()
	if GameSession.diagnostic_daily_active():
		GameSession.end_diagnostic_daily()
	get_tree().change_scene_to_file.call_deferred("res://scenes/menu/main_menu.tscn")


func _set_paused(value: bool) -> void:
	if finished:
		return
	var resuming := paused and not value
	paused = value
	# A press that paused the game or resumed it is not a hold. The next press is.
	_pointer_down = false
	if value:
		_silence_specials()
	if _events_on():
		_events.set_paused(value)
	get_tree().paused = value
	if value:
		if GameSession.has_method("flush_pending_save"):
			GameSession.flush_pending_save()
	elif _drop_resume_backlog or Engine.max_physics_steps_per_frame < _physics_step_cap:
		_drop_resume_backlog = false
		_arm_step_hold()
	if value and started and _mission_allowed():
		_set_mission_presentation("board")
	elif not value and started and _mission_allowed():
		if _events_on() and _events.blocks_swim():
			_set_mission_presentation("hidden")
		else:
			_set_mission_presentation("widget")
	if pause_layer:
		pause_layer.visible = value
		_layout_pause_controls(value and _mission_allowed())
	if _event_panel and (resuming or _event_panel.is_collapsed()):
		_event_panel.collapse()


func _build_pause() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.layer = 30
	pause_layer.visible = false
	pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(pause_layer)
	_pause_dim = ColorRect.new()
	_pause_dim.color = Palette.SHADOW
	_pause_dim.size = RR.screen_size()
	_pause_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_layer.add_child(_pause_dim)
	_pause_title = SpriteTextScript.new()
	_pause_title.position = Vector2(0, RR.VIEW_H * 0.30)
	_pause_title.configure("PAUSED", 34, Vector2(RR.VIEW_W, 42), HORIZONTAL_ALIGNMENT_CENTER)
	pause_layer.add_child(_pause_title)
	_pause_resume = UIKit.make_icon_button(Sprites.tex("btn_play"), func(): _set_paused(false), 0.48)
	_pause_resume.size = _pause_resume.custom_minimum_size
	_pause_resume.position = Vector2(RR.VIEW_W * 0.5 - 33, RR.VIEW_H * 0.42)
	pause_layer.add_child(_pause_resume)
	_pause_leave = UIKit.make_icon_button(Sprites.tex("btn_close"), _menu, 0.35)
	_pause_leave.size = _pause_leave.custom_minimum_size
	_pause_leave.position = Vector2(RR.VIEW_W * 0.5 - 24, RR.VIEW_H * 0.56)
	pause_layer.add_child(_pause_leave)
	_privacy_button = _make_privacy_button()
	pause_layer.add_child(_privacy_button)
	if EventLab.offered_on_pause():
		var lab := Button.new()
		lab.name = "EventLabButton"
		lab.text = "EVENT LAB"
		lab.focus_mode = Control.FOCUS_NONE
		lab.position = Vector2(24.0, RR.VIEW_H - 116.0)
		lab.size = Vector2(220.0, 44.0)
		lab.pressed.connect(func() -> void: _toggle_event_lab())
		pause_layer.add_child(lab)
	if preload("res://scenes/menu/ad_diagnostics_panel.gd").offered():
		var diagnostics := Button.new()
		diagnostics.name = "AdDiagnosticsButton"
		diagnostics.text = "AD DIAGNOSTICS"
		diagnostics.focus_mode = Control.FOCUS_NONE
		diagnostics.position = Vector2(24.0, RR.VIEW_H - 64.0)
		diagnostics.size = Vector2(220.0, 44.0)
		diagnostics.pressed.connect(func() -> void:
			preload("res://scenes/menu/ad_diagnostics_panel.gd").open_on(pause_layer)
		)
		pause_layer.add_child(diagnostics)
	var ads := get_node_or_null("/root/RewardedAds")
	if ads and ads.has_signal("privacy_options_changed") and not ads.privacy_options_changed.is_connected(_sync_privacy_button):
		ads.privacy_options_changed.connect(_sync_privacy_button)
	_sync_privacy_button()
	_add_speed_log_button(pause_layer)


func _layout_pause_controls(board_open: bool) -> void:
	if pause_layer == null or _pause_resume == null or _pause_leave == null:
		return
	var screen := RR.screen_size()
	pause_layer.layer = 36 if board_open else 30
	if _pause_dim:
		_pause_dim.size = screen
		_pause_dim.visible = not board_open
	if _pause_title:
		_pause_title.visible = not board_open
		_pause_title.position = Vector2(0, screen.y * 0.30)
	_place_speed_log_button(pause_layer)
	var diagnostics := pause_layer.get_node_or_null("AdDiagnosticsButton") as Button
	if diagnostics != null:
		var insets := RR.display_insets(screen)
		diagnostics.position = Vector2(insets.x + 16.0, screen.y - insets.w - 56.0)
	if not board_open:
		_pause_resume.position = Vector2(screen.x * 0.5 - 33, RR.VIEW_H * 0.42)
		_pause_leave.position = Vector2(screen.x * 0.5 - 24, RR.VIEW_H * 0.56)
		_place_privacy_button(false)
		return
	var resume_size := _pause_resume.size
	if resume_size.y < 8.0:
		resume_size = _pause_resume.custom_minimum_size
	var leave_size := _pause_leave.size
	if leave_size.y < 8.0:
		leave_size = _pause_leave.custom_minimum_size
	var gap := 18.0
	var row_h := maxf(resume_size.y, leave_size.y)
	var y := screen.y - 22.0 - row_h
	var x := (screen.x - resume_size.x - gap - leave_size.x) * 0.5
	_pause_resume.position = Vector2(x, y + (row_h - resume_size.y) * 0.5)
	_pause_leave.position = Vector2(x + resume_size.x + gap, y + (row_h - leave_size.y) * 0.5)
	_place_privacy_button(true)


func _make_privacy_button() -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.visible = false
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.custom_minimum_size = Vector2(240, 36)
	button.size = Vector2(240, 36)
	button.pressed.connect(func() -> void:
		var ads := get_node_or_null("/root/RewardedAds")
		if ads:
			ads.show_privacy_options()
	)
	var label := SpriteTextScript.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.configure("PRIVACY CHOICES", 16, Vector2(240, 28), HORIZONTAL_ALIGNMENT_CENTER)
	button.add_child(label)
	return button


func _sync_privacy_button(_required: bool = false) -> void:
	_place_privacy_button(pause_layer != null and pause_layer.layer == 36)


func _place_privacy_button(board_open: bool) -> void:
	if _privacy_button == null:
		return
	var ads := get_node_or_null("/root/RewardedAds")
	var required := false
	if ads != null:
		required = bool(ads.privacy_options_required())
	_privacy_button.visible = required and not board_open
	_privacy_button.mouse_filter = Control.MOUSE_FILTER_STOP if _privacy_button.visible else Control.MOUSE_FILTER_IGNORE
	if _pause_leave == null:
		return
	var screen := RR.screen_size()
	var leave_h := _pause_leave.size.y
	if leave_h < 8.0:
		leave_h = _pause_leave.custom_minimum_size.y
	_privacy_button.position = Vector2((screen.x - _privacy_button.size.x) * 0.5, _pause_leave.position.y + leave_h + 16.0)


func _prewarm_pipes() -> void:
	DiveObstacle.finish_mask_warm()
	for i in RR.PIPE_POOL_SIZE:
		_pipe_pool.append(_make_pooled_pipe())


func _prewarm_gameplay_draw() -> void:
	_warmup = Node2D.new()
	_warmup.z_index = 40
	add_child(_warmup)
	var ids: PackedStringArray = RR.PIPE_IDS.duplicate()
	ids.append("coin")
	ids.append("num_gold_0")
	ids.append("num_gold_1")
	ids.append("num_gold_2")
	ids.append("death_overlay")
	ids.append("btn_main_menu")
	ids.append("btn_share_small")
	ids.append("coin_ad_overlay")
	ids.append("splash_b")
	ids.append("alpha_slash")
	for digit in 10:
		ids.append("num_white_%d" % digit)
	for i in ids.size():
		var spr := Sprite2D.new()
		spr.texture = Sprites.tex(ids[i])
		spr.centered = true
		spr.scale = Vector2.ONE * 0.04
		spr.position = Vector2(8.0 + float(i) * 6.0, 8.0)
		spr.modulate.a = 0.05
		_warmup.add_child(spr)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.prewarm()


func _make_pooled_pipe() -> PipePair:
	var pair := PipePair.new()
	pair.process_mode = Node.PROCESS_MODE_PAUSABLE
	pair.rebuild(RR.PIPE_IDS[_pipe_pool.size() % RR.PIPE_IDS.size()], RR.VIEW_H * 0.45, RR.GAP)
	course.add_child(pair)
	course_draw.add_child(pair.visual)
	pair.visual.position = pair.position
	pair.activate()
	pair.deactivate()
	return pair


func _setup_harpoons() -> void:
	for lane in RR.HARPOON_LANES:
		for slot in RR.HARPOON_PER_LANE:
			var spear = HarpoonScript.new()
			add_child(spear)
			spear.setup(lane, RR.harpoon_lane_y(lane, slot))
			_harpoons.append(spear)


func _lane_center(lane: int) -> float:
	return RR.harpoon_lane_center(lane)


func _lane_of(y: float) -> int:
	return RR.harpoon_lane_of(y)


func harpoon_area_kills(fish_y: float, spear_lane: int) -> bool:
	return RR.harpoon_area_kills_at(fish_y, spear_lane, _safe_lane)


func _pipes_ahead() -> bool:
	var px := RR.PLAYER_X + scroll
	for pair in pipes:
		if pair.position.x > px - 70.0:
			return true
	return false


func _tick_harpoons(delta: float) -> void:
	# Warning and flight use this physics step. The render frame only pulses
	# the warning graphic, so a faster frame rate cannot fire an earlier shot.
	if _harpoon_event:
		_harpoon_clock += delta
		if _harpoon_clock >= EventRotation.HARPOON_ACTIVE and _shark_coins:
			_shark_coins.stop_spawning()
	if _harpoon_beat == 2:
		_warn_t = maxf(_warn_t - delta, 0.0)
	elif _harpoon_beat >= 3:
		for spear in _harpoons:
			spear.tick_flight(delta)
	if _harpoon_beat == 1:
		if not _pipes_ahead():
			_harpoon_round = 0
			_begin_harpoon_warn()
		return
	if _harpoon_beat == 2:
		if _warn_t <= 0.0:
			_begin_harpoon_fire()
		return
	if _harpoon_beat != 3:
		return
	var flying := false
	for spear in _harpoons:
		if not spear.flying:
			continue
		flying = true
		var left: float = spear.span_left()
		var right: float = spear.span_right()
		if left < RR.PLAYER_X + RR.FISH_BODY * 0.5 and right > RR.PLAYER_X - RR.FISH_BODY * 0.5:
			if player != null and player.alive and _lane_of(player.position.y) != _safe_lane:
				player.kill()
			if not _harpoon_checked:
				_strike_harpoon_ghosts()
				_harpoon_checked = true
	if not flying:
		_finish_harpoon_volley()


func _begin_harpoon_warn() -> void:
	_safe_lane = _pick_safe_lane()
	if _mission_track and not _harpoon_event and _harpoon_round == 0:
		_mission_harpoons_started += 1
	if _events_on() and not _harpoon_event:
		_harpoon_event = true
		_harpoon_clock = 0.0
		_harpoon_number += 1
		_harpoon_coin_base = maxi(_harpoon_lane_i - 1, 0)
		if _shark_coins:
			var layout := EventRotation.LAYOUT_EVENTS
			if _events != null:
				layout = _events.rotation_layout
			_shark_coins.begin_harpoon(_active_course_seed(), layout, _harpoon_number, _harpoon_lanes, _harpoon_coin_base)
	_warn_t = RR.HARPOON_WARN
	_harpoon_checked = false
	_harpoon_beat = 2
	for spear in _harpoons:
		if spear.lane == _safe_lane:
			spear.hide_idle()
		else:
			spear.arm()
	if _harpoon_round == 0 and hud:
		hud.show_feed("Harpoons incoming")
	if _events_on():
		_events.notify_harpoon_phase(GameplayEvents.State.HARPOON_WARNING)


func _pick_safe_lane() -> int:
	if _harpoon_lane_i >= _harpoon_lanes.size():
		_refill_harpoon_lanes()
	if _harpoon_lane_i < _harpoon_lanes.size():
		var lane := _harpoon_lanes[_harpoon_lane_i]
		_harpoon_lane_i += 1
		return lane
	push_error("[course] harpoon lanes exhausted seed=%d" % _active_course_seed())
	return 1


func _refill_harpoon_lanes() -> void:
	if _harpoon_lane_cursor <= 0:
		_harpoon_lane_cursor = layout.size()
	var guard := 0
	while _harpoon_lane_i >= _harpoon_lanes.size() and guard < 8:
		guard += 1
		var prev: Dictionary = layout[layout.size() - 1] if not layout.is_empty() else {}
		var built: Dictionary = CourseBuilderScript.continuation(
			_active_course_seed(),
			_harpoon_lane_cursor,
			_pipe_placement(),
			float(prev.get("gap_y", -1.0)),
			float(prev.get("gap_h", -1.0))
		)
		var lanes: PackedInt32Array = built.get("harpoon_lanes", PackedInt32Array())
		if lanes.is_empty():
			push_error("[course] harpoon refill failed seed=%d" % _active_course_seed())
			return
		for lane in lanes:
			_harpoon_lanes.append(int(lane))
		_harpoon_lane_cursor += CourseBuilderScript.CHUNK_PIPES
	if _shark_coins:
		_shark_coins.set_harpoon_lanes(_harpoon_lanes)


func _begin_harpoon_fire() -> void:
	_harpoon_beat = 3
	Sfx.play("grappling")
	_harpoon_shot_fired = 0
	for spear in _harpoons:
		spear.fire()
		if spear.flying:
			_harpoon_shot_fired += 1
	if _events_on():
		_events.notify_harpoon_phase(GameplayEvents.State.HARPOON_ACTIVE)


func _strike_harpoon_ghosts() -> void:
	for ghost in ghosts:
		if not ghost.alive:
			continue
		if ghost.control == ReefFish.CTRL_PLAYBACK:
			continue
		if _lane_of(ghost.position.y) == _safe_lane:
			continue
		if ghost.skill > 0.82 and absf(ghost.position.y - _lane_center(_safe_lane)) < 70.0:
			continue
		ghost.kill()


func _finish_harpoon_volley() -> void:
	if _mission_track and player != null and player.alive and _harpoon_shot_fired > 0:
		_mission_harpoons_dodged += _harpoon_shot_fired
	_harpoon_shot_fired = 0
	for spear in _harpoons:
		spear.hide_idle()
	_harpoon_round += 1
	if _events_on():
		if _harpoon_clock < EventRotation.HARPOON_ACTIVE:
			_begin_harpoon_warn()
			return
	elif _harpoon_round < RR.HARPOON_SHOTS:
		_begin_harpoon_warn()
		return
	_shift_upcoming_pipes(RR.VIEW_W + 120.0)
	_harpoon_round = 0
	_harpoon_beat = 0
	_harpoon_event = false
	if _shark_coins:
		_shark_coins.stop_spawning()
	if _events_on():
		_events.notify_harpoon_finished()
		return
	if _mission_track and player != null and player.alive:
		_note_mission_event_complete(DailyMissions.EVENT_HARPOON)
	_pipes_until_harpoon = RR.HARPOON_EVERY


func _playback_flap_tick(run, flaps: PackedInt32Array, index: int) -> int:
	if index < 0 or index >= flaps.size():
		return -1
	if run != null and run.has_method("flap_apply_tick"):
		return int(run.flap_apply_tick(int(flaps[index])))
	return int(flaps[index])


func _advance_playback() -> void:
	for ghost in ghosts:
		if ghost.control != ReefFish.CTRL_PLAYBACK or not ghost.alive:
			continue
		var run = ghost.ghost_run
		if run == null:
			continue
		var flaps = run.flap_ticks
		# Consume missed ticks without replaying them; fire this tick's flap once.
		while ghost.next_flap_index < flaps.size() and _playback_flap_tick(run, flaps, ghost.next_flap_index) < match_tick:
			ghost.next_flap_index += 1
		if ghost.next_flap_index < flaps.size() and _playback_flap_tick(run, flaps, ghost.next_flap_index) == match_tick:
			ghost.flap(false)
			ghost.next_flap_index += 1
		if _death_due(run.death_tick, match_tick):
			ghost.kill()
	for i in logical_death.size():
		if logical_alive[i] == 0:
			continue
		if not _death_due(logical_death[i], match_tick):
			continue
		logical_alive[i] = 0
		if _eliminate_participant("l:%d" % i) and not finished and _feed_wait <= 0.0 and i < logical_names.size():
			_feed_wait = 0.45
			hud.show_elimination(logical_names[i])


func _save_ghost_run() -> void:
	if DiveTestMode.engaged() or EventLab.engaged() or GameSession.diagnostic_daily_active():
		return
	var run = GhostRunScript.new()
	var daily := GameSession.match_mode == GameSession.MODE_DAILY
	var challenge: Dictionary = GameSession.current_challenge() if daily else {}
	var events_layout := _events_on() and _events.rotation_layout >= EventRotation.LAYOUT_EVENTS
	var wide_layout := events_layout and _events.rotation_layout >= GhostRunScript.LAYOUT_WIDE
	run.physics_version = int(challenge.get("physics_version", RR.PHYSICS_VERSION))
	if wide_layout:
		run.course_version = GhostRunScript.COURSE_VERSION_WIDE
	elif events_layout:
		run.course_version = GhostRunScript.COURSE_VERSION_EVENTS
	else:
		run.course_version = int(challenge.get("course_version", RR.COURSE_VERSION))
	run.layout_version = _events.rotation_layout if events_layout else 0
	run.version = GhostRunScript.VERSION_HOLDS if events_layout else GhostRunScript.VERSION
	run.hold_spans = _hold_spans if events_layout else PackedInt32Array()
	run.course_seed = GameSession.course_seed
	run.challenge_id = str(challenge.get("challenge_id", "")) if daily else ""
	run.display_name = _player_label()
	run.player_name = run.display_name
	run.fish_id = GameSession.selected_fish()
	run.hat_id = GameSession.hat_index
	run.flap_ticks = _recorded_flaps
	run.death_tick = match_tick
	run.score = score
	run.source = GhostRunScript.SOURCE_REAL
	run.player_id = GameSession.player_id
	run.created_at = int(Time.get_unix_time_from_system())
	run.run_id = "%s-%d-%d" % [GameSession.player_id, GameSession.course_seed, run.created_at]
	MissionDiagScript.ghost_upload("saved on this phone" if run.is_valid() else "not saved, failed validation")
	_ghost_match.save_local_run(run)


func _sample_perf() -> void:
	var frame_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var phys_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	_perf_n += 1
	_perf_sum += frame_ms
	_perf_phys_sum += phys_ms
	if frame_ms > _perf_worst:
		_perf_worst = frame_ms
	if phys_ms > _perf_phys_worst:
		_perf_phys_worst = phys_ms


func _debug_ghost_playback() -> void:
	if not started or not _dev_diag() or ghosts.is_empty():
		return
	if match_tick > 90 or (match_tick > 1 and match_tick % 15 != 0):
		return
	var ghost: ReefFish = ghosts[0]
	var run = ghost.ghost_run
	var consumed := ghost.next_flap_index
	var next_flap := -1
	var total := 0
	if run != null:
		total = run.flap_ticks.size()
		if consumed < total:
			next_flap = int(run.flap_ticks[consumed])
	print(
		"[ghost-dbg] tick=%d y=%.1f vy=%.1f consumed=%d/%d next_flap=%d gravity=1"
		% [match_tick, ghost.position.y, ghost.velocity.y, consumed, total, next_flap]
	)


func _dev_diag() -> bool:
	return OS.has_feature("editor") or OS.is_debug_build()


func _log_perf() -> void:
	if not _dev_diag():
		return
	var vis_play := 0
	for ghost in ghosts:
		if ghost.control == ReefFish.CTRL_PLAYBACK:
			vis_play += 1
	var avg := _perf_sum / float(maxi(_perf_n, 1))
	var avg_phys := _perf_phys_sum / float(maxi(_perf_n, 1))
	print(
		"[ghost-perf] seed=%d tick=%d vis=%d logical=%d nodes=%d avg_ms=%.2f worst_ms=%.2f avg_phys_ms=%.2f worst_phys_ms=%.2f fps=%.0f"
		% [
			GameSession.course_seed,
			match_tick,
			vis_play,
			logical_death.size(),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			avg,
			_perf_worst,
			avg_phys,
			_perf_phys_worst,
			Engine.get_frames_per_second(),
		]
	)


func _sample_pipe_spike(delta: float) -> void:
	if _spike_reported or _spike_phase == "idle":
		return
	var ms := delta * 1000.0
	if ms > float(_spike_worst[_spike_phase]):
		_spike_worst[_spike_phase] = ms
	if not started or finished or layout.size() < 2:
		return
	var px := RR.PLAYER_X + scroll
	var p1 := float(layout[0]["x"]) + RR.PLAYER_X - px
	var p2 := float(layout[1]["x"]) + RR.PLAYER_X - px
	if score >= 2:
		if _spike_phase != "score2":
			_spike_phase = "score2"
			return
		_spike_reported = true
		if not _dev_diag():
			return
		print(
			"[pipe-spike] start=%.1f pipe1=%.1f score1=%.1f pipe2=%.1f score2=%.1f"
			% [
				float(_spike_worst["start"]),
				float(_spike_worst["pipe1_approach"]),
				float(_spike_worst["score1"]),
				float(_spike_worst["pipe2_approach"]),
				float(_spike_worst["score2"]),
			]
		)
		return
	if score >= 1:
		_spike_phase = "pipe2_approach" if p2 < 220.0 else "score1"
		return
	if p1 < 220.0:
		_spike_phase = "pipe1_approach"


func _events_on() -> bool:
	return _events != null


func _daily_events_layout() -> int:
	if GameSession.match_mode != GameSession.MODE_DAILY or GameSession.practice_daily:
		return 0
	var challenge: Dictionary = GameSession.current_challenge()
	return DailyChallenge.published_layout_version(challenge)


func _lab_allows_reward_ad() -> bool:
	if not EventLab.engaged():
		return true
	if not EventLab.preview_ads:
		return false
	var config = load("res://scripts/ads/ad_config.gd")
	if config and config.has_method("monetization_mode"):
		return str(config.monetization_mode()) != "production"
	return false


func _coral_locked() -> bool:
	return _events_on() and _events.coral_controls()


func _coral_swim_silent() -> bool:
	if not (_events_on() and _events.coral_scrolling()):
		return false
	# After the exit ring, tap jumps use the normal swim sound again.
	if _coral_field != null and _coral_field.exit_jump_returned():
		return false
	return true


# How much of the cave glide is in charge of the player, 0 for normal tap to
# jump swimming up to 1 for hold to rise. It is the cave clock's, so it is the
# same for touch, mouse and every ghost.
func _coral_weight() -> float:
	if _coral_field == null or not _coral_locked():
		return 0.0
	return _coral_field.control_weight()


# Whether a tap must be ignored. The cave glide takes the tap only once it is
# fully in charge. While the controls are handed over, on the way in and on the
# way out, a tap still flaps, a smaller push the more the glide has taken over.
func _flap_suppressed() -> bool:
	if not _events_on():
		return false
	if _coral_field != null and _coral_field.exit_tap_open():
		return false
	return EventInput.tap_ignored(_events.suppresses_flap(), _coral_locked(), _coral_weight())


# While the glide is fully in charge a press or release is a hold or a release
# and never a flap, so it is used up here. Otherwise it flows on to be a tap.
func _coral_pointer(event: InputEvent) -> bool:
	if paused or finished:
		return false
	if _coral_field != null and _coral_field.exit_tap_open():
		return false
	if not EventInput.edge_used_by_glide(_coral_locked(), _coral_weight(), event):
		return false
	_mark_input_handled()
	return true


# Held counts from the moment the glide has any say, so a finger that is
# already down is thrust from the first step. A hold the glide does not hear yet
# is not recorded, which is the same thing a ghost is given back.
func _coral_held() -> bool:
	return _pointer_down and _coral_locked() and _coral_weight() > 0.0


func _ghost_coral_held(ghost: Node, run) -> bool:
	if run == null:
		return false
	# A recorded run replays the holds it stored. Fallback fish have no
	# recording, so they follow the same cave every player gets that day.
	if str(run.source) != GhostRunScript.SOURCE_FALLBACK or not run.hold_spans.is_empty():
		return bool(run.hold_at(match_tick))
	if ghost == null or _coral_field == null or _coral_field._course.is_empty():
		return false
	var center: Vector2 = CoralCourse.sample_at(_coral_field._course, _coral_field._distance)
	return ghost.position.y > center.x + 4.0


func _note_coral_hold() -> void:
	var noted: Dictionary = GhostRunScript.note_hold(_hold_spans, _hold_open, match_tick, _coral_held())
	_hold_spans = noted.get("spans", _hold_spans)
	_hold_open = int(noted.get("open_tick", -1))


func _tick_special_fields(delta: float) -> void:
	if not _events_on():
		return
	if _shark_field != null and (_events.state == GameplayEvents.State.SHARK_ACTIVE or _events.state == GameplayEvents.State.SHARK_CLEANUP):
		var bodies: Array = []
		if player != null:
			bodies.append(player)
		for ghost in ghosts:
			if ghost != null and ghost.alive:
				bodies.append(ghost)
		_shark_field.debug_draw = EventLab.show_hitboxes
		_shark_field.tick(delta, bodies)
		var shark_passes := _shark_field.take_new_passes()
		if _mission_track and player != null and player.alive and shark_passes > 0:
			_mission_sharks_dodged += shark_passes
		if _shark_field.finished() and player != null and player.alive:
			_events.notify_shark_finished()
			if _shark_coins:
				_shark_coins.stop_spawning()
	if _shark_coins != null and _harpoon_event:
		var gained_h := _shark_coins.tick_harpoon(delta, player, _harpoon_clock, _harpoons)
		for _coin in gained_h:
			_grant_event_coin()
	elif _shark_coins != null and (_shark_coins.live_count() > 0 or _events.state == GameplayEvents.State.SHARK_ACTIVE):
		var shark_clock := 0.0
		var sharks: Array = []
		if _shark_field != null:
			shark_clock = float(_shark_field._clock)
			sharks = _shark_field._sharks
		var gained := 0
		if _shark_coins._harpoon:
			gained = _shark_coins.tick_harpoon(delta, player, _harpoon_clock, _harpoons)
		else:
			gained = _shark_coins.tick(delta, player, shark_clock, sharks)
		for _coin in gained:
			_grant_event_coin()
	if _coral_field != null and _events.coral_scrolling():
		_coral_field.debug_draw = EventLab.show_hitboxes
		if not _events.coral_controls():
			_release_coral_controls()
			_coral_field.drift(delta)
		else:
			var outcome := ""
			if player != null:
				outcome = str(_coral_field.tick(delta, player, _pointer_down))
			if outcome == "hit" and player != null and player.alive:
				player.kill()
			elif outcome == "coin":
				_grant_event_coin()
			for ghost in ghosts:
				if ghost == null or not ghost.alive:
					continue
				var run = ghost.ghost_run
				var coral_course := GhostRunScript.COURSE_VERSION_WIDE if _events.rotation_layout >= GhostRunScript.LAYOUT_WIDE else GhostRunScript.COURSE_VERSION_EVENTS
				if run == null or int(run.course_version) != coral_course:
					ghost.visible = false
					continue
				if _coral_field.integrate(ghost, _ghost_coral_held(ghost, run), delta, true):
					ghost.kill()


func _score_coral_progress() -> void:
	if not _events_on() or player == null or not player.alive:
		return
	# The tunnel pays the same points however long it lasts, spread over all of it.
	var gap := EventRotation.CORAL_DURATION / float(EventRotation.CORAL_SCORE_POINTS)
	var due := mini(EventRotation.CORAL_SCORE_POINTS, int(floor(_events.coral_time / gap + 0.000001)))
	while _coral_scored < due:
		_coral_scored += 1
		score += 1
		player.pipes_cleared = score
		Sfx.play("checkpoint", -10.0)


func _grant_event_coin() -> void:
	_run_coins += 1
	_note_mission_diag(_note_mission_event_coin())
	if not GameSession.practice_daily and not GameSession.diagnostic_daily_active() and not EventLab.engaged():
		GameSession.add_coins(1)
	Sfx.play("coin", -10.0)
	if hud:
		hud.set_coins(_run_coins)


func _begin_shark_intro() -> void:
	_clear_corridor_for_lab()
	_start_shark_prepare()
	if _shark_field:
		_shark_field.show_title()
	_cue("checkpoint")


func _start_shark_prepare() -> void:
	if _shark_build != null:
		return
	var level := EventLab.difficulty if EventLab.engaged() else SharkPattern.difficulty_for_index(_events.shark_number)
	_shark_build = SharkBuild.new()
	_shark_build.begin(_active_course_seed(), level, maxi(_events.shark_number, 1), EventLab.engaged() and EventLab.shark_overlap)


func _step_shark_prepare() -> void:
	var state := _events.state
	if state != GameplayEvents.State.SHARK_PENDING and state != GameplayEvents.State.SHARK_INTRO:
		return
	_start_shark_prepare()
	if _shark_build != null and not _shark_build.ready():
		_shark_build.step(2500)


func _begin_shark_active() -> void:
	if _shark_field == null or not _events_on():
		return
	_start_shark_prepare()
	var pattern: Dictionary = _shark_build.result()
	_shark_build = null
	if EventLab.engaged():
		SharkPattern.paint_color(pattern, EventLab.shark_color)
	_shark_field.debug_draw = EventLab.show_hitboxes
	_shark_field.show_lanes = EventLab.shark_lanes or EventLab.show_hitboxes
	_shark_field.begin(pattern)
	if _mission_track:
		_mission_sharks_started += 1
	if _shark_coins:
		var layout := EventRotation.LAYOUT_EVENTS
		if _events != null:
			layout = _events.rotation_layout
		_shark_coins.begin(pattern, _active_course_seed(), layout, maxi(_events.shark_number, 1))


# The cave for the coming event. It is made while the event waits for a clear
# corridor, so the intro only has to show it, and the same seed, level and
# event number always make the same cave, whenever it is made.
var _coral_build: Dictionary = {}
var _coral_build_frame := -1


func _coral_course_for_event() -> Dictionary:
	var level := EventLab.difficulty if EventLab.engaged() else clampi(_events.coral_number - 1, 0, 3)
	var index := maxi(_events.coral_number, 1)
	var key := "%d:%d:%d" % [_active_course_seed(), level, index]
	if _coral_course.is_empty() or _coral_course_key != key:
		if _coral_build.is_empty() or str(_coral_build.get("key", "")) != key:
			_coral_build = CoralCourse.start_build(_active_course_seed(), level, index)
			_coral_build["key"] = key
		var frame := Engine.get_process_frames()
		if frame != _coral_build_frame:
			_coral_build_frame = frame
			CoralCourse.step_build(_coral_build, 2500)
		if bool(_coral_build.get("done", false)):
			_coral_course = _coral_build["course"]
			_coral_course_key = key
			_coral_build = {}
	return _coral_course


func _step_coral_prepare() -> void:
	if _events == null or _events.state != GameplayEvents.State.CORAL_PENDING:
		return
	_prepare_coral()


func _coral_prepare_ready() -> bool:
	if _coral_field == null or _coral_course.is_empty():
		return false
	return _coral_field.cave_ready()


func _prepare_coral() -> void:
	if _coral_field == null:
		return
	var course := _coral_course_for_event()
	if course.is_empty():
		return
	_coral_field.prepare(course)
	_coral_field.advance_build()


func _begin_coral(phase: String) -> void:
	if _coral_field == null:
		return
	if phase == "intro":
		_coral_scored = 0
		_clear_corridor_for_lab()
		var course := _coral_course_for_event()
		if course.is_empty() and not _coral_build.is_empty():
			CoralCourse.step_build(_coral_build, 1 << 30)
			_coral_course = _coral_build["course"]
			_coral_course_key = str(_coral_build.get("key", ""))
			_coral_build = {}
			course = _coral_course
		_coral_course = {}
		_coral_field.debug_draw = EventLab.show_hitboxes
		# The fish keeps flying normally, with the position and the velocity it
		# has. The entrance ring starts the hand-over a second before the mouth,
		# and nothing is reset or locked here.
		_coral_field.begin(course)
		return
	_coral_field.set_phase(phase)


# The glide is let go of for good. Position and velocity are left as they are.
func _release_coral_controls() -> void:
	if player and player.coral_glide:
		player.swim_lock = false
		player.coral_glide = false
	if player:
		player.coral_weight = 0.0
	for ghost in ghosts:
		if ghost == null or ghost.get("coral_glide") == null:
			continue
		if ghost.coral_glide:
			ghost.swim_lock = false
			ghost.coral_glide = false
		ghost.coral_weight = 0.0


func _end_coral_glide() -> void:
	if player:
		player.swim_lock = false
		player.coral_glide = false
		player.coral_weight = 0.0
	for ghost in ghosts:
		if ghost == null or ghost.get("coral_glide") == null:
			continue
		if ghost.coral_glide:
			ghost.swim_lock = false
			ghost.coral_glide = false
		ghost.coral_weight = 0.0


func _end_special_fields() -> void:
	_shark_build = null
	if _shark_field:
		_shark_field.stop()
	if _shark_coins and (_events == null or _events.state == GameplayEvents.State.GAME_OVER):
		_shark_coins.clear()
	elif _shark_coins:
		_shark_coins.stop_spawning()
	if _dive_coins and (_events == null or _events.state == GameplayEvents.State.GAME_OVER):
		_dive_coins.clear()
	elif _dive_coins:
		_dive_coins.stop_spawning()
	if _coral_field:
		_coral_field.stop()
	_silence_specials()
	_end_coral_glide()


func _silence_specials() -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("stop_event_sounds"):
		sfx.stop_event_sounds()


func _clear_corridor_for_lab() -> void:
	# Move the collision body and the drawn pipe together, then retire both.
	# Leaving the visual behind is what made a pipe stay on screen after an event.
	for pair in pipes:
		pair.position.x = scroll - 420.0
		if pair.visual:
			pair.visual.position = pair.position
		pair.scored = true
	_cull_pipes()
	_shift_upcoming_pipes(RR.VIEW_W + 240.0)


func _mount_event_lab() -> void:
	if not EventLab.allowed() or _event_panel != null:
		return
	_event_panel = EventLabPanelScript.new()
	add_child(_event_panel)
	_event_panel.bind(self)


func lab_button_wanted() -> bool:
	# Its faint "DIAG (+)" label reads like a stray mark over the water. Pause,
	# or press Ctrl+Shift+7, to reach the lab.
	return paused or EventLab.engaged()


func _toggle_event_lab() -> void:
	if not EventLab.allowed():
		return
	_mount_event_lab()
	if _event_panel == null:
		return
	_event_panel.visible = true
	if _event_panel.is_collapsed():
		_event_panel.expand()
	else:
		_event_panel.collapse()


func _event_lab_input(event: InputEvent) -> bool:
	if not EventLab.allowed():
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		var code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		if key.ctrl_pressed and key.shift_pressed and code == KEY_7:
			_toggle_event_lab()
			_mark_input_handled()
			return true
	if _event_panel == null or not _event_panel.visible:
		return false
	var pointed := event is InputEventMouseButton or event is InputEventMouseMotion or event is InputEventScreenTouch or event is InputEventScreenDrag
	if not pointed or not _event_panel.covers(event.position):
		return false
	# A lift still ends a coral hold. A press on the lab never starts a flap.
	var release := false
	if event is InputEventScreenTouch:
		release = not (event as InputEventScreenTouch).pressed
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		release = not (event as InputEventMouseButton).pressed
	return not release


func event_lab_play(kind: String) -> void:
	if not EventLab.allowed():
		return
	if GameSession.match_mode == GameSession.MODE_DAILY and not GameSession.editor_daily_test_enabled():
		if _event_panel and _event_panel._status:
			_event_panel._status.text = "Leave Daily Challenge first. Play Unlimited with that day's seed."
		return
	EventLab.engage(kind, EventLab.difficulty, EventLab.seed)
	if _event_panel:
		_event_panel.collapse()
	get_tree().paused = false
	paused = false
	get_tree().reload_current_scene.call_deferred()


func event_lab_menu() -> void:
	_menu()


func event_lab_retry() -> void:
	if not EventLab.engaged():
		return
	if _event_panel:
		_event_panel.collapse()
	get_tree().paused = false
	paused = false
	get_tree().reload_current_scene.call_deferred()


func course_preview_text() -> String:
	var seed := _active_course_seed()
	var layout := EventRotation.LAYOUT_PRODUCTION
	if EventLab.engaged() or (_events_on() and _events.rotation_layout >= EventRotation.LAYOUT_EVENTS):
		layout = EventRotation.LAYOUT_EVENTS
		if _events_on() and _events.rotation_layout >= EventRotation.LAYOUT_EVENTS:
			layout = _events.rotation_layout
	return CourseStreams.describe(seed, layout, _compatible_ghost_count(seed, layout))


func _compatible_ghost_count(seed: int, layout: int) -> int:
	var world_course := RR.COURSE_VERSION
	if layout >= GhostRunScript.LAYOUT_WIDE:
		world_course = GhostRunScript.COURSE_VERSION_WIDE
	elif layout >= EventRotation.LAYOUT_EVENTS:
		world_course = GhostRunScript.COURSE_VERSION_EVENTS
	var count := 0
	for ghost in ghosts:
		var run = ghost.ghost_run
		if run != null and run.has_method("matches_course") and run.matches_course(seed, world_course, layout, RR.PHYSICS_VERSION):
			count += 1
	return count


func event_lab_refresh_debug() -> void:
	if _shark_field:
		_shark_field.debug_draw = EventLab.show_hitboxes
		_shark_field.show_lanes = EventLab.shark_lanes or EventLab.show_hitboxes
	if _coral_field:
		_coral_field.debug_draw = EventLab.show_hitboxes


func event_lab_shark_eat() -> void:
	if _shark_field == null or player == null:
		return
	_shark_field.preview_eat(player)


func _setup_deep_dive() -> void:
	# Ranked Daily and Unlimited share harpoons, Deep Dives, and this field.
	# The dive textures start loading here and finish in the background before
	# the first dive. Practice runs leave the event system off.
	if not GameplayEvents.applies_to(GameSession.match_mode, GameSession.practice_daily):
		return
	_events = GameplayEvents.new()
	# Unlimited stays on the four-event cycle. Daily plays the layout the
	# server published: layout 5 keeps the harpoon and dive schedule, layout 6
	# uses the four-event cycle. The course seed keeps obstacles and coins the
	# same for every player on that layout.
	var daily_layout := _daily_events_layout()
	if GameSession.match_mode != GameSession.MODE_DAILY:
		_events.use_rotation(_active_course_seed(), GhostRunScript.LAYOUT_WIDE)
	elif daily_layout >= EventRotation.LAYOUT_EVENTS:
		_events.use_rotation(_active_course_seed(), daily_layout)
	_shark_field = SharkFieldScript.new()
	_shark_field.name = "SharkField"
	add_child(_shark_field)
	_shark_field.setup()
	_shark_coins = SharkCoins.new()
	_shark_coins.name = "SharkCoins"
	add_child(_shark_coins)
	_shark_coins.setup()
	_dive_coins = DiveCoins.new()
	_dive_coins.name = "DiveCoins"
	add_child(_dive_coins)
	_dive_coins.setup()
	_dive_rings = DiveRings.new()
	_dive_rings.name = "DiveRings"
	add_child(_dive_rings)
	_dive_rings.setup()
	_coral_field = CoralFieldScript.new()
	_coral_field.name = "CoralField"
	add_child(_coral_field)
	_coral_field.setup()
	_motion.configure(RR.VIEW_W)
	_dive_field = preload("res://scenes/deep_dive/dive_field.tscn").instantiate()
	_dive_field.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_dive_field)
	_dive_overlay = preload("res://scenes/deep_dive/dive_overlay.tscn").instantiate()
	add_child(_dive_overlay)
	_synced_state = GameplayEvents.State.NORMAL


func _ensure_course_ahead() -> void:
	if layout.size() - spawn_index > CourseBuilderScript.LOOKAHEAD:
		return
	var before := layout.size()
	var prev: Dictionary = layout[before - 1] if before > 0 and before <= layout.size() else {}
	var built: Dictionary = CourseBuilderScript.continuation(
		_active_course_seed(),
		before,
		_pipe_placement(),
		float(prev.get("gap_y", -1.0)),
		float(prev.get("gap_h", -1.0))
	)
	var placed: Array = CourseBuilderScript.placed_specs(layout, built.get("layout", []))
	if placed.is_empty():
		if not _course_extend_warned:
			_course_extend_warned = true
			push_error("[course] pipe extension produced nothing seed=%d size=%d spawn=%d" % [
				_active_course_seed(), before, spawn_index,
			])
		return
	for spec in placed:
		layout.append(spec)
	_course_extend_warned = false
	if _harpoon_lane_cursor <= before:
		var lanes: PackedInt32Array = built.get("harpoon_lanes", PackedInt32Array())
		for lane in lanes:
			_harpoon_lanes.append(int(lane))
		_harpoon_lane_cursor = layout.size()
	if _shark_coins:
		_shark_coins.set_harpoon_lanes(_harpoon_lanes)
	if spawn_index >= before:
		_recover_pipe_lead(before)


func _recover_pipe_lead(first_new: int) -> void:
	if first_new < 0 or first_new >= layout.size():
		return
	var lead := scroll + RR.VIEW_W + 80.0
	var have := float(layout[first_new]["x"])
	if have >= lead:
		return
	var shift := lead - have
	push_error("[course] pipes were behind the camera; shifting %d by %.1f" % [layout.size() - first_new, shift])
	for i in range(first_new, layout.size()):
		layout[i]["x"] = float(layout[i]["x"]) + shift


func _recover_daily_harpoon(delta: float) -> void:
	if _events_on() or _harpoon_beat == 0:
		_harpoon_stall = 0.0
		return
	var flying := false
	for spear in _harpoons:
		if spear.flying:
			flying = true
			break
	var stalled := false
	if _harpoon_beat == 1 and not _pipes_ahead():
		stalled = true
	elif _harpoon_beat == 2 and _warn_t <= 0.0:
		stalled = true
	elif _harpoon_beat == 3 and not flying:
		stalled = true
	if not stalled:
		_harpoon_stall = 0.0
		return
	_harpoon_stall += delta
	if _harpoon_stall < 0.75:
		return
	push_error("[course] harpoon beat %d stalled; restoring pipe spawning" % _harpoon_beat)
	for spear in _harpoons:
		spear.hide_idle()
	_harpoon_round = 0
	_harpoon_beat = 0
	_warn_t = 0.0
	_harpoon_stall = 0.0
	_pipes_until_harpoon = RR.HARPOON_EVERY


func _stage_was_abandoned(prev: int) -> bool:
	return (
		prev == GameplayEvents.State.HARPOON_PENDING
		or prev == GameplayEvents.State.HARPOON_WARNING
		or prev == GameplayEvents.State.HARPOON_ACTIVE
		or prev == GameplayEvents.State.DIVE_PENDING
		or prev == GameplayEvents.State.DIVE_TRANSITION_IN
		or prev == GameplayEvents.State.DEEP_DIVE
		or prev == GameplayEvents.State.DIVE_TRANSITION_OUT
		or prev == GameplayEvents.State.SHARK_PENDING
		or prev == GameplayEvents.State.SHARK_INTRO
		or prev == GameplayEvents.State.SHARK_ACTIVE
		or prev == GameplayEvents.State.CORAL_PENDING
		or prev == GameplayEvents.State.CORAL_INTRO
		or prev == GameplayEvents.State.CORAL_ACTIVE
	)


func _abandon_stage() -> void:
	for spear in _harpoons:
		spear.hide_idle()
	_harpoon_beat = 0
	_harpoon_round = 0
	_harpoon_event = false
	_harpoon_clock = 0.0
	_warn_t = 0.0
	_harpoon_stall = 0.0
	_halt_dive()
	_end_special_fields()
	if world:
		world.clear_bubbles()
	if _shark_coins:
		_shark_coins.clear()
	if _dive_coins:
		_dive_coins.clear()
	_restore_swim_physics()
	_shift_upcoming_pipes(RR.VIEW_W + 200.0)


func _can_spawn_pipes() -> bool:
	if _events_on():
		return _events.pipes_allowed()
	return _harpoon_beat == 0


func _scoring_open() -> bool:
	if not _events_on():
		return true
	return _events.scoring_allowed()


func _harpoon_live() -> bool:
	if not _events_on():
		return false
	return (
		_events.state == GameplayEvents.State.HARPOON_WARNING
		or _events.state == GameplayEvents.State.HARPOON_ACTIVE
		or _harpoon_beat != 0
	)


func _corridor_clear() -> bool:
	if _harpoon_beat != 0:
		return false
	for spear in _harpoons:
		if spear.armed or spear.flying:
			return false
	for pair in pipes:
		var screen_x := pair.position.x - scroll
		if screen_x > -90.0 and screen_x < RR.VIEW_W + 36.0:
			return false
	return true


func _hold_returning_pipes() -> void:
	# Scroll keeps moving while an event hides new pipes. A pipe whose layout
	# time has already passed would otherwise appear on top of the fish.
	if spawn_index >= layout.size():
		return
	var screen_x := float(layout[spawn_index]["x"]) + RR.PLAYER_X - scroll
	if screen_x < RR.VIEW_W + 80.0:
		_shift_upcoming_pipes(RR.VIEW_W + 240.0)


func _shift_upcoming_pipes(lead: float) -> void:
	if spawn_index >= layout.size():
		return
	var next_x := scroll + lead
	var shift := next_x - float(layout[spawn_index]["x"])
	if shift <= 0.0:
		return
	for i in range(spawn_index, layout.size()):
		layout[i]["x"] = float(layout[i]["x"]) + shift


func _sync_events() -> void:
	if not _events_on():
		return
	var now: int = _events.state
	if now == _synced_state:
		return
	var prev := _synced_state
	_synced_state = now
	if world:
		var swimming := now == GameplayEvents.State.NORMAL or now == GameplayEvents.State.RESUME_SWIMMING
		world.set_ambient_bubbles(swimming)
		var shark_event := (
			now == GameplayEvents.State.SHARK_PENDING
			or now == GameplayEvents.State.SHARK_INTRO
			or now == GameplayEvents.State.SHARK_ACTIVE
			or now == GameplayEvents.State.SHARK_CLEANUP
		)
		world.set_ambient_sharks(not shark_event)
	if now == GameplayEvents.State.HARPOON_WARNING and prev != GameplayEvents.State.HARPOON_ACTIVE and _harpoon_beat == 0:
		_harpoon_round = 0
		_begin_harpoon_warn()
	elif now == GameplayEvents.State.DIVE_PENDING:
		_begin_dive_approach()
	elif now == GameplayEvents.State.DIVE_TRANSITION_IN:
		if _dive_field == null:
			_events.recover_swim("deep dive field missing")
			_synced_state = _events.state
			_abandon_stage()
		else:
			_enter_dive_transition()
	elif now == GameplayEvents.State.DEEP_DIVE:
		_enter_dive_play()
	elif now == GameplayEvents.State.DIVE_TRANSITION_OUT:
		_enter_dive_outro()
	elif now == GameplayEvents.State.RESUME_SWIMMING:
		_enter_swim_resume()
	elif now == GameplayEvents.State.NORMAL:
		var abandoned := _stage_was_abandoned(prev)
		if abandoned:
			_abandon_stage()
		else:
			_end_special_fields()
		if player and (player.motion_lock or player.swim_lock):
			_restore_swim_physics()
		if prev == GameplayEvents.State.SHARK_CLEANUP:
			_shift_upcoming_pipes(RR.VIEW_W + 320.0)
			if _mission_track and player != null and player.alive and not abandoned:
				_note_mission_event_complete(DailyMissions.EVENT_SHARK)
		if prev == GameplayEvents.State.CORAL_EXIT and _mission_track and player != null and player.alive and not abandoned:
			_note_mission_event_complete(DailyMissions.EVENT_CORAL)
		if prev == GameplayEvents.State.HARPOON_CLEANUP and _mission_track and player != null and player.alive and not abandoned:
			_note_mission_event_complete(DailyMissions.EVENT_HARPOON)
		_hold_returning_pipes()
		_cull_pipes()
		if course:
			course.position.x = -scroll
		if not abandoned:
			_note_swim_window(prev)
	elif now == GameplayEvents.State.SHARK_INTRO:
		_begin_shark_intro()
	elif now == GameplayEvents.State.SHARK_ACTIVE:
		_begin_shark_active()
	elif now == GameplayEvents.State.CORAL_PENDING:
		_prepare_coral()
	elif now == GameplayEvents.State.CORAL_INTRO:
		_begin_coral("intro")
	elif now == GameplayEvents.State.CORAL_ACTIVE:
		if _mission_track:
			_mission_corals_started += 1
		_begin_coral("run")
	elif now == GameplayEvents.State.CORAL_EXIT:
		_begin_coral("exit")
	elif now == GameplayEvents.State.GAME_OVER:
		_halt_dive()
		_end_special_fields()


func _begin_dive_approach() -> void:
	_dive_enter_fired = false
	_dive_exit_fired = false
	_shift_upcoming_pipes(RR.VIEW_W + 180.0)
	if _dive_field:
		_dive_field.begin_ambient()
	var dive_n := maxi(_events.dive_number, 1) if _events else 1
	if DiveCourse.profiles_ready():
		DiveCourse.prepare_dive(dive_n, CourseBuilderScript.dive_seed(_active_course_seed(), dive_n))


func _tick_dive_rings(delta: float) -> void:
	if _dive_rings == null or _events == null:
		return
	if _events.state == GameplayEvents.State.DIVE_PENDING and _events.dive_approach_ready():
		if not _dive_rings.visible:
			_dive_rings.show_entrance()
		_dive_rings.advance(delta)
		if not _dive_enter_fired and _dive_rings.entrance_x() <= RR.PLAYER_X and _corridor_clear():
			_dive_enter_fired = true
			var at := player.position if player else Vector2(RR.PLAYER_X, 400.0)
			_dive_rings.cross(true, at)
			var sfx := get_node_or_null("/root/Sfx")
			if sfx and sfx.has_method("play_coral_ring_in"):
				sfx.play_coral_ring_in()
			_events.notify_dive_entered()
			_sync_events()
	elif _events.state == GameplayEvents.State.DEEP_DIVE and _dive_field != null:
		# The exit ring rides the dive scroll just past the final rock, so it
		# rises into view instead of appearing on the fish at the 20s mark.
		var exit_travel := _dive_field.last_travel() + 320.0
		var ring_y := DeepDiveConfig.FISH_Y + exit_travel - _dive_field.course_scroll()
		_dive_rings.advance(delta)
		if _dive_field.last_travel() > 0.0 and ring_y <= RR.screen_bottom() + 80.0:
			if not _dive_rings._shown_out:
				_dive_rings.show_exit(ring_y)
			else:
				_dive_rings.follow_exit(ring_y)
		if not _dive_exit_fired and _dive_field.final_rock_passed() and _dive_rings._shown_out and ring_y <= DeepDiveConfig.FISH_Y:
			_dive_exit_fired = true
			var at := player.position if player else Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y)
			_dive_rings.hold_exit()
			_dive_rings.cross(false, at)
			var sfx := get_node_or_null("/root/Sfx")
			if sfx and sfx.has_method("play_coral_ring_out"):
				sfx.play_coral_ring_out()
			_events.notify_dive_exited()
			_sync_events()
	elif _events.state == GameplayEvents.State.DIVE_TRANSITION_IN or _events.state == GameplayEvents.State.DIVE_TRANSITION_OUT:
		_dive_rings.advance(delta)
	elif _events.state == GameplayEvents.State.NORMAL or _events.state == GameplayEvents.State.RESUME_SWIMMING:
		_dive_rings.hide_rings()


func _enter_dive_transition() -> void:
	for spear in _harpoons:
		spear.hide_idle()
	_harpoon_beat = 0
	_harpoon_round = 0
	_dive_origin = player.position if player else _swim_home
	_motion.reset(RR.VIEW_W * 0.5)
	_count_cue = 0
	_survived_cue = false
	if player:
		player.velocity = Vector2.ZERO
		player.hold_dive(0.0)
	if _dive_field:
		_dive_field.begin_ambient()
	_set_dive_ghosts(true)
	_shift_upcoming_pipes(RR.VIEW_W + 180.0)
	if _mission_track:
		_set_mission_presentation("hidden")
	var dive_n := _events.dive_number if _events else 0
	if dive_n != _whoosh_dive:
		_whoosh_dive = dive_n
		var sfx := get_node_or_null("/root/Sfx")
		if sfx and sfx.has_method("play_dive_descend"):
			sfx.play_dive_descend()
		else:
			_cue("whoosh")
	_cue("checkpoint")


func _enter_dive_play() -> void:
	_dive_near_ids.clear()
	if player:
		_motion.reset(player.position.x)
		player.hold_dive(1.0)
	if _dive_field:
		var dive_n := maxi(_events.dive_number, 1)
		var seed := CourseBuilderScript.dive_seed(_active_course_seed(), dive_n)
		# The intro already stored this course once the catalog was warm.
		# A run that skipped those frames still builds this dive, not the
		# whole catalog, and does not show a loading screen.
		if DiveCourse.profiles_ready():
			DiveCourse.prepare_dive(dive_n, seed)
		_dive_field.start(dive_n, seed)
		if _dive_coins:
			var layout := EventRotation.LAYOUT_EVENTS
			if _events != null:
				layout = _events.rotation_layout
			_dive_coins.begin(_dive_field.course_specs(), _active_course_seed(), layout, dive_n)
	if _mission_track:
		_mission_dives_entered += 1


func _enter_dive_outro() -> void:
	_dive_leave_from = player.position if player else Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y)
	if _dive_field:
		_dive_field.stop_and_clear()
	if _dive_coins:
		_dive_coins.stop_spawning()
	if not _survived_cue:
		_survived_cue = true
		_cue("checkpoint")
		var sfx := get_node_or_null("/root/Sfx")
		if sfx and sfx.has_method("play_dive_ascend"):
			sfx.play_dive_ascend()


func _enter_swim_resume() -> void:
	_restore_swim_physics()
	_shift_upcoming_pipes(RR.VIEW_W + 320.0)
	if world:
		world.set_depth_blend(0.0)
	if _dive_field:
		_dive_field.halt()
	if _dive_coins:
		_dive_coins.clear()
	if _dive_rings:
		_dive_rings.hide_rings()
	var resume_sfx := get_node_or_null("/root/Sfx")
	if resume_sfx and resume_sfx.has_method("stop_dive"):
		resume_sfx.stop_dive()
	if _dive_overlay:
		_dive_overlay.hide_all()
	if hud:
		hud.set_dive_timer("", false)
	_set_dive_ghosts(false)
	if _mission_track:
		_mission_dives_completed += 1
		_note_mission_event_complete(DailyMissions.EVENT_DIVE)
	if _mission_track and not paused:
		_set_mission_presentation("widget")


func _halt_dive() -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.stop("whoosh")
		sfx.stop("swim")
		if sfx.has_method("stop_dive"):
			sfx.stop_dive()
	if player:
		player.release_dive()
	_motion.reset(RR.PLAYER_X)
	if world:
		world.set_depth_blend(0.0)
	if _dive_field:
		_dive_field.halt()
	if _dive_coins:
		_dive_coins.clear()
	if _dive_rings:
		_dive_rings.hide_rings()
	_dive_near_ids.clear()
	if _dive_overlay:
		_dive_overlay.hide_all()
	if hud:
		hud.set_dive_timer("", false)


func _restore_swim_physics() -> void:
	# The dive used to keep calling hold_dive through the resume window, which
	# left motion_lock set after the state returned to normal. Release once,
	# put the fish on the swim lane, and let tick() own gravity again.
	_motion.reset(RR.PLAYER_X)
	if player == null:
		return
	player.position = _swim_home
	player.release_dive()
	if started:
		player.started = true
	# Dive playback freezes ghosts where the swim stopped. The recorded flaps
	# resume from the shared swim lane, so each ghost has to return there too.
	for ghost in ghosts:
		if ghost == null or not ghost.alive:
			continue
		ghost.position.y = _swim_home.y
		ghost.velocity = Vector2.ZERO
		ghost.release_dive()


func _freeze_dive_hit() -> bool:
	if not DiveTestMode.engaged() or not DeepDiveConfig.freeze_on_death:
		return false
	if not DeepDiveConfig.editor_tools():
		return false
	if player == null or _dive_field == null:
		return false
	var rendered: Vector2 = player.get_global_transform_interpolated().origin
	_dive_field.capture_freeze(player.position, rendered)
	_dive_field.refresh_debug()
	_set_paused(true)
	if _dive_panel:
		_dive_panel._refresh()
	return true


func _update_dive_actor(delta: float) -> void:
	if player == null or _events == null:
		return
	if _events.steer_active():
		_motion.tick(delta)
	var tilt := 0.0
	if _events.steer_active() and absf(_motion.velocity) > 20.0:
		tilt = -signf(_motion.velocity) * 0.16
	player.set_dive_facing(_events.turn_amount(), tilt)
	player.hold_dive(0.0)
	var home := Vector2(_motion.x, DeepDiveConfig.FISH_Y)
	var turn := _events.turn_amount()
	match _events.state:
		GameplayEvents.State.DIVE_TRANSITION_IN:
			player.position = _dive_origin.lerp(home, _smoothstep(turn))
			if _dive_field:
				_dive_field.tick(delta, DeepDiveConfig.FISH_Y)
		GameplayEvents.State.DEEP_DIVE:
			player.position = home
			if _dive_field:
				var cleared := _dive_field.tick(delta, DeepDiveConfig.FISH_Y, _motion.x)
				_events.note_obstacles_dodged(cleared.x)
				_note_mission_dodges(cleared.x, cleared.y)
				if player.alive and _dive_field.take_hit():
					var crash := get_node_or_null("/root/Sfx")
					if crash and crash.has_method("play_dive_rock"):
						crash.play_dive_rock()
					if not _freeze_dive_hit():
						player.kill()
				elif player.alive:
					_note_dive_near()
			_tick_dive_coins(true)
		GameplayEvents.State.DIVE_TRANSITION_OUT:
			var u := _smoothstep(1.0 - turn)
			player.position = _dive_leave_from.lerp(_swim_home, u)
			if _dive_field:
				_dive_field.tick(delta, DeepDiveConfig.FISH_Y)
			_tick_dive_coins(false)
		_:
			player.position = _swim_home


func _note_dive_near() -> void:
	if _dive_field == null or player == null:
		return
	var reach := RR.FISH_HIT + 22.0
	for obs in _dive_field._live:
		if obs == null or not obs.active or obs.passed:
			continue
		var key := obs.get_instance_id()
		if _dive_near_ids.has(key):
			continue
		if obs.overlaps_art(player.position.x, DeepDiveConfig.FISH_Y, reach):
			_dive_near_ids[key] = true
			var sfx := get_node_or_null("/root/Sfx")
			if sfx and sfx.has_method("play_dive_near"):
				sfx.play_dive_near()
			return


func _tick_dive_coins(collect: bool) -> void:
	if _dive_coins == null:
		return
	var dive_scroll := 0.0
	if _dive_field != null:
		dive_scroll = _dive_field.course_scroll()
	var gained := _dive_coins.tick(0.0, player, dive_scroll, collect)
	for _coin in gained:
		_grant_event_coin()


func _present_dive() -> void:
	if not _events_on():
		return
	var blend := _events.depth_blend()
	if world:
		world.set_depth_blend(blend)
	if _dive_field:
		_dive_field.set_blend(blend)
	if _dive_overlay:
		_dive_overlay.sync(_events)
	if hud:
		var show_timer := _events.state == GameplayEvents.State.DEEP_DIVE
		hud.set_dive_timer(str(_events.seconds_left()), show_timer)
	var count := _events.intro_count()
	if count > 0 and count != _count_cue:
		_count_cue = count
		_cue("checkpoint")


func _set_dive_ghosts(should_hide: bool) -> void:
	_dive_ghosts_hidden = should_hide
	if should_hide:
		for ghost in ghosts:
			ghost.visible = false
		return
	var shown := mini(_shown_ghosts, ghosts.size())
	for i in ghosts.size():
		ghosts[i].visible = i < shown and ghosts[i].alive


func _route_dive_pointer(event: InputEvent) -> bool:
	if not _events_on() or paused or finished:
		return false
	var diving := _events.steer_active()
	var owned := diving or _flap_suppressed()
	if not owned:
		return false
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _button_node_at(touch.position):
			return false
		if touch.pressed and diving:
			_dive_tap(touch.position.x)
		_mark_input_handled()
		return true
	if event is InputEventScreenDrag:
		_mark_input_handled()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _button_node_at(event.position):
			return false
		if event.pressed and diving:
			_dive_tap(event.position.x)
		_mark_input_handled()
		return true
	return false


func _dive_tap(screen_x: float) -> void:
	var before := _motion.lane
	var shift := _motion.nudge(-1.0 if screen_x < RR.VIEW_W * 0.5 else 1.0)
	if absf(shift) >= 1.0:
		var sfx := get_node_or_null("/root/Sfx")
		if sfx and sfx.has_method("play_dive_slide"):
			sfx.play_dive_slide(shift, absf(_motion.destination() - _motion.x))
		_cue_lane_swim(shift)
	if not _mission_track:
		return
	var change := DailyMissions.count_lane_change(before, _motion.lane)
	_mission_lanes += int(change.lanes)
	_mission_lanes_left += int(change.left)
	_mission_lanes_right += int(change.right)


func _note_mission_dodges(obstacles: int, mines: int) -> void:
	if not _mission_track or obstacles <= 0:
		return
	_mission_obstacles += obstacles
	_mission_mines += mines


func _note_mission_event_coin() -> String:
	# Every event coin must be classified. An unclassified one makes the run
	# fail validation and none of its progress is recorded.
	if not _mission_track:
		return "event coin"
	# Harpoon and Shark coins stay collectible while their event cleans up.
	# The current event is checked first: the coin field stays in harpoon mode
	# after a Harpoon event, and that must not claim later event coins.
	if _events_on() and (_events.state == GameplayEvents.State.SHARK_ACTIVE or _events.state == GameplayEvents.State.SHARK_CLEANUP):
		_mission_shark_coins += 1
		return "shark coin"
	if _events_on() and (_events.state == GameplayEvents.State.CORAL_ACTIVE or _events.state == GameplayEvents.State.CORAL_EXIT or _events.state == GameplayEvents.State.CORAL_INTRO):
		_mission_coral_coins += 1
		return "coral coin"
	if _events_on() and _events.state == GameplayEvents.State.DEEP_DIVE:
		_mission_dive_coins += 1
		return "dive coin"
	if _harpoon_event or (_shark_coins != null and _shark_coins._harpoon):
		_mission_harpoon_coins += 1
		return "harpoon coin"
	return "unclassified event coin"


func _mission_coins() -> int:
	return maxi(0, _run_coins - _standing_bonus_coins)


func _note_mission_diag(kind: String) -> void:
	if MissionDiagScript.enabled():
		MissionDiagScript.action(kind, _swim_pipes, int(_mission_seconds), _mission_coins(), _mission_dive_facts())


# Mission uploads wait only for an active swim. The lobby and the result card
# share this scene, and holding them there left the board a run behind.
func mission_sync_safe() -> bool:
	return not started or finished


func _note_mission_event_complete(bit: int) -> void:
	if not _mission_track:
		return
	if bit == DailyMissions.EVENT_HARPOON:
		_mission_harpoons_completed += 1
	elif bit == DailyMissions.EVENT_SHARK:
		_mission_sharks_completed += 1
	elif bit == DailyMissions.EVENT_CORAL:
		_mission_corals_completed += 1
	_mission_events_mask |= bit
	var names := {DailyMissions.EVENT_HARPOON: "Harpoon", DailyMissions.EVENT_DIVE: "Deep Dive", DailyMissions.EVENT_SHARK: "Shark Attack", DailyMissions.EVENT_CORAL: "Coral Caverns"}
	_note_mission_diag("%s survived" % names.get(bit, "event"))


func _mission_dive_facts() -> Dictionary:
	var seconds := mini(int(floorf(_mission_dive_seconds + 0.05)), _mission_dives_entered * 20)
	var coral_seconds := mini(int(floorf(_mission_coral_seconds + 0.05)), _mission_corals_started * 20)
	var completed := _mission_sharks_completed + _mission_harpoons_completed + _mission_corals_completed + _mission_dives_completed
	return {
		"dives_entered": _mission_dives_entered,
		"dives_completed": _mission_dives_completed,
		"dive_seconds": maxi(0, seconds),
		"lane_changes": _mission_lanes,
		"lanes_left": _mission_lanes_left,
		"lanes_right": _mission_lanes_right,
		"obstacles": _mission_obstacles,
		"mines": _mission_mines,
		"sharks_started": _mission_sharks_started,
		"sharks_completed": _mission_sharks_completed,
		"sharks_dodged": _mission_sharks_dodged,
		"shark_coins": _mission_shark_coins,
		"harpoons_started": _mission_harpoons_started,
		"harpoons_completed": _mission_harpoons_completed,
		"harpoons_dodged": _mission_harpoons_dodged,
		"harpoon_coins": _mission_harpoon_coins,
		"corals_started": _mission_corals_started,
		"corals_completed": _mission_corals_completed,
		"coral_seconds": maxi(0, coral_seconds),
		"coral_coins": _mission_coral_coins,
		"dive_coins": _mission_dive_coins,
		"events_completed": completed,
		"events_mask": _mission_events_mask,
		"events_run_kinds": DailyMissions.event_kind_count(_mission_events_mask),
	}


func _smoothstep(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _cue_lane_swim(shift: float) -> void:
	if absf(shift) < 1.0 or finished or paused:
		return
	if player == null or not player.alive or not player.is_player:
		return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("play_lane_swim"):
		sfx.play_lane_swim()


func _cue(id: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.play(id, -11.0)


func debug_force_dive_play() -> void:
	if not _events_on() or player == null:
		return
	started = true
	_in_lobby = false
	player.alive = true
	player.started = true
	player.velocity = Vector2.ZERO
	player.position = Vector2(RR.VIEW_W * 0.5, DeepDiveConfig.FISH_Y)
	_events.debug_force_state(GameplayEvents.State.DEEP_DIVE)
	_synced_state = GameplayEvents.State.DEEP_DIVE
	_enter_dive_play()
