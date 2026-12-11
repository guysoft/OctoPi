#!/usr/bin/env bash
set -euo pipefail

# Test the web stack in an isolated network namespace with the image mounted read-only.
root=$1
cfg=$2
octoprint=
haproxy=
cleanup() {
    for pid in "$haproxy" "$octoprint"; do
        if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
    done
    wait
}
trap cleanup EXIT

ip link set lo up
install -d -m 700 -o 1000 -g 1000 "$root/run/octoprint-test"
if [[ -d "$root/home/pi/.octoprint" ]]; then
    cp -a "$root/home/pi/.octoprint/." "$root/run/octoprint-test/"
fi
HOME=/run/octoprint-test TMPDIR=/run/octoprint-test chroot --userspec=1000:1000 "$root" \
    /opt/octopi/oprint/bin/octoprint --basedir /run/octoprint-test \
    serve --host=127.0.0.1 --port=5000 >"$root/run/octoprint.log" 2>&1 &
octoprint=$!
chroot "$root" /usr/sbin/haproxy -db -f "$cfg" >"$root/run/haproxy.log" 2>&1 &
haproxy=$!

for ((i = 0; i < 90; i++)); do
    if ! kill -0 "$octoprint" "$haproxy" 2>/dev/null; then break; fi
    code=$(curl -s --max-time 3 -o "$root/run/wizard.html" -w '%{http_code}' http://127.0.0.1/ || true)
    if [[ "$code" == 200 ]] && grep -q 'CONFIG_WIZARD' "$root/run/wizard.html"; then
        echo "PASS: OctoPrint setup wizard is accessible through HAProxy (HTTP 200)"
        exit 0
    fi
    sleep 2
done

echo "FAIL: OctoPrint setup wizard did not load through HAProxy" >&2
tail -n 60 "$root/run/octoprint.log" "$root/run/haproxy.log" >&2
exit 1
