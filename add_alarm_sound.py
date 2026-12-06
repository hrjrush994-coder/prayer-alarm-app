#!/usr/bin/env python3
"""Add ios/Runner/alarm.wav to the Runner target's Resources phase so the
notification sound ships inside the app bundle. Idempotent: safe to re-run.

Usage: python3 add_alarm_sound.py
"""
import re
import secrets
import sys
from pathlib import Path

PBXPROJ = Path(__file__).parent / "ios/Runner.xcodeproj/project.pbxproj"


def new_id(existing: set[str]) -> str:
    while True:
        cand = secrets.token_hex(12).upper()
        if cand not in existing:
            return cand


def main() -> int:
    text = PBXPROJ.read_text()
    if "alarm.wav" in text:
        print("alarm.wav already in project.pbxproj — nothing to do.")
        return 0

    existing_ids = set(re.findall(r"\b[0-9A-F]{24}\b", text))
    build_file_id = new_id(existing_ids)
    existing_ids.add(build_file_id)
    file_ref_id = new_id(existing_ids)

    # 1. PBXBuildFile entry (after the Assets.xcassets build file line).
    anchor = "\t\t97C146FE1CF9000F007C117D /* Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = 97C146FD1CF9000F007C117D /* Assets.xcassets */; };\n"
    build_file_line = (
        f"\t\t{build_file_id} /* alarm.wav in Resources */ = "
        f"{{isa = PBXBuildFile; fileRef = {file_ref_id} /* alarm.wav */; }};\n"
    )
    assert anchor in text, "PBXBuildFile anchor not found"
    text = text.replace(anchor, anchor + build_file_line, 1)

    # 2. PBXFileReference entry (after the Info.plist file ref line).
    anchor = "\t\t97C147021CF9000F007C117D /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; };\n"
    file_ref_line = (
        f"\t\t{file_ref_id} /* alarm.wav */ = {{isa = PBXFileReference; "
        f"lastKnownFileType = audio.wav; path = alarm.wav; "
        f"sourceTree = \"<group>\"; }};\n"
    )
    assert anchor in text, "PBXFileReference anchor not found"
    text = text.replace(anchor, anchor + file_ref_line, 1)

    # 3. Add to the Runner group children.
    anchor = "\t\t\t\t97C147021CF9000F007C117D /* Info.plist */,\n"
    assert anchor in text, "Runner group anchor not found"
    text = text.replace(
        anchor,
        anchor + f"\t\t\t\t{file_ref_id} /* alarm.wav */,\n",
        1,
    )

    # 4. Add to the Runner target's Resources build phase (the one whose
    # files list already contains LaunchScreen.storyboard in Resources).
    anchor = "\t\t\t\t97C147011CF9000F007C117D /* LaunchScreen.storyboard in Resources */,\n"
    assert anchor in text, "Resources phase anchor not found"
    text = text.replace(
        anchor,
        anchor + f"\t\t\t\t{build_file_id} /* alarm.wav in Resources */,\n",
        1,
    )

    PBXPROJ.write_text(text)
    print(f"Added alarm.wav to project.pbxproj (ref {file_ref_id}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
