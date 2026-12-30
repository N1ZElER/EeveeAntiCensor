"""Offline regression checks for the manual release jobs. No app or media required."""
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile, ZipInfo

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPTS))
import prepare_eevee as stage
import verify_ipa as ipa
import verify_package as deb

# Synthetic values for the target without a fixed upstream build/UUID.
GENERIC = ipa.SpotifyIdentity("9.2.10", "921001234", "1234abcd" * 4)


class PackagingTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def configure(self, native):
        make = self.root / "Makefile"
        make.write_text("""REPO_SLUG ?= upstream
BRANCH_NAME ?= main
EeveeSpotify_FILES = $(shell find Sources/EeveeSpotify -name '*.swift') $(shell find Sources/EeveeSpotifyC -name '*.m')
EeveeSpotify_SWIFTFLAGS = -Osize
EeveeSpotify_CFLAGS = -Os
EeveeSpotify_FRAMEWORKS = AudioToolbox
""")
        (self.root / "control").write_text(f"""Package: com.eevee.spotify
Name: EeveeSpotify
Version: {stage.EEVEE_VERSION}
Architecture: iphoneos-arm
Description: A tweak to get Spotify Premium for free, just like Spotilife
Maintainer: jaydenjcpy
Depends: firmware (>= 16.1)

""")
        stage.configure_build(self.root, native)
        return make.read_text().splitlines()

    def test_build_flags_are_separate_and_unique(self):
        for native in (True, False):
            with self.subTest(native=native):
                lines = self.configure(native)
                self.assertEqual([x for x in lines if x.startswith("EeveeSpotify_FRAMEWORKS")],
                                 ["EeveeSpotify_FRAMEWORKS = AudioToolbox AVFoundation MediaPlayer CoreMedia Network"])
                self.assertEqual([x for x in lines if x.startswith("EeveeSpotify_LDFLAGS")],
                                 [] if native else ["EeveeSpotify_LDFLAGS += -Xlinker -rpath -Xlinker @executable_path/Frameworks"])
                self.assertEqual(sum("EACBridge" in x for x in lines), 2)

    @unittest.skipUnless(shutil.which("dpkg-deb"), "requires dpkg-deb")
    def test_deb_metadata(self):
        self.configure(True)
        control = (self.root / "control").read_text()
        self.assertNotIn("\n\n", control)
        metadata = self.root / "package/DEBIAN"
        metadata.mkdir(parents=True)
        metadata.chmod(0o755)
        for mode, arch in (("rootless", "iphoneos-arm64"), ("roothide", "iphoneos-arm64e")):
            with self.subTest(arch=arch):
                (metadata / "control").write_text(control.replace("iphoneos-arm", arch))
                package = self.root / f"{arch}.deb"
                subprocess.run(["dpkg-deb", "--root-owner-group", "--build", metadata.parent, package],
                               check=True, stdout=subprocess.DEVNULL)
                self.assertEqual(deb.field(package, "Version"), stage.version().replace("-", "~"))
                self.assertEqual(deb.field(package, "Package"), "com.roylax1337.eeveeanticensor")
                self.assertEqual(deb.field(package, "Conflicts"), "com.eevee.spotify")
                self.assertEqual(deb.field(package, "Architecture"), arch)
                # Only metadata is present, so skip the actual Xcode binary inspection.
                output = self.root / mode
                with patch.object(deb, "verify_tree") as verify_tree:
                    deb.main(package, output, mode)
                    verify_tree.assert_called_once()
                copied, = output.glob("*.deb")
                self.assertIn(arch, copied.name)
                checksum = hashlib.sha256(package.read_bytes()).hexdigest()
                self.assertEqual(copied.with_suffix(".deb.sha256").read_text(),
                                 f"{checksum}  {copied.name}\n")
                with self.assertRaisesRegex(SystemExit, "Unexpected architecture"):
                    deb.main(package, self.root / "wrong", "rootless" if mode == "roothide" else "roothide")

    def test_bundled_orion(self):
        lib = self.root / "Library"
        dylibs = lib / "MobileSubstrate/DynamicLibraries"
        frameworks = lib / "Frameworks"
        orion = frameworks / "EeveeSpotify/Orion.framework"
        proto = frameworks / "EeveeSwiftProtobuf.framework"
        bundle = lib / "Application Support/EeveeSpotify.bundle"
        for folder in (dylibs, orion, proto, bundle / "Licenses"):
            folder.mkdir(parents=True)
        for name in ("Eevee", "Orion", "SwiftProtobuf", "Sources"):
            (bundle / "Licenses" / (name + ".txt")).write_text("fixture")
        for folder in (orion, proto, bundle):
            (folder / "Info.plist").write_bytes(b"fixture")
        (orion / "Orion").write_bytes(b"fixture")
        (proto / "EeveeSwiftProtobuf").write_bytes(b"fixture")
        (dylibs / "KaraokeBackgroundShader.metallib").write_bytes(b"fixture")
        (dylibs / "EeveeSpotify.plist").write_bytes(b"com.spotify.client")
        (dylibs / "EeveeSpotify.dylib").write_bytes(
            b"EACDecodedTrack EACCatalog EACOverlay EACRowState EACOfflineAutomatic "
            b"EACOfflineKeepPlayed EACUsageDisabled com.roylax1337.eac.native")
        with patch.object(deb.subprocess, "run"), patch.object(deb.subprocess, "check_output") as inspect:
            for mode in ("rootless", "roothide"):
                base = "@loader_path/.jbroot/Library/Frameworks" if mode == "roothide" else "@loader_path/../../Frameworks"
                protobuf = base if mode == "roothide" else "@rpath"
                links = f"{protobuf}/EeveeSwiftProtobuf.framework/EeveeSwiftProtobuf\n@rpath/Orion.framework/Orion"
                inspect.side_effect = [links, f"path {base}/EeveeSpotify (offset 12)"]
                deb.verify_tree(self.root, mode)
                inspect.side_effect = [links, "path /Library/Frameworks (offset 12)"]
                with self.assertRaisesRegex(SystemExit, "search path for bundled Orion"):
                    deb.verify_tree(self.root, mode)
            (frameworks / "Orion.framework").mkdir()
            with self.assertRaisesRegex(SystemExit, "one bundled copy"):
                deb.verify_tree(self.root, "rootless")

    def fixture(self, mode="clean", identity=ipa.PROFILE):
        # The input is an inert header with no instructions or audio.
        path = self.root / f"{mode}.ipa"
        files = {}
        commands = [struct.pack("<II", 0x1B, 24) + bytes.fromhex(identity.uuid)] if identity.uuid else []
        if mode != "clean":
            files["EeveeSpotify.dylib"] = (b"EACDecodedTrack EACCatalog EACOverlay EACUsageDisabled "
                                           b"EACOfflineAutomatic EeveePixieUpdateArtistDownloads")
            files["SpotifyAudioProbe.dylib"] = b"fixture"
            if mode == "Patched":
                files["zxPluginsInject.dylib"] = b"fixture"
            for name in files:
                label = ("@rpath/" + name).encode() + b"\0"
                label += b"\0" * (-len(label) % 8)
                commands.append(struct.pack("<6I", 12, 24 + len(label), 24, 0, 0, 0) + label)
            for name in ("EeveeSwiftProtobuf", "Orion", "CydiaSubstrate"):
                files[f"{name}.framework/{name}"] = b"fixture"
        table = b"".join(commands)
        header = struct.pack("<8I", 0xFEEDFACF, 0x100000C, 0, 2, len(commands), len(table), 0, 0)
        with ZipFile(path, "w") as archive:
            archive.writestr(ipa.APP + "Info.plist", plistlib.dumps({
                "CFBundleShortVersionString": identity.version, "CFBundleVersion": identity.build,
                "CFBundleIdentifier": "com.spotify.client",
            }))
            archive.writestr(ipa.APP + "Spotify", header + table)
            for entry, content in files.items():
                archive.writestr(ipa.FRAMEWORKS + entry, content)
        return path

    def test_input_and_output_are_not_interchangeable(self):
        for mode in ("clean", "Patched", "NoPatch"):
            path = self.fixture(mode)
            ipa.verify(path, mode)
            for wrong in {"clean", "Patched", "NoPatch"} - {mode}:
                with self.subTest(mode=mode, wrong=wrong), self.assertRaises(SystemExit):
                    ipa.verify(path, wrong)

    def test_version_selection_and_identity(self):
        for identity in (GENERIC, ipa.PROFILE):
            for mode in ("clean", "Patched", "NoPatch"):
                path = self.fixture(mode, identity)
                self.assertEqual(ipa.verify(path, mode, identity.version), identity)
                other = ipa.PROFILE if identity == GENERIC else GENERIC
                with self.assertRaisesRegex(SystemExit, "Expected Spotify"):
                    ipa.verify(path, mode, other.version)
            for invalid in (identity._replace(build="invalid"), identity._replace(build=other.build),
                            identity._replace(uuid=other.uuid), identity._replace(uuid="0" * 32),
                            identity._replace(uuid=""), identity._replace(version="9.2.8")):
                with self.subTest(invalid=invalid), self.assertRaises(SystemExit):
                    ipa.verify(self.fixture(identity=invalid), "clean")

    def test_both_outputs_must_match_the_same_clean_input(self):
        def run(mode, identity):
            return subprocess.run([sys.executable, SCRIPTS / "verify_ipa.py", self.fixture(mode, identity),
                                   mode, "--identity", self.root / "spotify.json"],
                                  capture_output=True, text=True, timeout=10)

        clean = run("clean", GENERIC)
        self.assertEqual(clean.returncode, 0, clean.stderr)
        for mode in ("Patched", "NoPatch"):
            result = run(mode, GENERIC)
            self.assertEqual(result.returncode, 0, result.stderr)
            for other in (GENERIC._replace(build="921001235"), GENERIC._replace(uuid="abcd1234" * 4),
                          ipa.PROFILE):
                result = run(mode, other)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("changed from the clean input", result.stderr)

    def test_invalid_archive(self):
        symlink = ZipInfo(ipa.APP + "alias")
        symlink.external_attr = 0o120777 << 16
        for unsafe in ("../outside", ipa.APP + "./Spotify", symlink):
            path = self.fixture()
            with ZipFile(path, "a") as archive:
                archive.writestr(unsafe, b"fixture")
            with self.assertRaisesRegex(SystemExit, "Unsafe ZIP path"):
                ipa.verify(path, "clean")
        path = self.fixture("Patched")
        with ZipFile(path, "a") as archive:
            archive.writestr(ipa.APP + "SpotifyAudioProbe.dylib", b"duplicate")
        with self.assertRaisesRegex(SystemExit, "duplicate file"):
            ipa.verify(path, "Patched")

    def test_report_and_relink_sources_match_the_output(self):
        for mode, identity in (("Patched", ipa.PROFILE), ("NoPatch", GENERIC)):
            with self.subTest(mode=mode):
                self.check_report(mode, identity)

    def check_report(self, mode, identity):
        path = self.fixture(mode, identity)
        report = {"source_commit": stage.REV, "pixie_version": "1.5", "spotify_version": identity.version,
                  "spotify_uuid": identity.uuid, "generic": identity == GENERIC,
                  "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
        manifest = path.with_suffix(".build.json")
        manifest.write_text(json.dumps(report))
        with self.assertRaisesRegex(SystemExit, "Missing Pixie relink source"):
            ipa.verify_report(path, identity)
        for member in ("README.md", "NativeDownloads/src/Library/OfflineLibraryCatalog.m",
                       "NativeDownloads/tools/build_eevee_9192.py", "NativeDownloads/vendor/M4A-NOTICES.md"):
            target = path.with_suffix(".relink-sources") / member
            target.parent.mkdir(exist_ok=True, parents=True)
            target.write_bytes(b"fixture")
        if identity == ipa.PROFILE:
            with self.assertRaisesRegex(SystemExit, "Missing Pixie relink source"):
                ipa.verify_report(path, identity)
            profile = path.with_suffix(".relink-sources") / "NativeDownloads/targets/spotify-9.2.2.json"
            profile.parent.mkdir()
            profile.write_bytes(b"fixture")
        ipa.verify_report(path, identity)
        manifest.write_text(json.dumps({**report, "generic": not report["generic"]}))
        with self.assertRaisesRegex(SystemExit, "pinned target"):
            ipa.verify_report(path, identity)
        for field in ("sha256", "source_commit", "pixie_version", "spotify_uuid", "spotify_version"):
            manifest.write_text(json.dumps({**report, field: "wrong"}))
            with self.subTest(field=field), self.assertRaises(SystemExit):
                ipa.verify_report(path, identity)

    def test_input_validation_without_network_or_logging_the_url(self):
        stub = self.root / "curl"
        stub.write_text("""#!/bin/sh
while [ "$#" -gt 1 ]; do
    if [ "$1" = --output ]; then exec cp "$FIXTURE" "$2"; fi
    shift
done
exit 1
""")
        stub.chmod(0o755)
        url = "https://example.invalid/fixture?key=private-value"

        def check(fixture, link, sha, ok, version=""):
            env = dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"],
                       IPA_URL=link, IPA_SHA256=sha, FIXTURE=str(fixture), SPOTIFY_VERSION=version)
            result = subprocess.run(["bash", SCRIPTS / "fetch_ipa.sh", self.root / "download.ipa"],
                                    env=env, capture_output=True, text=True, timeout=15)
            self.assertNotIn("private-value", result.stderr + result.stdout)
            self.assertEqual(result.returncode == 0, ok, result.stderr)

        fixture = self.fixture(identity=GENERIC)
        digest = hashlib.sha256(fixture.read_bytes()).hexdigest().upper()
        for link, sha, ok in [(url, digest, True), (url, "", True), ("", "", False),
                              (url.replace("https:", "http:"), "", False), (url + "\n", "", False),
                              (url, "bad", False), (url, "0" * 64, False)]:
            check(fixture, link, sha, ok)
        legacy = self.fixture(identity=ipa.PROFILE)
        check(legacy, url, "", False)
        check(legacy, url, "", True, "9.2.2")


if __name__ == "__main__":
    unittest.main()
