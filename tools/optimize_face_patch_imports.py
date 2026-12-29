#!/usr/bin/env python3
"""Cap tiny facial sub-part extracted textures (eyelids/lips) to 512px in .png.import.

Preserves all 4 main character BaseColor textures at full 2048x2048 resolution while
reclaiming ~12.5 MB of Android APK size and mobile GPU VRAM from 5 tiny face patches.
"""
import re
import sys
from pathlib import Path

MODELS_DIR = Path(__file__).resolve().parent.parent / "game" / "assets" / "models"
SUBPART_KEYWORDS = ("UpperLid", "Quad_Lips", "Mouth_Quad_Patch")
TARGET_LIMIT = 512


def main() -> int:
    if not MODELS_DIR.is_dir():
        print(f"[ERR] Missing models dir: {MODELS_DIR}")
        return 1

    updated = 0
    for imp in sorted(MODELS_DIR.glob("*.png.import")):
        if not any(k in imp.name for k in SUBPART_KEYWORDS):
            continue
        text = imp.read_text(encoding="utf-8")
        new_text, count = re.subn(
            r"(?m)^process/size_limit=\d+$",
            f"process/size_limit={TARGET_LIMIT}",
            text,
        )
        if count == 0:
            new_text = text.rstrip("\n") + f"\nprocess/size_limit={TARGET_LIMIT}\n"
        if new_text != text:
            imp.write_text(new_text, encoding="utf-8", newline="\n")
            updated += 1
            print(f"  [CAP {TARGET_LIMIT}] {imp.name}")
        else:
            print(f"  [OK  {TARGET_LIMIT}] {imp.name}")

    print(f"optimize_face_patch_imports: updated={updated}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
