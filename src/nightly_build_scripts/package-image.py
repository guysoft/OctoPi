"""Package a built OctoPi image and record its provenance."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
from zipfile import ZIP_DEFLATED, ZipFile


def sha256(path):
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def package_image(image, package, env):
    target = env["TARGET"]
    if target == "lepotato":
        if image.name != "debian-13-base-arm64+aml-s905x-cc.img" or env["ARCH"] != "arm64":
            raise ValueError(f"Unexpected Le Potato base image: {image.name}")
        stem = "octopi-trixie-arm64-lepotato"
    else:
        # Match a dated Raspberry Pi OS Lite image and capture its OS codename and architecture.
        # Example: 2025-10-01-raspios-trixie-armhf-lite.img
        match = re.fullmatch(r"\d{4}-\d{2}-\d{2}-(?:raspios|raspbian)-([a-z0-9]+)-(armhf|arm64)-lite\.img", image.name)
        if not match or match[2] != target or target != env["ARCH"]:
            raise ValueError(f"Unexpected Raspberry Pi base image: {image.name}")
        stem = f"octopi-{match[1]}-{target}-lite"
    name = f"{stem}-{env['DIST_VERSION']}"
    package.mkdir()
    archive = package / f"{name}.zip"
    with ZipFile(archive, "w", compression=ZIP_DEFLATED, compresslevel=6) as output:
        output.write(image, arcname=f"{name}.img")

    for sidecar in image.parent.glob("ffmpeg-hls-*.tar.gz"):
        if sidecar.is_file():
            shutil.copyfile(sidecar, package / sidecar.name)

    manifest = {
        "version": env["DIST_VERSION"],
        "architecture": env["ARCH"],
        "target": target,
        "octopi_sha": env["GITHUB_SHA"],
        "custompios_sha": env["CUSTOMPIOS_SHA"],
        "base_image": (Path(env["RUNNER_TEMP"]) / "octopi-base.sha256").read_text().strip(),
        "run_id": env["GITHUB_RUN_ID"],
        "run_attempt": env["GITHUB_RUN_ATTEMPT"],
        "archive": archive.name,
        "entry": {
            "description": env["RPI_IMAGER_DESCRIPTION"],
            "icon": env["RPI_IMAGER_ICON"],
            "extract_sha256": sha256(image),
            "extract_size": image.stat().st_size,
            "image_download_sha256": sha256(archive),
            "image_download_size": archive.stat().st_size,
            "init_format": "systemd",
        },
    }
    base_source = Path(env["RUNNER_TEMP"]) / "octopi-base-source.json"
    if target == "lepotato":
        manifest["base_image_source"] = json.loads(base_source.read_text())
    (package / "provenance.json").write_text(json.dumps(manifest, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    args = parser.parse_args()
    package_image(args.image.resolve(), Path("publish"), os.environ)


if __name__ == "__main__":
    main()
