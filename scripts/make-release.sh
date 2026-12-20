#!/usr/bin/env bash
# Packages a release into out/release/<version>/:
#   mkxp-z-xbox-<version>-core.zip    the UWP core, its RetroArch .info file, the game installer, the license and SOURCE.txt
#   mkxp-z-xbox-<version>-source.tar.xz  the complete corresponding source (GPL): this repository, mkxp-z at the
#                                     pinned commit and the original source archives of every library the build used
#   SHA256SUMS
# Build the core first (scripts/build-core.sh uwp). Usage: scripts/make-release.sh <version>, e.g. 0.1.0
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:?version, e.g. 0.1.0}"
dll="$root/out/core-uwp/mkxp-z_libretro.dll"
up="$root/upstream/mkxp-z"
rel="$root/out/release/$version"
name="mkxp-z-xbox-$version"

[ -f "$dll" ] || { echo "No UWP core: run scripts/build-core.sh uwp first" >&2; exit 1; }
if ls "$root"/patches/common/*/zz-* > /dev/null 2>&1; then
    echo "Temporary zz-* debug patches are present: remove them and rebuild before a release" >&2; exit 1
fi
newest_input="$(find "$root/patches" "$root/scripts/container" -type f -newer "$dll" | head -1)"
[ -z "$newest_input" ] || echo "Warning: $newest_input changed after the core was built; rebuild first" >&2
commit="$(git -C "$up" rev-parse HEAD)"

rm -rf "$rel"; mkdir -p "$rel/core" "$rel/src/$name"

# Source: this repository's files (tracked or not, minus ignored), mkxp-z at the pinned commit, library archives.
# patches/games is left out: those patches change games (and quote their scripts), not the core.
(cd "$root" && git ls-files -co --exclude-standard -z | while IFS= read -r -d "" f; do case "$f" in patches/games/*) continue;; esac; [ -e "$f" ] && printf "%s\0" "$f"; done | tar --null -T - -c) | tar -x -C "$rel/src/$name"
mkdir -p "$rel/src/$name/upstream/mkxp-z"
git -C "$up" archive "$commit" | tar -x -C "$rel/src/$name/upstream/mkxp-z"
mkdir -p "$rel/src/$name/upstream/mkxp-z/subprojects/packagecache"
cp -a "$up/subprojects/packagecache/." "$rel/src/$name/upstream/mkxp-z/subprojects/packagecache/"
cat > "$rel/src/$name/SOURCE-RELEASE.txt" <<EOF
Source for $name.
upstream/mkxp-z is mkxp-z commit $commit (pull request #255) without our patches; the build applies
patches/common, and patches/uwp for the Xbox build. upstream/mkxp-z/subprojects/packagecache holds the unmodified
source archives of the libraries the build downloads. Build steps: README.md ("Usage").
EOF
tar -C "$rel/src" -cJf "$rel/$name-source.tar.xz" "$name"
rm -rf "$rel/src"

# Core package.
cp "$dll" "$rel/core/"
sed "s/^display_version = .*/display_version = \"$version\"/" "$root/retroarch/mkxp-z_libretro.info" > "$rel/core/mkxp-z_libretro.info"
cp "$root/out/core-uwp/LICENSE.txt" "$rel/core/LICENSE.txt"
cp "$root/scripts/xbox/install-game.ps1" "$root/scripts/xbox/install-game.bat" "$rel/core/"
cat > "$rel/core/SOURCE.txt" <<EOF
This core is free software under the GNU General Public License (see LICENSE.txt). It is built from mkxp-z
(https://github.com/mkxp-z/mkxp-z, commit $commit) with the patches in this project. The complete
corresponding source is published next to this file as $name-source.tar.xz.
Games, the RPG Maker RTP and fonts such as Arial are not included: use your own copies.
EOF
(cd "$rel/core" && zip -q -r "../$name-core.zip" .)
rm -rf "$rel/core"

(cd "$rel" && sha256sum ./*.zip ./*.tar.xz > SHA256SUMS)
ls -lh "$rel"
