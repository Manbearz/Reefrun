class_name GameplayEvents
extends RefCounted

signal state_changed(previous: int, current: int)

# One special event at a time. Ranked Daily and Unlimited share this schedule.
# A stage that never gets its start signal must not hold the pipes forever.
const CORRIDOR_LIMIT := 12.0
# Failsafe only. Active harpoon play lasts EventRotation.HARPOON_ACTIVE, then
# the shot already warned or flying still has to finish.
const HARPOON_LIMIT := 28.0
const SHARK_INTRO_SECS := 1.15
# Open water after the last shark has left, before normal pipes return.
const SHARK_CLEAR_SECS := 1.2
const CORAL_INTRO_SECS := CoralCourse.APPROACH_SEC
# The glide stays on through the exit funnel and the open water up to the exit
# ring, then the hand-over back to tapping finishes. Pipes resume after the
# same 1.15 seconds of recovery as before.
const CORAL_RECOVERY_SECS := 1.15


static func coral_tail_secs() -> float:
	return CoralCourse.blend_out_end() - CoralCourse.ramp_out_start()


static func coral_exit_secs() -> float:
	return coral_tail_secs() + CORAL_RECOVERY_SECS

enum State {
	NORMAL,
	HARPOON_PENDING,
	HARPOON_WARNING,
	HARPOON_ACTIVE,
	HARPOON_CLEANUP,
	DIVE_PENDING,
	DIVE_TRANSITION_IN,
	DEEP_DIVE,
	DIVE_TRANSITION_OUT,
	RESUME_SWIMMING,
	GAME_OVER,
	SHARK_PENDING,
	SHARK_INTRO,
	SHARK_ACTIVE,
	SHARK_CLEANUP,
	CORAL_PENDING,
	CORAL_INTRO,
	CORAL_ACTIVE,
	CORAL_EXIT,
}

var state: int = State.NORMAL
var pipes_passed := 0
var next_harpoon_pipe := DeepDiveConfig.HARPOON_FIRST_PIPE
var next_dive_pipe := DeepDiveConfig.DIVE_FIRST_PIPE
var dive_number := 0
var dives_survived := 0
var dive_obstacles_dodged := 0
var dive_survival_time := 0.0
var active_dive_time := 0.0
var coral_time := 0.0
var phase_time := 0.0
var rotation_layout := EventRotation.LAYOUT_PRODUCTION
var schedule_seed := 1
var slot_index := 0
var next_slot_pipe := EventRotation.SLOT_FIRST
var slot_stride := EventRotation.SLOT_STRIDE
var cycle_pipes := 0
# Pipes spawned for this cycle, including the ones waiting ahead of the fish.
# Spawning stops at the slot so the 16th and 17th pipes are never created.
var cycle_spawned := 0
var counting_pipes := true
var schedule_events := true
var shark_number := 0
var coral_number := 0
var paused := false
var token := 0
var fired_log: PackedStringArray = PackedStringArray()

var _queue: PackedStringArray = PackedStringArray()
var _consumed: Dictionary = {}
var _corridor := false
var _dive_approach := false
var _coral_ready := false


static func applies_to(mode: String, practice: bool) -> bool:
	if practice:
		return false
	return mode == "unlimited" or mode == "daily"


func reset() -> void:
	var prev := state
	state = State.NORMAL
	pipes_passed = 0
	next_harpoon_pipe = DeepDiveConfig.HARPOON_FIRST_PIPE
	next_dive_pipe = DeepDiveConfig.DIVE_FIRST_PIPE
	dive_number = 0
	dives_survived = 0
	dive_obstacles_dodged = 0
	dive_survival_time = 0.0
	active_dive_time = 0.0
	coral_time = 0.0
	phase_time = 0.0
	rotation_layout = EventRotation.LAYOUT_PRODUCTION
	schedule_seed = 1
	slot_index = 0
	next_slot_pipe = EventRotation.SLOT_FIRST
	slot_stride = EventRotation.SLOT_STRIDE
	cycle_pipes = 0
	cycle_spawned = 0
	counting_pipes = true
	schedule_events = true
	shark_number = 0
	coral_number = 0
	paused = false
	token = 0
	fired_log = PackedStringArray()
	_queue = PackedStringArray()
	_consumed = {}
	_corridor = false
	if prev != State.NORMAL:
		state_changed.emit(prev, state)


func note_pipes_passed(count: int) -> void:
	if state == State.GAME_OVER or count <= pipes_passed:
		return
	while pipes_passed < count:
		pipes_passed += 1
		if rotation_layout >= EventRotation.LAYOUT_EVENTS and schedule_events:
			# The cycle counts normal pipes only. A queued or active event
			# freezes the counter so leftover corridor pipes and event score
			# cannot start a second event.
			if counting_pipes and state == State.NORMAL and _queue.is_empty():
				cycle_pipes += 1
				if cycle_pipes >= next_slot_pipe:
					_enqueue(EventRotation.kind_at(schedule_seed, slot_index), pipes_passed)
					slot_index += 1
					next_slot_pipe = slot_stride
					counting_pipes = false
		else:
			if pipes_passed == next_harpoon_pipe:
				_enqueue("harpoon", pipes_passed)
				next_harpoon_pipe += DeepDiveConfig.HARPOON_PIPE_STRIDE
			if pipes_passed == next_dive_pipe:
				_enqueue("dive", pipes_passed)
				next_dive_pipe += DeepDiveConfig.DIVE_PIPE_STRIDE


func set_paused(value: bool) -> void:
	paused = value


func set_corridor_clear(clear: bool) -> void:
	_corridor = clear


func set_coral_ready(ready: bool) -> void:
	_coral_ready = ready


func notify_harpoon_phase(phase: int) -> void:
	if state == State.GAME_OVER:
		return
	if phase != State.HARPOON_WARNING and phase != State.HARPOON_ACTIVE:
		return
	if (
		state != State.HARPOON_PENDING
		and state != State.HARPOON_WARNING
		and state != State.HARPOON_ACTIVE
	):
		return
	phase_time = 0.0
	_enter_state(phase)


func notify_harpoon_finished() -> void:
	if state != State.HARPOON_WARNING and state != State.HARPOON_ACTIVE:
		return
	phase_time = 0.0
	_enter_state(State.HARPOON_CLEANUP)


func notify_shark_finished() -> void:
	if state != State.SHARK_ACTIVE:
		return
	phase_time = 0.0
	_enter_state(State.SHARK_CLEANUP)


func dive_approach_ready() -> bool:
	return state == State.DIVE_PENDING and _dive_approach


func notify_dive_entered() -> void:
	if state != State.DIVE_PENDING:
		return
	phase_time = 0.0
	active_dive_time = 0.0
	_enter_state(State.DIVE_TRANSITION_IN)


func notify_dive_exited() -> void:
	if state != State.DEEP_DIVE:
		return
	phase_time = 0.0
	_enter_state(State.DIVE_TRANSITION_OUT)


func notify_death() -> void:
	_queue = PackedStringArray()
	phase_time = 0.0
	active_dive_time = 0.0
	_enter_state(State.GAME_OVER)


func note_obstacles_dodged(count: int) -> void:
	if count <= 0 or state != State.DEEP_DIVE:
		return
	dive_obstacles_dodged += count


func tick(delta: float) -> void:
	if paused or state == State.GAME_OVER:
		return
	var guard := 0
	var step := maxf(delta, 0.0)
	while guard < 6:
		guard += 1
		var before := state
		_advance(step)
		if state == before:
			return
		step = 0.0


func note_pipe_spawned() -> void:
	if rotation_layout >= EventRotation.LAYOUT_EVENTS and schedule_events and counting_pipes:
		cycle_spawned += 1


func pipes_allowed() -> bool:
	if not _queue.is_empty():
		return false
	if state != State.NORMAL and state != State.RESUME_SWIMMING:
		return false
	# The next pipes are already spawned ahead of the fish. Stop before the
	# pipe after this cycle's 15th, so passing the 15th leaves none to fly.
	if (
		rotation_layout >= EventRotation.LAYOUT_EVENTS
		and schedule_events
		and counting_pipes
		and cycle_spawned >= next_slot_pipe
	):
		return false
	return true


func suppresses_flap() -> bool:
	return blocks_swim() or coral_controls()


func blocks_swim() -> bool:
	return (
		state == State.DIVE_TRANSITION_IN
		or state == State.DEEP_DIVE
		or state == State.DIVE_TRANSITION_OUT
	)


func coral_controls() -> bool:
	if state == State.CORAL_INTRO or state == State.CORAL_ACTIVE:
		return true
	# The tail is still passing. After that the recovery is normal tapping,
	# and pipes stay off until the exit ends.
	return state == State.CORAL_EXIT and phase_time < coral_tail_secs()


func coral_scrolling() -> bool:
	return (
		state == State.CORAL_INTRO
		or state == State.CORAL_ACTIVE
		or state == State.CORAL_EXIT
	)


func ghosts_frozen() -> bool:
	return blocks_swim()


func scoring_allowed() -> bool:
	return not blocks_swim() and not coral_controls() and state != State.GAME_OVER


func steer_active() -> bool:
	return state == State.DEEP_DIVE


func queued_count() -> int:
	return _queue.size()


func intro_title_visible() -> bool:
	return state == State.DIVE_TRANSITION_IN and phase_time < DeepDiveConfig.TRANSITION_IN


func intro_count() -> int:
	return 0


func survived_visible() -> bool:
	return state == State.DIVE_TRANSITION_OUT


func seconds_left() -> int:
	var remain := DeepDiveConfig.DURATION - active_dive_time
	if remain <= 0.0001:
		return 0
	return ceili(remain - 0.0001)


func turn_amount() -> float:
	if state == State.DEEP_DIVE:
		return 1.0
	if state == State.DIVE_TRANSITION_IN:
		return clampf(phase_time / DeepDiveConfig.TRANSITION_IN, 0.0, 1.0)
	if state == State.DIVE_TRANSITION_OUT:
		return 1.0 - clampf(phase_time / DeepDiveConfig.TRANSITION_OUT, 0.0, 1.0)
	return 0.0


func depth_blend() -> float:
	if state == State.DEEP_DIVE:
		return 1.0
	if state == State.DIVE_TRANSITION_IN:
		return clampf(phase_time / DeepDiveConfig.TRANSITION_IN, 0.0, 1.0)
	if state == State.DIVE_TRANSITION_OUT:
		return 1.0 - clampf(phase_time / DeepDiveConfig.TRANSITION_OUT, 0.0, 1.0)
	if state == State.RESUME_SWIMMING:
		return 0.0
	return 0.0


# Editor dive test only. Puts the run on the dive pipe and queues that dive.
func editor_arm_dive(level: int) -> bool:
	if not DiveTestMode.engaged():
		return false
	var clamped := clampi(level, 1, 17)
	var pipe := DeepDiveConfig.dive_pipe(clamped - 1)
	pipes_passed = pipe
	next_harpoon_pipe = DeepDiveConfig.HARPOON_FIRST_PIPE
	while next_harpoon_pipe <= pipe:
		next_harpoon_pipe += DeepDiveConfig.HARPOON_PIPE_STRIDE
	next_dive_pipe = pipe + DeepDiveConfig.DIVE_PIPE_STRIDE
	dive_number = clamped - 1
	_queue = PackedStringArray()
	_consumed = {}
	_enqueue("dive", pipe)
	return true


func use_rotation(seed: int, layout: int, stride: int = EventRotation.SLOT_STRIDE) -> void:
	if layout < EventRotation.LAYOUT_EVENTS:
		return
	rotation_layout = layout
	schedule_seed = seed if seed != 0 else 1
	slot_stride = maxi(stride, 1)
	slot_index = 0
	cycle_pipes = 0
	cycle_spawned = 0
	counting_pipes = true
	next_slot_pipe = 2 if stride < EventRotation.SLOT_STRIDE else EventRotation.SLOT_FIRST
	next_harpoon_pipe = 1000000
	next_dive_pipe = 1000000
	schedule_events = true


func lab_begin(kind: String) -> bool:
	if not EventLab.engaged() or state == State.GAME_OVER:
		return false
	if kind == "rotation":
		use_rotation(schedule_seed, EventRotation.LAYOUT_EVENTS, 3)
		var first := EventRotation.kind_at(schedule_seed, 0)
		slot_index = 1
		next_slot_pipe = 4
		return _begin_lab_kind(first)
	schedule_events = false
	return _begin_lab_kind(kind)


func _begin_lab_kind(kind: String) -> bool:
	phase_time = 0.0
	if kind == "harpoon":
		_enter_state(State.HARPOON_PENDING)
	elif kind == "dive":
		dive_number = [0, 5, 10, 15][EventLab.difficulty]
		dive_number += 1
		_enter_state(State.DIVE_PENDING)
	elif kind == "shark":
		shark_number += 1
		_enter_state(State.SHARK_INTRO)
	elif kind == "coral":
		coral_number += 1
		coral_time = 0.0
		_enter_state(State.CORAL_PENDING)
	else:
		return false
	return true


func debug_queue_dive() -> void:
	if state == State.GAME_OVER or blocks_swim():
		return
	if state != State.NORMAL and state != State.HARPOON_CLEANUP and state != State.DIVE_PENDING:
		return
	_queue.insert(0, "dive")
	fired_log.append("dive:debug")


func recover_swim(reason: String) -> void:
	if state == State.GAME_OVER or state == State.NORMAL:
		return
	push_error("[events] %s" % reason)
	if (
		state == State.DIVE_PENDING
		or state == State.DIVE_TRANSITION_IN
		or state == State.DEEP_DIVE
	):
		dive_number = maxi(0, dive_number - 1)
	phase_time = 0.0
	active_dive_time = 0.0
	_enter_state(State.NORMAL)


func debug_force_state(next: int) -> void:
	phase_time = 0.0
	if next == State.DEEP_DIVE:
		active_dive_time = 0.0
		if dive_number < 1:
			dive_number = 1
	_enter_state(next)


func _enqueue(kind: String, pipe: int) -> void:
	var key := "%s:%d" % [kind, pipe]
	if _consumed.has(key):
		return
	_consumed[key] = true
	_queue.append(kind)
	fired_log.append(key)


func _try_start_queued() -> void:
	if state != State.NORMAL or _queue.is_empty():
		return
	var kind := _queue[0]
	_queue.remove_at(0)
	if kind == "harpoon":
		phase_time = 0.0
		_enter_state(State.HARPOON_PENDING)
	elif kind == "dive":
		dive_number += 1
		phase_time = 0.0
		_enter_state(State.DIVE_PENDING)
	elif kind == "shark":
		shark_number += 1
		phase_time = 0.0
		_enter_state(State.SHARK_PENDING)
	elif kind == "coral":
		coral_number += 1
		coral_time = 0.0
		phase_time = 0.0
		_enter_state(State.CORAL_PENDING)


func _advance(delta: float) -> void:
	match state:
		State.NORMAL:
			_try_start_queued()
		State.HARPOON_PENDING:
			if _corridor:
				phase_time = 0.0
				_enter_state(State.HARPOON_WARNING)
			else:
				phase_time += delta
				if phase_time >= CORRIDOR_LIMIT:
					recover_swim("harpoon waited too long for a clear corridor")
		State.HARPOON_WARNING, State.HARPOON_ACTIVE:
			phase_time += delta
			if phase_time >= HARPOON_LIMIT:
				recover_swim("harpoon did not finish")
		State.HARPOON_CLEANUP:
			phase_time += delta
			if phase_time >= DeepDiveConfig.HARPOON_CLEANUP:
				phase_time = 0.0
				_enter_state(State.NORMAL)
		State.DIVE_PENDING:
			if _corridor:
				# The entrance ring is still swimming in. The dive starts when
				# the fish crosses it, and only while the corridor is still clear.
				# Scroll keeps moving during the approach, so a pipe can enter
				# after the first clear check. Freezing then would leave that pipe
				# on the fish.
				if not _dive_approach:
					_dive_approach = true
					phase_time = 0.0
				else:
					phase_time += delta
					if phase_time >= CORRIDOR_LIMIT:
						recover_swim("deep dive entrance ring did not arrive")
			elif _dive_approach:
				# A pipe rolled back into the lane. Keep swimming until it leaves.
				phase_time += delta
				if phase_time >= CORRIDOR_LIMIT:
					recover_swim("deep dive corridor filled before the entrance")
			else:
				phase_time += delta
				if phase_time >= CORRIDOR_LIMIT:
					recover_swim("deep dive waited too long for a clear corridor")
		State.DIVE_TRANSITION_IN:
			phase_time += delta
			if phase_time >= DeepDiveConfig.intro_total():
				phase_time = 0.0
				active_dive_time = 0.0
				_enter_state(State.DEEP_DIVE)
		State.DEEP_DIVE:
			var room := DeepDiveConfig.DURATION - active_dive_time
			var used := minf(delta, maxf(room, 0.0))
			active_dive_time += used
			dive_survival_time += used
			if active_dive_time > DeepDiveConfig.DURATION:
				active_dive_time = DeepDiveConfig.DURATION
			# The last rock and the exit ring finish the dive. A missing ring
			# must not hold the swim forever.
			if phase_time >= DeepDiveConfig.DURATION + 8.0:
				recover_swim("deep dive exit ring did not arrive")
			else:
				phase_time += delta
		State.DIVE_TRANSITION_OUT:
			phase_time += delta
			if phase_time >= DeepDiveConfig.TRANSITION_OUT:
				dives_survived += 1
				phase_time = 0.0
				_enter_state(State.RESUME_SWIMMING)
		State.RESUME_SWIMMING:
			phase_time += delta
			if phase_time >= DeepDiveConfig.RESUME_SECS:
				phase_time = 0.0
				_enter_state(State.NORMAL)
		State.SHARK_PENDING:
			if _corridor:
				phase_time = 0.0
				_enter_state(State.SHARK_INTRO)
			else:
				phase_time += delta
				if phase_time >= CORRIDOR_LIMIT:
					recover_swim("shark attack waited too long for a clear corridor")
		State.SHARK_INTRO:
			phase_time += delta
			if phase_time >= SHARK_INTRO_SECS:
				phase_time = 0.0
				_enter_state(State.SHARK_ACTIVE)
		State.SHARK_ACTIVE:
			phase_time += delta
			if phase_time >= EventRotation.SHARK_LIMIT:
				recover_swim("shark attack did not finish")
		State.SHARK_CLEANUP:
			phase_time += delta
			if phase_time >= SHARK_CLEAR_SECS:
				phase_time = 0.0
				_enter_state(State.NORMAL)
		State.CORAL_PENDING:
			if _corridor and _coral_ready:
				phase_time = 0.0
				coral_time = 0.0
				_enter_state(State.CORAL_INTRO)
			else:
				phase_time += delta
				# Building the cave is allowed to outlast a blocked corridor.
				# The intro still waits until the meshes are ready.
				if phase_time >= CORRIDOR_LIMIT and _coral_ready:
					recover_swim("coral caverns waited too long for a clear corridor")
				elif phase_time >= CORRIDOR_LIMIT * 2.0 and not _coral_ready:
					recover_swim("coral caverns did not finish building")
		State.CORAL_INTRO:
			phase_time += delta
			if phase_time >= CORAL_INTRO_SECS:
				phase_time = 0.0
				coral_time = 0.0
				_enter_state(State.CORAL_ACTIVE)
		State.CORAL_ACTIVE:
			var room := EventRotation.CORAL_DURATION - coral_time
			var used := minf(delta, maxf(room, 0.0))
			coral_time += used
			if coral_time >= EventRotation.CORAL_DURATION - 0.002:
				coral_time = EventRotation.CORAL_DURATION
				phase_time = 0.0
				_enter_state(State.CORAL_EXIT)
		State.CORAL_EXIT:
			phase_time += delta
			if phase_time >= coral_exit_secs():
				phase_time = 0.0
				_enter_state(State.NORMAL)
		_:
			pass


func _enter_state(next: int) -> void:
	if state == next:
		return
	var prev := state
	state = next
	token += 1
	if (
		rotation_layout >= EventRotation.LAYOUT_EVENTS
		and schedule_events
		and (next == State.NORMAL or next == State.RESUME_SWIMMING)
		and prev != State.NORMAL
		and prev != State.RESUME_SWIMMING
		and prev != State.GAME_OVER
	):
		cycle_pipes = 0
		cycle_spawned = 0
		counting_pipes = _queue.is_empty()
	state_changed.emit(prev, next)
