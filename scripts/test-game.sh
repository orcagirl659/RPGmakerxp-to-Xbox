#!/usr/bin/env bash
# Headless test run of a game on the native Linux build of the core (scripts/build-core.sh linux),
# with Mesa's software OpenGL. No RetroArch, window or GPU needed.
#   scripts/test-game.sh <game folder or Game.ini> <out dir> [frames]
# Writes <out dir>/log.txt and PNG screenshots. Environment variables RH_SHOTS, RH_INPUT, RH_KEYS, RH_OPTS,
# RH_DEBUG, RH_SYSTEM (system dir, e.g. one holding RTP/) and RH_SAVES are passed to the frontend
# (see scripts/test/headless-frontend.c).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
game="$(realpath "$1")"; out="$(realpath -m "$2")"; frames="${3:-600}"
[ -d "$game" ] && game="$game/Game.ini"
[ -f "$game" ] || { echo "no game at $game" >&2; exit 2; }
[ -f "$root/out/core-linux/mkxp-z_libretro.so" ] || { echo "build the core first: scripts/build-core.sh linux" >&2; exit 1; }
mkdir -p "$out"
podman image exists rmxp-xbox-test 2>/dev/null && [ "$(podman image inspect -f '{{.Created}}' rmxp-xbox-test)" \> "$(podman image inspect -f '{{.Created}}' rmxp-xbox-core)" ] \
    || podman build -t rmxp-xbox-test -f "$root/docker/test.Containerfile" "$root/docker" >&2
gamedir="$(dirname "$game")"
envs=()
for v in RH_SHOTS RH_INPUT RH_KEYS RH_OPTS RH_DEBUG; do [ -n "${!v:-}" ] && envs+=(-e "$v=${!v}"); done
# label=disable instead of :z, so game folders (for example the VM share) keep their SELinux labels.
# The game is mounted read-only: the core writes only to the save directory.
mounts=(-v "$root:/work" -v "$gamedir:/game:ro" -v "$out:/out")
[ -n "${RH_SYSTEM:-}" ] && { mounts+=(-v "$(realpath "$RH_SYSTEM"):/system:ro"); envs+=(-e RH_SYSTEM=/system); }
[ -n "${RH_SAVES:-}" ] && { mkdir -p "$RH_SAVES"; mounts+=(-v "$(realpath "$RH_SAVES"):/saves"); envs+=(-e RH_SAVES=/saves); }
podman run --rm --network none --security-opt label=disable "${mounts[@]}" "${envs[@]}" -e EGL_PLATFORM=surfaceless rmxp-xbox-test bash -c '
    set -e
    inc=$(dirname "$(find /work/upstream/mkxp-z/subprojects -name libretro.h -path "*libretro-common*" | head -1)")
    mkdir -p /work/build/test
    [ /work/build/test/headless-frontend -nt /work/scripts/test/headless-frontend.c ] || \
        gcc -O2 -Wall -o /work/build/test/headless-frontend /work/scripts/test/headless-frontend.c -I"$inc" -lEGL -ldl
    /work/build/test/headless-frontend /work/out/core-linux/mkxp-z_libretro.so "/game/'"$(basename "$game")"'" /out '"$frames"'
' 2>&1 | tee "$out/log.txt"
