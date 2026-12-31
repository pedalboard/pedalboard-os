#!/bin/bash
# Test services/prepare-modui-data.sh. Needs root and creates users: run it in a
# container ('make test').
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/services/prepare-modui-data.sh"
ROOT=$(mktemp -d)
chmod 755 "$ROOT"
export OLD_DATA="$ROOT/old/data" FAVORITES="$ROOT/default-favorites.json"
export MOD_DATA_DIR="$ROOT/new/mod-ui/data" MOD_USER_PEDALBOARDS_DIR="$ROOT/new/mod-ui/pedalboards"

fail() { echo "FAIL: $1" >&2; exit 1; }

getent passwd pedalboard >/dev/null || useradd --system --user-group pedalboard
useradd --create-home --home-dir "$ROOT/home" olduser
echo '["default"]' > "$FAVORITES"

echo "=== Fresh install ==="
"$SCRIPT"
[ "$(cat "$MOD_DATA_DIR/favorites.json")" = '["default"]' ] || fail "default favorites missing"
runuser -u pedalboard -- touch "$MOD_DATA_DIR/x" "$MOD_USER_PEDALBOARDS_DIR/x" || fail "not writable"

echo "=== Existing data ==="
rm -rf "$ROOT/new"
old="$ROOT/home/.pedalboards"
mkdir -p "$OLD_DATA" "$old/My Rig.pedalboard"
echo ttl > "$old/My Rig.pedalboard/manifest.ttl"
echo "[{\"title\": \"A\", \"pedalboards\": [{\"bundle\": \"$old/My Rig.pedalboard\"}]}]" > "$OLD_DATA/banks.json"
echo "{\"bank\": 0, \"pedalboard\": \"$old/My Rig.pedalboard\"}" > "$OLD_DATA/last.json"
echo '["mine"]' > "$OLD_DATA/favorites.json"
chown -R olduser: "$ROOT/old" "$old"
chmod 700 "$ROOT/home"
before=$(find "$ROOT/old" "$old" -type f -exec sha256sum {} + | sort)
mkdir -p "$MOD_DATA_DIR.tmp"
touch "$MOD_DATA_DIR.tmp/interrupted"
"$SCRIPT"
[ "$before" = "$(find "$ROOT/old" "$old" -type f -exec sha256sum {} + | sort)" ] || fail "originals changed"
[ ! -e "$MOD_DATA_DIR/interrupted" ] || fail "interrupted copy was used"
[ "$(cat "$MOD_DATA_DIR/favorites.json")" = '["mine"]' ] || fail "favorites replaced"
for file in banks.json last.json; do
    grep -qF "\"$MOD_USER_PEDALBOARDS_DIR/My Rig.pedalboard\"" "$MOD_DATA_DIR/$file" || fail "$file: old path"
done
runuser -u pedalboard -- test -w "$MOD_USER_PEDALBOARDS_DIR/My Rig.pedalboard/manifest.ttl" || fail "pedalboard not writable"

echo "=== Later starts keep changes ==="
echo '[]' > "$MOD_DATA_DIR/banks.json"
rm -r "$MOD_USER_PEDALBOARDS_DIR/My Rig.pedalboard"
"$SCRIPT"
[ "$(cat "$MOD_DATA_DIR/banks.json")" = '[]' ] || fail "banks overwritten"
[ ! -e "$MOD_USER_PEDALBOARDS_DIR/My Rig.pedalboard" ] || fail "deleted pedalboard came back"

echo "All tests passed."
