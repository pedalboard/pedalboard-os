#!/usr/bin/env bash
# Start the installed mod-host with a JACK server without sound card, load a plugin
# and check that it gets connected. Needs jackd2 and mda-lv2.
set -euo pipefail

# The newest entry in the Debian changelog is what has to be installed.
here=$(cd "$(dirname "$0")" && pwd)
version=$(sed -n '1s/.*+[0-9]*\.\(g[0-9a-f]*\)-.*/\1/p' "$here/debian/changelog")
mod-host -V | grep -F -- "-$version"
test -s /usr/share/doc/pedalboard-mod-host/copyright

export JACK_NO_AUDIO_RESERVATION=1
jackd --no-realtime -d dummy -r 48000 -p 256 > /tmp/jackd.log 2>&1 &
jack=$!
trap 'kill $jack 2>/dev/null || true' EXIT
for _ in $(seq 50); do
    jack_lsp > /dev/null 2>&1 && break
    sleep 0.1
done
mod-host -n -p 5555 -f 5556 > /tmp/mod-host.log 2>&1 &
host=$!
trap 'kill $host $jack 2>/dev/null || true' EXIT

if ! python3 - <<'PYTHON'
import socket, time

def connect(port):
    for _ in range(100):
        try:
            return socket.create_connection(("localhost", port), timeout=5)
        except OSError:
            time.sleep(0.1)
    raise SystemExit(f"mod-host doesn't listen on port {port}")

control, feedback = connect(5555), connect(5556)

def send(command):
    control.sendall(command.encode() + b"\0")
    reply = control.recv(1024).decode().strip("\0")
    print(f"{command} -> {reply}")
    return reply

checks = [
    send("add http://drobilla.net/plugins/mda/Overdrive 0") == "resp 0",
    send("connect system:capture_1 effect_0:left_in") == "resp 0",
    send("connect effect_0:left_out system:playback_1") == "resp 0",
    send("param_set 0 drive 0.5") == "resp 0",
    send("param_get 0 drive").startswith("resp 0 0.5"),
    send("bypass 0 1") == "resp 0",
    send("remove -1") == "resp 0",
]
raise SystemExit(0 if all(checks) else 1)
PYTHON
then
    cat /tmp/jackd.log /tmp/mod-host.log
    exit 1
fi
echo "mod-host works"
