"""Validate ReefRun's explicit rewarded-ad mode. Does not request an ad."""

import argparse
import io
import pathlib
import re
import struct
import sys
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]
ANDROID_APP_ID = "ca-app-pub-5190108736982657~2452653885"
IOS_APP_ID = "ca-app-pub-5190108736982657~5175195159"
ANDROID_TEST_UNIT = "ca-app-pub-3940256099942544/5224354917"
IOS_TEST_UNIT = "ca-app-pub-3940256099942544/1712485313"
ANDROID_LIVE_UNIT = "ca-app-pub-5190108736982657/3355591884"
IOS_LIVE_UNIT = "ca-app-pub-5190108736982657/2549031818"


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def const_string(source: str, name: str) -> str:
    match = re.search(rf'const {name} := "([^"]*)"', source)
    if match is None:
        fail(f"{name} was not found.")
    return match.group(1)


def check_source(platform: str, mode: str) -> tuple[str, str]:
    if platform not in ("ios", "android"):
        fail("Pass --platform ios or --platform android. One mode no longer applies to both stores.")
    if mode not in ("test", "production", "diagnostic"):
        fail(f"Unsupported ad mode {mode!r}. Use test, production, or diagnostic.")
    build = (ROOT / "scripts/ads/ad_build_mode.gd").read_text(encoding="utf-8")
    ads = (ROOT / "scripts/ads/ad_config.gd").read_text(encoding="utf-8")
    project = (ROOT / "project.godot").read_text(encoding="utf-8")
    ios_mode = const_string(build, "IOS_MODE")
    android_mode = const_string(build, "ANDROID_MODE")
    ios_marker = const_string(build, "IOS_OUTPUT_MARKER")
    android_marker = const_string(build, "ANDROID_OUTPUT_MARKER")
    if ios_mode not in ("test", "production", "diagnostic") or android_mode not in ("test", "production", "diagnostic"):
        fail("IOS_MODE and ANDROID_MODE must be test, production, or diagnostic.")
    if ios_marker != f"REEFRUN_IOS_AD_MODE={ios_mode}":
        fail(f"IOS_OUTPUT_MARKER is {ios_marker!r}.")
    if android_marker != f"REEFRUN_ANDROID_AD_MODE={android_mode}":
        fail(f"ANDROID_OUTPUT_MARKER is {android_marker!r}.")
    packed = ios_mode if platform == "ios" else android_mode
    marker = ios_marker if platform == "ios" else android_marker
    if mode == "production" and (ios_mode != "production" or android_mode != "production"):
        fail(
            "A production export requires both IOS_MODE and ANDROID_MODE to be production. "
            f"iOS is {ios_mode!r} and Android is {android_mode!r}."
        )
    if mode == "diagnostic" and platform == "ios" and android_mode != "production":
        fail(
            "An iOS diagnostic export requires ANDROID_MODE to stay production. "
            f"It is {android_mode!r}."
        )
    if mode == "diagnostic" and platform == "android" and ios_mode != "production":
        fail(
            "An Android diagnostic export requires IOS_MODE to stay production. "
            f"It is {ios_mode!r}."
        )
    if mode != packed:
        fail(
            f"The {platform} workflow was started in {mode!r}, but "
            f"scripts/ads/ad_build_mode.gd says {packed!r}. Refusing to build."
        )
    if "const MODE :=" in build:
        fail("Remove the old shared MODE. Ads are selected per platform.")
    selector = ads.split("static func rewarded_unit_for", 1)[-1].split("static func rewarded_unit_id", 1)[0]
    if 'normalize_mode(mode) != "production"' not in selector or "return test_unit" not in selector:
        fail("Test mode must return the Google test rewarded unit.")
    if "is_google_test_rewarded_unit(production)" not in selector:
        fail("Production mode must refuse a Google sample rewarded unit.")
    if "mode_for_platform" not in ads:
        fail("ad_config.gd must select the rewarded unit from the platform mode.")
    for required in (
        ANDROID_TEST_UNIT,
        IOS_TEST_UNIT,
        ANDROID_LIVE_UNIT,
        IOS_LIVE_UNIT,
        ANDROID_APP_ID,
        IOS_APP_ID,
    ):
        if required not in ads:
            fail(f"ad_config.gd is missing {required}.")
    if f'general/android/app_id="{ANDROID_APP_ID}"' not in project:
        fail("project.godot is missing the production Android AdMob app id.")
    if f'general/ios/app_id="{IOS_APP_ID}"' not in project:
        fail("project.godot is missing the production iOS AdMob app id.")
    selected = ""
    if platform == "ios" and packed == "production":
        selected = IOS_LIVE_UNIT
    elif platform == "ios" and packed in ("test", "diagnostic"):
        selected = IOS_TEST_UNIT
    elif platform == "android" and packed in ("test", "diagnostic"):
        selected = ANDROID_TEST_UNIT
    elif platform == "android" and packed == "production":
        selected = ANDROID_LIVE_UNIT
    if platform == "ios" and packed == "diagnostic":
        if IOS_LIVE_UNIT not in ads:
            fail("Diagnostic mode removed the production rewarded unit from ad_config.gd.")
        print(
            "Diagnostic iOS mode selects Google's official rewarded test unit. "
            f"Production unit {IOS_LIVE_UNIT} remains configured and is not requested."
        )
        check_diagnostic_cannot_release()
    if platform == "android" and packed == "diagnostic":
        if ANDROID_LIVE_UNIT not in ads:
            fail("Diagnostic mode removed the production Android rewarded unit from ad_config.gd.")
        print(
            "Diagnostic Android mode selects Google's official rewarded test unit. "
            f"Production unit {ANDROID_LIVE_UNIT} remains configured and is not requested."
        )
    print(
        f"{platform} ad mode is {packed}. Android mode is {android_mode}. "
        f"iOS mode is {ios_mode}. Selected rewarded unit is {selected}."
    )
    return marker, selected


def check_diagnostic_cannot_release() -> None:
    workflow = ROOT / ".github" / "workflows" / "ios-build.yml"
    text = workflow.read_text(encoding="utf-8")
    for banned in ("submit-for-review", "submit_for_review", "appStoreVersionSubmissions"):
        if banned in text:
            fail(f"Diagnostic mode refuses App Store review submission ({banned}).")
    if "xcrun altool --upload-app" not in text:
        fail("The iOS workflow no longer has its TestFlight upload command.")
    print("Diagnostic channel is internal TestFlight. This workflow does not submit for App Store review.")


def check_manifest(text: str) -> None:
    if ANDROID_APP_ID not in text:
        fail("The exported Android manifest does not contain the production AdMob app id.")
    if "com.google.android.gms.permission.AD_ID" not in text:
        fail("The exported Android manifest does not declare com.google.android.gms.permission.AD_ID.")
    if "android.permission.INTERNET" not in text:
        fail("The exported Android manifest does not declare android.permission.INTERNET.")


def package_files(path: pathlib.Path) -> list[pathlib.Path]:
    if path.is_file():
        return [path]
    if not path.is_dir():
        fail(f"Build output was not found: {path}")
    found = [
        item
        for item in path.rglob("*")
        if item.is_file() and item.suffix.lower() in {".pck", ".apk", ".aab", ".ipa"}
    ]
    if not found:
        fail(f"No exported pck, apk, aab, or ipa was found under {path}.")
    return found


def forbidden_markers(marker: str) -> list[str]:
    ios = (
        "REEFRUN_IOS_AD_MODE=test",
        "REEFRUN_IOS_AD_MODE=production",
        "REEFRUN_IOS_AD_MODE=diagnostic",
    )
    android = (
        "REEFRUN_ANDROID_AD_MODE=test",
        "REEFRUN_ANDROID_AD_MODE=production",
        "REEFRUN_ANDROID_AD_MODE=diagnostic",
    )
    if marker in ios:
        return [item for item in ios if item != marker]
    if marker in android:
        return [item for item in android if item != marker]
    fail(f"Unrecognized ad-mode marker {marker!r}.")


def check_packages(paths: list[str], marker: str, unit: str) -> None:
    blocked = forbidden_markers(marker)
    marker_bytes = marker.encode("utf-8")
    unit_bytes = unit.encode("utf-8")
    production_unit = ANDROID_LIVE_UNIT if marker.startswith("REEFRUN_ANDROID_AD_MODE=") else IOS_LIVE_UNIT
    production_bytes = production_unit.encode("utf-8")
    saw_marker = False
    saw_unit = False
    saw_production_constant = False
    parsed_pack = False
    for raw in paths:
        for package in package_files(pathlib.Path(raw)):
            blob = package.read_bytes()
            scripts, pack_count = script_text(package, blob)
            if pack_count:
                parsed_pack = True
            haystack = scripts if pack_count else blob
            for wrong in blocked:
                if wrong.encode("utf-8") in haystack:
                    fail(f"{package} contains {wrong}, which does not match this build.")
            if marker_bytes in haystack:
                saw_marker = True
                print(f"Found {marker} in {package}.")
            if unit_bytes and unit_bytes in haystack:
                saw_unit = True
                print(f"Found rewarded unit {unit} in {package}.")
            if production_bytes in haystack:
                saw_production_constant = True
    if not parsed_pack:
        fail("No Godot pack could be read from the exported package.")
    if not saw_marker:
        fail(
            "The exported package does not contain "
            f"{marker}. Compressed Godot scripts were read with zstandard. "
            "Refusing to ship an ad mode that cannot be verified."
        )
    if unit and parsed_pack and not saw_unit:
        fail(f"The exported scripts do not contain rewarded unit {unit}.")
    if marker.endswith("=diagnostic") and parsed_pack and not saw_production_constant:
        fail("The diagnostic export dropped the production rewarded unit constant.")
    if marker.endswith("=diagnostic") and saw_production_constant:
        print(f"Production unit {production_unit} is still in the export and is not the selected unit.")


PACK_SPARSE_BUNDLE = 1 << 2


def script_text(package: pathlib.Path, blob: bytes) -> tuple[bytes, int]:
    # Godot 4.7 Android exports keep the pack directory in assets.sparsepck and
    # store each script as its own zip entry. The directory offsets are not file data.
    sparse_text, sparse_count = read_sparse_scripts(blob)
    if sparse_count:
        return sparse_text, sparse_count
    chunks = []
    packs = 0
    for candidate in iter_blobs(package, blob):
        text, count = read_pack(candidate)
        if count:
            packs += count
            chunks.append(text)
    return b"\n".join(chunks), packs


def read_sparse_scripts(blob: bytes) -> tuple[bytes, int]:
    if blob[:2] != b"PK":
        return b"", 0
    try:
        archive = zipfile.ZipFile(io.BytesIO(blob))
    except zipfile.BadZipFile:
        return b"", 0
    names = set(archive.namelist())
    sparse_names = [name for name in names if name.endswith(".sparsepck")]
    if not sparse_names:
        return b"", 0
    out = bytearray()
    found = 0
    for sparse_name in sparse_names:
        header = archive.read(sparse_name)
        if len(header) < 24 or not header.startswith(b"GDPC"):
            continue
        flags = struct.unpack_from("<I", header, 20)[0]
        if not flags & PACK_SPARSE_BUNDLE:
            continue
        base = sparse_name.rsplit("/", 1)[0] if "/" in sparse_name else ""
        for path in pack_script_paths(header):
            relative = path.decode("utf-8", "replace")
            if relative.startswith("res://"):
                relative = relative[6:]
            candidates = [relative, f"assets/{relative}"]
            if base:
                candidates.insert(0, f"{base}/{relative}")
            data = b""
            for candidate in candidates:
                if candidate in names:
                    data = archive.read(candidate)
                    break
            if not data:
                fail(f"Sparse pack {sparse_name} lists {relative}, but that script is missing from the package.")
            found += 1
            if data.startswith(b"GDSC"):
                out.extend(decompress_gdsc(data))
            else:
                out.extend(data)
            out.extend(b"\n")
    return bytes(out), found


def pack_script_paths(blob: bytes) -> list[bytes]:
    if len(blob) < 40 or not blob.startswith(b"GDPC"):
        return []
    version = struct.unpack_from("<I", blob, 4)[0]
    if version < 2:
        return []
    _file_base, dir_offset = struct.unpack_from("<QQ", blob, 24)
    if dir_offset <= 0 or dir_offset + 4 > len(blob):
        return []
    count = struct.unpack_from("<I", blob, dir_offset)[0]
    if count <= 0 or count > 100000:
        return []
    cursor = dir_offset + 4
    paths = []
    for _ in range(count):
        if cursor + 4 > len(blob):
            return []
        length = struct.unpack_from("<I", blob, cursor)[0]
        cursor += 4
        if length > 4096 or cursor + length + 36 > len(blob):
            return []
        path = blob[cursor:cursor + length].split(b"\x00", 1)[0]
        cursor += length + 16 + 16 + 4
        if path.endswith(b".gdc") or path.endswith(b".gd"):
            paths.append(path)
    return paths


def iter_blobs(package: pathlib.Path, blob: bytes):
    yield blob
    payloads = [blob]
    if blob[:2] == b"PK" or package.suffix.lower() in {".ipa", ".apk", ".aab", ".zip"}:
        try:
            archive = zipfile.ZipFile(io.BytesIO(blob))
        except zipfile.BadZipFile:
            archive = None
        if archive is not None:
            payloads = []
            for info in archive.infolist():
                if info.is_dir() or info.file_size <= 0 or info.file_size > 80_000_000:
                    continue
                payloads.append(archive.read(info))
    for payload in payloads:
        start = 0
        while True:
            found = payload.find(b"GDPC", start)
            if found < 0:
                break
            yield payload[found:]
            start = found + 4


def read_pack(blob: bytes) -> tuple[bytes, int]:
    if len(blob) < 40 or not blob.startswith(b"GDPC"):
        return b"", 0
    version = struct.unpack_from("<I", blob, 4)[0]
    if version < 2:
        return b"", 0
    flags = struct.unpack_from("<I", blob, 20)[0]
    if flags & PACK_SPARSE_BUNDLE:
        return b"", 0
    file_base, dir_offset = struct.unpack_from("<QQ", blob, 24)
    if dir_offset <= 0 or dir_offset + 4 > len(blob):
        return b"", 0
    count = struct.unpack_from("<I", blob, dir_offset)[0]
    if count <= 0 or count > 100000:
        return b"", 0
    cursor = dir_offset + 4
    out = bytearray()
    found = 0
    for _ in range(count):
        if cursor + 4 > len(blob):
            return b"", 0
        length = struct.unpack_from("<I", blob, cursor)[0]
        cursor += 4
        if length > 4096 or cursor + length + 36 > len(blob):
            return b"", 0
        path = blob[cursor:cursor + length].split(b"\x00", 1)[0]
        cursor += length
        offset, size = struct.unpack_from("<QQ", blob, cursor)
        cursor += 16 + 16 + 4
        if not path.endswith(b".gdc") and not path.endswith(b".gd"):
            continue
        absolute = file_base + offset
        if size <= 0 or size > 20_000_000 or absolute + size > len(blob):
            continue
        chunk = blob[absolute:absolute + size]
        found += 1
        if chunk.startswith(b"GDSC"):
            out.extend(decompress_gdsc(chunk))
        else:
            out.extend(chunk)
        out.extend(b"\n")
    return bytes(out), found


def decompress_gdsc(chunk: bytes) -> bytes:
    if len(chunk) < 16 or not chunk.startswith(b"GDSC"):
        return b""
    try:
        import zstandard
    except ImportError:
        fail("Reading the exported scripts requires zstandard. Install it with python3 -m pip install zstandard.")
    raw_size = struct.unpack_from("<I", chunk, 8)[0]
    if raw_size <= 0 or raw_size > 20_000_000:
        fail("A compressed Godot script has an unexpected size.")
    try:
        return zstandard.ZstdDecompressor().decompress(chunk[12:], max_output_size=raw_size + 64)
    except zstandard.ZstdError as exc:
        fail(f"Could not decompress a Godot script: {exc}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--platform", required=True, choices=("ios", "android"))
    parser.add_argument("--mode", default="test")
    parser.add_argument("--manifest", action="append", default=[])
    parser.add_argument("--manifest-file", action="append", default=[])
    parser.add_argument("--package", action="append", default=[])
    parser.add_argument("--distribution", default="", choices=("", "testflight", "app-store"))
    args = parser.parse_args()
    mode = (args.mode or "test").strip().lower()
    if mode == "":
        mode = "test"
    if mode == "diagnostic" and args.distribution == "app-store":
        fail(
            "A diagnostic iOS build cannot be submitted for App Store release. "
            "Upload it to internal TestFlight only."
        )
    marker, selected = check_source(args.platform, mode)
    if mode == "diagnostic" and args.distribution == "testflight":
        print(f"TestFlight upload will request rewarded unit {selected}.")
    for manifest in args.manifest:
        check_manifest(manifest)
    for manifest_path in args.manifest_file:
        check_manifest(pathlib.Path(manifest_path).read_text(encoding="utf-8", errors="replace"))
    if args.package:
        check_packages(args.package, marker, selected)


if __name__ == "__main__":
    main()
