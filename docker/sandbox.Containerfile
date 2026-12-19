# Stage 1 build environment: compiles Ruby + mkxp-z bindings to WASM, then to C via wasm2c.
# Mirrors the "LR sandbox" job in upstream's .github/workflows/autobuild.yml.
FROM docker.io/library/ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        binaryen ccache cmake diffutils git make ninja-build python3-pip ruby universal-ctags \
        gcc g++ curl python3 xz-utils ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN pip3 install --break-system-packages "meson>=1.4,<2"
RUN curl --retry 5 -L https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-30/wasi-sdk-30.0-x86_64-linux.tar.gz \
        | tar -xz -C /opt && mv /opt/wasi-sdk-30.0-x86_64-linux /opt/wasi-sdk
WORKDIR /work
