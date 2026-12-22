# Stage 1 build environment: compiles Ruby + mkxp-z bindings to WASM, then to C via wasm2c.
# Mirrors the "LR sandbox" job in upstream's .github/workflows/autobuild.yml.
FROM docker.io/library/ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        ccache cmake diffutils git make ninja-build python3-pip ruby universal-ctags \
        gcc g++ curl python3 xz-utils ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# Ubuntu 24.04's binaryen (108) is too old: Ruby's `wasm-opt --asyncify --no-inline=...` step fails, and since
# Ruby's Makefile ignores that failure, sandbox.wasm comes out without asyncify. Upstream CI gets a newer one
# from ubuntu-latest. Linked into /usr/bin because an existing build dir has /usr/bin/wasm-opt baked in.
ARG BINARYEN=version_133
RUN curl --retry 5 -L https://github.com/WebAssembly/binaryen/releases/download/${BINARYEN}/binaryen-${BINARYEN}-x86_64-linux.tar.gz \
        | tar -xz -C /opt && mv /opt/binaryen-${BINARYEN} /opt/binaryen \
    && ln -s /opt/binaryen/bin/* /usr/bin/ && wasm-opt --version
RUN pip3 install --break-system-packages "meson>=1.4,<2"
# Must match expected_wasi_sdk_version in upstream's libretro/meson.build.
RUN curl --retry 5 -L https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-35/wasi-sdk-35.0-x86_64-linux.tar.gz \
        | tar -xz -C /opt && mv /opt/wasi-sdk-35.0-x86_64-linux /opt/wasi-sdk
WORKDIR /work
