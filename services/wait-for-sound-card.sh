#!/bin/sh
# Wait until the sound card in $1 (ALSA name or number) can be used by this user.
# sound.target is reached with the first card, which may be another one.
set -eu

CARD=$1
TIMEOUT=${2:-10}
PROC=${PROC_ASOUND:-/proc/asound}
DEV=${DEV_SND:-/dev/snd}

ready() {
    case "$CARD" in
        *[!0-9]*) dir=$(readlink "$PROC/$CARD") || return 1 ;;
        *) dir="card$CARD" ;;
    esac
    [ -d "$PROC/$dir" ] || return 1
    number=${dir#card}
    # The device files exist before udev gives the audio group access to them.
    for file in "$DEV/controlC$number" "$DEV/pcmC${number}D"*; do
        [ -r "$file" ] && [ -w "$file" ] || return 1
    done
}

[ -n "$CARD" ] || { echo "No sound card configured (AUDIO_CARD)" >&2; exit 1; }

tries=$((TIMEOUT * 10))
while ! ready; do
    if [ "$tries" -le 0 ]; then
        echo "Sound card '$CARD' not ready after $TIMEOUT s" >&2
        exit 1
    fi
    tries=$((tries - 1))
    sleep 0.1
done
