extends SceneTree

# A 400ms stall must be discarded by one single-step frame. The cap may rise
# to 8 only after that frame. Raising it earlier replays eight ticks.
# Godot --headless --path . --script res://tools/test_step_backlog.gd


func _initialize() -> void:
	ProjectSettings.set_setting("network/http_proxy/host", "127.0.0.1")
	ProjectSettings.set_setting("network/http_proxy/port", 9)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	Engine.max_physics_steps_per_frame = 1
	var counter := Counter.new()
	root.add_child(counter)
	var frames := 0
	while not counter.done and frames < 90:
		await process_frame
		frames += 1
	var debt := int(counter.debt_ticks)
	var burst := 0
	for n in counter.opened:
		burst = maxi(burst, int(n))
	var ok := counter.done and debt <= 1 and burst <= 1
	print("[backlog] debt=%d burst=%d samples=%s ok=%s" % [debt, burst, counter.samples, ok])
	counter.queue_free()
	quit(0 if ok else 1)


class Counter extends Node:
	var done := false
	var phase := "warmup"
	var frame_ticks := 0
	var samples: Array = []
	var opened: Array = []
	var debt_ticks := -1

	func _ready() -> void:
		Engine.max_physics_steps_per_frame = 1

	func _physics_process(_delta: float) -> void:
		frame_ticks += 1
		if phase == "block":
			var start := Time.get_ticks_msec()
			while Time.get_ticks_msec() - start < 400:
				pass
			phase = "after_block"

	func _process(_delta: float) -> void:
		samples.append(frame_ticks)
		frame_ticks = 0
		if phase == "warmup" and samples.size() >= 3:
			phase = "block"
			Engine.max_physics_steps_per_frame = 1
		elif phase == "after_block":
			# This process belongs to the stall frame. The large delta is the
			# next physics frame, which still has to run at one step.
			phase = "debt_frame"
		elif phase == "debt_frame":
			debt_ticks = int(samples[samples.size() - 1])
			Engine.max_physics_steps_per_frame = 8
			phase = "opened"
		elif phase == "opened":
			opened.append(int(samples[samples.size() - 1]))
			if opened.size() >= 5:
				done = true
				set_process(false)
				set_physics_process(false)
