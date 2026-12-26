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
  (on a machine of your own; `work` and `homelab` are in [docs/install.md](docs/install.md), they ask your git
  name and email too). **desktop**: `true` on a machine with a screen (WezTerm, VS Code, the font), `false` on a
  server; type the word.
- Then it installs the tools (`sudo` asks for your password once) and writes the files: about 2 minutes.
- Then open a new shell (`exec bash -l`): the prompt changes. Check: `kitx doctor`, every row `ok` or `off` (on a
  small or busy VM `start pwsh` may read `stale`: its budget is for a real machine, [docs/shell.md](docs/shell.md)).

**Windows 11**, two commands in PowerShell (not as administrator):

```powershell
winget configure -f https://raw.githubusercontent.com/leewiscovitch/wiscokit/main/packages/windows.dsc.yaml --accept-configuration-agreements
chezmoi init --apply leewiscovitch/wiscokit
```

