#!/bin/bash
# Test services/prepare-modui-data.sh. Needs root and creates users: run it in a
# container ('make test').
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/services/prepare-modui-data.sh"
ROOT=$(mktemp -d)
chmod 755 "$ROOT"
export OLD_DATA="$ROOT/old/data" FAVORITES="$ROOT/default-favorites.json"
export MOD_DATA_DIR="$ROOT/new/mod-ui/data" MOD_USER_PEDALBOARDS_DIR="$ROOT/new/mod-ui/pedalboards"
export MOD_USER_FILES_DIR="$ROOT/new/user-files" MODELS="$ROOT/models"

fail() { echo "FAIL: $1" >&2; exit 1; }

getent passwd pedalboard >/dev/null || useradd --system --user-group pedalboard
useradd --create-home --home-dir "$ROOT/home" olduser
echo '["default"]' > "$FAVORITES"
mkdir "$MODELS"
echo clean > "$MODELS/clean.json"
echo lead > "$MODELS/lead one.aidax"

echo "=== Fresh install ==="
"$SCRIPT"
[ "$(cat "$MOD_DATA_DIR/favorites.json")" = '["default"]' ] || fail "default favorites missing"
runuser -u pedalboard -- touch "$MOD_DATA_DIR/x" "$MOD_USER_PEDALBOARDS_DIR/x" || fail "not writable"
amps="$MOD_USER_FILES_DIR/Aida DSP Models"
[ "$(runuser -u pedalboard -- cat "$amps/clean.json" "$amps/lead one.aidax")" = "$(printf 'clean\nlead')" ] || fail "amp models missing"
runuser -u pedalboard -- touch "$MOD_USER_FILES_DIR/Speaker Cabinets IRs/x" || fail "cabinets not writable"

echo "=== Amp models change ==="
echo mine > "$amps/own.json"
ln -s /nowhere "$amps/own-link.json"
rm "$amps/clean.json"
echo "my clean" > "$amps/clean.json"
rm "$MODELS/lead one.aidax"
echo new > "$MODELS/new.json"
"$SCRIPT"
"$SCRIPT"
[ "$(cat "$amps/own.json" "$amps/clean.json")" = "$(printf 'mine\nmy clean')" ] || fail "own models changed"
[ "$(cat "$MODELS/clean.json")" = clean ] || fail "installed model changed"
[ -L "$amps/own-link.json" ] || fail "own link removed"
[ ! -L "$amps/lead one.aidax" ] || fail "link to a removed model left"
[ "$(cat "$amps/new.json")" = new ] || fail "new model missing"

echo "=== No installed models ==="
mv "$MODELS" "$MODELS.away"
rm -rf "$ROOT/new"
"$SCRIPT"
[ -z "$(ls -A "$amps")" ] || fail "unexpected amp models"
mv "$MODELS.away" "$MODELS"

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
