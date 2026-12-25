extends RefCounted

# Temporary TestFlight Daily status report.
# Disabled for the production release candidate. The Settings entry stays hidden.
const ENABLED := false


static func enabled() -> bool:
	return ENABLED
