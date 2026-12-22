<!-- Draft comment for mkxp-z PR #255 (https://github.com/mkxp-z/mkxp-z/pull/255). Edit freely before posting:
     it should sound like you. Post it as a comment on the PR, or open an issue on mkxp-z and link the PR. -->

Hi @white-axe, thanks for the libretro core. I've been using PR #255 (at 720334e) to run RPG Maker games on an
Xbox Series X in Developer Mode, through RetroArch's UWP build, and on the way I found some bugs. Would fixes for
these be welcome, and if so, where should I send them: pull requests against your `libretro` branch, or later
against `dev`?

Up front: I wrote these fixes with a lot of help from an AI coding assistant (Claude). I've tested every one, on
the console and with a headless test runner that loads the core in a tiny libretro frontend and scripts the
inputs. I'll keep each pull request small and explain exactly what it changes and why.

Bugs, each with a small fix:

1. **The core aborts on load on Windows and Xbox.** PhysFS's base and user dirs are set to `"/"`, and
   `PHYSFS_init` asserts that they end in the platform separator, which is `\` on Windows.
2. **A and B are swapped for games that read `Input::Controller`.** `mkxpDefaultControllerMapping` maps the SDL
   face buttons by name, but SDL names them by Xbox position and the RetroPad by SNES position. On an Xbox
   controller, A cancels and B confirms in Pokémon Essentials games such as Pokémon Insurgence.
3. **Games that read `Input::Controller` see every press twice.** The controller is also mirrored onto keyboard
   keys, so a game that checks both moves the cursor twice per D-pad tap.
4. **`Input::Controller` analog axes always read 0.** `getControllerAxisValue` is still a TODO.
5. **The picture is cropped after a game makes its window bigger.** For example `Graphics.resize_screen`, or
   zooming 2x. `SET_GEOMETRY` can't raise `max_width`/`max_height`, so the core needs `SET_SYSTEM_AV_INFO` there.
6. **`Input.pressex?` and friends read Integer arguments as SDL scancodes.** Desktop mkxp-z reads them as Windows
   virtual-key codes, so `Input.pressex?(0x0D)` (Enter) checks J. Related bugs:
   - `Input.text_input = nil` turns text input on;
   - `Input.text_input` and `Input.gets` don't receive typed characters;
   - the keyboard doesn't control the game at all while RetroArch's Game Focus is on.
7. **`System.file_exist?` is missing in the sandbox.** Desktop mkxp-z has it, but the sandbox binding only
   defines `file_exists?`.
8. **Sandbox Ruby startup:** `RbConfig` isn't loaded (RubyGems is off, so nothing preloads it), and
   `require 'net/http'` fails because `io/wait` isn't available.

I also have changes that are features rather than bug fixes. I'd only send those if you want them:
- a Ruby emulation of the most common `Win32API` calls (INI files, key states, window metrics);
- plain TCP sockets for the sandbox;
- a core option to choose the default controller layout (Xbox-style, where the bottom button confirms, or the
  current one);
- `Input::D/E/F` for games built for Pokémon Reborn's mkxp-z fork;
- running several game frames per `retro_run` when a game sets a frame rate above 60;
- patches that let the third-party libraries build for UWP with llvm-mingw.

Everything is GPL, and my patches are public at https://github.com/orcagirl659/RPGmakerxp-to-Xbox. 
My dicord username is also Orcaboi659 if you want to get in contact! Happy to change the approach
on any of these, or to just file them as issues if you'd rather fix them your own way.
