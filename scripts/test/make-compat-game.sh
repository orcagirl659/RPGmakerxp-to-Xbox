#!/usr/bin/env bash
# Builds the compatibility self-test game (scripts/test/compat-game) into build/test/compat-game: an RPG Maker XP
# project whose only script is main.rb. Run it with scripts/test-game.sh, or copy it to RetroArch like any game.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/build/test/compat-game"
mkdir -p "$out/Data"
cp "$root/scripts/test/compat-game/Game.ini" "$out/"
podman run --rm -v "$root:/work:z" rmxp-xbox-core ruby -rzlib -e '
  code = File.binread("/work/scripts/test/compat-game/main.rb")
  File.binwrite("/work/build/test/compat-game/Data/Scripts.rxdata", Marshal.dump([[1, "Main", Zlib::Deflate.deflate(code)]]))'
echo "$out"
