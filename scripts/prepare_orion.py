"""Supply the same pinned Orion binary for Eevee 7.6 IPA and DEB builds."""
import hashlib
from pathlib import Path
import subprocess
import sys

# These are the arm64 Orion 1.0.2 files used by Cyan in upstream IPA builds.
ORION = ("https://raw.githubusercontent.com/asdfzxcvbn/pyzule-rw/"
         "740d3716dcd98c20c000f12cdb88f1f0b2a533a4/cyan/extras/Orion.framework/")
LICENSE = ("https://raw.githubusercontent.com/theos/orion/"
           "f9a1b2d194849da9d4769ed08526d985fdaf1f0c/LICENSE.md")


def fetch(url, dest, digest):
    subprocess.run(["curl", "-fsSL", "--proto", "=https", "--retry", "3",
                    "--max-time", "50", url, "-o", dest], check=True)
    if hashlib.sha256(dest.read_bytes()).hexdigest() != digest:
        raise SystemExit(f"Checksum mismatch for {dest.name}")


def prepare(build):
    orion = build / "Orion.framework"
    orion.mkdir()
    fetch(ORION + "Orion", orion / "Orion",
          "290889165a4d156a41ed29c88015083e40b5101153e52fa462f2a25d4942a4e8")
    fetch(ORION + "Info.plist", orion / "Info.plist",
          "b3b9ce166f994293d94ed46a81476df2c78db7c25cf076d29571721aaceeb375")
    fetch(LICENSE, build / "Orion.txt",
          "5afa9b37c934d452ecd7d3c184367657f279149add82a6d62b0ca23490b116a4")
    (orion / "Orion").chmod(0o755)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
