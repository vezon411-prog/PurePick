import os
import zlib
import struct
import hashlib

ROOT = r"C:\Users\wilme\.gemini\antigravity\scratch\PurePick"


def write_png_1024(out_path: str) -> None:
    """Generate a 1024x1024 Apple App Store Blue & Liquid Frosted White AppIcon PNG (8-bit RGB, no alpha)."""
    w, h = 1024, 1024
    cx, cy = w / 2.0, h / 2.0
    rows = []

    for y in range(h):
        row = bytearray([0])
        ny = y / 1023.0  # 0 top -> 1 bottom
        cy_norm = (y - cy) / 512.0
        for x in range(w):
            cx_norm = (x - cx) / 512.0
            dist = (cx_norm * cx_norm + cy_norm * cy_norm) ** 0.5

            # Signature Apple App Store sky-to-royal blue vertical gradient (#38A8FF -> #0066FF)
            r = int(56 * (1.0 - ny) + 0 * ny)
            g = int(168 * (1.0 - ny) + 102 * ny)
            b = int(255 * (1.0 - ny) + 255 * ny)

            # Subtle top-center specular highlight
            glow = max(0.0, 1.0 - (((cx_norm) ** 2 + (cy_norm + 0.55) ** 2) ** 0.5) / 1.15)
            r = min(255, int(r + 36 * glow))
            g = min(255, int(g + 32 * glow))

            # Back translucent frosted photo card (tilted/offset slightly up)
            bx, by = abs(cx_norm), abs(cy_norm + 0.08)
            brx, bry = max(0.0, bx - 0.34), max(0.0, by - 0.26)
            in_back_card = (bx <= 0.44 and by <= 0.36) and ((brx * brx + bry * bry) <= 0.10 * 0.10)
            if in_back_card:
                r = int(r * 0.42 + 255 * 0.58)
                g = int(g * 0.42 + 255 * 0.58)
                b = int(b * 0.42 + 255 * 0.58)

            # Foreground crisp pure-white photo card with checkmark/lens accent
            fx, fy = abs(cx_norm), abs(cy_norm - 0.04)
            frx, fry = max(0.0, fx - 0.40), max(0.0, fy - 0.32)
            in_front_card = (fx <= 0.52 and fy <= 0.44) and ((frx * frx + fry * fry) <= 0.12 * 0.12)
            if in_front_card:
                r, g, b = 248, 251, 255
                # Inner Apple-blue sun & mountain minimalist photo glyph
                sun_d = (((cx_norm + 0.18) ** 2 + (cy_norm + 0.12) ** 2) ** 0.5)
                if sun_d <= 0.085:
                    r, g, b = 0, 122, 255
                mtn_y = 0.26 - max(0.0, 0.26 - abs(cx_norm - 0.06) * 0.72)
                if cy_norm >= (0.08 + abs(cx_norm - 0.05) * 0.62) and fy <= 0.34 and fx <= 0.42:
                    r, g, b = 18, 132, 255

            row.extend((r, g, b))
        rows.append(bytes(row))

    raw_data = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)  # 8-bit Truecolor RGB (no alpha)
    png_bytes = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw_data, 6)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(png_bytes)


def uid(seed: str) -> str:
    return hashlib.md5(seed.encode("utf-8")).hexdigest()[:24].upper()


def generate_xcodeproj() -> None:
    assets_dir = os.path.join(ROOT, "PurePick", "Assets.xcassets")
    icon_dir = os.path.join(assets_dir, "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)

    with open(os.path.join(assets_dir, "Contents.json"), "w", encoding="utf-8") as f:
        f.write('{\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n')

    with open(os.path.join(icon_dir, "Contents.json"), "w", encoding="utf-8") as f:
        f.write(
            '{\n  "images" : [\n    {\n      "filename" : "AppIcon.png",\n      "idiom" : "universal",\n      "platform" : "ios",\n      "size" : "1024x1024"\n    }\n  ],\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n'
        )

    write_png_1024(os.path.join(icon_dir, "AppIcon.png"))

    # Discover all Swift files under PurePick/
    swift_rel_paths = []
    src_root = os.path.join(ROOT, "PurePick")
    for dirpath, _, filenames in os.walk(src_root):
        for fn in sorted(filenames):
            if fn.endswith(".swift"):
                rel = os.path.relpath(os.path.join(dirpath, fn), ROOT).replace("\\", "/")
                swift_rel_paths.append(rel)
    swift_rel_paths.sort()

    proj_id = uid("PBXProject_PurePick")
    target_id = uid("PBXNativeTarget_PurePick")
    main_group_id = uid("MainGroup")
    products_group_id = uid("ProductsGroup")
    sources_phase_id = uid("SourcesPhase")
    resources_phase_id = uid("ResourcesPhase")
    frameworks_phase_id = uid("FrameworksPhase")
    app_product_id = uid("PurePick.app")
    proj_cfg_list_id = uid("ProjConfigList")
    proj_dbg_id = uid("ProjDebug")
    proj_rel_id = uid("ProjRelease")
    tgt_cfg_list_id = uid("TargetConfigList")
    tgt_dbg_id = uid("TargetDebug")
    tgt_rel_id = uid("TargetRelease")

    assets_file_ref = uid("FileRef_Assets.xcassets")
    assets_build_file = uid("BuildFile_Assets.xcassets")
    plist_file_ref = uid("FileRef_Info.plist")

    file_refs = []
    build_files = []
    source_build_ids = []

    for rel in swift_rel_paths:
        fref = uid(f"FileRef_{rel}")
        bref = uid(f"BuildFile_{rel}")
        name = os.path.basename(rel)
        file_refs.append((fref, name, rel, "sourcecode.swift"))
        build_files.append((bref, fref, name))
        source_build_ids.append((bref, name))

    pbx_build_file_lines = [
        f"\t\t{bref} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};"
        for bref, fref, name in build_files
    ]
    pbx_build_file_lines.append(
        f"\t\t{assets_build_file} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_file_ref} /* Assets.xcassets */; }};"
    )

    pbx_file_ref_lines = [
        f"\t\t{app_product_id} /* PurePick.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = PurePick.app; sourceTree = BUILT_PRODUCTS_DIR; }};",
        f"\t\t{assets_file_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; name = Assets.xcassets; path = PurePick/Assets.xcassets; sourceTree = \"<group>\"; }};",
        f"\t\t{plist_file_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = Info.plist; path = PurePick/Info.plist; sourceTree = \"<group>\"; }};",
    ]
    for fref, name, rel, ftype in file_refs:
        pbx_file_ref_lines.append(
            f"\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; name = {name}; path = {rel}; sourceTree = \"<group>\"; }};"
        )

    group_children = [
        f"\t\t\t\t{plist_file_ref} /* Info.plist */,",
        f"\t\t\t\t{assets_file_ref} /* Assets.xcassets */,",
    ] + [f"\t\t\t\t{fref} /* {name} */," for fref, name, _, _ in file_refs] + [
        f"\t\t\t\t{products_group_id} /* Products */,"
    ]

    sources_entries = "\n".join([f"\t\t\t\t{bref} /* {name} in Sources */," for bref, name in source_build_ids])

    pbxproj = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(pbx_build_file_lines)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(pbx_file_ref_lines)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{frameworks_phase_id} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{main_group_id} = {{
			isa = PBXGroup;
			children = (
{chr(10).join(group_children)}
			);
			sourceTree = "<group>";
		}};
		{products_group_id} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{app_product_id} /* PurePick.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{target_id} /* PurePick */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {tgt_cfg_list_id} /* Build configuration list for PBXNativeTarget "PurePick" */;
			buildPhases = (
				{sources_phase_id} /* Sources */,
				{frameworks_phase_id} /* Frameworks */,
				{resources_phase_id} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = PurePick;
			productName = PurePick;
			productReference = {app_product_id} /* PurePick.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{proj_id} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1540;
				LastUpgradeCheck = 1540;
			}};
			buildConfigurationList = {proj_cfg_list_id} /* Build configuration list for PBXProject "PurePick" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = zh_CN;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				zh_CN,
				Base,
			);
			mainGroup = {main_group_id};
			productRefGroup = {products_group_id} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{target_id} /* PurePick */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{resources_phase_id} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{assets_build_file} /* Assets.xcassets in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{sources_phase_id} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{sources_entries}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{proj_dbg_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{proj_rel_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				SWIFT_VERSION = 5.0;
			}};
			name = Release;
		}};
		{tgt_dbg_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 7;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = PurePick/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.5.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.purepick.photojudge;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
			}};
			name = Debug;
		}};
		{tgt_rel_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 7;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = PurePick/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.5.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.purepick.photojudge;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{proj_cfg_list_id} /* Build configuration list for PBXProject "PurePick" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{proj_dbg_id} /* Debug */,
				{proj_rel_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{tgt_cfg_list_id} /* Build configuration list for PBXNativeTarget "PurePick" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{tgt_dbg_id} /* Debug */,
				{tgt_rel_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {proj_id} /* Project object */;
}}
"""
    xcodeproj_dir = os.path.join(ROOT, "PurePick.xcodeproj")
    scheme_dir = os.path.join(xcodeproj_dir, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)

    with open(os.path.join(xcodeproj_dir, "project.pbxproj"), "w", encoding="utf-8") as f:
        f.write(pbxproj)

    scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1540"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target_id}"
               BuildableName = "PurePick.app"
               BlueprintName = "PurePick"
               ReferencedContainer = "container:PurePick.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "PurePick.app"
            BlueprintName = "PurePick"
            ReferencedContainer = "container:PurePick.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    with open(os.path.join(scheme_dir, "PurePick.xcscheme"), "w", encoding="utf-8") as f:
        f.write(scheme_xml)

    print(f"Generated AppIcon.png (1024x1024 RGB) and PurePick.xcodeproj with {len(swift_rel_paths)} Swift files.")


if __name__ == "__main__":
    generate_xcodeproj()
