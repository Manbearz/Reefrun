extends RefCounted

# Temporary TestFlight Daily status report.
# Set ENABLED to false, or remove the Settings entry, before App Store submission.
const ENABLED := true


static func enabled() -> bool:
	return ENABLED
