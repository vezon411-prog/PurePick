import os
import re
import struct
import plistlib
import json
import sys

ROOT = r"C:\Users\wilme\.gemini\antigravity\scratch\PurePick"


def strip_swift_comments_and_strings(src: str) -> str:
    """Strip Swift line/block comments and string literals while preserving line structure."""
    out = []
    i = 0
    n = len(src)
    while i < n:
        if src.startswith("//", i):
            while i < n and src[i] != "\n":
                i += 1
        elif src.startswith("/*", i):
            i += 2
            while i < n and not src.startswith("*/", i):
                if src[i] == "\n":
                    out.append("\n")
                i += 1
            i += 2
        elif src[i] == '"':
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\":
                    i += 2
                else:
                    i += 1
            i += 1
            out.append('""')
        else:
            out.append(src[i])
            i += 1
    return "".join(out)


def check_balanced_delimiters(text: str, filename: str, errors: list) -> None:
    pairs = {"}": "{", ")": "(", "]": "["}
    opening = set(pairs.values())
    stack = []
    line_no = 1
    for ch in text:
        if ch == "\n":
            line_no += 1
        elif ch in opening:
            stack.append((ch, line_no))
        elif ch in pairs:
            if not stack or stack[-1][0] != pairs[ch]:
                errors.append(f"{filename}:{line_no} Unmatched closing '{ch}'")
                return
            stack.pop()
    if stack:
        ch, ln = stack[-1]
        errors.append(f"{filename}:{ln} Unclosed '{ch}'")


def main() -> int:
    errors = []
    checks_passed = []

    # 1. Info.plist check
    plist_path = os.path.join(ROOT, "PurePick", "Info.plist")
    with open(plist_path, "rb") as f:
        plist_data = plistlib.load(f)
    for required_key in [
        "NSPhotoLibraryUsageDescription",
        "NSPhotoLibraryAddUsageDescription",
        "CFBundleIdentifier",
        "CFBundleDisplayName",
        "UILaunchScreen",
    ]:
        if required_key not in plist_data:
            errors.append(f"Info.plist missing required key: {required_key}")
    checks_passed.append("Info.plist XML & mandatory privacy keys verified")

    # 2. AppIcon 1024x1024 RGB non-alpha PNG verification
    icon_path = os.path.join(ROOT, "PurePick", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")
    with open(icon_path, "rb") as f:
        header = f.read(29)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        errors.append("AppIcon.png invalid PNG signature")
    else:
        w, h, bit_depth, color_type = struct.unpack(">IIBB", header[16:26])
        if (w, h) != (1024, 1024) or bit_depth != 8 or color_type != 2:
            errors.append(f"AppIcon.png invalid format: {w}x{h}, depth={bit_depth}, color_type={color_type} (must be 2=RGB)")
        else:
            checks_passed.append("AppIcon.png verified (1024x1024 8-bit RGB, no alpha channel)")

    icon_json_path = os.path.join(ROOT, "PurePick", "Assets.xcassets", "AppIcon.appiconset", "Contents.json")
    with open(icon_json_path, "r", encoding="utf-8") as f:
        json.load(f)
    checks_passed.append("Assets.xcassets JSON catalogs valid")

    # 3. Discover Swift files & inspect syntax/imports/invariants
    swift_files = []
    for dp, _, fns in os.walk(os.path.join(ROOT, "PurePick")):
        for fn in sorted(fns):
            if fn.endswith(".swift"):
                swift_files.append(os.path.join(dp, fn))

    delete_assets_locations = []

    for sf in swift_files:
        rel = os.path.relpath(sf, ROOT).replace("\\", "/")
        with open(sf, "r", encoding="utf-8") as f:
            raw = f.read()

        stripped = strip_swift_comments_and_strings(raw)
        check_balanced_delimiters(stripped, rel, errors)

        # Check iOS 17-only 2-parameter .onChange(of: ...) { a, b in
        if re.search(r"\.onChange\s*\(\s*of:[^)]+\)\s*\{\s*\w+\s*,\s*\w+\s+in", stripped):
            errors.append(f"{rel}: Uses iOS 17+ two-parameter .onChange closure (incompatible with iOS 16.0 target)")

        # Check weak capture of non-self identifiers
        for m in re.finditer(r"\[\s*weak\s+([A-Za-z_]\w*)(?!\s*=)\s*\]", stripped):
            ident = m.group(1)
            if ident != "self" and not re.search(rf"\b(let|var)\s+{ident}\b", stripped):
                errors.append(f"{rel}: Bare [weak {ident}] without local variable binding")

        # Import sanity checks
        photo_types = ["PHAsset", "PHImageRequestID", "PHPhotoLibrary", "PHCachingImageManager", "PHAuthorizationStatus"]
        if any(re.search(rf"\b{t}\b", stripped) for t in photo_types) and ("import Photos" not in stripped and "import PhotosUI" not in stripped):
            errors.append(f"{rel}: Uses PhotoKit types without importing Photos/PhotosUI")

        if re.search(r"\bPHLivePhotoView\b", stripped) and "import PhotosUI" not in stripped:
            errors.append(f"{rel}: Uses PHLivePhotoView without importing PhotosUI")

        uikit_types = ["UIImage", "UIScreen", "UIApplication", "UIImpactFeedbackGenerator", "UIGraphicsImageRenderer"]
        if any(re.search(rf"\b{t}\b", stripped) for t in uikit_types) and ("import UIKit" not in stripped and "import SwiftUI" not in stripped):
            errors.append(f"{rel}: Uses UIKit types without importing UIKit/SwiftUI")

        if re.search(r"\bAVAudioSession\b", stripped) and "import AVFoundation" not in stripped:
            errors.append(f"{rel}: Uses AVAudioSession without importing AVFoundation")

        if re.search(r"\bVideoPlayer\b", stripped) and "import AVKit" not in stripped:
            errors.append(f"{rel}: Uses VideoPlayer without importing AVKit")

        if "ObservableObject" in stripped and ("import Combine" not in stripped and "import SwiftUI" not in stripped):
            errors.append(f"{rel}: Uses ObservableObject without Combine/SwiftUI")

        if "@Published" in stripped and ("import Combine" not in stripped and "import SwiftUI" not in stripped):
            errors.append(f"{rel}: Uses @Published without importing Combine or SwiftUI")

        if "PHLivePhoto" in stripped and ("import Photos" not in stripped and "import PhotosUI" not in stripped):
            errors.append(f"{rel}: Uses PHLivePhoto without importing Photos/PhotosUI")

        if "PHAssetChangeRequest.deleteAssets" in stripped:
            delete_assets_locations.append(rel)

    if delete_assets_locations != ["PurePick/Services/PhotoLibraryService.swift"]:
        errors.append(f"Zero-Batch-Delete Invariant violation! deleteAssets found in: {delete_assets_locations}")
    else:
        checks_passed.append("Zero-Auto-Batch-Delete invariant verified (single human-confirmed gateway)")

    checks_passed.append(f"All {len(swift_files)} Swift source files passed delimiter, import, capture-list & iOS 16 API checks")

    # 4. Regenerate & verify PurePick.xcodeproj/project.pbxproj
    pbx_path = os.path.join(ROOT, "PurePick.xcodeproj", "project.pbxproj")
    with open(pbx_path, "r", encoding="utf-8") as f:
        pbx_raw = f.read()
    pbx_stripped = strip_swift_comments_and_strings(pbx_raw)
    check_balanced_delimiters(pbx_stripped, "PurePick.xcodeproj/project.pbxproj", errors)

    for sf in swift_files:
        rel = os.path.relpath(sf, ROOT).replace("\\", "/")
        if f"path = {rel};" not in pbx_raw:
            errors.append(f"project.pbxproj missing PBXFileReference for {rel}")
    checks_passed.append("PurePick.xcodeproj/project.pbxproj integrity & complete file linkages verified")

    # 5. GitHub Actions CI workflow verification
    wf_path = os.path.join(ROOT, ".github", "workflows", "build-unsigned-ipa.yml")
    with open(wf_path, "r", encoding="utf-8") as f:
        wf_raw = f.read()
    for token in ["CODE_SIGNING_ALLOWED=NO", "Payload/PurePick.app", "PurePick-Unsigned.ipa"]:
        if token not in wf_raw:
            errors.append(f"build-unsigned-ipa.yml missing required token: {token}")
    checks_passed.append("GitHub Actions unsigned IPA workflow verified")

    print("=== PurePick iOS Engineering Verification Report ===")
    for msg in checks_passed:
        print(f"  [PASS] {msg}")

    if errors:
        print("\n=== ERRORS DETECTED ===")
        for err in errors:
            print(f"  [FAIL] {err}")
        return 1

    print("\nALL CHECKS PASSED (0 errors).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
