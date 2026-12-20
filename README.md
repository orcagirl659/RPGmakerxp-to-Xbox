# RPG Maker XP → Xbox Series X|S

Play RPG Maker XP games (first target: **Pokémon Reborn**) natively on Xbox Series X|S in **Dev Mode**.

## Approach

We don't emulate Windows. We use **mkxp-z**, the open-source RGSS runtime that Pokémon Essentials
games (including Reborn's `Game-z.exe`) already ship with, built as a **libretro core** and run
inside **RetroArch's UWP build** on the Xbox.

- mkxp-z [PR #255](https://github.com/mkxp-z/mkxp-z/pull/255) adds the libretro core. In it,
  Ruby runs as WebAssembly that wasm2c translates to portable C, so Ruby needs no OS-specific port.
- RetroArch for UWP already handles the Xbox shell, controller input, audio, and OpenGL ES through
  ANGLE (Direct3D 11). The core needs OpenGL ES 2.0 or newer.

## Pipeline

| Stage | What | Where |
|---|---|---|
| 1. Sandbox | Ruby + bindings → WASM → C (platform-independent) | Linux, `scripts/build-sandbox.sh` (podman) |
| 2. Core | Build `mkxp-z_libretro.dll` for **UWP x64** (and desktop win64 as a baseline) | Linux, `scripts/build-core.sh` (podman, llvm-mingw) |
| 3. Package | Add the core to RetroArch's UWP package, then sign it | Windows 11 VM (Windows SDK) |
| 4. Deploy | Install the package on the Xbox through Dev Mode's Device Portal | Any browser on the LAN |

## Milestones

- [x] M1: Stage 1 sandbox builds locally
- [ ] M2: Desktop win64 core (upstream target) runs Reborn in desktop RetroArch on the VM (baseline)
- [ ] M3: UWP x64 core builds and loads in RetroArch UWP (ANGLE) on the VM
- [ ] M4: Same package runs on the Xbox in Dev Mode and boots Reborn to its title screen
- [ ] M5: Playable: saves persist, controller mapping right, performance acceptable
- [ ] M6: Community release: an installable package plus docs (users supply their own game files)

## Known risks

- UWP apps can only load DLLs that ship inside their package, so the core must be bundled into RetroArch's package.
- On Xbox, a DLL built with mingw must import only APIs that UWP allows, or it won't load.
- Dev Mode apps need "Game" mode set in Dev Home, otherwise memory is capped low.
- Reborn depends on some Windows APIs (Win32API calls). mkxp-z stubs most of them, but each gap needs checking.

## Distribution

We ship the player only. Users copy their own legally obtained game files to the console.
Contact the Reborn team before any public release.

## Usage

```bash
./scripts/fetch-upstream.sh   # pin mkxp-z (PR #255) into upstream/
./scripts/build-sandbox.sh    # stage 1 -> build/sandbox-out/
./scripts/build-core.sh uwp   # stage 2 -> out/core-uwp/mkxp-z_libretro.dll (checks UWP-allowed imports)
./scripts/build-core.sh win64 # stage 2 desktop baseline -> out/core-win64/
./scripts/build-core.sh linux # native core for the headless tests -> out/core-linux/
./scripts/make-release.sh 0.1.0  # core zip + complete source archive (GPL) -> out/release/0.1.0/
```

Installing a game on the Xbox from Windows: drag the game folder onto `scripts/xbox/install-game.bat` (or run
`install-game.ps1`). It sends the game, the RTP it needs and the core's .info file through Device Portal.
Release zips include it.

Upstreaming: `docs/upstream/patch-guide.md` explains every patch and where it belongs; `docs/upstream/first-message.md`
is the draft first message to mkxp-z.

Testing without a console (needs the linux core):

```bash
./scripts/test-game.sh <game dir> <out dir> [frames]  # one game, headless: log.txt + screenshots
./scripts/test-batch.sh <games dir> <out dir> [frames] # every game under a folder -> summary.md
./scripts/test/make-compat-game.sh                    # self-test game -> build/test/compat-game
```

Stage 2 uses llvm-mingw's `x86_64-w64-mingw32uwp-*` wrappers (WINAPI_FAMILY_APP, windowsapp, ucrtapp), so most
APIs that UWP forbids fail at compile time. The core links its C++ runtime statically, and after a UWP build
`scripts/container/check-imports.sh` fails if the DLL imports anything outside `api-ms-win-*` and `vcruntime140_app`.

Licensing: mkxp-z is GPLv2+, so anything we distribute that includes it is GPL too.
