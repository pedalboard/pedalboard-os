#!/bin/sh
# Make the disk read-only (ro), so that the power can be cut, or writable again (rw).
# Needs root.
set -eu

BOOT=/boot/firmware

is_readonly() { findmnt -rno OPTIONS "$1" | grep -qE '^ro(,|$)'; }

writable() {
    mount -o remount,rw /
    if mountpoint -q "$BOOT"; then mount -o remount,rw "$BOOT"; fi
    # Moves the log of the gig from memory to the disk.
    journalctl --flush
}

readonly_() {
    # Keep the log in memory. This also closes its files on the disk.
    journalctl --relinquish-var
    sync
    if mountpoint -q "$BOOT"; then mount -o remount,ro "$BOOT" || return 1; fi
    # Fails as long as a program has a file open for writing.
    tries=20
    until mount -o remount,ro / 2>/dev/null; do
        tries=$((tries - 1))
        [ "$tries" -gt 0 ] || return 1
        sleep 0.25
    done
    is_readonly /
}

case "${1:-}" in
    ro)
        if ! readonly_; then
            echo "The disk is still writable: don't cut the power" >&2
            writable
            exit 1
        fi
        echo "The disk is read-only: the power can be cut"
        ;;
    rw)
        writable
        echo "The disk is writable: shut down before cutting the power"
        ;;
    *)
        echo "Usage: $0 ro|rw" >&2
        exit 2
        ;;
esac
