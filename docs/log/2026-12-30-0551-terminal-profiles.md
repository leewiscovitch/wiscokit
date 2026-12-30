# 2026-12-30 05:51 UTC · Four PowerShells in Windows Terminal, kitx in 5.1, LeopardWM's wheel

## Done

- **Windows Terminal's menu:** PowerShell 7 (the default), PowerShell 7 (Admin), Windows PowerShell 5.1, Windows
  PowerShell 5.1 (Admin); the Admin ones elevate and have a dark red tab. The profiles are in the fragment
  (`home/.chezmoidata/terminal-profiles.json`); the default, the order and hiding the older entries are in `settings.json`,
  set by the new `kitx wt-profiles` (`--dry`, `--remove`), which the apply runs. New key `terminal_profiles`, `on` with
  every profile, `work` too.
- **`kitx` in Windows PowerShell 5.1 and cmd:** `~/.local/bin/kitx.cmd`, that folder on the user's PATH. Not a function in
  5.1's profile: with Windows' default policy (`Restricted`) no profile loads there.
- **An elevated pwsh:** `kit.ps1` passes over a tool whose winget link can't be followed. Before, it printed .NET's
  and the program's errors at the start.
- **LeopardWM:** Ctrl+Alt+wheel walks the workspaces, the empty ones passed over (`[gestures]`, `[behavior]`).
- `Json.psm1`: a last value with a comment behind it and no comma was read with the comment as part of it.

## Found

- **A fragment can't hide a profile the file already lists:** Windows Terminal writes `"hidden": false` into
  `settings.json` for every profile it generates, and the user's file wins (its source, release 1.25). `elevate` in a
  fragment is read like any other profile key.
- A fragment's profile that the file lacks but Windows Terminal has seen before counts as deleted by the user and
  stays hidden. So `kitx wt-profiles` writes the four entries itself.
- LeopardWM adds its default hotkeys to a config whose chords and actions don't use them: Ctrl+Alt+1 to 9 are live
  beside the kit's own keys.

## Checked

- Each new test failed first, then passed. The whole suite on Linux before the last renames in `Wt.psm1`: 330 passed, 0
  failed, 17 skipped. CI on the branch at `a70ea19`: Ubuntu 334 passed, Windows 287 passed, 0 failed, the analyzer
  clean. On Windows also `kitx` started from Windows PowerShell 5.1, and the PATH's registry value.
- `kitx wt-profiles` on a copy of a real `settings.json` with a hand-made Admin profile, WSL and own keys: the four in,
  four hidden, a second run changed nothing, `--remove` gave the first file back byte for byte.
- The new tool search in an elevated pwsh on a Windows 11 laptop (over SSH, in memory): Starship, fzf and atuin
  found, zoxide and eza passed over in silence.

## Not run

- The four profiles at a desktop: the menu, the consent prompt, the tab's colour, the kit's profile in an elevated
  window. The apply's two new scripts on a real Windows home.
- LeopardWM's wheel and the empty workspaces (from 0.4.7's source).

## Next

The owner applies it on his laptop and tries the four entries and the wheel.
