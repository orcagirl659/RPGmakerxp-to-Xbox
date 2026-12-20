# Stage 2 build environment: cross-compiles the mkxp-z libretro core for Windows with llvm-mingw.
# The same toolchain builds both targets:
#   x86_64-w64-mingw32-clang     -> desktop win64 core (baseline, milestone M2)
#   x86_64-w64-mingw32uwp-clang  -> UWP x64 core for RetroArch UWP / Xbox (milestone M3)
# The UWP wrappers compile with WINAPI_FAMILY=WINAPI_FAMILY_APP and link against windowsapp + ucrtapp,
# so most calls to APIs that UWP forbids fail at compile or link time, not on the console.
FROM docker.io/library/ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        ccache cmake diffutils git make ninja-build python3 python3-pip ruby \
        gcc g++ curl xz-utils ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN pip3 install --break-system-packages "meson>=1.4,<2"
# Pinned to the release upstream's CI uses, but the UCRT build: UWP requires UCRT, not msvcrt.
ARG LLVM_MINGW=llvm-mingw-20260224-ucrt-ubuntu-22.04-x86_64
RUN curl --retry 5 -L https://github.com/mstorsjo/llvm-mingw/releases/download/20260224/${LLVM_MINGW}.tar.xz \
        | tar -xJ -C /opt && mv /opt/${LLVM_MINGW} /opt/llvm-mingw \
    && cd /opt/llvm-mingw/x86_64-w64-mingw32/lib && rm libc++.dll.a libunwind.dll.a libwinpthread.dll.a libpthread.dll.a
# ^ Static runtime only: the core must not import libc++.dll and friends (a UWP package can't load them), and
#   meson's link line can switch the linker back to -Bdynamic before the driver adds -lc++.
ENV PATH=/opt/llvm-mingw/bin:$PATH
WORKDIR /work
