#!/usr/bin/env bash
# Stage 1: build the platform-independent sandbox (Ruby -> WASM -> C) into build/sandbox-out.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
podman build -t rmxp-xbox-sandbox -f "$root/docker/sandbox.Containerfile" "$root/docker"
mkdir -p "$root/build" "$root/ccache"
podman run --rm -v "$root:/work:z" -e CCACHE_DIR=/work/ccache rmxp-xbox-sandbox bash -c '
    set -e
    cd /work/upstream/mkxp-z
    git config --global --add safe.directory "$(pwd)"
    [ -f /work/build/sandbox/build.ninja ] || { rm -rf /work/build/sandbox; meson setup --prefix /work/build/sandbox-out --buildtype release \
        -Dlibretro=true -Dsandbox_only=true -Dwasi_sdk_path=/opt/wasi-sdk /work/build/sandbox; }
    ninja -C /work/build/sandbox
    meson install -C /work/build/sandbox --no-rebuild --tags mkxp-z-sandbox
    python3 /work/scripts/container/check-sandbox-wasm.py /work/build/sandbox-out/sandbox.wasm
'
