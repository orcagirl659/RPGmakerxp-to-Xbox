#!/usr/bin/env bash
# Compatibility sweep: runs every RPG Maker game found under <games dir> headless through the core and writes
# <out dir>/summary.md (one row per game) plus <out dir>/<game>/log.txt and screenshots.
#
# Usage: scripts/test-batch.sh <games dir> <out dir> [frames]
# Each game gets confirm presses (Xbox A) every 2 seconds after its 10th second, to get past title screens and
# opening text. RH_SYSTEM (a system dir holding mkxp-z/RTP/...) is passed through to scripts/test-game.sh.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
games="${1:?games dir}"; out="${2:?out dir}"; frames="${3:-5400}"
mkdir -p "$out"

presses=""; for ((f = 600; f < frames; f += 120)); do presses+="${presses:+,}$f:b:4"; done
shots=""; for f in 600 1800 3600 $((frames - 1)); do ((f < frames)) && shots+="${shots:+,}$f"; done

summary="$out/summary.md"
printf '| Game | RGSS | Result | Script errors | Missing Win32API | Audio failures | Audio heard | Run time |\n|---|---|---|---|---|---|---|---|\n' > "$summary"

find -L "$games" -maxdepth 3 -iname game.ini -print0 | sort -z | while IFS= read -r -d '' ini; do
  dir="$(dirname "$ini")"; name="$(basename "$dir")"; log="$out/$name/log.txt"
  echo "== $name"
  RH_INPUT="$presses" RH_SHOTS="$shots" "$root/scripts/test-game.sh" "$dir" "$out/$name" "$frames" > /dev/null 2>&1
  if [ ! -f "$log" ]; then printf '| %s | ? | runner failed | | | | | |\n' "$name" >> "$summary"; continue; fi

  rgss="$(grep -oE 'RGSS version [0-9]' "$log" | head -1 | grep -oE '[0-9]$')"
  errors="$(grep -E 'mkxp-z std(out|err)\].*(Error|Exception)|OSD:.*(Error|rror)' "$log" | sed -E 's/.*\] //; s/\x1b\[[0-9;]*m//g' | sort -u | head -3 | tr '\n|' '; ')"
  win32="$(grep -oE 'Win32API [^ ]+ is not available' "$log" | sed -E 's/Win32API ([^ ]+) .*/\1/' | sort -u | tr '\n' ' ')"
  audio="$(grep -cE 'Unable to decode' "$log")"
  heard="no"; grep -qE 'audio peak 0\.(0[1-9]|[1-9])|audio peak [1-9]' "$log" && heard="yes"
  time="$(grep -oE 'ran [0-9]+ frames in [0-9.]+s' "$log" | grep -oE '[0-9.]+s$')"
  if grep -q 'retro_load_game FAILED' "$log"; then result="load failed"
  elif [ -z "$time" ]; then result="crashed"
  elif [ -n "$errors" ]; then result="ran, errors logged"
  else result="ran"; fi
  printf '| %s | %s | %s | %s | %s | %s | %s | %s |\n' "$name" "${rgss:-?}" "$result" "${errors:--}" "${win32:--}" "$audio" "$heard" "${time:-?}" >> "$summary"
done
echo "$summary"
cat "$summary"
