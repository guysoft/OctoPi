import hashlib
import json
from pathlib import Path
import subprocess
from zipfile import ZipFile

import pytest

REPO = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("target,arch,base,stem", [
    ("armhf", "armhf", "2026-12-05-raspios-trixie-armhf-lite", "octopi-trixie-armhf-lite-1.2.0"),
    ("arm64", "arm64", "2026-12-05-raspios-trixie-arm64-lite", "octopi-trixie-arm64-lite-1.2.0"),
    ("lepotato", "arm64", "debian-13-base-arm64+aml-s905x-cc", "octopi-trixie-arm64-lepotato-1.2.0"),
])
def test_package_image_cli(tmp_path, monkeypatch, target, arch, base, stem):
    image = tmp_path / "workspace" / f"{base}.img"
    image.parent.mkdir()
    image.write_bytes(b"test image")
    sidecar = image.parent / "ffmpeg-hls-arm.tar.gz"
    sidecar.write_bytes(b"test ffmpeg")
    (tmp_path / "octopi-base.sha256").write_text("base-checksum  image.img.xz\n")
    if target == "lepotato":
        source = {"url": "https://example.org/base.img.xz", "release_date": "2026-12-04",
                  "extract_sha256": "a" * 64}
        (tmp_path / "octopi-base-source.json").write_text(json.dumps(source))
    for key, value in {
        "RUNNER_TEMP": str(tmp_path),
        "ARCH": arch,
        "TARGET": target,
        "GITHUB_SHA": "octopi",
        "CUSTOMPIOS_SHA": "custompios",
        "GITHUB_RUN_ID": "42",
        "GITHUB_RUN_ATTEMPT": "1",
    }.items():
        monkeypatch.setenv(key, value)

    subprocess.run(
        ["bash", "-ec", 'source "$1/src/config"; python3 "$1/src/nightly_build_scripts/package-image.py" "$2"',
         "package-image", str(REPO), str(image)],
        cwd=tmp_path,
        check=True,
    )

    output = tmp_path / "publish"
    manifest = json.loads((output / "provenance.json").read_text())
    archive = output / manifest["archive"]
    assert archive.name == f"{stem}.zip"
    with ZipFile(archive) as zipped:
        assert zipped.namelist() == [f"{stem}.img"]
        assert zipped.read(f"{stem}.img") == image.read_bytes()
    assert (output / sidecar.name).read_bytes() == sidecar.read_bytes()
    assert manifest["architecture"] == arch
    assert manifest["target"] == target
    assert manifest["base_image"] == "base-checksum  image.img.xz"
    if target == "lepotato":
        assert manifest["base_image_source"] == source
    else:
        assert "base_image_source" not in manifest
    assert manifest["entry"]["description"]
    assert manifest["entry"]["extract_sha256"] == hashlib.sha256(image.read_bytes()).hexdigest()
    assert manifest["entry"]["image_download_sha256"] == hashlib.sha256(archive.read_bytes()).hexdigest()
    assert manifest["entry"]["image_download_size"] == archive.stat().st_size
