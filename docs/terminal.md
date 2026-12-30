# The terminals

The kit sets up two terminals the same way: **WezTerm** (Windows and Linux) and **Windows Terminal** (Windows). Both
get one font and one colour scheme from `[data.kit]` (`terminal_font`, `scheme`; [install.md](install.md)), and
both open the kit's pwsh ([shell.md](shell.md)). Nothing of this is written with `desktop = false`.

| File | What it is |
|---|---|
| `home/dot_config/wezterm/wezterm.lua.tmpl` | WezTerm's config: font, scheme, little chrome, the keys from `keys.lua`, then `site.lua` |
| `home/dot_config/wezterm/keys.lua` | the leader and the bindings (generated from `keys/wezterm.json` by `kitx keys render`) |
| `home/AppData/Local/Microsoft/Windows Terminal/Fragments/wiscokit/kit.json.tmpl` | Windows Terminal's fragment: the four PowerShell profiles and one scheme |
| `home/.chezmoidata/schemes.json` | the three schemes the kit knows, the colours as Windows Terminal ships them |
| `tools/kitx/Wt.psm1` | `kitx wt-profiles` and `kitx wt-actions`: the default profile, the hidden ones and Shift+Enter in Windows Terminal's own `settings.json` |

## WezTerm

`~/.config/wezterm/wezterm.lua` (generated: its first line says so) sets:

- the font `terminal_font` at 11 points, and the scheme `scheme` with its colours written into the file (WezTerm's
  own scheme of the same name may differ by a shade: the kit's colours are Windows Terminal's, so both match);
- the tab bar only from two tabs on, a plain one; small padding; no update check;
- on Windows: `pwsh.exe -NoLogo` as the program, and `front_end = 'WebGpu'`. WezTerm's default (OpenGL) needs a
  driver of OpenGL 3.3, which a VM's display or a remote desktop hasn't: there the window never opens and the log
  says "OpenGL implementation is too old". WebGpu draws through Direct3D and works on both (seen on a Windows 11 VM);
- the leader and the keys from `keys.lua` (below);
- then `site.lua`, if there is one.

**`site.lua`** sits beside `wezterm.lua` and is never written by the kit. It returns either a function, which gets the
config and may change anything, or a list, whose entries go into the launcher (Leader Space):

```lua
-- ~/.config/wezterm/site.lua: a list of launcher entries
return {
  { label = 'a host by ssh', args = { 'ssh', 'host.example' } },
}
```

```lua
-- ~/.config/wezterm/site.lua: a function, for anything else
return function(config)
  config.font_size = 12
  table.insert(config.keys, { key = 'q', mods = 'LEADER', action = require('wezterm').action.QuitApplication })
end
```

A `site.lua` that fails to load is written to WezTerm's log (`wiscokit: site.lua: <the cause>`) and the rest of the
config still loads.

### The keys

The **leader is Ctrl+a**: press it, let go, then the key within 1.5 s. The keys are the cheat sheet's
`keys/wezterm.json`: `keys.lua` is generated from it (`kitx keys render`), so a key, or the leader itself, is
changed there and rendered, never in `keys.lua` ([keyboard-first.md](keyboard-first.md)). The table below is the
kit's own keys; WezTerm's defaults that the cheat sheet teaches are in [cheatsheet.md](cheatsheet.md).

| Keys | Does |
|---|---|
| Leader `\|` (Shift+\\) | split: a new pane on the right |
| Leader `-` | split: a new pane below |
| Leader h, j, k, l, or the arrows | go to the pane left, below, above, right |
| Leader z | zoom the pane to the whole window and back (the title shows `[Z]`) |
| Leader x | close the pane (asks only if a program other than an idle shell runs in it) |
| Leader c | new tab |
| Leader n, p | next, previous tab (wraps round) |
| Leader 1 to 9 | tab by number |
| Leader `[` | copy mode (move with the keys, `v` to select, `y` to copy, Esc to leave) |
| Leader Space | the launcher (a site's entries first, then WezTerm's) |
| Leader Ctrl+a | send Ctrl+a itself to the program (in pwsh: select the whole line) |

Check: `wezterm show-keys` prints `Leader: Char('a') CTRL 1.5s` and each binding above under `LEADER`. If the config
failed, show-keys still exits 0 but prints WezTerm's defaults (no leader line).

## Windows Terminal

**The fragment** `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\wiscokit\kit.json` adds the kit's profiles,
each with the kit's font and scheme, and the scheme itself. Windows Terminal reads it when it starts and whenever its
`settings.json` changes.

### The four PowerShells

| In the menu | Runs | |
|---|---|---|
| **PowerShell 7** | `pwsh.exe -NoLogo` | the default: a new window, a new tab |
| **PowerShell 7 (Admin)** | the same, elevated | a dark red tab |
| **Windows PowerShell 5.1** | `powershell.exe` | no kit in it, but `kitx` ([shell.md](shell.md)) |
| **Windows PowerShell 5.1 (Admin)** | the same, elevated | a dark red tab |

- They are data: `home/.chezmoidata/terminal-profiles.json`.
- **An Admin entry asks for consent and opens a window of its own:** Windows Terminal never has elevated and normal
  tabs in one window. On an account without administrator rights Windows asks for another account's password, and
  that account may have no `pwsh` (the Store's is per user).
- **PowerShell 7 is found on the PATH,** so the Store's and the MSI's both work; with both, the MSI's comes first.
- What the kit's profile does in an elevated PowerShell 7: [shell.md](shell.md) "An elevated pwsh".

**What goes into `settings.json`.** A fragment can add profiles, but the default is not its to set, and a profile the
file already lists has its own `hidden` there, which wins over a fragment's. So the apply runs
`kitx wt-profiles`, which changes these keys and nothing else:

- the four entries first in `profiles.list` (guid, name, `source`, `hidden`; the rest stays in the fragment);
- `defaultProfile`: PowerShell 7;
- `"hidden": true` on every other profile that only starts a PowerShell: Windows Terminal's own "Windows
  PowerShell", the "PowerShell" it generates, "PowerShell (kit)" of older kits, and one made by hand that runs
  `pwsh` or `powershell` with no argument. One that runs something in it (`-File`, `-Command`) stays, as do WSL, cmd
  and the rest. Nothing is deleted.

```powershell
# a normal PowerShell; the apply does the second one by itself
kitx wt-profiles --dry       # says each change, changes nothing
kitx wt-profiles             # a second run says "nothing to change"
kitx wt-profiles --remove    # the default as before, what it hid shown again, its four entries out
```

- Comments, encoding and line ends are kept. The file as it was is kept beside it
  (`settings.json.wiscokit-<UTC time>.bak`), and what was changed in `settings.json.wiscokit-profiles.json`, which
  `--remove` reads. A file that isn't JSON is left alone: one line, exit 1.
- **Another default, or one shown again, is yours to choose** in Windows Terminal's Settings: the apply runs the command again only
  when the kit's list, the key or the presence of `settings.json` changes. `kitx doctor`'s row
  `terminal profiles` then says `warn`, which doesn't fail it.
- **For good:** `terminal_profiles = "off"` under `[data.kit]` in chezmoi's config, then `chezmoi apply`: it runs
  `--remove`, and the fragment has the one profile "PowerShell (kit)" again.
- Windows Terminal never started: there is no `settings.json`, and the apply says so. Start it once, apply again.
- By hand: Settings → Startup → Default profile; and on each profile's page "Hide profile from dropdown".

**The default terminal application** (what opens a script's console window) is the plain console on a machine with
LeopardWM: [leopardwm.md](leopardwm.md) "Script windows".

**Shift+Enter** — `kitx wt-actions` puts one action and its key into Windows Terminal's own `settings.json`
(a fragment can't bind a key):

```json
{ "command": { "action": "sendInput", "input": "\u001b\r" }, "id": "User.wiscokit.newline" }
{ "id": "User.wiscokit.newline", "keys": "shift+enter" }
```

Shift+Enter then sends Esc+Enter, which Claude Code and other terminal programs read as "a new line, don't send".
In pwsh, PSReadLine reads Esc+Enter as Alt+Enter, which the kit binds to `AddLine`: Shift+Enter still adds a line
there (the picture: `echo abc`, Shift+Enter, `echo def`, Enter runs both).

```powershell
kitx wt-actions --dry       # says what it would add, changes nothing
kitx wt-actions             # adds them; a second run says "nothing to change"
kitx wt-actions --remove    # takes the kit's two entries out again
kitx wt-actions --path <settings.json>   # another file than the one found
```

- It finds `settings.json` of the Store's Windows Terminal, then the Preview's, then an unpacked one.
- The file's comments, its other entries, its encoding and line ends are kept; only the two entries are added or
  taken out. Before writing it keeps a copy beside the file, `settings.json.wiscokit-<UTC time>.bak`, and prints
  its path. The edited text is parsed before it is written: a file that would not parse is never written.
- It stops with exit 1 and one line, writing nothing, when the file is missing or isn't JSON, when Shift+Enter is
  already bound to another action (`kitx: add shift+enter to windows terminal: shift+enter is bound to <id> in
  <path>`), or when the kit's id is there with another action.
- By hand: Settings → Open JSON file, add the first line above to `actions` and the second to `keybindings`, save;
  Windows Terminal reloads it at once.

## The font

The kit's default is **JetBrains Mono's Nerd Font build** (installed by the packages: [packages.md](packages.md)).
The name to write is `JetBrainsMono Nerd Font Mono`; Windows' font list shows the families as "JetBrainsMono NF",
"NFM" and "NFP", and all three apps take the long name:

| App | Where | Seen |
|---|---|---|
| WezTerm | `config.font` (the kit) | JetBrains Mono's shapes: the dotted zero, the curled l |
| Windows Terminal | the profile's `font.face` (the kit) | the same, with ligatures (`->` `!=` `==` `=>` joined), no warning about a missing font |
| VS Code | `"terminal.integrated.fontFamily": "JetBrainsMono Nerd Font Mono"` in `settings.json` (the kit, merged) | the same shapes; VS Code's terminal draws no ligatures by default |

The Nerd build carries the symbols Starship's prompt uses (the branch mark). WezTerm also bundles Nerd symbols
as a fallback, so in WezTerm any font shows them; Windows Terminal and VS Code need the Nerd font for them.
`Cascadia Mono` ships with Windows 11 and needs no install.

## The look

Three schemes both terminals have by name, and two fonts: the same prompt, `ll home` and a staged diff in WezTerm on
the Windows 11 test machine. **The owner's pick is the default** (`kit_defaults` in
`home/.chezmoidata/profiles.json`): `Campbell` and `JetBrainsMono Nerd Font Mono`, the top left (2026-12-26: "I like
this one").

| | JetBrainsMono Nerd Font Mono | Cascadia Mono |
|---|---|---|
| Campbell | ![](img/look-campbell-jetbrains.png) | ![](img/look-campbell-cascadia.png) |
| One Half Dark | ![](img/look-one-half-dark-jetbrains.png) | ![](img/look-one-half-dark-cascadia.png) |
| VSCode Dark Modern | ![](img/look-vscode-dark-modern-jetbrains.png) | ![](img/look-vscode-dark-modern-cascadia.png) |

A machine's own choice, without changing the kit: in `~/.config/chezmoi/chezmoi.toml` under `[data.kit]`,
`scheme = "One Half Dark"` and `terminal_font = "Cascadia Mono"`, then `chezmoi apply`. A scheme the kit doesn't
know stops the apply: `wiscokit: read [data.kit]: scheme can't be 'Nope' (the kit's: Campbell, One Half Dark,
VSCode Dark Modern)`.

## What was seen

On the Windows 11 test machine (a VM, its screen read through the host), 2026-12-26, WezTerm 20240203-110809-5046fc22
from winget, Windows Terminal 1.25.3551 from the Store:

- WezTerm started with the kit's config (after `front_end = 'WebGpu'`; with OpenGL the window never opened).
- Each leader binding typed and seen:

  | | |
  |---|---|
  | three panes: Leader `\|`, Leader `-`, then h/j/k/l and the arrows | ![](img/terminal-wezterm-panes.png) |
  | Leader z: one pane zoomed, `[Z]` in the title | ![](img/terminal-wezterm-zoom.png) |
  | Leader c twice: three tabs, the tab bar appears | ![](img/terminal-wezterm-tabs.png) |
  | Leader `[`: copy mode | ![](img/terminal-wezterm-copy-mode.png) |
  | Leader Space: the launcher, a `site.lua` entry first | ![](img/terminal-wezterm-launcher.png) |
  | Leader Ctrl+a: pwsh's Ctrl+a, the whole line selected | ![](img/terminal-wezterm-ctrl-a.png) |

  Leader 1 went to tab 1, Leader n and p wrapped round, Leader x closed a pane with no question (pwsh idle).
- Windows Terminal: "PowerShell (kit)" (the kit's one profile then) opened with the kit's scheme and font ![](img/terminal-wt-profile.png)
- `kitx wt-actions` on the real `settings.json`: `--dry`, the add, a second run ("nothing to change"), `--remove`,
  the add again; Shift+Enter in pwsh then added a line ![](img/terminal-wt-shift-enter.png)
- VS Code's terminal with the font's name set by hand ![](img/terminal-vscode-font.png)
- A starship init kept from before a change to `kit.ps1` garbled the continuation prompt: the kept init code is now
  made again whenever `kit.ps1` changes ([shell.md](shell.md)).

The tests (`tests/Terminal.Tests.ps1`) load the config in WezTerm itself where it is there (CI unpacks the kit's pin,
[wezterm-nightly.md](wezterm-nightly.md), on both runners) and check every binding through `show-keys`; render the fragment for two sets of data;
refuse an unknown scheme; leave both out with `desktop = false`; and run `kitx wt-actions` on a copy of a fresh
`settings.json` (with a comment of its own, CRLF): the add once, its backup, `--dry`, `--remove` back to the
original, a file without the lists, a conflict, a missing file. `kitx wt-profiles` is tested the
same way, on a file with a hand-made Admin profile, WSL, a profile that runs a script, and comments.
