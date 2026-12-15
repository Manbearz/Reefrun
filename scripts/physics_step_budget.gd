class_name PhysicsStepBudget
extends Object

# Godot's default catch-up allowance. A swim must not adopt a lower cap left
# behind by a rewarded ad or a focus loss. One rendered frame may still run a
# single step so a long background does not replay a backlog.
const MIN_STEPS := 8


static func adopt(engine_cap: int) -> int:
	return maxi(engine_cap, MIN_STEPS)
