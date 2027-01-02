#!/bin/sh
# Prepare the MOD UI folders. Runs as root before pedalboard-modui starts.
#
# MOD UI used to keep its data in /opt/mod-ui/data and its pedalboards in the
# home folder of the user it ran as. Copy both once; the originals stay.
set -eu

: "${MOD_DATA_DIR:?}" "${MOD_USER_PEDALBOARDS_DIR:?}" "${MOD_USER_FILES_DIR:?}"
OLD_DATA=${OLD_DATA:-/opt/mod-ui/data}
FAVORITES=${FAVORITES:-/etc/pedalboard/mod-favorites.json}
MODELS=${MODELS:-/etc/pedalboard/models}
OWNER=pedalboard:pedalboard

# Copy the contents of folder $1 (may be missing) to the new folder $2.
# The final rename makes sure that an interrupted copy is started again.
copy_once() {
    rm -rf "$2.tmp"
    mkdir -p "$2.tmp"
    if [ -n "$1" ] && [ -d "$1" ]; then
        echo "Copying $1 to $2"
        cp -a "$1/." "$2.tmp/"
    fi
    if [ "$2" = "$MOD_DATA_DIR" ] && [ -n "$old_pedalboards" ]; then
        # These files contain full paths. MOD UI drops bank entries whose path is missing.
        for file in banks.json last.json; do
            if [ -f "$2.tmp/$file" ]; then
                sed -i "s|\"$old_pedalboards/|\"$MOD_USER_PEDALBOARDS_DIR/|g" "$2.tmp/$file"
            fi
        done
    fi
    chown -Rh "$OWNER" "$2.tmp"
    mv "$2.tmp" "$2"
}

# The owner of the old data is the user MOD UI ran as.
old_pedalboards=""
if [ -d "$OLD_DATA" ]; then
    old_home=$(getent passwd "$(stat -c %u "$OLD_DATA")" | cut -d: -f6)
    if [ -n "$old_home" ]; then
        old_pedalboards="${old_home%/}/.pedalboards"
    fi
fi

install -d -o "${OWNER%:*}" -g "${OWNER#*:}" "$(dirname "$MOD_DATA_DIR")"
[ -d "$MOD_USER_PEDALBOARDS_DIR" ] || copy_once "$old_pedalboards" "$MOD_USER_PEDALBOARDS_DIR"
[ -d "$MOD_DATA_DIR" ] || copy_once "$OLD_DATA" "$MOD_DATA_DIR"

# Install the default favorites unless there are some already.
if [ -f "$FAVORITES" ]; then
    current=$(cat "$MOD_DATA_DIR/favorites.json" 2>/dev/null || true)
    if [ -z "$current" ] || [ "$current" = "[]" ]; then
        install -o "${OWNER%:*}" -g "${OWNER#*:}" -m 644 "$FAVORITES" "$MOD_DATA_DIR/favorites.json"
    fi
fi

# Files that can be selected in MOD UI. It expects exactly these folder names.
amps="$MOD_USER_FILES_DIR/Aida DSP Models"
install -d -o "${OWNER%:*}" -g "${OWNER#*:}" "$MOD_USER_FILES_DIR" "$amps" "$MOD_USER_FILES_DIR/Speaker Cabinets IRs"

# Link the installed amp models. The user's own files stay, also those with the same name.
# Links to single files, because MOD UI doesn't follow links to folders.
for file in "$amps"/*; do
    if [ -L "$file" ] && [ ! -e "$file" ]; then
        case "$(readlink "$file")" in
            "$MODELS"/*) rm "$file" ;;
        esac
    fi
done
for file in "$MODELS"/*.json "$MODELS"/*.aidax; do
    link="$amps/${file##*/}"
    if [ -f "$file" ] && [ ! -e "$link" ] && [ ! -L "$link" ]; then
        ln -s "$file" "$link"
    fi
done
