#!/usr/bin/env bash
# List the DLLs a built core imports. For the uwp target, fail if any import falls outside the set a
# UWP app may load (the api-ms-win-* API sets, the app CRT, and Winsock's ws2_32, which RetroArch's
# own UWP build imports for netplay): such a core would not load on Xbox.
# Usage: check-imports.sh <uwp|win64> <core.dll>
set -euo pipefail
target="$1" dll="$2"
imports=$(llvm-readobj --coff-imports "$dll")
dlls=$(grep -oP '^\s*Name: \K\S+' <<< "$imports" | sort -u)
echo "$dlls" | sed 's/^/  /'
[ "$target" = uwp ] || exit 0

bad=$(grep -viE '^(api-ms-win-.*|vcruntime140_app|ws2_32)\.dll$' <<< "$dlls" || true)
if [ -n "$bad" ]; then
    echo "!! Imports that UWP does not allow:"
    for d in $bad; do
        echo "  $d:"
        awk -v d="$d" '/Name:/ {in_dll = ($2 == d)} in_dll && /Symbol:/ {print "    " $2}' <<< "$imports"
    done
    exit 1
fi
echo "OK: every import is allowed in UWP."
