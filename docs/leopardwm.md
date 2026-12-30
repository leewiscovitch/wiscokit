# LeopardWM: the scrolling tiler on Windows

LeopardWM ([jcardama/LeopardWM](https://github.com/jcardama/LeopardWM), GPL-3.0, Rust) tiles Windows 11's windows the
way niri does on Linux: they stand in columns on one horizontal strip, and the screen scrolls over it. Its base key
is **Ctrl+Alt** ("Mod" below), so Windows' own Win+ keys stay. The kit installs it at a pinned version, writes its
config from the kit's data and starts it at sign-in, when the kit's key `leopardwm` is `on`.

## Which machines

| Profile | `leopardwm` | |
|---|---|---|
| `homelab` | `on` by default | `leopardwm = "off"` in the config turns it off |
| `default` | `off` by default | `leopardwm = "on"` turns it on |
| `work` | `off`, fixed | `on` stops the apply: an unsigned program with global keyboard hooks and a Defender exclusion is for a work machine's rules to allow first ("A work machine" below) |
| a name of one's own | `off` by default | as `default` |

## Installing it

Two steps: the program once per machine, in an elevated prompt; the rest by the apply, in a normal one. The elevated one
may be PowerShell 7 or Windows PowerShell 5.1: `kitx` is in both ([shell.md](shell.md) "`kitx` outside pwsh"; a window
opened after the apply that brought it).

```powershell
# run in PowerShell as administrator (once a machine, and once a new pinned version)
kitx leopardwm install --dry     # what it would do; changes nothing
kitx leopardwm install
```

```powershell
# a normal PowerShell
chezmoi apply                     # the config, and autostart at sign-in
kitx doctor                       # rows leopardwm, leopardwm running, leopardwm exclusion, plain console
```

What `kitx leopardwm install` does, in this order, stopping at the first fault:

1. **Defender is the running antivirus?** (`(Get-MpComputerStatus).AMRunningMode` is `Normal`.) If not, no
   exclusion is needed and none is made; it says so.
2. **A policy that ignores local exclusions** (`DisableLocalAdminMerge = 1` under
   `HKLM\SOFTWARE\Policies\Microsoft\Windows Defender`) stops it here: nothing is installed.
3. **The exclusion of one file,** `C:\Program Files\LeopardWM\leopardwm.exe` (`Add-MpPreference -ExclusionPath`),
   added and read back (`Get-MpPreference`). Refused, or not kept: it stops, nothing is installed.
4. **The zip** from upstream's release, its SHA-256 checked against `packages/windows.json`'s pin, then unpacked
   into a temporary folder and **each program's SHA-256** checked against its own pin (`files`).
5. **Into `C:\Program Files\LeopardWM`** (the old folder replaced: stop LeopardWM first, `lwm stop`), the hashes
   checked again there, the folder on the machine's PATH, a Start menu link for all users, a stamp in
   `%ProgramData%\wiscokit\pkg\leopardwm`.

A fault after step 3 removes what it made: the folder and the exclusion it added (one that was there before stays).

**The apply never elevates.** Its releases step says `leopardwm: not installed: run in PowerShell as administrator:
kitx leopardwm install` and goes on. Its LeopardWM script runs `lwm autostart enable` (LeopardWM's own `HKCU` Run
entry) once the program is there, and `lwm reload` when the config changed and LeopardWM is running. It runs
again when the program appears and when the config's sources change.

## Why the exclusion, and why this folder

Defender's machine-learning layer flags `leopardwm.exe` 0.4.6 as `Trojan:Win32/Bearfoos.A!ml`: an unsigned program
that installs global keyboard and mouse hooks looks like a keylogger to a model. One engine of about seventy on
VirusTotal flagged it the same way, by its own ML score; the rest, Defender's engine there included, didn't. Without the
exclusion, real-time protection quarantines the file at the unpack or the first start.

Defender has no exclusion by hash outside Defender for Endpoint: the narrowest is one file's path. A path the user
can write would be a hole, because any program the user runs could put a file there and Defender would skip it.
`C:\Program Files` is writable only by an administrator, so the exclusion covers the pinned file and nothing a
user's program can drop. The other programs of the zip (`lwm.exe`, the watchdog, the CLI) are not excluded.

The exclusion goes when Microsoft no longer flags the file: a new pin without `exclude` (and `kitx leopardwm
install` again, which leaves an existing exclusion; take it out with `Remove-MpPreference -ExclusionPath
'C:\Program Files\LeopardWM\leopardwm.exe'` as administrator). To ask Microsoft: their file submission page,
"incorrect detection", with the file and its SHA-256.

## The keys

The kit's keys are data: `keys/leopardwm.json` ([cheatsheet.md](cheatsheet.md), `kitx keys show leopardwm`). They
are niri's habits on LeopardWM's base key:

- Mod+H / L and Mod+Left / Right: focus the column left / right
- Mod+F: widen the column to the screen; Mod+R: cycle its width (1/3, 1/2, 2/3)
- Mod+Q: close the window; Mod+V: float or tile it
- Mod+Up / Down: the workspace above / below; with Shift, the window moves there
- Mod+Space: the overview; Mod+P: pause tiling; **Ctrl+Win+Esc: let go of every window at once**

An action the kit binds loses its LeopardWM default chord, so a default the kit keeps is bound again in the data
(Mod+H / L, Mod+Shift+Left / Right, Mod+Shift+PageUp / PageDown).

## The config

`%APPDATA%\leopardwm\config\config.toml`, the whole file, made by chezmoi from:

- the `[hotkeys]` of `keys/leopardwm.json` (`kitx keys render` writes them to `home/.chezmoitemplates/leopardwm-hotkeys.toml`)
- the `[behavior]`, `[gestures]` and `[layout]` of `home/.chezmoidata/leopardwm.json` (`kit_leopardwm`), each key
  written as it stands ("The wheel and the empty workspaces", "One window, then two" below)
- the window rules of `home/.chezmoidata/leopardwm.json` (`kit_leopardwm.window_rules`; "Script windows" below), each written as
  `[[window_rules]]` with its keys (`match_executable`, `match_class`, `match_title`, `action`: `float`, `ignore`,
  `tile`)
- with profile `work`, also `home/.chezmoidata/leopardwm-work.json`'s rules (`kit_leopardwm_work`)

**LeopardWM's Settings window writes this file too.** The next `chezmoi apply` puts the kit's back (`chezmoi diff`
shows it first). A change that is to stay goes into the kit's data.

### The wheel and the empty workspaces

Hold Mod (Ctrl+Alt) and turn the mouse wheel: up is the workspace above, down the one below, as Mod+Up / Down.
Workspaces with no window are passed over.

| | Kit | LeopardWM's default | |
|---|---|---|---|
| `[gestures]` `scroll_up` | `workspace_prev` | `focus_next` | the wheel with Mod held |
| `[gestures]` `scroll_down` | `workspace_next` | `focus_prev` | |
| `[behavior]` `skip_empty_workspaces` | `true` | `false` | for the wheel, Mod+Up / Down and Mod+Shift+Left / Right |

- **To an empty workspace:** Mod+1 to Mod+9 (each screen has nine). Mod+Shift+1 to 9 moves the window there, and
  Mod+Shift+Up / Down to the next one, empty or not; you stay where you are. The number keys are LeopardWM's
  defaults, not in the kit's `[hotkeys]`: it adds every default whose chord and action the file doesn't use.
- With windows on one workspace only, the wheel does nothing. After the last one it starts again at the first.
- A minimized window counts as a window; one pinned to every workspace doesn't.
- `chezmoi apply` has a running LeopardWM read the config again (`lwm reload`); no restart is needed.

This is from 0.4.7's source and README; it was not tried at a desktop.

### One window, then two

The first window on an empty workspace fills the screen; the second makes it half and half. Two settings do it:

| `[layout]` | Kit | LeopardWM's default | |
|---|---|---|---|
| `single_column_full_width` | `true` | `false` | a row's only column fills it (0.4.7 and later) |
| `default_width_preset` | `2` | `1` | a new column opens at the second of `width_presets`: 1/2, not 1/3 |
| `width_presets` | `[0.333, 0.5, 0.667]` | the same | written out so the `2` above always means a half |

- The full width is only shown, never saved: the column keeps its own width (1/2) and has it again when a second
  one opens. Back to one column, it fills again. A third column is a half too, and the strip scrolls.
- Minimized and floating windows don't count: one window beside a minimized one fills the screen.
- A width set by hand on the only column (Mod+R, a drag of its edge) stays until a column opens or closes, or
  LeopardWM restarts.
- A column already open keeps the width it had: one opened before the setting is still 1/3 beside a second one.
  Mod+R changes it, or close and open the window.
- `single_column_full_width` is in the config file only: the Settings window has no switch for it.
- **0.4.6 and older ignore it:** an unknown key is a line in the log and in `lwm doctor`, the rest of the config is
  read as always. So an apply before the new program is installed breaks nothing; new columns are 1/2 already.

### Script windows

A script or a scheduled task often opens a console window for a second. Tiled, it makes a second column, and the
window that filled the screen jumps to half and back. Two settings together stop that:

| | Kit | Without it |
|---|---|---|
| a window rule: `match_class = "^ConsoleWindowClass$"`, `action = "ignore"` | the plain console window is never tiled | LeopardWM skips it only while its title is a path ending in `.exe`; with a real title and the focus it is tiled |
| Windows' default terminal application (this user's) | Windows Console Host, the plain console | Windows Terminal or "Let Windows decide": script windows open in Windows Terminal, and no rule can tell them from your own |

- **Windows Terminal opened by its own name stays as it is:** from the Start menu, the taskbar or `wt`, tiled, with the kit's
  profiles. WezTerm too.
- **A console program started directly gets the plain window, and that floats:** `cmd` or `pwsh` from Win+R, "Windows PowerShell"
  from the Start menu, a double-clicked `.bat`. Mod+arrows don't reach it; Alt+Tab does.
- It may still take the focus for its second, and lies over the other windows; they don't move.
- **The key:** `plain_console` in `[data.kit]`, `on` by default. It acts only with `leopardwm = "on"` and LeopardWM
  installed; otherwise the apply leaves the default terminal alone, or puts it back if the kit had set it.
  The rule is written either way.

```powershell
# a normal PowerShell; the apply does the second one by itself
kitx console --dry        # says what it would change
kitx console              # a second run says "nothing to change"
kitx console --remove     # the default terminal as it was before the kit
```

What it writes: `DelegationConsole` and `DelegationTerminal` under `HKCU\Console\%%Startup`, both
`{B23D10C0-E52E-411E-9D5B-C09FDF709C7D}`. The values it found are kept under `HKCU\Software\wiscokit\Console`, which
`--remove` reads. New console windows follow at once; open ones stay.

- **By hand:** Windows Terminal, Settings → Startup → Default terminal application → Windows Console Host. A choice made there
  later stays: the apply runs the command again only when its keys or LeopardWM's presence change, and `kitx doctor`'s row
  `plain console` says `warn`, which doesn't fail it.
- **For good:** `plain_console = "off"` under `[data.kit]` in chezmoi's config, then `chezmoi apply`: it runs `--remove`.
- **Check:** with one window filling the screen, Win+R, `cmd /c timeout 3`: a plain black window for three seconds, and
  the window behind it doesn't move.

The rule and the filter are from 0.4.7's source. **Seen at a desktop** (2026-12-30, a Windows 11 laptop, LeopardWM 0.4.7):
`cmd /c timeout 3` opened a window of class `ConsoleWindowClass`; the full-screen window kept its place, its size and
the focus before, during (0.7 s and 2.0 s in) and after it, and the off-screen columns didn't move.

## A work machine

The work profile's file holds what differs at work: today one rule, LeopardWM leaves the Remote Desktop client
(`mstsc.exe`) alone so a full-screen session keeps Ctrl+Alt+arrows. It is written but unused: `work` fixes
`leopardwm = "off"`. Before it changes, the machine's rules are read. What to check (a normal prompt; it only reads):

```powershell
# a normal PowerShell
Get-MpComputerStatus | Select-Object AMRunningMode, IsTamperProtected
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender" /s
# DisableLocalAdminMerge = 1: local exclusions are ignored there, and kitx leopardwm install stops at step 2
```

And the employer's written rules on unsigned software, programs with keyboard hooks, Defender exclusions and
administrator prompts. An endpoint product may read the hooks as a keylogger even with Defender's exclusion.

## A newer version

1. Read upstream's release notes, and what changed in its source between the two tags (`git diff v<old> v<new>`):
   nothing new that reaches the network, starts by itself, writes elsewhere or records keys. Download its `LeopardWM-<v>-x86_64-windows.zip` on a machine that isn't the target,
   take the zip's SHA-256 (the same as in the release's `checksums.txt` and in GitHub's API, the asset's `digest`)
   and each `.exe`'s SHA-256 from inside it. Nothing of the zip is run.
2. `packages/windows.json`: `version`, `url`, `sha256`, `dir`, every `files` entry.
3. Read the README's hotkey table against `keys/leopardwm.json` (renamed actions, new defaults that clash).
4. On each machine, the clone first, because the pin is read from it:

```powershell
# a normal PowerShell
chezmoi git pull      # the new pin; changes nothing else yet
lwm stop
```

```powershell
# run in PowerShell as administrator
kitx leopardwm install
```

```powershell
# a normal PowerShell
chezmoi apply
lwm run               # LeopardWM again, without a sign-out
lwm --version
```

**Back to the version before** (it stopped working, Defender took it): the same three blocks, with
`chezmoi git -- checkout <the kit's commit before the new pin>` in place of `chezmoi git pull`. The kit then stays at
that commit until `chezmoi git -- checkout main`.

## The way back

```powershell
# run in PowerShell as administrator
kitx leopardwm remove     # stops it, removes the folder, the PATH entry, the link, the stamp and the exclusion
```

```powershell
# a normal PowerShell
reg delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v LeopardWM /f   # autostart (lwm is gone now)
Remove-Item -Recurse $env:APPDATA\leopardwm, $env:LOCALAPPDATA\leopardwm         # its config and logs
```

Then `leopardwm = "off"` in chezmoi's config, so the next apply writes nothing of it, and `chezmoi apply`: it puts the
default terminal back ("Script windows"; by hand `kitx console --remove`).

## What goes wrong

- **Elevated windows stay floating:** LeopardWM runs as the user and can't move them (`lwm doctor` lists them).
- **Started from an SSH session** it runs in session 0, apart from the desktop, and `lwm` there can't reach the
  daemon's pipe ("Daemon is not running" is then not true). Start it at the desktop, or sign out and in.
- **`kitx leopardwm install` says the old folder can't be removed:** LeopardWM is running; `lwm stop`, then again.
- **Unsigned:** SmartScreen may warn when a program of the zip starts for the first time.
- **The install says a pinned file is missing or isn't the pin's, right after a clean download:** Defender quarantined
  it while it was unpacked in `%TEMP%` (only the installed `leopardwm.exe` is excluded). Nothing is installed and
  the exclusion is taken out again. Look at `Get-MpThreatDetection` (elevated), then report the file to Microsoft
  as a false positive.
- **A window is off-screen after LeopardWM stopped** (`lwm stop`, a crash, a remove): it stays where the strip
  put it, and Alt+Tab may not bring it forward. Select it (Alt+Tab or the taskbar), then Win+Up; or, with the
  program there, `lwm emergency-uncloak` shows every window it hid.
- **Stop it at once:** Ctrl+Win+Esc, or `lwm stop`, or the tray icon's menu.
