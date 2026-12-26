# Keyboard first

How to move from the mouse to the keys, one app at a time, with the cheat sheet beside the work; and how the cheat
sheet is kept: three JSON files, one per app, that are also where the kit's own keys come from.

The sheet itself: [cheatsheet.md](cheatsheet.md) (generated), or `kitx keys show` in a terminal.

## The path

- **A week a step, one app at a time.** Each key has a step, 1 to 5. Start with one app (the one used most) at
  step 1: six keys at most. When they come without thinking, move that app to step 2 (`kitx keys step <app> 2`),
  then start the next app at step 1. Five steps of three apps is about fifteen weeks; nobody has to hurry.
- **The sheet beside the work.** `kitx keys show <app>` prints the keys up to the app's step, by group; a pane or a
  tab of its own keeps it in sight (in WezTerm: `Leader |`, then `kitx keys show wezterm`). `--all` prints every
  step. No app named: all three.
- **Three habits** carry more than any single key:
  1. **The command palette** (VS Code Ctrl+Shift+P): every command by its name. When the key isn't known, the
     palette shows it beside the name: the way new keys are learned.
  2. **Fuzzy open** (VS Code Ctrl+P, a file by a part of its name; in the shell fzf's Ctrl+T a file and Alt+C a
     folder; Ctrl+R the history): type a few letters instead of walking folders.
  3. **The leader** (WezTerm Ctrl+A, let go, then the key): every pane and tab key is the leader and one more key,
     so none of them collides with a program running inside.

### What each step-1 key replaces

| App | Keys | Does | The mouse move it replaces |
|---|---|---|---|
| WezTerm | `Leader \|` | split: a new pane on the right | a second window dragged beside the first |
| WezTerm | `Leader -` | split: a new pane below | the same, stacked |
| WezTerm | `Leader z` | zoom the pane to the window and back | maximising and restoring a window |
| WezTerm | `Leader c` | a new tab | the `+` of the tab bar |
| WezTerm | `Leader 1..9` | tab 1 to 9 | clicking a tab |
| WezTerm | `Leader Space` | the launcher | the drop-down beside the tabs |
| PowerShell | `Ctrl+Space` | pick a completion from a menu | (Tab Tab Tab) reading the list and clicking nothing |
| PowerShell | `Ctrl+R` | search the history backwards | scrolling back to copy an old command |
| PowerShell | `Right` | accept the suggestion | copying a command and pasting it |
| PowerShell | `Ctrl+Left`, `Ctrl+Right` | a word left, right | clicking in the line to put the cursor |
| PowerShell | `Ctrl+Backspace` | delete the word before the cursor | selecting a word with the mouse to retype it |
| VS Code | `Ctrl+Shift+P` | the command palette | the menus |
| VS Code | `Ctrl+P` | open a file by a part of its name | the Explorer's tree |
| VS Code | `Ctrl+Shift+O` | go to a symbol in the file | scrolling to a function |
| VS Code | `Ctrl+B` | show or hide the side bar | the activity bar's icons |
| VS Code | ``Ctrl+` `` | show or hide the terminal | the Terminal tab of the panel |
| VS Code | `Ctrl+1` | the first editor group | clicking into the editor |

PowerShell's "what is this key" (`Alt+?`, `WhatIsKey`) is at step 2: step 1 holds six keys at most.

## The data

`keys/<app>.json` (`wezterm`, `psreadline`, `vscode`), held to `keys/schema.json`. One entry a key:

```json
{ "id": "vscode.terminal-new-line", "keys": "Shift+Enter", "does": "Start a new line in the terminal's shell",
  "group": "Terminal", "step": 3,
  "bind": { "command": "workbench.action.terminal.sendSequence", "when": "terminalFocus", "args": { "text": "\u001b\r" } } }
```

- `id`: `<app>.<words-with-dashes>`, unique, never reused for another key.
- `keys`: one chord, or a sequence of chords separated by one space (`Ctrl+K Ctrl+S`); `{"windows": ..., "linux":
  ...}` when the two differ. Modifiers `Ctrl`, `Shift`, `Alt`, `Win`; named keys `Space`, `Enter`, `Tab`, `Esc`,
  `Backspace`, `Delete`, `Insert`, `Home`, `End`, `PageUp`, `PageDown`, `Up`, `Down`, `Left`, `Right`, `F1` to
  `F24`, `Plus` for `+`; any other key as its character. `Leader` and a range `1..9` (last, one action per digit)
  only in WezTerm.
- `does`: at most 60 characters, starting with a capital. `group`: the sheet's heading. `step`: 1 to 5, at most six
  entries at step 1.
- Exactly one of:
  - `bind`: the kit makes the key. WezTerm `{action, args}` (an action of `wezterm.action`), VS Code `{command,
    when, args}`, PSReadLine `{function}` (a PSReadLine function) or `{script}` (a function of `fzf.ps1`);
  - `default`: the app's own key; the value is the app's name for it (the action, command or function), and a test
    holds it to the app;
  - `set`: the kit sets the key elsewhere; the value says where (`fzf.ps1`).
- `wezterm.json` also holds `leader` (`{"keys": "Ctrl+A", "timeout_ms": 1500}`): the one place the leader is set.

### The commands

| Command | Does |
|---|---|
| `kitx keys check` | holds the three files to the schema and the rules above (a line `keys/<app>.json: <id>: <the cause>` each), and says which generated file is stale; exit 1 on any |
| `kitx keys render` | writes the four generated files; `--dry` only names them. Nothing changed: `nothing to change: the generated files are current` |
| `kitx keys show [<app>] [--all]` | the sheet up to each app's step, in the terminal |
| `kitx keys step <app> [<n>]` | sets the app's step (1 to 5) or prints it; kept in `~/.config/wiscokit/steps.json` (a person's, never the kit's) |

**Changing a key:** edit `keys/<app>.json`, `kitx keys check`, `kitx keys render`, commit the data and the generated
files together (CI fails on a stale one), `chezmoi apply`. The generated files, each with a first line saying so:

| File | From | Lands in |
|---|---|---|
| `home/dot_config/wezterm/keys.lua` | `keys/wezterm.json` | `~/.config/wezterm/keys.lua` |
| `home/dot_local/share/wiscokit/ps/keys.generated.ps1` | `keys/psreadline.json` | dot-sourced by `kit.ps1` after PSReadLine's options |
| `home/.chezmoitemplates/vscode-keybindings.json` | `keys/vscode.json` | VS Code's `keybindings.json` (below) |
| `docs/cheatsheet.md` | all three | this repository |

### How the defaults are held to the apps

Every `default` is checked against the app, not written from memory (`tests/Keys.Tests.ps1`):

- **WezTerm:** `wezterm show-keys` with the kit's config; each default's chord is listed against its action (the
  copy mode's under `Key Table: copy_mode`).
- **PSReadLine:** `Get-PSReadLineKeyHandler -Bound` in a fresh pwsh with `EditMode Windows`; each default's chord is
  bound to its function. (On Linux, `-Chord 'Ctrl+Alt+?'` finds nothing though `-Bound` lists the key; the test
  reads `-Bound`.) It runs on both CI runners.
- **VS Code:** its default keybindings can't be read without running it, so they are captured once per version
  into `tests/fixtures/keys/vscode-defaults-<windows|linux>.json` (key and command only), and the test holds each
  default to the file of its system.

**Capturing VS Code's defaults** (a new VS Code version, or a key added): `tests/fixtures/keys/capture/` is a small
extension whose test runner opens "Preferences: Open Default Keyboard Shortcuts (JSON)" and writes its text to the
file named by `KIT_OUT`. Run with empty, throw-away folders, so no profile or extension of yours is read:

```sh
# Linux: headless, with xvfb (apt install xvfb)
KIT_OUT=/tmp/defaults-linux.jsonc xvfb-run -a code --user-data-dir /tmp/cap-ud --extensions-dir /tmp/cap-ed \
  --disable-extensions --extensionDevelopmentPath="$PWD/tests/fixtures/keys/capture" \
  --extensionTestsPath="$PWD/tests/fixtures/keys/capture/run.js"
```

```powershell
# Windows: from a normal prompt (over SSH too: VS Code runs without the desktop for this)
$env:KIT_OUT = "$env:TEMP\defaults-windows.jsonc"; $cap = "$PWD\tests\fixtures\keys\capture"
$code = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"
Start-Process -Wait -FilePath $code -ArgumentList @('--user-data-dir', "$env:TEMP\cap-ud", '--extensions-dir',
  "$env:TEMP\cap-ed", '--disable-extensions', "--extensionDevelopmentPath=$cap", "--extensionTestsPath=$cap\run.js")
```

Then the text (JSON with comments) becomes the fixture: the comments taken out, each binding's `key` and `command`
kept, one binding a line, under a first `//` line naming the version and the system. Check: `Invoke-Pester
tests/Keys.Tests.ps1` passes, and `git diff` of the fixture shows only what the new version changed.

## VS Code's two files

Placed by the script `home/.chezmoiscripts/run_onchange_after_vscode.ps1.tmpl` (with `desktop = true` and `pwsh`
installed; the folder is `%APPDATA%\Code\User` on Windows, `~/.config/Code/User` on Linux):

- **`keybindings.json`, whole:** a generated header and the kit's binds for this system. A file that already holds
  keys of its own is first kept beside it as `keybindings.json.wiscokit-<UTC time>.bak`, and the apply says so
  (`wiscokit: VS Code's keybindings.json had keys of its own: kept as ...`). Keys of your own go in VS Code's
  Profiles or a site's file, not here: the next change of `keys/vscode.json` writes the file again.
- **`settings.json`, merged:** the kit's settings (`home/.chezmoidata/vscode-settings.json`: the font in the editor
  and the terminal, pwsh as the terminal on Windows, no start page, format on save for PowerShell, Remote-SSH's
  login terminal and time-out) are each replaced where they are or added after the last setting. Comments, trailing
  commas and every other setting stay as they were. A file that isn't JSON (with comments) is left as it is and the
  apply stops: `kitx: merge settings.json: <path>: <the cause>`.

By hand: copy the `windows` or `linux` list of `home/.chezmoitemplates/vscode-keybindings.json` into
`keybindings.json` ("Preferences: Open Keyboard Shortcuts (JSON)"), and the settings into "Preferences: Open User
Settings (JSON)", the font name in place of `{font}`.

**Check:** "Preferences: Open Keyboard Shortcuts" (Ctrl+K Ctrl+S), search `terminal.sendSequence`: Shift+Enter with
`terminalFocus` and Source **User**, above VS Code's own (System) Shift+Enter, which is for pwsh only. In the
terminal, `echo one`, Shift+Enter, `echo two`, Enter: both lines run, as one input.

![The kit's Shift+Enter in Keyboard Shortcuts, Source User](img/keys-vscode-shortcuts.png)

### Profiles

A Profile made with "Profiles: New Profile", its **Settings** and **Keyboard Shortcuts** set to **Default** (the
form's drop-downs), reads both files of the default profile: the
kit's keys and settings work in it with nothing more. VS Code records it in `globalStorage/storage.json`
(`userDataProfiles`, `useDefaultFlags: {settings: true, keybindings: true}`). A profile with its own settings or
keybindings does not get the kit's: the kit only writes the default profile's files.

![Shift+Enter in a profile "Work" (the WO badge): two lines, one input](img/keys-vscode-work-profile.png)

## What was seen

2026-12-26, Windows 11 test machine (a local account), VS Code 1.151.1, the kit applied by `chezmoi apply`:
VS Code had no `keybindings.json` or `settings.json` before; both were written, the terminal showed the kit's font.
Shift+Enter in the terminal added a continuation line, Enter ran both lines (the default profile, then two profiles
"Home" and "Work" made by hand with Settings and Keyboard Shortcuts from Default; the check above in "Work").
Keyboard Shortcuts showed the kit's binding as Source User. On Linux (Ubuntu, the same VS Code in a throw-away home):
a `settings.json` with a comment and a trailing comma got the kit's settings and kept both. The defaults of all three
apps held against the apps: `wezterm show-keys` (20240203), PSReadLine 2.4.5 on pwsh 7.7.0 (Linux; Windows on CI), VS Code's captured
defaults for both systems.
