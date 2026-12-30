# The shell

What the kit adds to an interactive PowerShell 7 (`pwsh`) and bash, how to check it, and how to do each part by
hand. The files: `home/dot_local/share/wiscokit/ps/kit.ps1.tmpl` and `fzf.ps1`,
`home/dot_local/share/wiscokit/sh/kit.bash.tmpl`, `home/dot_config/starship.toml`, `home/dot_local/bin/executable_kitx.tmpl`.
The profile and `~/.bashrc` hold one line each, in the kit's marked block ([install.md](install.md) "What the kit
touches"), that loads the whole file.

## What runs, in this order

Both shells, only when the shell is interactive; nothing at all when `CLAUDECODE`, `CI` or `KIT_OFF` is set. A
tool that isn't installed is passed over without a word (`kitx doctor` names it, row `tool <name>`).

| Part | pwsh | bash |
|---|---|---|
| guard | interactive: not `-Command`, `-File`, `-EncodedCommand` or `-NonInteractive`, unless `-NoExit` | `$-` has `i` |
| options and history | on Windows the console's output in UTF-8; PSReadLine: `EditMode Windows` (first: it resets the keys), `HistoryNoDuplicates`, 10000 lines, `PredictionSource HistoryAndPlugin`, `PredictionViewStyle ListView` (inline in a window under 50 by 5, checked again at each prompt through Starship's `Invoke-Starship-PreCommand`: a split pane and a window made smaller follow), Ctrl+R `ReverseSearchHistory` (only with `atuin = "off"`); then `keys.generated.ps1`, the cheat sheet's binds from `keys/psreadline.json`: Ctrl+Space `MenuComplete`, Alt+Enter `AddLine` (Windows Terminal's Shift+Enter arrives as Alt+Enter: [terminal.md](terminal.md)) | `histappend`, `checkwinsize`, `HISTCONTROL=ignoreboth:erasedups`, 100000 lines |
| Starship | the prompt (`starship init powershell`), not with `skip = ["starship"]` | the prompt (`starship init bash`), the same |
| zoxide | `z`, `zi`; `cd` stays `cd` | the same |
| fzf | Ctrl+T a file at the cursor, Alt+C go to a folder, Alt+R a history line (only with `atuin = "off"`): PSReadLine handlers in `fzf.ps1`, no module | fzf's own `fzf --bash`: Ctrl+T, Alt+C, and Ctrl+R only with `atuin = "off"` |
| aliases | functions `ll` (`eza -l`), `la` (`eza -la`), `lt` (`eza --tree`) when eza is there; `bat`, `fd` for Debian's `batcat`, `fdfind`; `ls` and `cat` stay as they are | the same, as aliases |
| `kitx` | a function running `tools/kitx.ps1` of the kit's clone; on Windows also `~/.local/bin/kitx.cmd`, for every other shell ("`kitx` outside pwsh" below) | `~/.local/bin/kitx` (a file, also for scripts) |
| atuin | only with `atuin = "init"`: `atuin init powershell --disable-up-arrow` | only with `atuin = "init"`: `atuin init bash --disable-up-arrow`, after Starship |
| a site's parts | `~/.config/wiscokit/site.d/*.ps1`, last, in name order (ordinal: digits, capitals, small letters); one that fails says `wiscokit: load site.d/<file>: <the cause>` and the rest still load | `site.d/*.sh`, last, in name order |

**The history keys, by `atuin`:**

| `atuin` | Ctrl+R in pwsh | Ctrl+R in bash | the up arrow | fzf's history key |
|---|---|---|---|---|
| `off` | PSReadLine's `ReverseSearchHistory` | fzf's history | the shell's own | pwsh Alt+R, bash Ctrl+R |
| `init` | atuin's search | atuin's search | the shell's own (`--disable-up-arrow`) | none |
| `site` | PSReadLine's own (the kit binds nothing) | bash's `reverse-search-history` (the kit binds nothing) | the shell's own | none |

With `site`, a site's own hook (in `site.d` or its own marked block) binds what it wants. The up arrow is never
atuin's here: in pwsh it moves through the prediction list, which atuin's up-arrow binding would take away.

## `kitx` outside pwsh (Windows)

The function is only in the kit's PowerShell 7. For Windows PowerShell 5.1 and `cmd`, elevated or not, the apply
writes `~/.local/bin/kitx.cmd`, which runs `tools/kitx.ps1` in `pwsh`, and puts that folder on the user's PATH
(the script `run_onchange_after_kitx-path.ps1.tmpl`; the PATH's other parts stay as written). A `.cmd`, not a
function in 5.1's profile: Windows' default policy (`Restricted`) loads no profile there at all.

- **Check,** in a new Windows PowerShell window: `kitx --help` prints the usage.
- **By hand:** `& pwsh -NoProfile -File <the clone>\tools\kitx.ps1 <command>`.
- **An administrator prompt opened with another account's password** has that account's PATH: `kitx` isn't there.
- **The way back:** delete `kitx.cmd`, and take the folder out in Settings, "Edit environment variables for your
  account", Path.

## An elevated pwsh (Windows)

The kit loads in "PowerShell 7 (Admin)" too, with less in it. Winget puts its portable tools (zoxide, eza, bat, fd,
ripgrep, chezmoi) on the PATH as links. Windows lets no elevated process follow a link that was made without elevation: `The path cannot be traversed because it contains an untrusted mount point`. `kit.ps1` passes over a tool
whose link can't be followed, as if it weren't installed: no `z`, no `ll`, no message. Starship and fzf are installed under
`C:\Program Files`, so the prompt and the pickers are there, and `kitx` is. Run `chezmoi apply` and `kitx doctor` in a
normal window.

## Doing it by hand

What the files do, line by line, for a machine without chezmoi.

```powershell
# pwsh: put these lines in $PROFILE.CurrentUserAllHosts (it says where: $PROFILE.CurrentUserAllHosts)
Set-PSReadLineOption -EditMode Windows
Set-PSReadLineOption -HistoryNoDuplicates -MaximumHistoryCount 10000 -HistorySearchCursorMovesToEnd
Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView
Set-PSReadLineKeyHandler -Chord 'Ctrl+Spacebar' -Function MenuComplete   # these two: keys.generated.ps1
Set-PSReadLineKeyHandler -Chord 'Alt+Enter' -Function AddLine
Invoke-Expression (& starship init powershell | Out-String)
Invoke-Expression (& zoxide init powershell | Out-String)
function ll { eza -l @args }; function la { eza -la @args }; function lt { eza --tree @args }
# atuin, if wanted (instead of PSReadLine's Ctrl+R):
Invoke-Expression (& atuin init powershell --disable-up-arrow | Out-String)
```

```sh
# bash: at the end of ~/.bashrc
shopt -s histappend checkwinsize
HISTCONTROL=ignoreboth:erasedups HISTSIZE=100000 HISTFILESIZE=100000
eval "$(starship init bash)"
eval "$(zoxide init bash)"
eval "$(fzf --bash)"                          # with atuin: FZF_CTRL_R_COMMAND= eval "$(fzf --bash)"
alias ll='eza -l' la='eza -la' lt='eza --tree'
eval "$(atuin init bash --disable-up-arrow)"  # if wanted; after Starship: its hook must be last
```

- **Check:** a new window starts without a line of text before the prompt; `z`, `ll` work; in pwsh, typing a
  command seen before shows the list under the line (`<-/N>` on the right), F2 switches it to one grey suggestion
  in the line and back.
- **What goes wrong:** a warning about `ListView` and the window size: the window is under 50 by 5 characters (the
  kit reads the console's own size, `[Console]::WindowWidth`, as PSReadLine does; it then starts inline, and switches at the next prompt when a pane or window becomes that small; with `starship`
  in `skip` only at the start). A prompt without Starship's look: `starship` isn't on the PATH (`kitx doctor`).

## The init code kept in `~/.cache/wiscokit/`

`starship init`, `zoxide init` and `atuin init` each print PowerShell code; running the tool at every start cost
a process each (40 ms and more). `kit.ps1` keeps each tool's code in `~/.cache/wiscokit/<tool>-init.ps1`, whose
first line is its key: the tool's path, its file's size and time (a new version is a new file), the arguments, and
for Starship the time of `starship.toml`. When the key differs the file is made again; when the folder can't be
written the code is loaded from a file of the session in the temp folder, deleted once loaded.

Starship's init also asks `starship prompt --continuation` at every start; its answer is written into the kept
file in place of the call (made again when `starship.toml` changes). If a later Starship words that call otherwise,
the code is kept as Starship gave it.

- **By hand:** `Remove-Item ~/.cache/wiscokit -Recurse` forces new files at the next start; nothing else reads them.
- Under `AllSigned` these files are unsigned code, which the policy refuses: with `sign = true` the kit runs their
  text as a script block instead ([signing.md](signing.md) "How the kit lives under AllSigned").

bash's part runs the tools each time: it adds 40 to 100 ms all told (below), so it keeps nothing.

## Start time

`kitx doctor`'s rows `start bash` and `start pwsh` are the median of five interactive starts with the kit less
five with `KIT_OFF=1`; pwsh's baseline also imports PSReadLine (an interactive pwsh loads it anyway; the kit only
loads it first). The budget is 300 ms, and 800 ms on Windows, where Starship's and zoxide's init alone take 200
to 300 ms on the test machine; the owner keeps them for now and will revisit it (the plan, Task 4). The same
measure, ten or more starts each way:

```powershell
Import-Module ~/src/wiscokit/tools/kitx/Doctor.psm1
Measure-KitStart -Exe bash -Arguments '-i','-c','exit' -Runs 10
Measure-KitStart -Exe pwsh -Arguments '-NoLogo','-NoExit','-Command','exit' -OffArguments '-NoLogo','-NoExit','-Command','Import-Module PSReadLine; exit' -Runs 10
```

What made it fit (pwsh, measured on the Linux test machine part by part):

- **No cmdlet of `Microsoft.PowerShell.Utility` or `.Management` in `kit.ps1`:** the first `Select-Object`,
  `Join-Path`, `Set-Alias` or `Remove-Variable` of a session loads that module, 100 ms or more. The file uses the
  engine's own commands and .NET (`[IO.Path]::Combine`, `[IO.File]::Exists`). Starship's own code still loads
  Utility (`Get-Random`); its prompt would anyway.
- **The PATH searched by hand:** `Get-Command` cost 15 ms a name, 147 ms for the nine names.
- **The init code kept** (above): 50 ms Starship, 12 ms zoxide, 30 ms atuin, plus Starship's continuation prompt.

What is left (Linux, `atuin = "init"`): the guard and the helpers about 50 ms, PSReadLine's options 40 ms (most of
it `EditMode`), Starship's code 50 to 110 ms (with the Utility module), zoxide's 30 ms, atuin's 50 to 70 ms.

| Machine | bash | pwsh |
|---|---|---|
| Linux test machine (Ubuntu 26.10, 5 cores, a VM), `atuin = "off"` | 45, 53 ms | 219, 291 ms |
| the same, `atuin = "init"`, before the work above | 94, 103 ms | 321, 348 ms |
| the same, `atuin = "init"` | 60, 62 ms | 207, 288 ms |
| Windows 11 test machine (a VM, 2 cores, Defender on), `atuin = "off"` | (no bash) | 476 to 590 ms |
| the same, `atuin = "init"` | (no bash) | 511 to 760 ms (one run 1121) |

The numbers move by tens of milliseconds between two runs of the same measure on a VM, by hundreds on the Windows
one.

**Windows has a budget of its own.** On the Windows test machine pwsh's own start is slow, and what the kit loads costs
more there, part by part (an SSH session, PSReadLine's import included): the guard and the helpers 80 to 140 ms
(the cost of running a profile's first lines at all: the same with no regular expression), PSReadLine's options
100 to 170 ms, Starship's code 100 to 280 ms (alone, with both modules already loaded: 150 to 200 ms), zoxide's 50
to 90 ms. pwsh says so itself above 500 ms: `Loading personal and system profiles took 719ms.` under its banner.
Taking Starship or zoxide out would meet 300 ms; deferring them past the first prompt would draw a plain prompt
first. The owner kept them and raised Windows' budget to 800 ms for now, to revisit (the plan's status note of
Task 4); the 476 to 760 ms measured there are within it.

## What was seen

**Linux** (Ubuntu 26.10 test machine, a throwaway user, the kit applied with its packages: starship 1.26, zoxide
0.10, fzf 0.74, eza 0.23, atuin 18.29, pwsh 7.7.1), driven through a pseudo-terminal of 120 by 40:

- bash: `sleep 3` then the prompt read `~ took 3s ❯`: Starship's duration works with atuin's hook loaded after it
  (atuin brings its own copy of bash-preexec). `atuin history list` showed each command. `z ~`, `ll` worked.
- pwsh: the list showed under the line while typing (`<-/5>`, the lines marked `[History]`);
  `PredictionViewStyle` read `ListView`; `z /etc`, `ll` worked.
- A pseudo-terminal that doesn't answer the cursor position query (`ESC[6n`) hangs pwsh at start, and what was
  typed meanwhile can land in its history as garbage: a test harness's fault (a real terminal answers), seen once.

**Windows 11** (the test machine, build 26300, pwsh 7.7.1 from winget, PSReadLine 2.4.5, Windows Terminal, the
kit's packages from Task 3; the screen read through the VM's console):

- Typing `Get-` showed the list under the line, the matching part coloured, each line marked `[History]`
  ([picture](img/shell-listview.png)). F2 switched to the grey suggestion in the line
  ([picture](img/shell-inline-f2.png)) and back.
- Ctrl+Space on `Get-Pr` opened the menu of the 13 matches ([picture](img/shell-menu-ctrl-space.png)); on `Get-Ch`,
  with one match, it completed in place. Esc first closes the list, a second Esc clears the line.
- Ctrl+R: `bck-i-search` ([picture](img/shell-ctrl-r.png)).
- Ctrl+T: fzf's file list, full screen in Windows Terminal (`--height` is not honoured there); Enter put the file
  name at the cursor. The prompt drawn again after it lost Starship's `❯` to `?` while the console wrote code page
  437: `kit.ps1` now sets the console's output to UTF-8 on Windows, and the sign stays.
- `atuin = "init"`: Ctrl+R opened atuin's search with the session's commands ([picture](img/shell-atuin-ctrl-r.png));
  **Enter runs the command picked at once** (Tab puts it on the line to edit; atuin's header says so). The list
  view still showed while typing ([picture](img/shell-atuin-listview.png)), and the up arrow stayed PSReadLine's.
- pwsh's banner said `Loading personal and system profiles took 719ms.` (1269 ms once, the first start after an
  apply).
