"""Point one Android checkout at diagnostic mode for an internal APK.

Rewrites only the packed Android mode to "diagnostic". Diagnostic mode still
requests Google's official Android rewarded test unit. The production Android
unit, the iOS mode, and both AdMob app ids stay where they are. The committed
Android mode stays "production". Do not commit this rewrite, and do not upload the
result to Google Play.
"""

import argparse
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MODE_FILE = ROOT / "scripts" / "ads" / "ad_build_mode.gd"
CONFIG_FILE = ROOT / "scripts" / "ads" / "ad_config.gd"
PROJECT_FILE = ROOT / "project.godot"
DEMO_UNIT = "ca-app-pub-3940256099942544/5224354917"
PRODUCTION_UNIT = "ca-app-pub-5190108736982657/3355591884"
ANDROID_APP_ID = "ca-app-pub-5190108736982657~2452653885"
COMMITTED_MODE = 'const ANDROID_MODE := "production"'
DIAGNOSTIC_MODE = 'const ANDROID_MODE := "diagnostic"'
COMMITTED_MARKER = 'const ANDROID_OUTPUT_MARKER := "REEFRUN_ANDROID_AD_MODE=production"'
DIAGNOSTIC_MARKER = 'const ANDROID_OUTPUT_MARKER := "REEFRUN_ANDROID_AD_MODE=diagnostic"'


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--confirm-demo-unit", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if not args.confirm_demo_unit:
        fail("Refusing to change the Android ad mode without --confirm-demo-unit.")
    mode_text = MODE_FILE.read_text(encoding="utf-8")
    config_text = CONFIG_FILE.read_text(encoding="utf-8")
    project_text = PROJECT_FILE.read_text(encoding="utf-8")
    if PRODUCTION_UNIT not in config_text or DEMO_UNIT not in config_text:
        fail("ad_config.gd no longer contains both the production unit and Google's test unit.")
    if f'general/android/app_id="{ANDROID_APP_ID}"' not in project_text:
        fail("project.godot no longer has ReefRun's Android AdMob app id.")
    if 'const IOS_MODE := "production"' not in mode_text:
        fail("IOS_MODE must stay on the committed production selection.")
    if COMMITTED_MODE not in mode_text or COMMITTED_MARKER not in mode_text:
        fail(
            "ANDROID_MODE is not production. The committed source must stay on the "
            "live unit. Refusing to treat another mode as this diagnostic."
        )
    if mode_text.count(COMMITTED_MODE) != 1 or mode_text.count(COMMITTED_MARKER) != 1:
        fail("Expected exactly one Android mode and one Android output marker.")
    rewritten = mode_text.replace(COMMITTED_MODE, DIAGNOSTIC_MODE, 1).replace(
        COMMITTED_MARKER, DIAGNOSTIC_MARKER, 1
    )
    print(f"Diagnostic Android mode selects {DEMO_UNIT}.")
    print(f"Production unit {PRODUCTION_UNIT} remains in ad_config.gd and is not requested.")
    print(f"Android AdMob app id stays {ANDROID_APP_ID}.")
    print("This checkout is an internal diagnostic APK only. Do not commit it or upload it to Google Play.")
    if args.dry_run:
        print("Dry run. No file was written.")
        return
    MODE_FILE.write_text(rewritten, encoding="utf-8", newline="\n")
    print(f"Wrote {MODE_FILE}.")


if __name__ == "__main__":
    main()
