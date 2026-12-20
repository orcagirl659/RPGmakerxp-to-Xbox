# Developer tools

- `win32api.rb`: source of the Ruby Win32API emulation that sandbox-ruby-startup.patch embeds in
  `binding-sandbox/sandbox.cpp`. After editing it, embed it into the patched tree and regenerate the patch:
  `python3 scripts/dev/embed-win32api.py scripts/dev/win32api.rb upstream/mkxp-z/binding-sandbox/sandbox.cpp`
  (replaces everything from the `unless defined?(Win32API) ...` line up to the end of the `-e` script).
- `rgssad-extract.rb`: extracts one file from an RGSSAD v1 archive (Game.rgssad), e.g. Data/Scripts.rxdata, for
  debugging a game's scripts: `ruby scripts/dev/rgssad-extract.rb Game.rgssad Data/Scripts.rxdata out.rxdata`
