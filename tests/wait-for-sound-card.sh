#!/bin/bash
# Test services/wait-for-sound-card.sh with a fake /proc/asound and /dev/snd.
# Needs root, to check file permissions as another user: run it in a container.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/services/wait-for-sound-card.sh"
ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
chmod 755 "$ROOT"
mkdir "$ROOT/proc" "$ROOT/dev"

fail() { echo "FAIL: $1" >&2; exit 1; }
wait_for() { runuser -u nobody -- env PROC_ASOUND="$ROOT/proc" DEV_SND="$ROOT/dev" "$SCRIPT" "$@"; }
add_card() { # number name mode
    install -m "$3" /dev/null "$ROOT/dev/controlC$1"
    install -m "$3" /dev/null "$ROOT/dev/pcmC$1D0p"
    mkdir "$ROOT/proc/card$1"
    ln -s "card$1" "$ROOT/proc/$2"
}

echo "=== Only another card ==="
add_card 0 hdmi 666
if wait_for hifiberry 1 2>/dev/null; then fail "accepted a missing card"; fi
if wait_for "" 1 2>/dev/null; then fail "accepted an empty name"; fi

echo "=== Card appears later, permissions even later ==="
(sleep 0.5; add_card 1 hifiberry 600; sleep 0.5; chmod 666 "$ROOT"/dev/*C1*) &
wait_for hifiberry 5 || fail "did not find the card"
[ -n "$(find "$ROOT/dev/pcmC1D0p" -perm 666)" ] || fail "did not wait for the permissions"
wait

echo "=== Card is ready ==="
wait_for hifiberry 0 || fail "card by name"
wait_for 1 0 || fail "card by number"
if wait_for 7 0 2>/dev/null; then fail "accepted a missing number"; fi

echo "All tests passed."
