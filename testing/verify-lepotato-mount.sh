#!/usr/bin/env bash
set -euo pipefail
modprobe loop
root=$(mktemp -d)
trap 'rmdir "$root"' EXIT

try_mount() {
    local dev=$1 opts=$2
    echo "Mounting $dev with $opts"
    blkid -p "$dev" || true
    if mount -t btrfs -o "$opts" "$dev" "$root"; then
        echo "Mounted successfully"
        sed -n '1,15p' "$root/etc/fstab" || true
        umount "$root"
    else
        dmesg | tail -24
    fi
}

for image in "$@"; do
    echo "::group::$(basename "$image")"
    sfdisk --json "$image"
    disk=$(losetup --find --show --read-only --partscan "$image")
    udevadm settle
    lsblk -o NAME,SIZE,RO,TYPE,FSTYPE,UUID "$disk"
    try_mount "${disk}p2" ro,nologreplay
    losetup -d "$disk"
    read -r offset length < <(sfdisk --json "$image" | jq -r '
        .partitiontable | .sectorsize as $sector |
        .partitions[1] | [(.start * $sector), (.size * $sector)] | @tsv')
    disk=$(losetup --find --show --read-only --offset "$offset" --sizelimit "$length" "$image")
    try_mount "$disk" ro,rescue=nologreplay
    losetup -d "$disk"
    echo "::endgroup::"
done
