# 2026-12-30 16:10 UTC · Script windows and LeopardWM: applied, and seen at a desktop

## Done

- The owner applied the kit at `a95b1a2` on his laptop. `docs/leopardwm.md` "Script windows" says what was seen.

## Checked

By the coordinating session, on the owner's word, at 16:07 UTC, and reported to this one:

- A one-off scheduled task in the signed-in user's session (interactive, not elevated) ran a hidden PowerShell: it listed the
  visible windows' positions (`EnumWindows`, `GetWindowRect`), opened `cmd /c timeout 3`, listed them again 0.7 s and 2.0 s
  in, and 1 s after it closed. This is how a session over SSH can check a desktop it can't see.
- The console window was of class `ConsoleWindowClass`, 1013x618 at 101,101. The full-screen window stayed at 4,10, 1276x764,
  all four times and kept the focus; the off-screen columns didn't move. The task and its files are removed.

## Not run

- `kitx console --remove` on a real user's setting (the tests run it on a registry key of their own).

## Next

Nothing planned.
