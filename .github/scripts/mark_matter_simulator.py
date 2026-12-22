#!/usr/bin/env python3
"""Retag the vendored Matter.framework so the iOS simulator linker accepts it.

Matter.framework is an arm64 device dylib plus a matching .tbd. The unit-test
job rewrites the local checkout only. Device builds keep the original files.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FRAMEWORK = ROOT / "Matter.framework"
BINARY = FRAMEWORK / "Matter"
TBD = FRAMEWORK / "Matter.tbd"
DEVICE_TARGET = '"target":"arm64-ios"'
SIMULATOR_TARGET = '"target":"arm64-ios-simulator"'


def main() -> int:
    if not BINARY.is_file() or not TBD.is_file():
        print(f"error: {FRAMEWORK} is missing the Matter binary or Matter.tbd", file=sys.stderr)
        return 1

    patched = FRAMEWORK / "Matter.sim"
    subprocess.run(
        [
            "vtool",
            "-set-build-version",
            "iossim",
            "14.0",
            "26.1",
            "-replace",
            "-output",
            str(patched),
            str(BINARY),
        ],
        check=True,
    )
    patched.replace(BINARY)

    text = TBD.read_text()
    found = text.count(DEVICE_TARGET)
    if found != 1:
        print(f"error: expected one device target in {TBD}, found {found}", file=sys.stderr)
        return 1
    TBD.write_text(text.replace(DEVICE_TARGET, SIMULATOR_TARGET, 1))

    subprocess.run(["codesign", "--force", "--sign", "-", str(FRAMEWORK)], check=True)
    print(f"Marked {FRAMEWORK} as iOS simulator")
    return 0


if __name__ == "__main__":
    sys.exit(main())
