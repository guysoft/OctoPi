#!/usr/bin/env bash
set -euo pipefail

root=$(mktemp -d)
loop=
cleanup() {
    if mountpoint -q "$root/dev"; then umount "$root/dev"; fi
    if mountpoint -q "$root/run"; then umount "$root/run"; fi
    if mountpoint -q "$root"; then umount "$root"; fi
    if [[ -n "$loop" ]]; then losetup -d "$loop"; fi
    rmdir "$root"
}
trap cleanup EXIT
loop=$(losetup --find --show --read-only --partscan "$1")
udevadm settle
mount -o ro,noload "${loop}p2" "$root"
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
