"""Describe signed Android release assets for the game's update checker."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path


def main():
    aapt, output, *apks = map(Path, sys.argv[1:])
    assets = {}
    installed_package = "nz.stone_and_banner"
    for apk in apks:
        abi = apk.stem.removeprefix("stone-and-banner-android-")
        badging = subprocess.check_output([aapt, "dump", "badging", apk], text=True)
        package = re.search(
            r"^package: name='([^']+)' versionCode='([0-9]+)'", badging, re.M
        )
        if not package:
            raise ValueError(f"Missing package name or versionCode in {apk}")
        if package[1] != installed_package:
            raise ValueError(
                f"{apk} uses {package[1]}; an in-place update requires {installed_package}"
            )
        with apk.open("rb") as stream:
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
        assets[abi] = {
            "file": apk.name,
            "versionCode": int(package[2]),
            "size": apk.stat().st_size,
            "sha256": digest.hexdigest(),
        }
    output.write_text(json.dumps({"apks": assets}, indent=2) + "\n")


if __name__ == "__main__":
    main()
