#!/usr/bin/env bash
# Stage 3: copy an RPG Maker game folder into RetroArch's LocalState on an Xbox in Dev Mode,
# through Device Portal's file API (POST /api/filesystem/apps/file).
#
#   ./scripts/xbox/upload-game.sh <game folder>
#       First install: each top-level part of the game is zipped, uploaded and unpacked on the
#       console (extract=true). Unpacking does NOT replace files that already exist there.
#   ./scripts/xbox/upload-game.sh <game folder> <file> [file ...]
#       Update: uploads just these files (paths relative to the game folder, e.g.
#       Scripts/Options.rb), one by one, replacing the console's copies. Their folders must
#       already exist on the console.
#
# Asks for the Xbox IP (or set XBOX_IP) and the Device Portal username and password.
# Result on the console: LocalState\<game folder name>\Game.ini
set -euo pipefail
game="${1:?usage: $0 <game folder> [file ...]}"
shift
game="$(cd "$game" && pwd)"
name="$(basename "$game")"
ip="${XBOX_IP:-}"
[ -n "$ip" ] || read -rp "Xbox IP (as in Device Portal's address): " ip
read -rp "Device Portal username: " user
read -rsp "Device Portal password: " pass; echo
base="https://$ip:11443"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
jar="$work/cookies"
auth=(-k -s -u "$user:$pass" -b "$jar" -c "$jar")

# Find RetroArch's package full name (identity name from its manifest).
curl "${auth[@]}" -f "$base/api/app/packagemanager/packages" -o "$work/packages.json"
pfn="$(python3 -I - "$work/packages.json" <<'EOF'
import json, sys
pk = json.load(open(sys.argv[1]))["InstalledPackages"]
m = [p["PackageFullName"] for p in pk if p["PackageFullName"].startswith("1e4cf179-f3c2-404f-b9f3-cb2070a5aad8_")]
print(m[0] if m else "")
EOF
)"
[ -n "$pfn" ] || { echo "RetroArch package not found on the console." >&2; exit 1; }
echo "RetroArch package: $pfn"
csrf="$(awk '$6 == "CSRF-Token" { print $7 }' "$jar" | tail -n1)"

urlpath() {  # Windows path under the package folder, URL-encoded: \LocalState\<rel>
    python3 -I -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

post() {  # $1 = local file, $2 = console folder (Windows path), $3 = extract true|false
    echo "Uploading $(basename "$1") ($(du -h "$1" | cut -f1)) to $2 ..."
    code="$(curl "${auth[@]}" -o "$work/resp" -w '%{http_code}' \
        -H "X-CSRF-Token: $csrf" \
        -F "file=@$1$([ "$3" = true ] && echo ';type=application/zip')" \
        "$base/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$pfn&path=$(urlpath "$2")&extract=$3")"
    if [ "$code" != 200 ]; then
        echo "Upload of $(basename "$1") failed: HTTP $code" >&2
        cat "$work/resp" >&2; echo >&2
        exit 1
    fi
}

if [ $# -gt 0 ]; then
    for rel in "$@"; do
        rel="${rel#./}"
        [ -f "$game/$rel" ] || { echo "Not a file in $name: $rel" >&2; exit 1; }
        dir="$(dirname "$rel")"
        target="\\LocalState\\$name"
        [ "$dir" = . ] || target="$target\\${dir//\//\\}"
        post "$game/$rel" "$target" false
    done
    echo "Done. Restart the game in RetroArch to pick up the changes."
    exit 0
fi

# Linux-only files the libretro core never uses.
skip='Game.AppImage|discord_game_sdk.so'

cd "$(dirname "$game")"
parts=()
for entry in "$name"/*; do
    b="$(basename "$entry")"
    [[ "$b" =~ ^($skip)$ ]] && continue
    [ -d "$entry" ] && parts+=("$entry")
done
# Loose top-level files go together in one zip.
python3 -I - "$work/files.zip" "$name" "$skip" <<'EOF'
import os, re, sys, zipfile
out, name, skip = sys.argv[1:]
with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as z:
    for f in sorted(os.listdir(name)):
        p = os.path.join(name, f)
        if os.path.isfile(p) and not re.fullmatch(skip, f):
            z.write(p)
EOF
post "$work/files.zip" '\LocalState' true
for d in "${parts[@]}"; do
    z="$work/$(basename "$d").zip"
    python3 -I - "$z" "$d" <<'EOF'
import os, sys, zipfile
out, top = sys.argv[1:]
with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as z:
    for root, dirs, files in os.walk(top):
        dirs.sort()
        if not files and not dirs:
            z.write(root)  # keep empty folders
        for f in sorted(files):
            z.write(os.path.join(root, f))
EOF
    post "$z" '\LocalState' true
    rm -f "$z"
done
echo "Done. In RetroArch: Load Content -> LocalState folder -> $name -> Game.ini"
