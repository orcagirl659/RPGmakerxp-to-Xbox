#!/usr/bin/env bash
# Runs inside the rmxp-xbox-core container (see scripts/build-core.sh). Argument: uwp, win64 or linux
# (linux = native build used only by the headless test runner, scripts/test-game.sh).
set -euo pipefail
target="$1"
# uwp: the wrapper adds -lwindowsapp only after every user -l option, so meson's default desktop libraries
# (winlibs: -lkernel32 -luser32 ...) and subprojects' -l options would win and import desktop DLLs such as
# KERNEL32.dll. Put windowsapp first and drop the winlibs; whatever windowsapp lacks then shows up in
# check-imports.sh instead of being hidden.
case "$target" in
    uwp)   triple=x86_64-w64-mingw32uwp; link_first=", '-lwindowsapp', '/work/build/core-uwp/libuwpshims.a'"; winlibs="
c_winlibs = []
cpp_winlibs = []" ;;
    win64) triple=x86_64-w64-mingw32; link_first=""; winlibs="" ;;
    linux) triple=""; lto=false ;;
esac
bdir=/work/build/core-$target
mkdir -p "$bdir"

# uwp: stand-ins for Win32 functions the prebuilt C++ runtime calls but UWP lacks (see uwp-shims.c).
if [ "$target" = uwp ]; then
    $triple-clang -O2 -c /work/scripts/container/uwp-shims.c -o "$bdir/uwp-shims.o"
    llvm-ar rcs "$bdir/libuwpshims.a" "$bdir/uwp-shims.o"
fi

# -static links libc++, libunwind and winpthreads into the core: a UWP package can only load
# DLLs it ships, so the core must not depend on llvm-mingw's runtime DLLs. (-static alone isn't enough:
# meson's -Wl,-Bdynamic after a static library flips the linker back, so the image also deletes the
# runtime import libraries, see docker/core.Containerfile.)
if [ "$target" != linux ]; then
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
c_link_args = ['-static'$link_first]
cpp_link_args = ['-static'$link_first]$winlibs
EOF
cross=(--cross-file "$bdir/cross.toml")
else
cross=()
fi

cd /work/upstream/mkxp-z
git config --global --add safe.directory "$(pwd)"
[ -f "$bdir/build.ninja" ] || meson setup --prefix "/work/out/core-$target" "${cross[@]}" \
    --buildtype release -Dstrip=true -Db_lto=${lto:-true} -Dlibretro=true -Dlibretro_save_states=true \
    -Dsandbox_path=/work/build/sandbox-out "$bdir"

# Our fixes to mkxp-z's subprojects, from patches/common/ (every target) and patches/<target>/, each laid out
# as <subproject dir>/*.patch. meson setup has
# unpacked the subprojects by now and ninja hasn't compiled them yet; a patch to a subproject's meson.build
# makes ninja reconfigure before building. Already-applied patches are skipped.
for p in /work/patches/common/*/*.patch /work/patches/"$target"/*/*.patch; do
    [ -e "$p" ] || continue
    sub=$(basename "$(dirname "$p")")
    # patches/<target>/mkxp-z/ patches mkxp-z itself; any other folder names a subproject.
    if [ "$sub" = mkxp-z ]; then sub=/work/upstream/mkxp-z; else sub=/work/upstream/mkxp-z/subprojects/$sub; fi
    if patch -d "$sub" -p1 -R -s -f --dry-run < "$p" > /dev/null 2>&1; then
        echo "patch already applied: ${p#/work/}"
    else
        echo "applying patch: ${p#/work/}"
        patch -d "$sub" -p1 -N -s < "$p"
    fi
done

# Test builds skip LTO: linking the sandbox with LTO takes many minutes on every rebuild.
[ "$target" = linux ] && meson configure "$bdir" -Db_lto=false > /dev/null
ninja -C "$bdir"
meson install -C "$bdir" --no-rebuild --tags mkxp-z

[ "$target" = linux ] && exit 0
dll=$(ls /work/out/core-"$target"/*.dll)
echo "== Imported DLLs of $dll"
/work/scripts/container/check-imports.sh "$target" "$dll"
