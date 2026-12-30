# Installing the kit on a machine

What the kit writes into a home directory, the values that switch it, how a site sets a machine up first, how to
check it and how to take it out again. A person's way in is the README's "Set up a machine" (one command on
Linux, two on Windows); this page is the same by hand, and what a site does first.

## By hand, today

Needs: `git`, chezmoi 2.75 or later, PowerShell 7.5 or later (`pwsh`) for the profiles and `kitx`.

```sh
git clone https://github.com/leewiscovitch/wiscokit.git ~/src/wiscokit
chezmoi init --source ~/src/wiscokit     # asks what the profile leaves open (below), writes chezmoi's config
chezmoi diff                             # read what it would write
chezmoi apply
pwsh ~/src/wiscokit/tools/kitx.ps1 doctor
```

- `chezmoi init` writes `~/.config/chezmoi/chezmoi.toml` with `sourceDir` (the clone, wherever it is), the table
  `[data.kit]` and `[interpreters.ps1]` (`pwsh`). Run again, it asks nothing it already has.
- On Windows the same commands work in `pwsh`; `~` is `%USERPROFILE%`.
- Check: `kitx doctor` exits 0 and every row is `ok` or `off`.

## The values (`[data.kit]`)

| Key | Values | What it switches |
|---|---|---|
| `profile` | `default`, `work`, `homelab`, or a name of one's own (lowercase letters, digits, `-`, `_`) | only which of the keys below are asked and which are fixed |
| `git_name`, `git_email` | text, may be empty | the `[user]` of `~/.config/git/config`; both empty: no `[user]` (your `~/.gitconfig` gives it) |
| `atuin` | `off`, `init`, `site` | `init`: the kit's shell block starts atuin. `site`: a site's own block does, and the kit binds none of the history keys. `off`: no atuin; Ctrl+R is the shell's own search (pwsh) or fzf's (bash) ([shell.md](shell.md)) |
| `desktop` | `true`, `false` | `false`: a headless host: no terminal, editor or font files (not asked on Windows: `true`) |
| `secrets` | `off`, `bitwarden` | whether a template may call the `bw` CLI ([secrets.md](secrets.md)) |
| `leopardwm` | `off`, `on` | LeopardWM, the scrolling tiler, on Windows ([leopardwm.md](leopardwm.md)): its config and autostart; the program itself by `kitx leopardwm install` as administrator. Default `on` with `homelab`, `off` otherwise; `work` fixes `off` |
| `terminal_profiles` | `on`, `off` | Windows Terminal's menu: the kit's four PowerShells, PowerShell 7 the default, the other plain ones hidden ([terminal.md](terminal.md) "The four PowerShells"); `off`: one profile "PowerShell (kit)", and `settings.json` as it was. Default `on` with every profile |
| `plain_console` | `on`, `off` | with LeopardWM on and installed: script windows open in the plain console, which it leaves alone ([leopardwm.md](leopardwm.md) "Script windows"); `off`: the default terminal as it was. Default `on` with every profile; without LeopardWM it does nothing |
| `sign` | `false`, `true` | PowerShell files loaded from the signed copies `kitx sign` makes ([signing.md](signing.md)); default `false` |
| `skip` | a list of `ssh`, `git`, `bash`, `powershell`, `starship`, `packages` | parts a site keeps itself: the kit writes nothing of them; default empty |
| `terminal_font` | a font family's name | the font of both terminals ([terminal.md](terminal.md)); default `JetBrainsMono Nerd Font Mono` |
| `scheme` | `Campbell`, `One Half Dark`, `VSCode Dark Modern` | the colour scheme of both terminals; default `Campbell`; another name stops the apply |

**Profiles** (`home/.chezmoidata/profiles.json`, the only place they are defined):

| Profile | Fixes | Asks |
|---|---|---|
| `default` | `git_name` and `git_email` empty, `atuin = "off"`, `secrets = "off"` | `desktop` |
| `work` | `atuin = "off"`, `leopardwm = "off"` | `git_name`, `git_email`, `desktop`, `secrets` (with a line: say `bitwarden` only if the machine's rules allow a password manager's CLI) |
| `homelab` | nothing | `git_name`, `git_email`, `atuin`, `desktop`, `secrets` |
| a name of one's own | nothing | the same as `homelab`; the name is only a label |

A value the profile fixes may be written in the file only with the fixed value: `atuin = "init"` with `work` stops
the apply. `sign`, `skip`, `terminal_font`, `terminal_profiles`, `plain_console` and `scheme` are never asked: they have defaults and are set by editing
the file.

**A wrong value stops the apply with one line,** and nothing is written:

```text
chezmoi: .chezmoiignore: template: ...: error calling fail: wiscokit: atuin can't be 'maybe'
```

chezmoi 2.75 shortens a template's message to its first and last part: the kit's line
`wiscokit: read [data.kit]: atuin can't be 'maybe'` shows as `wiscokit: atuin can't be 'maybe'`. `kitx doctor`'s
`data` row shows the same cause. The causes: `<key> is no key of the kit`, `<key> can't be '<value>'`,
`<key> can't be '<value>' with profile '<p>'`, `<key> is not set and profile '<p>' fixes nothing` (or
`doesn't fix it`), `profile is not set`.

## What the kit touches

| File | How | Not written when |
|---|---|---|
| `~/.config/git/config` | whole file; your `~/.gitconfig` is read after it and wins | `skip` has `git` |
| `~/.local/share/wiscokit/ps/kit.ps1`, `fzf.ps1` | whole files (the PowerShell part, [shell.md](shell.md)) | `skip` has `powershell` |
| `~/.local/share/wiscokit/sh/kit.bash` | whole file (the bash part, [shell.md](shell.md)) | Windows; `skip` has `bash` |
| `~/.config/starship.toml` | whole file (the prompt) | `skip` has `starship` |
| `~/.local/bin/kitx` | whole file (runs `tools/kitx.ps1` of the clone) | Windows (there `kitx` is a function of `kit.ps1`, and `kitx.cmd`) |
| `~/.local/bin/kitx.cmd`, and that folder on the user's PATH | whole file; one part added at the PATH's end ([shell.md](shell.md) "`kitx` outside pwsh") | not Windows |
| `~/.bashrc` | marked block at the end: one line loading `kit.bash`, only in an interactive shell | Windows; `skip` has `bash` |
| `~/.ssh/config` | marked block at the top: `Include config.d/*.conf`; the file becomes mode 0600 | `skip` has `ssh` |
| pwsh's profile (`$PROFILE.CurrentUserAllHosts`) | marked block at the end: one line loading `kit.ps1` | `skip` has `powershell`; no `pwsh` yet |
| Windows PowerShell 5.1's profile | marked block: two comment lines saying the kit is for pwsh | as above; only on Windows |
| `~/.local/share/wiscokit/ps/keys.generated.ps1` | whole file, generated from `keys/psreadline.json` ([keyboard-first.md](keyboard-first.md)) | `skip` has `powershell` |
| `~/.config/wezterm/wezterm.lua`, `keys.lua` | whole files (WezTerm, [terminal.md](terminal.md)); `keys.lua` generated from `keys/wezterm.json` | `desktop = false` |
| VS Code's `keybindings.json` (`%APPDATA%\Code\User\`, `~/.config/Code/User/`) | whole file, generated from `keys/vscode.json`; a file with keys of its own is first kept as `keybindings.json.wiscokit-<UTC time>.bak` | `desktop = false`; no `pwsh` |
| VS Code's `settings.json` (the same folder) | the kit's settings merged in (`home/.chezmoidata/vscode-settings.json`, and `remote.SSH.defaultExtensions`: the ids of `packages/vscode-extensions.json` whose `where` is `workspace`, [vscode-remote.md](vscode-remote.md)): each replaced in place or added after the last; comments and every other setting stay; a file that isn't JSON stops the apply with a line and is left as it is | `desktop = false`; no `pwsh` |
| `~/.config/wiscokit/steps.json` | never by the apply: `kitx keys step` writes it (where each app's cheat sheet is) | until run |
| `%APPDATA%\leopardwm\config\config.toml` | whole file, from `keys/leopardwm.json` and `home/.chezmoidata/leopardwm*.json` ([leopardwm.md](leopardwm.md)); LeopardWM's Settings window writes it too, the apply puts the kit's back | not Windows; `leopardwm = "off"` |
| `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\wiscokit\kit.json` | whole file: the four PowerShell profiles and one scheme | not Windows; `desktop = false` |
| Windows Terminal's `settings.json` | by key, a backup beside it, every other key and comment kept: the four profiles first in the list, `defaultProfile`, and `hidden` on the other plain PowerShells (`kitx wt-profiles`, [terminal.md](terminal.md)); a file that isn't JSON stops the apply with a line and is left as it is | not Windows; `desktop = false`; `terminal_profiles = "off"`; no such file yet |
| Windows' default terminal (`DelegationConsole`, `DelegationTerminal` under `HKCU\Console\%%Startup`) | both values set to the plain console, the ones before kept under `HKCU\Software\wiscokit\Console` (`kitx console`, [leopardwm.md](leopardwm.md) "Script windows") | not Windows; `leopardwm` or `plain_console` off; LeopardWM not installed |
| the same `settings.json`, Shift+Enter | never by the apply: `kitx wt-actions` adds one action and its key | until run by hand |
| the Linux tools (apt packages, `~/.local/bin`, `~/.local/share/fonts/wiscokit/`, stamps in `~/.local/share/wiscokit/pkg/`) | installed by the script `run_onchange_after_packages.sh.tmpl` (sudo asks once): [packages.md](packages.md) | Windows (there `winget configure`, by hand); `skip` has `packages`; not amd64 |

**The marks** are the lines `# BEGIN wiscokit` and `# END wiscokit`. Only what is between them is ever replaced; every
other byte of the file stays, its encoding (UTF-8 with or without a mark, UTF-16, other bytes) and its line ends
(LF or CRLF) too. The block's lines are data: `home/.chezmoidata/blocks.json`.

**Damaged marks stop the apply** and leave the file as it is: a `BEGIN` without its `END` (or the other way), two
pairs, `END` before `BEGIN`, the marks inside another tool's block (`# BEGIN <name>` ... `# END <name>`, or
`# >>> <name> >>>` ... `# <<< <name> <<<`) or across one. The line names the file:

```text
chezmoi: .bashrc: template: ...: error calling fail: wiscokit: the marks are damaged (BEGIN without END)
kitx: edit /home/me/.config/powershell/profile.ps1: the marks are damaged: BEGIN without END
```

Fix by hand: delete the stray mark (or the whole damaged block) and apply again.

**The PowerShell profiles are not chezmoi's files:** their folder moves with Documents (a folder moved by OneDrive or a
policy). The script `home/.chezmoiscripts/run_onchange_after_profile.ps1.tmpl` asks each PowerShell present for
`$PROFILE.CurrentUserAllHosts` and keeps the block there with `Set-KitBlock` (`tools/kitx/Block.psm1`). It runs again
when its text changes (the blocks are in it). Before `pwsh` is installed it is empty and does not run. On a
Linux machine whose first apply installs `pwsh`, the block still lands in that apply: chezmoi renders a script just
before it runs it, and the profile script runs after the packages script (seen on Ubuntu 26.10, chezmoi 2.75.0).

**Non-interactive shells are untouched:** `bash -c`, a script, `ssh host cmd` read nothing of the kit
(the block's line checks `$-` first); an interactive shell with `CLAUDECODE`, `CI` or `KIT_OFF` set loads `kit.bash`,
which returns at once. `kit.ps1` returns at once with those, and for `pwsh -Command`, `-File`, `-EncodedCommand` or
`-NonInteractive` unless `-NoExit` is given.

## The drop-ins (a site's, never written by the kit)

| Place | Read by | For |
|---|---|---|
| `~/.ssh/config.d/*.conf` | the `Include` line at the top of `~/.ssh/config` | a site's hosts and jump hosts |
| `~/.config/wiscokit/site.d/*.ps1` | `kit.ps1`, last, in name order | a site's functions, history or hint hooks |
| `~/.config/wiscokit/site.d/*.sh` | `kit.bash`, last, in name order | the same for bash |
| `~/.config/wezterm/site.lua` | `wezterm.lua`, last ([terminal.md](terminal.md)) | a function taking the config, or a table of launch-menu entries |
| `~/.config/wiscokit/private-patterns` | `kitx scan` | words never to commit, one regular expression a line |

`Include` paths are relative to `~/.ssh`. A file there is read where the `Include` stands (at the top), so its
`Host` blocks come before the ones of `~/.ssh/config`: for each option ssh takes the first value it finds.

## A site sets it up first

A machine with no prompt (configuration management) gets chezmoi's config written for it, then `chezmoi init`
asks nothing and `chezmoi apply` runs unattended:

```toml
# ~/.config/chezmoi/chezmoi.toml, written by the site
sourceDir = "/opt/wiscokit"            # the kit's clone, at the commit the site pins

[data.kit]
    profile = "homelab"                 # or the site's own name; then every asked key must be here
    git_name = ""
    git_email = ""
    atuin = "site"
    desktop = false
    secrets = "off"
    skip = ["ssh", "git", "packages"]

[interpreters.ps1]
    command = "pwsh"
    args = ["-NoLogo", "-NoProfile"]
```

- `tests/fixtures/data/` holds such files for each profile; `headless-site.toml` is the shape above.
- **Where the block goes:** at the end of a file when it has no marks. A site whose own block must stay last (a
  history tool that takes over the prompt hook) writes the empty marks itself where the kit's block belongs,
  before the first apply:

  ```sh
  # BEGIN wiscokit
  # END wiscokit
  ```

  The kit then only fills them, in place.
- Check after the run: `chezmoi status` prints nothing, `kitx doctor` exits 0.

## Checking

```sh
pwsh tools/kitx.ps1 doctor          # a row each: chezmoi, the data, each block, the hook, the patterns, shell start
pwsh tools/kitx.ps1 doctor --json   # the same rows as JSON
pwsh tools/kitx.ps1 status          # chezmoi status in words, and the profiles' blocks
```

- `doctor`'s states: `ok`; `missing` (not there: the next apply or a step on this page puts it there); `off` (turned
  off by a value, or a tool not installed); `stale` (there but wrong: other lines, damaged marks, a wrong value,
  more than 300 ms added to a shell's start, 800 ms on Windows). Exit 1 on a `missing` or `stale` row.
- **Shell start** is the median of five interactive starts with the kit, less five with `KIT_OFF=1`
  (`bash -i -c exit`; `pwsh -NoExit -Command exit`, whose baseline also imports PSReadLine, which every interactive
  pwsh loads anyway): [shell.md](shell.md) "Start time".
- `status` says, for each file that differs, whether it was changed here since the kit last wrote it and what the
  next apply does; `chezmoi diff` shows the text.

## The way back

1. Take the blocks out (each leaves the rest of its file as it was):

   ```powershell
   Import-Module ~/src/wiscokit/tools/kitx/Block.psm1
   Remove-KitBlock ~/.bashrc
   Remove-KitBlock ~/.ssh/config
   Remove-KitBlock $PROFILE.CurrentUserAllHosts                     # pwsh's
   Remove-KitBlock (powershell.exe -NoProfile -Command '$PROFILE.CurrentUserAllHosts')   # Windows only
   ```

2. Remove the kit's whole files: `~/.config/git/config` (keep it if you like its aliases),
   `~/.config/starship.toml`, `~/.local/bin/kitx` (Linux), `~/.local/share/wiscokit/`, `~/.cache/wiscokit/` (the
   tools' init code kept by `kit.ps1`) and `~/.config/wiscokit/` (keep `site.d` and `private-patterns` if they are
   a site's).
   LeopardWM: [leopardwm.md](leopardwm.md) "The way back", and `kitx console --remove`. Windows Terminal: `kitx wt-profiles --remove`, then delete
   the folder `Fragments\wiscokit`. `kitx` for 5.1: [shell.md](shell.md) "`kitx` outside pwsh".
   VS Code: delete `keybindings.json` (or put back the `.wiscokit-*.bak` beside it) and take the kit's lines out of
   `settings.json` by hand (the names are in `home/.chezmoidata/vscode-settings.json`).
3. `chezmoi purge` removes chezmoi's own config, its state and the source folder, asking `yes/no/all/quit` before
   each: the source folder is the kit's clone (`sourceDir`), so answer `no` there to keep it.
4. Check: `grep -n wiscokit ~/.bashrc ~/.ssh/config` prints nothing.

## Proved

**Linux** (2026-12-25): Ubuntu 26.10 guest, chezmoi 2.75.0, PowerShell 7.7.0: `pwsh tests/run.ps1` 99 tests passed,
the analyzer clean. On a throwaway home: `kitx doctor` all `ok` (the patterns `off`), the kit adds 10 ms to bash's
start and 0 ms to pwsh's (only the guards so far); `kitx status`: nothing to do.

**Windows 11** (2026-12-25): build 26300, a local account over SSH (OpenSSH Server), portable PowerShell 7.7.1,
chezmoi 2.75.0, Windows PowerShell 5.1 present.

- `chezmoi init --source <clone>` wrote `sourceDir = "C:/tech/kitx/repo"` (chezmoi writes `/` on Windows and reads it
  back the same), the `[data.kit]` given and `[interpreters.ps1]`.
- **The interpreter:** chezmoi ran the profile script with `pwsh -NoLogo -NoProfile` (`chezmoi dump-config`:
  `{"command":"pwsh","args":["-NoLogo","-NoProfile"]}`); without that table chezmoi's default for `.ps1`
  is Windows PowerShell (by chezmoi's documentation, not tried here), and the kit's modules need 7.
- **The profiles:** `pwsh` gave `C:\Users\<you>\Documents\PowerShell\profile.ps1`, `powershell.exe` gave
  `...\Documents\WindowsPowerShell\profile.ps1`; both got their block on the first apply.
- **A moved Documents folder:** with `Personal` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User
  Shell Folders` set to another folder, pwsh's profile path moved with it, `chezmoi status` showed
  ` R .chezmoiscripts/profile.ps1`, and the apply put both blocks in the new folder; `chezmoi status` was then
  empty. With `Personal` back (`%USERPROFILE%\Documents`), the same again.
- **The block loaded:** a line added to `kit.ps1` printed in `pwsh -NoExit` and in a pwsh fed by stdin, and not
  with `-Command`, `-File` or `KIT_OFF=1`. In an SSH session `[Environment]::UserInteractive` is false, so the
  guard does not use it.
- `kitx doctor`: every row `ok` (the patterns `off`); the kit added 144 ms to pwsh's start (the profile and the
  guard alone).
- `pwsh tests/run.ps1`: 85 passed, 14 skipped (the bash-only ones), the analyzer clean.

**The first run as a stranger** (2026-12-26 and 27, Task 7): only `README.md` open, the commands typed as written,
on fresh machines.

- Linux, an Ubuntu 26.04 cloud image (2 cores, 2 GiB): three passes, each on a new machine. Pass 1 met two
  questions the page didn't explain (profile, desktop) and a commit hook missing in the clone; pass 2 met apt's
  lock, held by the image's own first-boot upgrade (`Unable to acquire the dpkg frontend lock`). Both fixed (the
  README's two answers; the apply now sets the clone's hook; apt waits up to 10 minutes for the lock,
  [packages.md](packages.md)). Pass 3 needed nothing else: about a minute, `kitx doctor` every row `ok` or `off`
  but `start pwsh` (517 ms against 300 on that small VM).
- Windows 11 (build 26300, 2 cores, a fresh clone): `winget configure` said `Configuration is not enabled`
  (`--enable`: about 7 minutes); then all 14 tools in an hour, six consent prompts, some behind the window;
  `chezmoi` not found in the same window (a new one found it); the profile question takes `d` at once. All on the
  README now. `kitx doctor` every row `ok` or `off` but `start pwsh` (939 ms against 800).
- The VS Code side, on the same Windows to the Linux machine: [vscode-remote.md](vscode-remote.md).

## Remote access first: `tools/ssh-on.ps1` (Windows)

For a fresh Windows 10 or 11 that is to be set up from another machine. In PowerShell **as administrator**
(right-click Start, Terminal (Admin)):

```powershell
irm https://github.com/leewiscovitch/wiscokit/raw/main/tools/ssh-on.ps1 | iex
```

It installs Windows' own OpenSSH server, starts it with Windows, makes PowerShell its shell, and opens port 22 to
the local network only (rule `kitx-ssh-on`; Windows' own rule, open to any address, is turned off). It ends by
printing the name, the addresses and the host key's fingerprint: compare that with what the other machine shows
at its first connection. Safe to run again.

- It adds no key unless given one (`-Key`, in the script's head), so the account's password works over SSH.
  Put a key in, then turn passwords off (`PasswordAuthentication no` in `C:\ProgramData\ssh\sshd_config`,
  `Restart-Service sshd`).
- **The way back** (as administrator): `Remove-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0;
  Remove-NetFirewallRule -Name kitx-ssh-on`.
