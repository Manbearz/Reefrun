class_name SharkBuild
extends RefCounted

# Builds the same pattern SharkPattern.make returns, a few milliseconds at a
# time, so the fairness flight is finished before the sharks start swimming.

var _seed := 1
var _level := 0
var _index := 1
var _overlap := false
var _attempt := 0
var _attempts := 10
var _stream := 1
var _candidate: Dictionary = {}
var _job: Dictionary = {}
var _fly: Dictionary = {}
var _rate := 0
var _ready := false
var _result: Dictionary = {}


func begin(seed: int, difficulty: int, event_index: int, overlap: bool) -> void:
	_seed = seed
	_level = clampi(difficulty, 0, 3)
	_index = maxi(event_index, 1)
	_overlap = overlap
	_attempt = 0
	_attempts = 16 if overlap else 10
	var tag := "shark-overlap:%d" % _level if overlap else "shark:%d" % _index
	var stream_name := CourseStreams.OBSTACLE
	_stream = CourseStreams.mix(seed, EventRotation.LAYOUT_EVENTS, "%s:%s" % [stream_name, tag])
	_ready = false
	_result = {}
	_candidate = {}
	_job = {}
	_fly = {}
	_rate = 0
	_next_candidate()


func ready() -> bool:
	return _ready


func result() -> Dictionary:
	if not _ready:
		finish()
	return _result


func finish() -> void:
	var guard := 0
	while not _ready and guard < 4000:
		step(20000)
		guard += 1
	if not _ready:
		_accept(_fallback())


func step(budget_usec: int) -> void:
	if _ready:
		return
	var started := Time.get_ticks_usec()
	while not _ready and Time.get_ticks_usec() - started < budget_usec:
		if _candidate.is_empty():
			if _job.is_empty():
				_next_candidate()
			elif SharkPattern.build_step(_job, budget_usec - (Time.get_ticks_usec() - started)):
				_candidate = _job["pattern"]
				_job = {}
				_rate = 0
				_fly = SharkPattern.fly_begin(_candidate, 1.0 / 60.0)
			continue
		var status := SharkPattern.fly_step(_fly, 1800)
		if status == 0:
			continue
		if status < 0:
			_attempt += 1
			_candidate = {}
			continue
		if _rate == 0:
			_rate = 1
			_fly = SharkPattern.fly_begin(_candidate, 1.0 / 120.0)
			continue
		if _overlap and not SharkPattern.has_overlap(_candidate):
			_attempt += 1
			_candidate = {}
			continue
		if not SharkPattern.passes_without_flight(_candidate):
			_attempt += 1
			_candidate = {}
			continue
		_accept(_candidate)
		return
	if not _ready and _attempt >= _attempts and _candidate.is_empty():
		_accept(_fallback())


func _next_candidate() -> void:
	if _attempt >= _attempts:
		_accept(_fallback())
		return
	var lanes := SharkPattern.attack_ys()
	var stride := 13 if _overlap else 17
	var scale := 1.0 if _overlap else 1.0 + float(_attempt) * 0.06
	_job = SharkPattern.candidate_begin(_stream + _attempt * stride, _level, lanes, scale, _overlap)


func _fallback() -> Dictionary:
	if _overlap:
		return SharkPattern.overlap_demo(_seed, _level)
	return SharkPattern.make(_seed, _level, _index)


func _accept(pattern: Dictionary) -> void:
	var painted := pattern.duplicate(true)
	if not _overlap:
		SharkPattern.paint(painted, _seed, _index)
	_result = painted
	_ready = true
