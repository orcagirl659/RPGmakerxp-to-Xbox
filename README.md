# RPG Maker games on Xbox

Play RPG Maker XP, VX and VX Ace games on an Xbox Series X|S in Developer Mode, with a controller.

This project builds [mkxp-z](https://github.com/mkxp-z/mkxp-z), an open-source player for RPG Maker games, as a
core for RetroArch, and fixes what stopped games from running or playing well on the Xbox. It includes a Windows
tool that copies a game to the console.

> **Status: early.** Games run on a real Xbox Series X, but there is no ready-to-install release yet.
> Instructions for players will come with the first release. Until then this repository is for people who want
> to build and test it.

## What works

| Game | Engine | Result |
|---|---|---|
| Pokémon Reborn | XP | Plays on Xbox: saves, controller, 2x zoom, fast-forward, online trading |
| Pokémon Insurgence | XP | Plays on Xbox. The 3D map add-on (H-Mode7) is off, so those maps are flat |
| The Witch's House | VX | Reaches gameplay with music (tested on PC only so far) |
| Ao Oni | XP | Reaches gameplay; needs the RPG Maker XP RTP (tested on PC only so far) |

More games are being tested. If you try one, please open an issue with the game's name and what happened.

**Which games can work:** games made with RPG Maker **XP**, **VX** or **VX Ace**. To check, look in the game's
`Data` folder: `.rxdata` files mean XP, `.rvdata` VX, `.rvdata2` VX Ace. Games with `RPG_RT.exe` (RPG Maker
2000/2003), a `www` folder (MV/MZ), or made with other engines like Wolf RPG Editor won't work.

**Known limits:**
- Games that need their own Windows DLL files may lose that feature or not run. Common Windows functions
  (settings files, key checks, window size) are handled.
- Name entry needs a USB keyboard unless the game has an on-screen letter grid. Many Pokémon fan games do.
- Very script-heavy games may run slower than on a PC.

## Controls

The bottom button confirms and the right button cancels, as in most Xbox games:

| Xbox | Game button | Usually |
|---|---|---|
| A | C | Confirm / talk |
| B | B | Cancel / menu |
| Y | A | Varies by game (often run) |
| X | X | Varies by game |
| LB / RB | L / R | Page up / down |
| LT / RT | Ctrl / Shift | Varies by game |
| Start | Alt | |
| Left / right stick click | Y / Z | |

Games that read the controller themselves (such as Pokémon Insurgence) use their own layout. You can remap
everything in RetroArch's Quick Menu → Controls, and switch the whole layout to Nintendo-style or Pokémon Reborn's
under Quick Menu → Core Options.

## Your games

This project doesn't include any games, the RPG Maker RTP or fonts. Use your own copies of games you're allowed to
play: the free and paid games their creators publish.

## For developers

Builds run on Linux in podman containers; packaging runs on Windows with the Windows SDK.

```bash
./scripts/fetch-upstream.sh      # mkxp-z (PR #255, the libretro core) at the pinned commit -> upstream/
./scripts/build-sandbox.sh       # Ruby -> WebAssembly -> C, platform-independent -> build/sandbox-out/
./scripts/build-core.sh uwp      # Xbox core -> out/core-uwp/mkxp-z_libretro.dll (checks UWP-allowed imports)
./scripts/build-core.sh win64    # desktop Windows core -> out/core-win64/
./scripts/build-core.sh linux    # native core for the headless tests -> out/core-linux/
./scripts/make-release.sh 0.1.0  # core zip + complete source archive (GPL) -> out/release/0.1.0/
```

- **Patches:** `patches/common/<library>/` apply to every build, and `patches/uwp/` only to the Xbox build.
  [docs/upstream/patch-guide.md](docs/upstream/patch-guide.md) explains each one in plain English.
- **Getting the core onto the Xbox:** RetroArch on Xbox only loads cores packaged inside its app.
  `scripts/xbox/repack-retroarch.ps1` adds the core to RetroArch's UWP `.appx` and signs it; install the result
  through Device Portal.
- **Installing a game:** drag the game folder onto `scripts/xbox/install-game.bat` on Windows. It sends the
  game, the RTP the game needs and the core's `.info` file through Device Portal. To replace changed files, run
  `install-game.ps1 -Game <folder> -Update <file>`. From Linux, use `scripts/xbox/upload-game.sh`.
- **Testing without a console:**
  ```bash
  ./scripts/test-game.sh <game dir> <out dir> [frames]   # one game, headless: log.txt + screenshots
  ./scripts/test-batch.sh <games dir> <out dir> [frames] # every game in a folder -> summary.md
  ./scripts/test/make-compat-game.sh                     # self-test game -> build/test/compat-game
  ```
  The runner loads the core in a small libretro frontend (`scripts/test/headless-frontend.c`) with software
  OpenGL, scripts button presses and saves screenshots.

How it runs on the Xbox: RetroArch's UWP build gives the core an OpenGL 4.6 context (Mesa on Direct3D 12). The
game's Ruby scripts run in mkxp-z's sandbox, where Ruby is compiled to WebAssembly and then to C, so it needs no
Xbox-specific port. The core is built with llvm-mingw's UWP toolchain, and the build fails if the DLL imports any
Windows function that UWP apps aren't allowed to use.

## Contributing upstream

The goal is to get these fixes into mkxp-z and the core into RetroArch's official Xbox builds, so no repackaging
is needed. [docs/upstream/](docs/upstream/) tracks that.

## How this was made

Most of the code and patches were written with help from an AI coding assistant (Claude), and every change was
tested on a real Xbox Series X or with the headless test runner above.

## License

mkxp-z is GPLv2 or later, and so is everything here that is built into the core. Each release includes the
complete source.
