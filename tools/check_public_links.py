# Production iOS builds must ship real privacy and support URLs.
# A diagnostic TestFlight build may keep the constants empty.
import argparse
import pathlib
import re
import sys


def constant(text: str, name: str) -> str:
    match = re.search(rf'(?m)^const\s+{name}\s*:=\s*"([^"]*)"', text)
    return match.group(1).strip() if match else ""


def openable(url: str) -> bool:
    if not url.startswith("https://") or len(url) < 12 or " " in url:
        return False
    return url.find("://", 8) < 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("production", "diagnostic"), required=True)
    args = parser.parse_args()
    text = pathlib.Path("scripts/public_links.gd").read_text(encoding="utf-8")
    privacy = constant(text, "PRIVACY_POLICY_URL")
    support = constant(text, "SUPPORT_URL")
    if args.mode == "diagnostic":
        for label, url in (("privacy", privacy), ("support", support)):
            if url and not openable(url):
                print(f"Diagnostic {label} URL is set but is not an https address.")
                return 1
        print("Diagnostic build may ship before the public privacy and support pages exist.")
        return 0
    if not openable(privacy) or not openable(support):
        print("Production build is missing a public https privacy policy URL or support URL.")
        print("Set both constants in scripts/public_links.gd after the lunarent.gg pages exist.")
        return 1
    print("Production privacy and support URLs are present.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
