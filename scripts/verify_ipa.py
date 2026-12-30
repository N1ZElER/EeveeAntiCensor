
"""Validate Spotify 9.2.2 IPA input and final EAC packages."""

import argparse
import hashlib
import json
import plistlib
import stat
import struct
from collections import Counter
from pathlib import Path, PurePosixPath
from zipfile import BadZipFile, ZipFile

from prepare_eevee import PIXIE_VERSION, REV

APP = "Payload/Spotify.app/"
FRAMEWORKS = APP + "Frameworks/"
UUID = "bedf0071845d39bbb2d096f9a8095e66"

DYLIB_COMMANDS = {
    0xC, 0x80000018, 0x8000001F,
    0x20, 0x80000023,
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def macho(data):
    require(
        len(data) >= 32 and data[:4] == b"\xcf\xfa\xed\xfe",
        "Expected thin 64-bit Mach-O",
    )

    cpu = struct.unpack_from("<I", data, 4)[0]
    require(cpu == 0x100000C, "Expected arm64")

    count, total = struct.unpack_from("<II", data, 16)
    offset = 32
    end = offset + total

    require(end <= len(data), "Invalid command table")

    links = []
    uuid = None
    encrypted = False

    for _ in range(count):
        require(offset + 8 <= end, "Truncated command")
        cmd, size = struct.unpack_from("<II", data, offset)

        require(
            size >= 8 and offset + size <= end,
            "Invalid load command",
        )

        if cmd in DYLIB_COMMANDS:
            require(size >= 24, "Truncated library command")
            name_offset = struct.unpack_from(
                "<I", data, offset + 8
            )[0]
            require(24 <= name_offset < size, "Invalid library path offset")

            name = data[
                offset + name_offset:offset + size
            ].split(b"\0", 1)[0].decode()

            links.append(name)

        elif cmd == 0x1B:
            require(size == 24 and uuid is None, "Invalid or duplicate UUID")
            uuid = data[offset + 8:offset + 24].hex()

        elif cmd in (0x21, 0x2C):
            require(size >= 20, "Truncated encryption information")
            encrypted = encrypted or bool(
                struct.unpack_from("<I", data, offset + 16)[0]
            )

        offset += size

    require(offset == end, "Invalid command table size")

    return uuid, encrypted, links


def verify(path, mode):
    require(
        mode in ("clean", "Patched", "NoPatch"),
        "Unknown build mode",
    )

    with ZipFile(path) as ipa:
        names = Counter(ipa.namelist())
        require(names[APP + "Info.plist"] == 1 and names[APP + "Spotify"] == 1,
                "Missing or duplicate Spotify executable or Info.plist")
        for item in ipa.infolist():
            name = item.filename
            entry = PurePosixPath(name)
            require(not entry.is_absolute() and ".." not in entry.parts and "\\" not in name
                    and str(entry) == name.rstrip("/") and not stat.S_ISLNK(item.external_attr >> 16),
                    "Unsafe ZIP path")
            if not name.endswith("/"):
                require(names[name] == 1, "Duplicate file in IPA")
        require(ipa.testzip() is None, "Corrupted IPA")
        info = plistlib.loads(ipa.read(APP + "Info.plist"))
        require(isinstance(info, dict), "Invalid Spotify Info.plist")

        require(
            info.get("CFBundleShortVersionString") == "9.2.2",
            "Expected Spotify 9.2.2",
        )

        require(
            str(info.get("CFBundleVersion")) == "920202587",
            "Wrong Spotify build",
        )

        require(
            info.get("CFBundleIdentifier") == "com.spotify.client",
            "Unexpected bundle identifier",
        )

        uuid, encrypted, links = macho(
            ipa.read(APP + "Spotify")
        )

        require(uuid == UUID, "Unsupported Spotify UUID")
        require(not encrypted, "Spotify is encrypted")

        links = Counter(
            link.rsplit("/", 1)[-1] for link in links
        )

        eevee = "EeveeSpotify.dylib"
        probe = "SpotifyAudioProbe.dylib"
        zxp = "zxPluginsInject.dylib"

        if mode == "clean":
            for name in (eevee, probe, zxp):
                require(
                    links[name] == 0
                    and not any(
                        n.rsplit("/", 1)[-1] == name
                        for n in names
                    ),
                    f"Input IPA already contains {name}",
                )
        else:
            for name in (eevee, probe):
                require(
                    links[name] == 1,
                    f"Missing or duplicate link: {name}",
                )
                require(
                    names[FRAMEWORKS + name] == 1 and ipa.getinfo(FRAMEWORKS + name).file_size > 0
                    and sum(n.rsplit("/", 1)[-1] == name for n in names) == 1,
                    f"Missing or duplicate file: {name}",
                )

            expected = int(mode == "Patched")

            require(
                links[zxp] == expected,
                "Unexpected ZXP linkage",
            )

            require(
                names[FRAMEWORKS + zxp] == expected and
                sum(n.rsplit("/", 1)[-1] == zxp for n in names) == expected,
                "Unexpected ZXP file",
            )

            if expected:
                require(ipa.getinfo(FRAMEWORKS + zxp).file_size > 0, "Empty ZXP file")

            for relative in (
                "EeveeSwiftProtobuf.framework/EeveeSwiftProtobuf",
                "Orion.framework/Orion",
                "CydiaSubstrate.framework/CydiaSubstrate",
            ):
                require(
                    names[FRAMEWORKS + relative] == 1 and ipa.getinfo(FRAMEWORKS + relative).file_size > 0,
                    f"Missing framework: {relative}",
                )

            library = ipa.read(FRAMEWORKS + eevee)

            for marker in (
                b"EACDecodedTrack",
                b"EACCatalog",
                b"EACOverlay",
                b"EACUsageDisabled",
                b"EACOfflineAutomatic",
                b"EeveePixieUpdateArtistDownloads",
            ):
                require(
                    marker in library,
                    f"Missing marker: {marker!r}",
                )

            require(
                not any(
                    n.startswith(APP + "Watch/")
                    for n in names
                ),
                "Unexpected Watch app",
            )

    print(f"PASS: {mode}: {path}")


def verify_report(path):
    """Match the pinned upstream report to this exact IPA, not its sibling."""
    path = Path(path)
    report_file = path.with_suffix(".build.json")
    require(report_file.is_file(), "Missing Pixie build report")
    report = json.loads(report_file.read_bytes())
    require(isinstance(report, dict) and report.get("source_commit") == REV and report.get("pixie_version") == PIXIE_VERSION
            and report.get("spotify_version") == "9.2.2" and report.get("spotify_uuid") == UUID,
            "Pixie report does not match the pinned target")
    with path.open("rb") as f:
        require(report.get("sha256") == hashlib.file_digest(f, "sha256").hexdigest(),
                "Pixie report belongs to a different IPA")
    sources = path.with_suffix(".relink-sources")
    for member in ("README.md", "NativeDownloads/targets/spotify-9.2.2.json",
                   "NativeDownloads/tools/build_eevee_9192.py", "NativeDownloads/vendor/M4A-NOTICES.md"):
        file = sources / member
        require(file.is_file() and file.stat().st_size, f"Missing Pixie relink source: {member}")
    print(f"PASS: Pixie report and relink sources: {path.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("mode", choices=("clean", "Patched", "NoPatch"))
    parser.add_argument("--check-report", action="store_true")
    args = parser.parse_args()
    try:
        verify(args.ipa, args.mode)
        if args.check_report:
            verify_report(args.ipa)
    except (OSError, ValueError, RuntimeError, BadZipFile, plistlib.InvalidFileException) as exc:
        parser.error(f"Cannot read IPA or report ({type(exc).__name__})")
