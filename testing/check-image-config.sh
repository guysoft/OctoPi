#!/usr/bin/env bash
set -euo pipefail

root=$(mktemp -d)
loop=
cleanup() {
    if mountpoint -q "$root/boot/efi"; then umount "$root/boot/efi"; fi
    if mountpoint -q "$root/home"; then umount "$root/home"; fi
    if mountpoint -q "$root/dev"; then umount "$root/dev"; fi
    if mountpoint -q "$root/run"; then umount "$root/run"; fi
    if mountpoint -q "$root"; then umount "$root"; fi
    if [[ -n "$loop" ]]; then losetup -d "$loop"; fi
    rmdir "$root"
}
trap cleanup EXIT
loop=$(losetup --find --show --read-only --partscan "$1")
udevadm settle
if [[ "${2:-}" == lepotato ]]; then
    # Use the Btrfs rescue option to avoid replaying the log on a read-only image.
    if ! mount -t btrfs -o ro,rescue=nologreplay "${loop}p2" "$root"; then
        dmesg | tail -24 >&2
        exit 1
    fi
else
    mount -o ro,noload "${loop}p2" "$root"
fi
mount --bind /dev "$root/dev"
mount -t tmpfs tmpfs "$root/run"
mkdir -p "$root/run/sshd"

# A fresh image may not have host keys yet. Supply a temporary test key.
chroot "$root" /usr/bin/ssh-keygen -q -t ed25519 -N '' -f /run/test-host-key
chroot "$root" /usr/sbin/sshd -t -h /run/test-host-key
chroot "$root" /usr/bin/ssh -G -F /etc/ssh/ssh_config localhost >/dev/null

cfg=/etc/haproxy/haproxy.cfg
if [[ ! -f "$root/etc/ssl/snakeoil.pem" ]]; then
    # OctoPi generates this cert on first boot. Substitute only its path.
    openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=octopi \
        -keyout "$root/run/haproxy.key" -out "$root/run/haproxy.crt"
    cat "$root/run/haproxy.crt" "$root/run/haproxy.key" > "$root/run/haproxy.pem"
    sed 's|/etc/ssl/snakeoil\.pem|/run/haproxy.pem|g' "$root$cfg" > "$root/run/haproxy.cfg"
    cfg=/run/haproxy.cfg
fi
chroot "$root" /usr/sbin/haproxy -c -f "$cfg"

if [[ "${2:-}" == lepotato ]]; then
    grep -qx 'VERSION_CODENAME=trixie' "$root/etc/os-release"
    # Check the files first boot will see, not the directory hidden by /home.
    mount -t btrfs -o ro,rescue=nologreplay,subvol=@home "${loop}p2" "$root/home"
    test -s "$root/home/pi/.octoprint/config.yaml"
    chroot "$root" /usr/bin/test -x /home/pi/oprint/bin/octoprint
    grep -Eq '^[^#[:space:]]+[[:space:]]+/boot/efi[[:space:]]+vfat[[:space:]]' "$root/etc/fstab"
    mount -o ro "${loop}p1" "$root/boot/efi"
    test -n "$(find "$root/boot/efi" -type f -iname '*.efi' -print -quit)"
    for service in octoprint.service haproxy.service; do
        systemctl --root="$root" is-enabled --quiet "$service"
    done
    unshare --net bash "$(dirname "$0")/test-lepotato-e2e.sh" "$root" "$cfg"
fi
