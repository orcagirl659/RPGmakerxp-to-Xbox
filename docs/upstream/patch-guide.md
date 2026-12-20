# Our patches, in plain English

What each patch does, why we need it, and where it should go. Use it to answer maintainers' questions. Every
patch file also starts with a technical description.

Where a patch goes:
- **Send first**: a clear bug in mkxp-z's libretro code (PR #255). Easy to explain and easy to accept.
- **Discuss first**: a new feature or a changed default. Ask before sending code.
- **Other project**: the bug is in a library that mkxp-z uses, so the fix goes to that library.
- **Keep**: only for one game, or only for how we package things.

Before a patch can go upstream it has to be split or rebased onto white-axe's `libretro` branch. Our patches
build on each other: for example, `input-keyboard-text` assumes `input-extra-buttons` is applied first, and it
contains Reborn-only keyboard keys that must come out.

## Send first: bugs in the libretro core

| Patch | The problem in one sentence | How it was found and tested |
|---|---|---|
| `icculus-physfs-eb3383b/retro-dirsep.patch` | On Windows and Xbox the core crashed on start with an assertion, because PhysFS wants folder paths to end in `\` and the core passed `/`. | First Windows test. Every game loads now. |
| `input-controller-positional.patch` | Xbox A and B were swapped (also X and Y) for games that read the controller directly, because SDL and RetroArch name buttons by different positions. | Pokémon Insurgence: A cancelled. Fixed on the Xbox. |
| `input-pad-api-no-key-mirror.patch` | Games that read both the keyboard and the controller saw every button press twice, so menus skipped options. | Insurgence D-pad skipping. A test game proves 1 tap = 1 move; fixed on the Xbox. |
| `input-analog-axes.patch` | Analog sticks and triggers always read as "not moved" (the code was an unfinished TODO). | Reborn's analog turbo on L2. |
| `core-resize-avinfo.patch` | When a game made its window bigger (2x zoom), the picture was cropped, because the core used a RetroArch call that can't grow the screen. | Reborn's 2x mode. |
| `sandbox-file-exist-alias.patch` | `System.file_exist?` exists on desktop mkxp-z but was missing here, so games calling it crashed. | Reborn crashed at start. |
| `input-keyboard-text.patch` (bug-fix part only) | Keyboard key codes were read in the wrong numbering (Enter came through as J); text typing wasn't wired up; and the keyboard did nothing while RetroArch's "Game Focus" was on. | Typing names in Reborn. Note: this patch also holds Reborn-only extra keys (Shift = run, Tab/M/T = turbo, F7 = mute); those are not part of the upstream version. |
| `sandbox-ruby-startup.patch` (RbConfig and io/wait part only) | Two standard Ruby pieces didn't load in the sandbox, so games using them crashed at start. | Reborn's update checker. |

## Discuss first: features

| Patch | What it adds | Why a maintainer might hesitate |
|---|---|---|
| `sandbox-ruby-startup.patch` (Win32API part; source in `scripts/dev/win32api.rb`) | Stand-ins for the Windows functions old RPG Maker games call most (reading and writing INI files, checking keys, window size, the clock). Unknown functions are logged once and return 0 instead of crashing. | It's a lot of Ruby code (a few hundred lines), and they may prefer another design. It's the biggest help for compatibility, though. |
| `sandbox-net-sockets.patch` | Plain internet connections (no encryption) from inside the sandbox. Reborn's online play works on the Xbox with it. | It opens network access from game scripts, so they may want an on/off option. |
| `input-extra-buttons.patch` | A core option to pick the default controller layout: Xbox-style (bottom button confirms, now the default), Nintendo-style (mkxp-z's original) or Pokémon Reborn. Also adds buttons D, E and F, which games made for Reborn's version of mkxp-z need. | It changes the default layout. Discuss the default and the option names. Auto-picking the Reborn layout from the game title is a judgement call. |
| `core-frame-catchup.patch` | Lets a game's own fast-forward work: when a game asks for more than 60 frames per second, the core runs extra frames. | Changes timing; they'll want to know it can't make slow games slower (it can't: it only kicks in when the game asks for more than 60). |
| `preload-libretro-compat.patch` | A built-in script with fixes for game add-ons that need Windows DLLs. Right now: games using the "H-Mode7" 3D map add-on get flat maps instead of crashing. | Game-specific workarounds inside the engine. Some maintainers prefer not to have them. |
| `sandbox-settings-hint.patch` | F1 (which opens the key settings window on PC) shows a hint pointing to RetroArch's menu instead. | Small; mostly a question of wording. |
| `audio-se-position.patch`, `tilemap-shared-autotiles.patch` | Two functions that Pokémon Reborn's own version of mkxp-z added (sounds placed left/right, animated tiles kept in step). | They belong to Reborn's version; the mkxp-z maintainers may want those authors involved. The tile one is our best guess at how Reborn's unpublished code behaves. |

## Other projects

| Patch | Goes to | What it fixes |
|---|---|---|
| `libsndfile-1.2.2/id3-padding.patch` | libsndfile (github.com/libsndfile/libsndfile) | MP3 files with a tag at the start failed to play when opened the way mkxp-z opens them, so The Witch's House was silent. Two bugs: padding after the tag, and the file position after skipping the tag. |
| `patches/uwp/*` (fluidsynth, physfs, mpg123, openal-soft) | Each library, or mkxp-z's build files if they want Xbox builds | The libraries only knew how to build for Xbox/UWP with Microsoft's compiler, not with the free llvm-mingw one we use. Only needed if libretro or mkxp-z build the core for Xbox with llvm-mingw. |

## Keep

- `patches/games/reborn-19.5.0/*`: changes to Pokémon Reborn's own scripts. They're for the Reborn team if
  anyone; we don't ship game files.
- `scripts/xbox/*`, `scripts/make-release.sh`, `scripts/test*`: our own tools. The headless test runner
  (`scripts/test/headless-frontend.c`) could be useful to mkxp-z for automated testing, if they want it.

## Answering "was this AI-generated?"

Say yes, and that you tested each change on the Xbox and with the headless runner. If they ask how a change
works, the patch's header and this page should cover it. For anything deeper, say you'll check and come back
rather than guessing.
