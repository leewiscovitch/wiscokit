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

<!-- Task 7 -->
The two commands to set up a machine: written in Task 7.
