# wiscokit: one sysadmin's day-to-day kit for Windows and Linux (design)

Written 2026-12-25 from the owner's decisions of that day. **The owner answered its open points the same day** ("Open for the owner", his words there) and asked for no other change: the decisions below
are the owner's; everything under "Design" that is not in that list is the writer's call and marked so.
The plan: [`2026-12-25-kit`](../plans/2026-12-25-kit.md).

## Why

The owner works at a keyboard all day on two kinds of machine: Linux hosts he runs himself, and a managed
Windows fleet at work (Intune, Azure; local administrator, `winget` available). Today each machine is set up by
hand, differently, and he reaches for the mouse first. He wants one kit that makes any of his machines feel the
same in an afternoon, that he can carry to work as it is, and that moves him toward the keyboard a step at a time.

This repository is public so that it can be cloned anywhere with no key, and so that nothing private can hide in
it: it holds **no value of any site** (no host name, address, account, domain, employer). A site's values reach a
machine from outside the repository ("Site values" below).

## Decided by the owner (2026-12-25)

1. **Targets:** Windows and Linux. It must carry over to work. Claude Code is used where it is present, never
   required.
2. **Name and place:** `wiscokit`, public, no site values, scanned for them by a test.
3. **Dotfiles:** chezmoi (Windows and Linux, templates per OS, secrets from Bitwarden or Vaultwarden).
4. **Installs:** `winget` on Windows (built in; `winget configure` with a DSC file); a package list on Linux. No
   scoop, no Chocolatey.
5. **Terminal:** WezTerm (one Lua config, a leader key for panes and tabs). Windows Terminal is the fallback, with
   the same colour scheme and font.
6. **Shell:** PowerShell 7 on both (PSReadLine: ListView predictions, Ctrl+R, Ctrl+Space); bash stays on Linux.
   Starship, zoxide, fzf, ripgrep, fd, bat, eza; atuin where it works.
7. **Editor:** VS Code stays the main one (Remote-SSH to his own hosts, local editing for Windows work). Zed gets a
   one-week trial on YAML and Python, judged on real work. No Neovim.
8. **Keyboard first, step by step:** a cheat sheet in the repository for VS Code, PSReadLine and WezTerm;
   `keybindings.json` kept in chezmoi.
9. **Script signing:** a guide: execution policy (RemoteSigned against AllSigned and WDAC),
   `Set-AuthenticodeSignature` with a timestamp server, Trusted Publishers; a private CA's code-signing certificate
   with trust pushed by Group Policy; the work version (the company's PKI or Azure's signing service, pushed by
   Intune).
10. **Later (v2, "keep that in mind"):** a side screen shows the cheat sheet's shortcuts for the app he is in.
    So the cheat sheet is data, per app, that a program can read.
11. **Two pages he asked for, to understand them:** VS Code Remote-SSH (the server on the host, UI against
    workspace extensions, `~/.ssh/config` and Windows' ssh-agent, Profiles against settings layers), and Claude
    Code in VS Code.

## Goals

- A new machine of his is at his setup with **two commands on Windows** (`winget configure` on the kit's file,
  then `chezmoi init --apply`) and **one on Linux** (chezmoi's own one-line install with `init --apply`; its
  first run installs the packages), read from a page, without Claude. A site's own set-up (its values, below) is
  a step before these and not counted.
- The same keys do the same thing in the terminal and the shell on both systems.
- Every file the kit writes is either wholly the kit's or a marked block inside a file other tools also write.
- The cheat sheet and the kit's own key bindings **cannot disagree**: both come from the same data.
- A site (his lab, his employer) adds its own values without a commit here.
- Every step is also written for a person to do by hand: what the command is, why it is there, what to check.

## Non-goals

- No Neovim, no tmux config, no macOS (a later target if he gets one; nothing here may rule it out).
- Not a provisioning system: no services, no users, no firewall. Packages and a user's own files only.
- Not Settings Sync's replacement for extensions' own state; the kit keeps a list of extensions, no more.
- `~/.claude` (Claude Code's own settings and login) is not managed in v1.
- v2 (the side screen) is not built here; only its data is shaped for it.

## Anti-goals (a failure even if it works)

- A site's value in this repository, in a file, a commit message, a test fixture or a CI log.
- Anything at work that talks to his lab (a history server, a hint feed, a private CA) or that needs a secret
  manager his employer has not approved.
- A shell that is slower to start than a person notices (the bound: 300 ms added on the test machines), or that
  changes what a **non-interactive** shell does. Scripts, remote commands, CI and coding agents start plain shells
  and must get exactly what they got before.
- A wrong guess applied silently: an unknown profile, a missing tool or a bad value stops with one line saying
  what and where.
- Overwriting a file's part that another tool wrote (a history hook, a vendor's block in a profile).
- A script signed by a key that sits in this repository, or trust in a certificate added to a machine without its
  owner's say.

## Constraints

- **Windows:** Windows 11, `winget` present, local administrator available but used only for the package step;
  both Windows PowerShell 5.1 (present before the kit; its profile gets two lines) and PowerShell 7.
- **Linux:** Ubuntu LTS and Debian stable first (apt); the list's format must not rule out another family.
- **One language for the kit's own tool:** PowerShell 7, since it is on both by decision 6 and is what the signing
  guide signs. The exceptions are chezmoi's own scripts that must run before PowerShell 7 exists on Linux (POSIX
  sh). There is no bootstrap script: the two commands are the tools' own.
- **The owner's public identity is not a site value:** his GitHub account's name (it is in the clone URL) and the
  name and address his commits to public repositories already carry. Everything else of a site is.
- **Data files are JSON:** PowerShell and Python both read it with nothing installed (YAML needs a module in
  PowerShell).
- **Helper commands are named `<name>x`** with subcommands (the owner's rule): the kit's is `kitx`.
- **Error lines:** `kitx: <the operation, lowercase>: <the cause>`; `couldn't`, `can't`; no period at the end.
- An execution policy of AllSigned must be survivable (decision 9): every PowerShell file the kit loads can be
  signed on the machine, and chezmoi must not undo the signatures.

## Approaches

How a public repository with no site values still gives a machine its site's hosts, identities and switches.

**A. One public repository; a site's values arrive beside it (picked).** The kit owns generic files and leaves
named *drop-in* places a site fills by its own means (a lab's configuration management, a person by hand). The few
values the kit's own templates need (a git identity, which features are on) are asked once by `chezmoi init` and
kept in chezmoi's local config file, which is in no repository. Costs: a site's part needs a second mechanism.
Gains: nothing private can leak by a commit here; work needs no second repository; a stranger can use the kit.

**B. A public repository and a private overlay** (a second chezmoi source, or `.chezmoiexternal` pulling a private
repository). Everything is chezmoi. Costs: a key on every machine before the first apply; the overlay for work
would have to live on the employer's systems or not exist; two sources fighting over one file. Not picked.

**C. One private repository holding everything.** The simplest to write. Ruled out by decision 2 and by work: an
employer's machine should not clone a private repository full of another site's names.

## Design

Everything in this section is the writer's call unless it restates a decision above.

### The repository

```
README.md                 what it is, the two commands, where each thing is
AGENTS.md                 rules for people and agents working here (no site values, the tests, the log)
.chezmoiroot              -> home
home/                     chezmoi's source: only what lands in a home directory
packages/                 windows.dsc.yaml, linux.json, vscode-extensions.json
keys/                     the cheat sheet as data: one JSON file per app, schema.json
tools/kitx.ps1            the kit's tool (kitx: doctor, status, keys, sign, pkg)
tools/kitx/               its modules (*.psm1)
docs/                     the pages (below), the log (docs/log/, one file per entry), superpowers/
tests/                    Pester tests, the private-values scan, fixtures
.github/workflows/        check.yml: Windows and Ubuntu runners
.githooks/pre-commit      the private-values scan
```

### Site values

Three ways in, none through this repository:

1. **chezmoi's own config** (`~/.config/chezmoi/chezmoi.toml`, written by `chezmoi init` from
   `home/.chezmoi.toml.tmpl`): a table `[data.kit]`.

   | Key | Values | Default | What it switches |
   |---|---|---|---|
   | `profile` | `default`, `work`, `homelab`, or any name of one's own | asked | only the defaults of the keys below |
   | `git_name`, `git_email` | text | asked | `~/.config/git/config` |
   | `atuin` | `off`, `init`, `site` | `off` | `init`: the kit's block starts atuin. `site`: a site starts it in a block of its own, and the kit binds neither Ctrl+R nor the up arrow nor fzf's history key, in either shell. `off`: no atuin; those keys are the kit's |
   | `desktop` | `true`, `false` | asked (`true` on Windows) | `false`: a headless host: no terminal, editor or font files, none of their packages |
   | `skip` | a list of `ssh`, `git`, `bash`, `powershell`, `starship`, `packages` | empty | parts a site manages itself: the kit writes nothing of them. `packages`: the kit installs nothing; the site reads the list |
   | `secrets` | `off`, `bitwarden` | `off` (`work`: always asked) | whether any template may call Bitwarden |
   | `sign` | `false`, `true` | `false` | whether PowerShell files are loaded from the signed copies ("Signing") |
   | `terminal_font`, `scheme` | text | the kit's | the one font and scheme both terminals use |

   **A profile is a named set of defaults, kept as data** (`home/.chezmoidata/profiles.json`: name to the keys
   it fixes): `default` fixes all off and asks only `desktop`; `homelab` fixes nothing and asks everything;
   `work` asks everything but fixes `atuin = "off"` and asks `secrets` with a warning line. Nothing more has to be
   defined now: **any other name is taken as a profile of one's own**, which fixes nothing, so every key is asked
   (or must be in the config file written for the machine) and the name is only a label the templates can test.
   A name that becomes common gets a line in the data file later.
   A machine with no prompt (set up by configuration management) gets this file written for it; `chezmoi init`
   then asks nothing. An unknown key or value fails the apply with one line.
2. **Drop-ins** the kit reads when they exist and never writes:

   | Place | Read by | For |
   |---|---|---|
   | `~/.ssh/config.d/*.conf` | `~/.ssh/config` (`Include`, first line) | a site's hosts and jump hosts |
   | `~/.config/wiscokit/site.d/*.ps1` | the PowerShell block | a site's functions, history or hint hooks |
   | `~/.config/wiscokit/site.d/*.sh` | the bash block | the same for bash |
   | `~/.config/wezterm/site.lua` | `wezterm.lua` (`pcall(require, 'site')`) | launch-menu entries, SSH domains |
   | `~/.config/wiscokit/private-patterns` | the private-values scan | words that must never be committed (an employer's name, its domains), one regular expression a line |

3. **Secrets** by chezmoi's Bitwarden functions (`bitwarden`, `bitwardenFields`), which only wrap the `bw` CLI;
   `bw config server <url>` points it at a self-hosted server (Vaultwarden through it: by inference from
   Bitwarden's page, to prove). Only when `secrets = "bitwarden"`; every such
   template first checks the flag and, with it off, renders the file without the secret or not at all. **v1 needs no
   secret**: the mechanism ships with one worked example (a token file for a CLI) and the rule. A locked or absent
   `bw` stops the apply with a line naming the item it wanted, never an empty value in a file.

### Whole files and marked blocks

- **Whole files** (only the kit writes them): `~/.config/wezterm/wezterm.lua` and `keys.lua`,
  `~/.config/starship.toml`, `~/.config/git/config` (the user's own `~/.gitconfig` still wins where both set a
  value; it holds aliases and display settings for a person, and nothing that changes what a script's `git`
  does: no `pull.rebase`, no `autocrlf`, no hooks path, no signing), `~/.config/wiscokit/*` but `site.d`, VS
  Code's `keybindings.json`, Windows Terminal's fragment
  (`%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\wiscokit\kit.json`: the colour scheme and one profile of
  the kit's own, "PowerShell (kit)", with the font and the scheme; a fragment can't set the defaults of other
  profiles, so making it the default profile is the person's one click, on the page).
- **Marked blocks** (`# BEGIN wiscokit` … `# END wiscokit`; only what is between the marks is ever replaced):
  `~/.bashrc` and `~/.ssh/config` (the `Include` line, at the top) by chezmoi `modify_` scripts; VS Code's
  `settings.json` (the kit's keys only, merged as JSON with comments kept; a key the person changed in the UI is
  reported by `kitx status`, never fought).
  **The PowerShell profiles are not chezmoi targets**: their folder moves with Documents (OneDrive's folder move
  on a managed fleet), so a chezmoi `run_onchange_` script asks each PowerShell present for
  `$PROFILE.CurrentUserAllHosts` and keeps the block there (5.1's is two lines saying the kit is for PowerShell
  7). The block is one line that loads the kit's own file (`~/.local/share/wiscokit/ps/kit.ps1`), so it changes
  almost never.
  **Where a block goes when there is none:** at the end. A site whose own blocks must stay last (a history tool
  that takes over the prompt hook) writes the empty marks itself, where it wants them, before the first apply; the
  kit then only fills them.
- Windows Terminal's `settings.json` is the application's own and is rewritten by it: the kit touches it only by
  one documented, optional merge (the `shift+enter` action for chat programs), run on request (`kitx wt-actions`).

### The shell

The same block content in idea for both shells; all of it runs **only in an interactive shell** and returns at
once when `CLAUDECODE`, `CI` or `KIT_OFF` is set.

- **PowerShell 7:** PSReadLine with `PredictionSource HistoryAndPlugin`, `PredictionViewStyle ListView`,
  `EditMode Windows`, history without duplicates; Ctrl+Space `MenuComplete`; Ctrl+R `ReverseSearchHistory`
  unless atuin holds it; the key handlers from `keys/psreadline.json` ("The cheat sheet"); Starship, zoxide (`z`,
  never replacing `cd`); fzf's keys through PSReadLine handlers written here (no extra module); aliases only
  where the tool is present (`ls` stays PowerShell's; `ll` is eza); then `site.d/*.ps1` in name order.
- **bash:** Starship, zoxide, fzf's key bindings, the aliases, atuin by the flag, then `site.d/*.sh`.
- **atuin** "where it works": on PowerShell it is upstream's second tier (kept by a contributor, best effort;
  `atuin init powershell | Out-String | Invoke-Expression`, PSReadLine needed). The kit starts it only with
  `atuin = "init"`. A site that already installs atuin with
  its own server keeps the flag `off` and its own hook in `site.d` or in its own marked block.
- Order inside a profile: the kit's block does not move other tools' blocks. A hook that must come after the
  kit's (one that wraps a PSReadLine handler) lives in `site.d`, which the block reads last.

### The terminal

- **WezTerm:** `wezterm.lua` (font, scheme, no tab bar clutter, the default program PowerShell 7 on Windows and
  the login shell on Linux), `keys.lua` **generated** from `keys/wezterm.json`. Leader: `Ctrl+Space` would collide
  with PSReadLine's completion, so the leader is **`Ctrl+a`**, timeout 1.5 s (WezTerm's default is 1 s) (`Ctrl+a` twice sends it through).
  After the leader: `|` and `-` split, `h j k l` and the arrows move, `z` zooms a pane, `x` closes it, `c` a new
  tab, `1`-`9` a tab by number, `n`/`p` next and previous, `[` copy mode, `Space` the launcher (which lists
  `site.lua`'s entries).
- **Windows Terminal:** the fragment's profile "PowerShell (kit)" has the same scheme and font. Its own pane keys are documented in the
  cheat sheet as defaults; no leader there.
- **The look is the owner's pick:** three schemes that exist in both terminals and two fonts, shown to him as
  screenshots of his own prompt; the pick goes into the defaults. One Nerd Font installed by the package step so
  both terminals and VS Code's terminal use the same.
- **Which WezTerm:** its last stable release is of 2024-02-03 and is what `winget` installs; newer work is only in
  nightly builds, which upstream calls possibly unstable. The kit installs the stable and its config uses nothing
  newer; if the stable fails a proof on Windows 11, the choice (nightly by hand, pinned by date) goes to the
  owner.

### Packages

- **Windows:** `packages/windows.dsc.yaml` for `winget configure`, in the DSC v3 form (processor `dscv3`,
  resources of type `Microsoft.WinGet/Package`, WinGet 1.11 or later; the older 0.2 form only if a target's
  WinGet is older), exact ids, `source: winget`. Machine-wide packages (Git, PowerShell 7, the font) raise one
  consent prompt, which is the only elevated moment: `Microsoft.PowerShell`, `wez.wezterm`,
  `Git.Git`, `twpayne.chezmoi`, `Starship.Starship`, `ajeetdsouza.zoxide`, `junegunn.fzf`,
  `BurntSushi.ripgrep.MSVC`, `sharkdp.fd`, `sharkdp.bat`, `eza-community.eza`, `Atuinsh.Atuin`,
  `Microsoft.VisualStudioCode`, the font (`DEVCOM.JetBrainsMonoNerdFont`), and `Bitwarden.CLI` (only with the
  `secrets` flag: a second, small file). Ids as read from winget's manifests on 2026-12-25; the task checks each
  with `winget show --id <id> -e` before it is written. The first run is the plain command on the page (`winget configure -f
  windows.dsc.yaml`, the file fetched by the line before it). `kitx pkg` is for later runs: it runs
  `winget configure` and falls back to `winget install --id` line by line where configure is switched off by
  policy, saying which it did. Zed is not in the list (its trial installs it by hand and removes it or adds it).
- **Linux:** `packages/linux.json`: for each tool its apt name where the distribution's version is good enough,
  else an upstream release pinned by version and SHA-256 into `~/.local/bin`; each entry says `"desktop": true`
  when only a desktop wants it. A chezmoi `run_onchange_` script (POSIX sh, `sudo apt-get` for the apt names)
  installs from it at the first apply and whenever the file changes; `kitx pkg` does the same later. A site with configuration management reads the same file and
  installs by its own means.
- **VS Code's extensions:** `packages/vscode-extensions.json` (id, why, `where`: `ui` or `workspace`);
  `kitx pkg vscode` installs them with `code --install-extension`.

### The cheat sheet, as data

One file per app, `keys/<app>.json`, checked against `keys/schema.json`:

```json
{
  "v": 1,
  "app": "wezterm",
  "name": "WezTerm",
  "match": { "windows": { "process": ["wezterm-gui.exe"] }, "linux": { "class": ["org.wezfurlong.wezterm"] } },
  "entries": [
    { "id": "wezterm.split-right", "keys": "Leader |", "does": "Split the pane left and right",
      "group": "Panes", "step": 1, "bind": { "action": "SplitHorizontal", "args": { "domain": "CurrentPaneDomain" } } },
    { "id": "wezterm.copy-mode", "keys": { "windows": "Ctrl+Shift+X", "linux": "Ctrl+Shift+X" },
      "does": "Move and select with the keyboard", "group": "Copying", "step": 3 }
  ]
}
```

- `keys`: one string for both systems or one per system; chords in one spelling (`Ctrl+Shift+P`, `Leader |`, a
  sequence as `Ctrl+K Ctrl+S`).
- `bind` present: **the kit sets this key**, and its config is generated from this entry (`keys.lua` for WezTerm,
  `keybindings.json` entries for VS Code with `command` and `when`, `Set-PSReadLineKeyHandler` lines for
  PSReadLine). `bind` absent: the app's own default, written down only.
- `step` (1 to 5): the order he learns them in. Step 1 is at most six keys an app, the ones that replace his most
  frequent mouse moves.
- `match`: how a program tells this app is in front (a process name on Windows, a window class on Linux); for a
  shell, `"shell": "powershell"`. Read by v2 only.
- Apps at the start: `vscode`, `psreadline`, `wezterm`; then `windows-terminal`, `bash` (readline), `windows`
  (the system's own window keys), `zed` if the trial keeps it.

`kitx keys`:

| Command | Does |
|---|---|
| `kitx keys render` | writes the generated configs and `docs/cheatsheet.md` from the data; CI fails when they are stale |
| `kitx keys check` | the schema; ids unique; no chord bound twice in one app and context; every `bind` renders |
| `kitx keys show [<app>] [--all]` | prints the app's keys up to his current step, in the terminal |
| `kitx keys step <app> [<n>]` | reads or sets his step for an app (a local file, `~/.config/wiscokit/steps.json`) |

`docs/keyboard-first.md` is the path itself: how to use the steps (a week a step, one app at a time, the mouse
move each key replaces), and the three habits that carry everywhere (the command palette, fuzzy open, the
leader).

**v2's fit** (not built here): a reader takes `keys/*.json` as they are; what it needs from a machine is only
*which app id is in front*, matched on the machine against `match`, so no window title ever leaves it.

### The editor

- VS Code: `keybindings.json` whole (generated part and nothing else), the kit's keys of `settings.json` (font,
  the terminal's profile, format on save for the languages he uses, `remote.SSH` basics), the extensions list.
  Profiles: he makes two by hand from the page ("Home" and "Work"), each taking settings and keybindings from the
  default profile and differing in extensions; whether that holds as documented is to prove.
- `docs/vscode-remote.md` (decision 11), generic: what Remote-SSH installs on a host and where, which extensions
  run where and how to tell, `~/.ssh/config` as the one list of hosts for VS Code and the shell alike, Windows'
  ssh-agent service (an elevated step, marked), the settings layers (user, remote machine, workspace) against
  Profiles, what goes wrong.
- `docs/claude-code-vscode.md`, generic: the extension against the CLI in the integrated terminal, where it runs
  with Remote-SSH (on the host, with that user's login and instruction files: upstream's pages imply it and do
  not say it outright, so the page says what was seen), what it shares with the CLI (the login, the settings, the
  conversation history: `claude --resume` in the same folder), and that a session started in the extension shows
  at claude.ai and in the phone's app only after `/remote-control` in its prompt box (or "Enable Remote Control
  for all sessions"), and goes offline when VS Code closes. A site's own flow is the site's page.
- **The Zed trial:** one week on real YAML and Python work, a diary (`docs/zed-trial.md`: a line a day, what was
  better, what was missing), judged on a fixed list written before the week: remote editing from Windows over
  SSH, YAML with Jinja and its linter, Python's language server, the git views, Claude Code beside it, his
  keys. The verdict is his: kept beside VS Code (then `keys/zed.json` and its config join the kit), or removed.

### Signing

`docs/signing.md`, in the order a person learns it, each with commands to try on a test machine:

1. What an execution policy is and is not (a seat belt, not a security boundary); the scopes; RemoteSigned
   against AllSigned; where WDAC and Constrained Language Mode take over.
2. A self-signed code-signing certificate, on a test machine only: make it, sign a script with
   `Set-AuthenticodeSignature -TimestampServer`, see `Get-AuthenticodeSignature`, change a byte, see it refused.
3. Why the timestamp matters (a signature that outlives its certificate).
4. Trust: the root in Trusted Root, the signing certificate in Trusted Publishers; what the prompt means with
   neither.
5. A private CA: issuing a code-signing certificate (the extended key usage), pushing both stores by Group
   Policy; where the private key lives and who may sign.
6. The work version: a certificate from the company's PKI, or Azure's signing service (named Artifact Signing
   since 2026, Trusted Signing before; `signtool` with its dlib, or the module `ArtifactSigning`); trust by Intune,
   whose trusted-certificate profile has no Trusted Publishers store, so it is a custom profile
   (`./Device/Vendor/MSFT/RootCATrustedCertificates/TrustedPublisher/<thumbprint>/EncodedCertificate`); what to
   ask the security team before touching a managed machine's stores. Nothing here is run at work without that.
7. Signing on Linux or in CI (if proven, "To prove first").

**How the kit lives under AllSigned.** A signature covers a whole file, so three things follow.

- *The kit's own files.* chezmoi writes them unsigned into `~/.local/share/wiscokit/ps/`. With `sign = true`,
  `kitx sign` copies each to `~/.local/share/wiscokit/ps-signed/` and signs the copy, only when its source's hash
  changed (a manifest beside the copies); the profile's line then loads from the signed folder. chezmoi never
  sees a signature, so it never removes one.
- *The profile itself* is a shared file and must be signed whole. `kitx sign --profile` signs it as it stands
  and says first, in one line each, whose blocks it is about to vouch for (every marked block it finds, and any
  unmarked text); any later edit by any tool breaks the signature and PowerShell then refuses the profile, which
  `kitx doctor` reports. The script that keeps the kit's block takes a signature off before it edits and says
  that the profile needs signing again. This is the honest cost of AllSigned on a shared profile, and the guide
  says so.
- *A site's `site.d/*.ps1`* are the site's to sign; unsigned ones are skipped with a line, never loaded.

Which key signs is the machine's affair: `kitx sign` uses the one code-signing certificate with a private key in
the user's store, or the one named by thumbprint, and fails with a line when there is none or more than one. A
site that keeps its key elsewhere signs there and delivers signed copies; the kit then only checks
(`kitx sign --check`). The repository holds no certificate and no key. **AllSigned is first lived on test
machines only**; on a daily machine it is the owner's decision after he has seen the cost above.

### `kitx`

`kitx doctor` (what is installed, which versions, which flags, whether the blocks are in place, how long the
shell takes to start), `kitx status` (chezmoi's status in plain words, VS Code's drift), `kitx pkg`, `kitx keys`,
`kitx sign`, `kitx wt-actions`. Exit codes: 0 done, 1 a check failed, 2 wrong use. Every subcommand has `--help`
and a dry form where it changes something.

### Tests and CI

On GitHub's Windows and Ubuntu runners, and the same by hand (`pwsh tests/run.ps1`). What needs a screen
(the terminals' look, ListView, VS Code) is proved by a session on a Windows 11 test machine it can see and type
into, then by the owner on his own:

- chezmoi applies into an empty home for each profile from fixture data, twice (the second run changes nothing);
  a home with foreign blocks in the profiles keeps them byte for byte.
- A non-interactive shell's output and environment are the same with and without the kit.
- `kitx keys check`; the generated files are current; `wezterm.lua` loads (`wezterm show-keys`) where WezTerm can
  be installed on the runner, else Lua's syntax check.
- PSScriptAnalyzer and Pester for `kitx`; shellcheck for the `sh` scripts.
- `packages/` parses; every Linux pin has a SHA-256.
- The private-values scan over the whole repository and the commit messages, with its self-test; the scan's own
  built-in list is generic (private address ranges, `@` addresses but the placeholders and the owner's public
  one), the rest comes from `private-patterns` on the machine that commits. CI therefore sees only the generic
  list: a site's word committed from a machine without its patterns file is not caught by CI. Accepted; the
  guard is the hook on every machine that commits, and `kitx doctor` says when a clone has no hook or no
  patterns file.

## To prove first

Each is a question whose answer changes a task; the task that owns it says so.

1. `winget configure`: allowed without a prompt for consent on a fresh machine; what a policy that switches it
   off looks like; whether user-scope packages install without elevation.
2. chezmoi `modify_` scripts on Windows (which interpreter runs them, CRLF kept) and the JSON merge into
   `settings.json` with comments in the file.
3. A Windows Terminal fragment's font and scheme reach every profile; the same Nerd Font name works in WezTerm,
   Windows Terminal and VS Code.
4. PSReadLine's ListView beside a history tool that binds Enter, Ctrl+R and the up arrow, and beside a hook on
   the space key; in bash, Starship's prompt hook before a history tool's block that must be last.
5. VS Code Profiles taking keybindings and settings from the default profile.
6. Under AllSigned: PSReadLine handlers, Starship's and zoxide's generated init code (they are evaluated text,
   not files: allowed or not), and the signed-copy scheme end to end.
7. Signing a `.ps1` on Linux (`osslsigncode`) that Windows accepts.
8. Shell start time with the block, on both systems.
9. `bw` against a Vaultwarden server from a chezmoi template; WezTerm's stable release on Windows 11.

## Left to the builder

The exact contents of each config beyond what is fixed here; Pester's layout; the Linux pins; the wording of the
pages; the scan's generic patterns; how `kitx` finds the repository (chezmoi's source path).

## Open for the owner: answered (2026-12-25)

1. **The look** (scheme, font): his pick from screenshots (plan Task 5). Still open, by its nature.
2. **The leader `Ctrl+a`:** (the owner, 2026-12-25: "We can start with that, but I might want to change after
   using it"). So the leader is one entry of the data (`keys/wezterm.json`, top-level `leader`), changed in one
   place, and `docs/terminal.md` says how.
3. **Profiles' names:** (the owner, 2026-12-25: "`default`, `work`, `homelab` and then support for any custom
   names? or do we have to define all now?"). Those three, and any name of one's own ("Site values").
4. **The Zed week:** no date is fixed. The trial starts when he says so, any time after Task 6; nothing waits
   for it.
