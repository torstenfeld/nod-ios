#!/usr/bin/env python3
"""Turns xtool's generated Xcode project into an App Store build project.

Usage: prepare-xcode-project.py <xtool-tmp-dir> <repo-dir> <build-number> <team-id>

- adds Resources/Assets.xcassets (AppIcon) to the NodApp target and sets the icon name
- signs automatically with the given team
- sets CFBundleVersion, display name, CFBundleIconName and ITSAppUsesNonExemptEncryption in the three Info.plists
"""
import os
import plistlib
import re
import sys
from pathlib import Path


def app_target_block(text: str) -> tuple[int, int]:
    """Start/end of the PBXNativeTarget object for NodApp-App, verified to be an application."""
    # Object IDs are hex or, in xtool's output, quoted names like "xtool:NodApp".
    m = re.search(r'^\t\t(?:\w+|"[^"\n]+") /\* NodApp-App \*/ = \{\n\t\t\tisa = PBXNativeTarget;\n', text, re.M)
    if not m:
        sys.exit("app target NodApp-App not found")
    end = text.index("\n\t\t};", m.end())
    if 'productType = "com.apple.product-type.application";' not in text[m.start():end]:
        sys.exit("NodApp-App is not an application target")
    return m.start(), end


def patch_pbxproj(path: Path, assets_rel: str, team: str) -> None:
    text = path.read_text()
    file_ref, build_file, phase = "A55E7C0000000000000000A1", "A55E7C0000000000000000A2", "A55E7C0000000000000000A3"
    if phase not in text:
        text = text.replace(
            "/* Begin PBXFileReference section */",
            "/* Begin PBXFileReference section */\n"
            f'\t\t{file_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; '
            f'path = "{assets_rel}"; sourceTree = SOURCE_ROOT; }};',
        )
        if "/* Begin PBXBuildFile section */" not in text:
            text = text.replace("/* Begin PBXFileReference section */",
                                "/* Begin PBXBuildFile section */\n/* End PBXBuildFile section */\n\n/* Begin PBXFileReference section */")
        text = text.replace(
            "/* Begin PBXBuildFile section */",
            "/* Begin PBXBuildFile section */\n"
            f"\t\t{build_file} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref} /* Assets.xcassets */; }};",
        )
        resources = (f"\t\t{phase} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
                     f"\t\t\tfiles = (\n\t\t\t\t{build_file} /* Assets.xcassets in Resources */,\n\t\t\t);\n"
                     "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n")
        if "/* Begin PBXResourcesBuildPhase section */" in text:
            text = text.replace("/* Begin PBXResourcesBuildPhase section */",
                                "/* Begin PBXResourcesBuildPhase section */\n" + resources.rstrip("\n"))
        else:
            text = text.replace("/* Begin PBXSourcesBuildPhase section */",
                                "/* Begin PBXResourcesBuildPhase section */\n" + resources
                                + "/* End PBXResourcesBuildPhase section */\n\n/* Begin PBXSourcesBuildPhase section */")
        # Attach the phase to the app target: its own object block, which must be an application target.
        start, end = app_target_block(text)
        phases = text.index("buildPhases = (", start)
        if phases > end:
            sys.exit("app target has no buildPhases")
        insert_at = text.index("\n", phases) + 1
        text = text[:insert_at] + f"\t\t\t\t{phase} /* Resources */,\n" + text[insert_at:]
    start, end = app_target_block(text)
    if f"{phase} /* Resources */" not in text[start:end]:
        sys.exit("asset catalog phase is not attached to the app target")
    text = re.sub(r"(buildSettings = \{\n)", r"\1\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n"
                  rf"\t\t\t\tDEVELOPMENT_TEAM = {team};\n\t\t\t\tCODE_SIGN_STYLE = Automatic;\n", text)
    path.write_text(text)


def patch_plist(path: Path, build: str, display: str | None, app: bool) -> None:
    with path.open("rb") as f:
        data = plistlib.load(f)
    data["CFBundleVersion"] = build
    if display:
        data["CFBundleDisplayName"] = display
    if app:
        data.pop("CFBundleIconFile", None)
        data["CFBundleIconName"] = "AppIcon"
        data["ITSAppUsesNonExemptEncryption"] = False
    with path.open("wb") as f:
        plistlib.dump(data, f)


def main() -> None:
    tmp, repo, build, team = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4]
    patch_pbxproj(tmp / "NodApp.xcodeproj" / "project.pbxproj",
                  os.path.relpath(repo / "Resources" / "Assets.xcassets", tmp), team)
    with (repo / "NodApp-Info.plist").open("rb") as f:
        display = plistlib.load(f).get("CFBundleDisplayName")
    patch_plist(tmp / "NodApp" / "Info.plist", build, display, app=True)
    for ext in ("NodShare", "NodWidget"):
        patch_plist(tmp / ext / "Info.plist", build, None, app=False)
    print("prepared", tmp)


if __name__ == "__main__":
    main()
