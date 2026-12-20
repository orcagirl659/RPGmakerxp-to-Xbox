# Headless test runner: the core build image plus Mesa (llvmpipe) so a native Linux build of the core can run
# games without a window or GPU (EGL surfaceless). Used by scripts/test-game.sh.
FROM localhost/rmxp-xbox-core
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        libegl1 libegl-dev libgl1-mesa-dri libgl-dev libegl-mesa0 \
    && rm -rf /var/lib/apt/lists/*
