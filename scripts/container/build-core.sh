#!/usr/bin/env bash
# Runs inside the rmxp-xbox-core container (see scripts/build-core.sh). Argument: uwp or win64.
set -euo pipefail
target="$1"
case "$target" in
    uwp)   triple=x86_64-w64-mingw32uwp ;;
    win64) triple=x86_64-w64-mingw32 ;;
esac
bdir=/work/build/core-$target
mkdir -p "$bdir"

# -static links libc++, libunwind and winpthreads into the core: a UWP package can only load
# DLLs it ships, so the core must not depend on llvm-mingw's runtime DLLs.
cat > "$bdir/cross.toml" << EOF
[binaries]
c = ['ccache', '$triple-clang']
cpp = ['ccache', '$triple-clang++']
ar = 'llvm-ar'
strip = 'llvm-strip'
windres = '$triple-windres'
cmake = 'cmake'
[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
[built-in options]
c_link_args = ['-static']
cpp_link_args = ['-static']
EOF

cd /work/upstream/mkxp-z
git config --global --add safe.directory "$(pwd)"
[ -f "$bdir/build.ninja" ] || meson setup --prefix "/work/out/core-$target" --cross-file "$bdir/cross.toml" \
    --buildtype release -Dstrip=true -Db_lto=true -Dlibretro=true -Dlibretro_save_states=true \
    -Dsandbox_path=/work/build/sandbox-out "$bdir"

# Our fixes to mkxp-z's subprojects, from patches/<target>/<subproject dir>/*.patch. meson setup has
# unpacked the subprojects by now and ninja hasn't compiled them yet. Already-applied patches are skipped.
for p in /work/patches/"$target"/*/*.patch; do
    [ -e "$p" ] || continue
    sub=/work/upstream/mkxp-z/subprojects/$(basename "$(dirname "$p")")
    if patch -d "$sub" -p1 -R -s -f --dry-run < "$p" > /dev/null 2>&1; then
        echo "patch already applied: ${p#/work/}"
    else
        echo "applying patch: ${p#/work/}"
        patch -d "$sub" -p1 -N -s < "$p"
    fi
done

ninja -C "$bdir"
meson install -C "$bdir" --no-rebuild --tags mkxp-z

dll=$(ls /work/out/core-"$target"/*.dll)
echo "== Imported DLLs of $dll"
/work/scripts/container/check-imports.sh "$target" "$dll"
