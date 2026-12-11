#!/usr/bin/env bash
set -euo pipefail

# Official Debian 13 console image for AML-S905X-CC; checksum from
# https://libre.computer/imager.json (extract_sha256, not the .xz checksum).
name='debian-13-base-arm64+aml-s905x-cc.img.xz'
url='https://download.libre.computer/v1/os/debian/13/20261204-203836/debian-13-base-arm64%2Baml-s905x-cc.img.xz'
sha='34c865d46de0eacfe32abb1bc0f881302bd89cbbc6eb2dfc83f368498ca67e37'
mkdir -p "$1"
tmp=$(mktemp "$1/.lepotato.XXXXXX")
trap 'rm -f "$tmp"' EXIT
curl --fail --location --retry 3 --output "$tmp" "$url"
actual=$(xz -dc "$tmp" | sha256sum)
if [[ "${actual%% *}" != "$sha" ]]; then
    echo "Le Potato base image SHA-256 mismatch" >&2
    exit 1
fi
mv "$tmp" "$1/$name"
