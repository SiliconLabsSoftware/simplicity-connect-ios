#!/usr/bin/env python3
"""Mark Realm 4.3.2's arm64 device objects as an iOS simulator slice.

Xcode 27 simulators are arm64-only. Realm 4.3.2 ships a single arm64 slice
built for the device, so the linker rejects it for the simulator. This rewrites
that slice in the local Pods tree after `pod install`.

The rewritten archive is not valid for device builds. Run it only in the
simulator test job.
"""

from __future__ import annotations

import argparse
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
LC_SYMTAB = 0x2
LC_SEGMENT_64 = 0x19
LC_VERSION_MIN_IPHONEOS = 0x25
LC_DATA_IN_CODE = 0x29
LC_LINKER_OPTIMIZATION_HINT = 0x2E
LC_BUILD_VERSION = 0x32
PLATFORM_IOSSIMULATOR = 7
SECTION_TYPE_MASK = 0xFF
ZEROFILL_TYPES = {0x1, 0xC, 0x12}
# build_version_command is 8 bytes larger than version_min_command.
HEADER_GROWTH = 8


def _u32(data: bytes, offset: int) -> int:
    return struct.unpack_from("<I", data, offset)[0]


def _pack_u32(value: int) -> bytes:
    return struct.pack("<I", value)


def _shift_u32(blob: bytearray, offset: int) -> None:
    value = _u32(blob, offset)
    if value:
        struct.pack_into("<I", blob, offset, value + HEADER_GROWTH)


def _shift_u64(blob: bytearray, offset: int) -> None:
    value = struct.unpack_from("<Q", blob, offset)[0]
    struct.pack_into("<Q", blob, offset, value + HEADER_GROWTH)


def _update_segment(command: bytes) -> bytes:
    blob = bytearray(command)
    _shift_u64(blob, 32)  # vmsize
    _shift_u64(blob, 40)  # fileoff
    _shift_u64(blob, 48)  # filesize
    nsects = _u32(blob, 64)
    section = 72
    for _ in range(nsects):
        flags = _u32(blob, section + 64)
        if (flags & SECTION_TYPE_MASK) not in ZEROFILL_TYPES:
            _shift_u32(blob, section + 48)  # offset
        _shift_u32(blob, section + 56)  # reloff
        section += 80
    return bytes(blob)


def _build_version(minos: int, sdk: int) -> bytes:
    return struct.pack(
        "<IIIIII",
        LC_BUILD_VERSION,
        24,
        PLATFORM_IOSSIMULATOR,
        minos << 16,
        sdk << 16,
        0,
    )


def _update_linkedit(command: bytes) -> bytes:
    blob = bytearray(command)
    _shift_u32(blob, 8)  # dataoff
    return bytes(blob)


def _update_symtab(command: bytes) -> bytes:
    blob = bytearray(command)
    _shift_u32(blob, 8)  # symoff
    _shift_u32(blob, 16)  # stroff
    return bytes(blob)


def patch_object(data: bytes, minos: int = 12, sdk: int = 17) -> bytes:
    if len(data) < 32 or _u32(data, 0) != MH_MAGIC_64 or _u32(data, 4) != CPU_TYPE_ARM64:
        raise ValueError("expected an arm64 Mach-O object")

    ncmds = _u32(data, 16)
    offset = 32
    commands: list[bytes] = []
    replaced = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, offset)
        raw = data[offset : offset + cmdsize]
        if cmd == LC_SEGMENT_64:
            commands.append(_update_segment(raw))
        elif cmd == LC_VERSION_MIN_IPHONEOS:
            commands.append(_build_version(minos, sdk))
            replaced = True
        elif cmd in (LC_DATA_IN_CODE, LC_LINKER_OPTIMIZATION_HINT):
            commands.append(_update_linkedit(raw))
        elif cmd == LC_SYMTAB:
            commands.append(_update_symtab(raw))
        else:
            commands.append(raw)
        offset += cmdsize

    if not replaced:
        raise ValueError("object has no LC_VERSION_MIN_IPHONEOS command")

    program = data[offset:]
    edited = b"".join(commands)
    header = bytearray(data[:32])
    struct.pack_into("<I", header, 20, len(edited))
    return bytes(header) + edited + program


def _run(cmd: list[str], cwd: Path | None = None) -> None:
    subprocess.run(cmd, cwd=cwd, check=True)


def _archive_objects(archive: bytes) -> list[tuple[str, bytes]]:
    if not archive.startswith(b"!<arch>\n"):
        raise ValueError("expected a BSD ar archive")
    offset = 8
    members: list[tuple[str, bytes]] = []
    while offset + 60 <= len(archive):
        header = archive[offset : offset + 60]
        if not header.strip(b"\x00 "):
            break
        name = header[:16]
        size = int(header[48:58])
        offset += 60
        body = archive[offset : offset + size]
        offset += size + (size & 1)
        if name.startswith(b"#1/"):
            name_len = int(name[3:])
            real_name = body[:name_len].split(b"\x00", 1)[0].decode()
            body = body[name_len:]
        else:
            real_name = name.decode().strip()
        if real_name.endswith(".o"):
            members.append((real_name, body))
    return members


def patch_archive(library: Path) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        thin = root / "realm-arm64.a"
        patched = root / "realm-arm64-sim.a"
        objects = root / "objects"
        objects.mkdir()
        _run(["lipo", "-thin", "arm64", str(library), "-output", str(thin)])
        written: list[Path] = []
        for index, (name, body) in enumerate(_archive_objects(thin.read_bytes())):
            path = objects / f"{index:04d}-{Path(name).name}"
            path.write_bytes(patch_object(body))
            written.append(path)
        if not written:
            raise ValueError(f"no arm64 objects found in {library}")
        _run(["libtool", "-static", "-o", str(patched), *map(str, written)])
        replacement = root / "librealmcore-ios.a"
        _run(["lipo", str(library), "-replace", "arm64", str(patched), "-output", str(replacement)])
        shutil.copyfile(replacement, library)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "library",
        nargs="?",
        default="Pods/Realm/core/librealmcore-ios.a",
        help="Path to Realm's fat librealmcore-ios.a",
    )
    args = parser.parse_args()
    library = Path(args.library)
    if not library.is_file():
        print(f"error: Realm core library not found at {library}", file=sys.stderr)
        return 1
    patch_archive(library)
    print(f"Marked arm64 slice as iOS simulator: {library}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
