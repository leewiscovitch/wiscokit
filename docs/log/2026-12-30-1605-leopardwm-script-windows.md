# 2026-12-30 16:05 UTC · Script windows no longer shift LeopardWM's full-width window

## Done

- **A window rule** (`home/.chezmoidata/leopardwm.json`): `^ConsoleWindowClass$`, `ignore`. The plain console is never tiled.
- **The plain console as Windows' default terminal** (this user's), so that script windows are of that class: `kitx console`
  (`--dry`, `--remove`; `tools/kitx/Console.psm1`), run by the apply. New key `plain_console`, `on` with every profile; it acts
  only with `leopardwm = "on"` and LeopardWM installed, else the apply puts back what the kit had changed.
- `kitx doctor`'s row `plain console`. `docs/leopardwm.md` "Script windows": what changes for one's own windows, by hand, the
  way back, a check.

## Found (LeopardWM 0.4.7's source)

- Its own filter (`is_transient_console_host`) skips a plain console only while the title is the program's path or ends in
  `.exe`; at the focus, with a real title, it is tiled. An `ignore` rule holds in both places.
- A script window in Windows Terminal has Windows Terminal's class and program: no rule can tell it from one's own.
- Windows gives a new process its own `ProgramFiles`: a test can't redirect it through the environment.

## Checked

- The new tests failed first, then passed. CI at `2812530`: Ubuntu 344 passed, Windows 308 passed, 0 failed, the analyzer clean;
  on Windows with the registry's values on a key of the test's own (set, a second run, `--dry`, `--remove`, none there before,
  another terminal chosen since).
- The whole suite on Linux at the commit before the tests' last fix: 340 passed, 0 failed.

## Not run

- At a desktop: the apply on a real Windows home, a script window beside a full-width one (a session over SSH sees no desktop).

## Next

The owner applies it on his laptop and does the check in "Script windows".
