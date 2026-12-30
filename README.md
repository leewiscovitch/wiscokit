# wiscokit

One setup for a person's machines, Windows and Linux: dotfiles and settings through chezmoi, packages from a
list, a terminal and a shell that look and behave the same everywhere, and a cheat sheet that is data (the key
bindings are generated from it). A tool, `kitx`, checks, renders and signs.

It is public and holds no value of a site: no host, address, account or employer. A site's values sit beside
the clone, in chezmoi's local data and drop-in folders.

- Design: `docs/superpowers/specs/2026-12-25-kit-design.md`; plan: `docs/superpowers/plans/2026-12-25-kit.md`.
- Tests, by hand: `pwsh tests/run.ps1` (Pester and PSScriptAnalyzer, PowerShell 7.5 or later).
- The values scan: `pwsh tools/kitx.ps1 scan` (the tree), `scan --staged`, `scan --messages <range>`.
- Once per clone, the commit hook: `git config core.hooksPath .githooks`
- A machine's own words to refuse go one a line in `~/.config/wiscokit/private-patterns`; they are never printed.

## Set up a machine

**Linux** (Ubuntu 26.04 or later, Debian 13; amd64; your user can `sudo`), one command:

```sh
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply leewiscovitch/wiscokit
```

- It installs chezmoi into `~/.local/bin`, clones the kit and asks two questions. **profile**: type `default`
  and Enter (on a machine of your own; `work` and `homelab` are in [docs/install.md](docs/install.md), they ask
  your git name and email too). **desktop**: `true` on a machine with a screen (WezTerm, VS Code, the font),
  `false` on a server; type the word.
- Then it installs the tools (`sudo` asks for your password once) and writes the files: about 2 minutes.
- Then open a new shell (`exec bash -l`): the prompt changes. Check: `kitx doctor`, every row `ok` or `off`.

**Windows 11**, two commands in PowerShell (not as administrator):

```powershell
winget configure -f https://raw.githubusercontent.com/leewiscovitch/wiscokit/main/packages/windows.dsc.yaml --accept-configuration-agreements
chezmoi init --apply leewiscovitch/wiscokit
```

- At the desktop, not over SSH (winget can't reach the Store from an SSH session).
- **The first command** installs 13 tools (the list: [docs/packages.md](docs/packages.md); WezTerm comes with the
  second, per user). On a new Windows 11
  it first says `Configuration is not enabled`: run `winget configure --enable` once (a few minutes: it updates
  App Installer from the Store), then the command again.
- **Windows asks for consent (UAC) once per installer that installs for the whole machine** (Git,
  Starship, fzf, fd, the font): answer Yes each time, soon (one left a few minutes may fail with
  `1602`; run the command again and only the rest is installed). The second command may ask twice more, for
  WezTerm: the Visual C++ runtime it needs, and removing winget's stable WezTerm if it is there. **A prompt may open behind the window:** a
  shield flashing in the taskbar; click it. It ends with `Configuration successfully applied` (10 minutes on a
  laptop; an hour on a small test VM, half of it prompts waiting behind the window).
- **The second command in a new PowerShell window** (the old one doesn't know the new tools' paths). It asks
  **profile**: press `d` for `default` (on Windows the first letter picks it at once; type nothing more). Then it
  writes the files: a minute.
- Windows Terminal's menu has four PowerShells now (7 and 5.1, each also as Admin), PowerShell 7 the default
  ([docs/terminal.md](docs/terminal.md)).
- Then open WezTerm from the Start menu: the prompt is the kit's. Check: `kitx doctor`, every row `ok` or `off`.
- **LeopardWM** (a scrolling tiler; on with profile `homelab`): one more command, in PowerShell **as
  administrator**, `kitx leopardwm install`, then `chezmoi apply` again in a normal one ([docs/leopardwm.md](docs/leopardwm.md)).

On a small or busy VM `kitx doctor`'s `start pwsh` may read `stale` (seen: 517 ms on Linux, 939 ms on Windows, on
2-core test VMs): its budget is for a real machine ([docs/shell.md](docs/shell.md)). More on what the kit writes,
the profiles and the way back: [docs/install.md](docs/install.md).


## VS Code on another machine

`kitx pkg vscode` installs the kit's VS Code extensions (Remote-SSH, Claude Code and the languages). The hosts
are `~/.ssh/config`'s (a file per host in `~/.ssh/config.d/`); on Windows the ssh-agent service is started once, as
administrator. The kit tells Remote-SSH to install its workspace extensions on each host. All of it, as seen:
[docs/vscode-remote.md](docs/vscode-remote.md); Claude Code in the editor and on a host:
[docs/claude-code-vscode.md](docs/claude-code-vscode.md).

## Signing PowerShell scripts

A guide from the execution policy to a private CA and signing on Linux, each part tried on a test machine, and how
the kit runs under `AllSigned` (`sign = true`, `kitx sign`): [docs/signing.md](docs/signing.md). `AllSigned` is for
test machines first; on a daily one it is your call after reading its cost there.
