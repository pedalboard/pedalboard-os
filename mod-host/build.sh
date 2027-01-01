#!/usr/bin/env bash
# Build pedalboard-mod-host_*.deb and the matching source archive into a folder.
# Needs the build dependencies from debian/control. 'make build-mod-host' has them.
set -euo pipefail

# The version to package. After a change, adapt debian/changelog too.
COMMIT=f14a230bf48b42035406d2b2dca038efa4d2abca

here=$(cd "$(dirname "$0")" && pwd)
out=$(mkdir -p "$1" && cd "$1" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git clone --quiet https://github.com/mod-audio/mod-host.git "$work/git"
git -C "$work/git" checkout --quiet "$COMMIT"

# v0.10.6-593-gf14a230 is 0.10.6+593.gf14a230 in Debian's format.
upstream=$(git -C "$work/git" describe --tags | sed 's/^v//; s/-/+/; s/-/./')
version=$(dpkg-parsechangelog -l "$here/debian/changelog" -S Version)
if [ "${version%-*}" != "$upstream" ]; then
    echo "debian/changelog has version $version, but the source is $upstream" >&2
    exit 1
fi

# The version number of the program comes from git, so create this file now.
make -C "$work/git" src/info.h

# The GPL asks for the source of exactly this build, including the packaging.
source="$work/pedalboard-mod-host-$version"
mkdir "$source"
git -C "$work/git" archive HEAD | tar -x -C "$source"
cp "$work/git/src/info.h" "$source/src/"
cp -R "$here/debian" "$source/"
tar -C "$work" -czf "$out/pedalboard-mod-host_${version}_source.tar.gz" "$(basename "$source")"

(cd "$source" && dpkg-buildpackage -us -uc -b)
mv "$work"/pedalboard-mod-host_*.deb "$out/"
