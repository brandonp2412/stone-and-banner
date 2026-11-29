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
    for apk in apks:
        abi = apk.stem.removeprefix("stone-and-banner-android-")
        badging = subprocess.check_output([aapt, "dump", "badging", apk], text=True)
        version_code = re.search(r"^package: .*?versionCode='([0-9]+)'", badging, re.M)
        if not version_code:
            raise ValueError(f"Missing versionCode in {apk}")
        with apk.open("rb") as stream:
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
        assets[abi] = {
            "file": apk.name,
            "versionCode": int(version_code[1]),
            "size": apk.stat().st_size,
            "sha256": digest.hexdigest(),
        }
    output.write_text(json.dumps({"apks": assets}, indent=2) + "\n")


if __name__ == "__main__":
    main()
