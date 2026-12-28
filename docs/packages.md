# Packages

The tools the kit's files expect, how they get onto a machine, and how to change the list. Windows uses winget's
configuration file (`packages/windows.dsc.yaml`); Linux uses `packages/linux.json` through a chezmoi script and
`kitx pkg`. A site with its own configuration management reads the same two files and installs by its own means,
with `skip = ["packages"]` in `[data.kit]`.

## The list

| Tool | What the kit uses it for | Windows (winget id) | Linux |
|---|---|---|---|
| PowerShell 7 | `kitx`, the profile's block | `Microsoft.PowerShell` | Microsoft's `.deb`, pinned |
| WezTerm | the terminal (desktop) | the kit's own: a dated nightly's zip, per user (`packages/windows.json`) | the same nightly's `.deb`, the kit's release asset, pinned (desktop only) |
| LeopardWM | the scrolling tiler (desktop, key `leopardwm`; [leopardwm.md](leopardwm.md)) | the kit's own: upstream's zip for the whole machine, by `kitx leopardwm install` as administrator (`packages/windows.json`, `scope: machine`) | none (Windows only) |
| Git | git, and on Windows its ssh and bash | `Git.Git` | apt `git` |
| chezmoi | applies the kit | `twpayne.chezmoi` | upstream's archive, pinned |
| Starship | the prompt | `Starship.Starship` | apt `starship` |
| zoxide | `z` | `ajeetdsouza.zoxide` | apt `zoxide` |
| fzf | the pickers | `junegunn.fzf` | apt `fzf` |
| ripgrep | `rg` | `BurntSushi.ripgrep.MSVC` | apt `ripgrep` |
| fd | `fd` | `sharkdp.fd` | apt `fd-find` (the program is `fdfind`) |
| bat | `bat` | `sharkdp.bat` | apt `bat` (the program is `batcat`) |
| eza | `ll` | `eza-community.eza` | apt `eza` |
| Atuin | the shell history (with `atuin` on) | `Atuinsh.Atuin` | upstream's static build, pinned |
| VS Code | the editor (desktop) | `Microsoft.VisualStudioCode` | Microsoft's `.deb`, pinned first install (desktop only) |
| JetBrainsMono Nerd Font | the terminal's and editor's font (desktop) | `DEVCOM.JetBrainsMonoNerdFont` | the Nerd Fonts archive, pinned, into `~/.local/share/fonts/wiscokit/` (desktop only) |
| Bitwarden CLI | `bw`, only with `secrets = "bitwarden"` ([secrets.md](secrets.md)) | `Bitwarden.CLI` (`packages/windows-secrets.dsc.yaml`) | upstream's OSS build (a zip), pinned (only with `secrets = "bitwarden"`; `unzip` comes by apt when missing) |

Each Linux entry's `why` in `linux.json` says why it is apt or a pin. The rule: **apt where both Ubuntu's LTS
(26.04) and Debian stable (13) carry a version with what the kit's config uses**, else upstream's release, pinned
by version and SHA-256 (read 2026-12-25):

- apt in both: git (2.47 / 2.53), starship (1.22), zoxide (0.9.7 / 0.9.8), fzf (0.60 / 0.67; `fzf --bash` needs
  0.48), ripgrep (14.1 / 15.1), fd (10.2 / 10.3), bat (0.25), eza (0.21 / 0.23).
- **Atuin is a pin**: the kit's bash hook needs atuin's own preexec (18.18.0 and later); Debian 13 has 18.6.1,
  Ubuntu 26.04 18.8.0. The pin is the version winget installs (18.29.0).
- **PowerShell is a pin of Microsoft's own `.deb`**, not its apt repository: neither distribution carries
  PowerShell, and Microsoft's repository has no Ubuntu interim release (26.10 has none), so the one `.deb` for
  both is pinned. (The plan allowed the repository as a special case; looked at, the `.deb` covers more.)
- chezmoi, WezTerm, VS Code, the font and the Bitwarden CLI are in neither archive.
- **WezTerm is a dated nightly kept as this repository's release** (upstream's stable is of 2024-02-03): both
  systems' pins point at it; on Windows it is not winget's `wez.wezterm` but the kit's own step, `packages/windows.json`
  (the apply and `kitx pkg` unpack it per user, no administrator). Why, the take and the way back:
  [wezterm-nightly.md](wezterm-nightly.md).
- The pins are amd64 builds. On another architecture the chezmoi script says so and installs nothing; install the
  tools by hand there.

## Windows: the first run

From a plain (not elevated) PowerShell prompt. The first command is needed once on a fresh Windows 11:
`winget configure` is off there and says "Configuration is not enabled. Run `winget configure --enable`".

```powershell
winget configure --enable
irm https://raw.githubusercontent.com/leewiscovitch/wiscokit/main/packages/windows.dsc.yaml -OutFile $env:TEMP\wiscokit.dsc.yaml
winget configure -f $env:TEMP\wiscokit.dsc.yaml
```

- `winget configure -f` also takes the URL itself (`winget configure -f https://raw.githubusercontent.com/leewiscovitch/wiscokit/main/packages/windows.dsc.yaml`,
  proved); the page fetches the file first so it can be read before it runs.
- `winget configure --enable` updates App Installer from the Store (seen: winget 1.11.510 to 1.30.320, about two
  minutes) and ends with an error code of its own (`0x80004004`) because it replaced itself while running: run
  `winget --version` after it, a version of 1.12 or later means it worked.
- The first `winget configure` installs Microsoft's DSC package by itself (a minute), lists every unit, and asks
  once: "Have you reviewed the configuration and would you like to proceed applying it to the system? [Y] Yes
  [N] No". `--accept-configuration-agreements` answers it.
- **Then Windows asks for consent (UAC) once for each package that installs machine-wide**, not once for the
  run. Seen: WezTerm, Starship, fd, fzf, the font (see "What was seen"). **Answer each soon:** a prompt left for a
  few minutes is taken as No, that package fails with `ShellExecute installer failed: 1602` and the run goes on to
  the next. The others (PowerShell from its msix, the portable tools) install without asking.
- At the end, `Some of the configuration was not applied successfully` when any unit failed. Run the same command
  again: what is installed is checked and left alone, only the rest is installed.
- Check: `winget list --source winget` names each id, or `kitx doctor` (a row a tool).
- WezTerm is not in this file: the first `chezmoi apply` installs it per user from `packages/windows.json`
  ([wezterm-nightly.md](wezterm-nightly.md)). Two consent prompts may come with it: the Visual C++ runtime
  (`Microsoft.VCRedist.2015+.x64`, which WezTerm needs) when it isn't there, and the uninstall of winget's stable
  `wez.wezterm` when that is there.

## Later runs: `kitx pkg`

```
kitx pkg --dry          # a line a package: ok, or would install; changes nothing
kitx pkg                # installs what is missing; exit 1 when one couldn't be installed
kitx pkg vscode         # VS Code's extensions (packages/vscode-extensions.json), each id not yet there
```

- **Windows:** `kitx pkg` lists what winget sees installed (`winget export`), runs `winget configure` with the
  kit's file (and `windows-secrets.dsc.yaml` with `secrets = "bitwarden"`) when anything is missing, then says a
  line a package: `ok`, `installed`, `couldn't: <cause>`. Where `winget configure` is switched off (a policy, or
  not enabled yet) it says `kitx: pkg: winget configure is off (<winget's words>): installing one package at a
  time` and runs `winget install --id <id> -e` for each missing one. It never enables configure by itself.
- **Windows, then the kit's own releases** (`packages/windows.json`, today WezTerm): a line each, `ok`,
  `installed <version>`, `would install <version>`, `couldn't: <cause>`, after winget's lines
  ([wezterm-nightly.md](wezterm-nightly.md)).
- **Run it at the desktop on Windows, not over SSH:** winget in an SSH session on a fresh machine couldn't open
  its source ("Data required by the source is missing", 0x8a15000f), so it lists nothing.
- **Linux:** `kitx pkg` feeds the list made from `linux.json` to `tools/pkg-linux.sh`, the same program the chezmoi
  script runs.
- With `skip` holding `packages` it says so and does nothing.

## Linux: what the chezmoi script does

`home/.chezmoiscripts/run_onchange_after_packages.sh.tmpl` renders the list from `packages/linux.json` (desktop
entries only with `desktop = true`) and runs `tools/pkg-linux.sh` with it. It runs at the first apply, and again
whenever the list or the installer changes. It is an *after* script: the kit's files land first, and when
something couldn't be installed it exits 1, chezmoi doesn't record it as run, and the next apply runs it again.

For each tool, `pkg-linux.sh`:

- **apt:** `ok` when the package is installed, or `ok: not the kit's (<path>)` when one of its commands is on the
  PATH from elsewhere (a site's install is left alone). The missing ones in one `sudo apt-get update` and one
  `sudo apt-get install -y --no-install-recommends ...`: sudo asks for the password once.
  apt waits up to 10 minutes for another apt to finish (`-o DPkg::Lock::Timeout=600`; `KIT_APT_LOCK_WAIT` in
  seconds): a machine just booted runs its own updates first (seen on a fresh Ubuntu 26.04 cloud image: cloud-init's
  upgrade held the lock, and without the wait every apt tool failed with "Unable to acquire the dpkg frontend lock").
- **a pin:** download with curl (no `curl` on the machine: it joins the apt install above), check the SHA-256
  against the pin (a mismatch installs nothing), then
  `into: bin` the program into `~/.local/bin`, `into: deb` `sudo apt-get install ./<file>.deb`, `into: fonts`
  the files into `~/.local/share/fonts/wiscokit/<name>/` and `fc-cache`. A stamp in
  `~/.local/share/wiscokit/pkg/<name>` holds the SHA-256 installed, so a moved pin installs again; a tool on the
  PATH with no stamp is a site's and left alone.
- No network: each download says `couldn't: download <url>: <curl's words>`, exit 1; the next apply (or
  `kitx pkg`) completes it.

By hand, the same as the script, from the clone's root:

```sh
KIT_PKG_DRY=1 pwsh -c 'Import-Module ./tools/kitx/Pkg.psm1; Get-KitLinuxList -Desktop $false' | sh tools/pkg-linux.sh
pwsh -c 'Import-Module ./tools/kitx/Pkg.psm1; Get-KitLinuxList -Desktop $false' | sh tools/pkg-linux.sh
```

Without PowerShell yet: `sudo apt-get install git starship zoxide fzf ripgrep fd-find bat eza`, then each pin's
URL from `linux.json`, checked with `sha256sum` against its `sha256` before it is unpacked.

## A tool more

1. Windows: `winget show --id <id> -e --source winget` prints `Found <name> [<id>]`: the id exactly as printed.
   Add a resource to `packages/windows.dsc.yaml` (same four lines as the others), and the line to
   `tests/fixtures/packages/winget-show.txt`.
2. Linux: an entry in `packages/linux.json` with exactly one of `apt` and `release`, `cmd` (the commands
   `kitx doctor` looks for), `winget` (the id above) and a `why` that says why apt or a pin. For a pin: the
   release's URL, its SHA-256 (`curl -sSL <url> | sha256sum`, or the release page's digest), `bin` and `into`.
3. `pwsh tests/run.ps1`: the files parse, `linux.json` holds against `linux.schema.json`, the two lists name the
   same tools.

Not in the list, for the host manager of another project (it reads `~/.ssh/config`): the AWS CLI
(`Amazon.AWSCLI`) and the Session Manager plugin (`Amazon.SessionManagerPlugin`), both checked with `winget show`
on 2026-12-25; OpenSSH's client is part of Windows 11, and Windows' ssh-agent service is
`docs/vscode-remote.md`'s (an elevated step).

## A pin moved

1. The new version's URL and SHA-256 into the entry (`version`, `url`, `sha256`).
2. `pwsh tests/run.ps1`, then `chezmoi apply`: the script's text changed, so it runs; the stamp differs, so the new
   release is installed.

## What was seen

**Windows 11** (2026-12-25): build 26300, first-start setup finished with a local administrator (UAC on, its
default level), signed in at the desktop, nothing of the list on it; Windows Terminal with Windows PowerShell 5.1,
not elevated.

- winget was 1.11.510 (App Installer 1.26). `winget configure -f` refused at once: "Configuration is not enabled.
  Run `winget configure --enable` to enable it."
- `winget configure --enable` ("Enabling configuration components. Requires store access."): 1.8 minutes, a
  progress bar to 100 %, then exit `0x80004004`: it had updated App Installer from the Store and was shut down by
  its own update (winget's log: "Asked to shutdown while installing AppInstaller"). After it, winget 1.30.320 and
  configure on. No prompt.
- With `$schema: https://aka.ms/dsc/schemas/v3/bundled/config/document.json` (the form first written), winget
  1.30 said "Configuration file version ... is not known". It knows one DSC v3 document URI, the one in winget's
  own sources and tests (`https://raw.githubusercontent.com/PowerShell/DSC/main/schemas/2023/08/config/document.json`,
  with `processor: dscv3` as a plain value); the files use that.
- The first real run: "Desired State Configuration package not found on the system. Installing the package..."
  (about a minute), the units listed, one agreement question (answered `y`), then the units one by one.
  **Consent prompts:** one per machine-wide installer: WezTerm and fzf and the font ("unknown publisher", a yellow
  prompt), Starship ("Verified publisher: SignPath Foundation") and fd; Git installed right after an approved
  prompt and may have had its own. PowerShell (msix), chezmoi, zoxide, ripgrep, bat, eza, Atuin and VS Code (user
  scope) asked nothing. Three prompts were not answered for a few minutes and came back as No: WezTerm, Starship
  and fd failed (`ShellExecute installer failed: 1602`, WezTerm's `: 2`), the run went on, and ended "Some of the
  configuration was not applied successfully" after 23.3 minutes (most of it the prompts' waiting).
- The second run (with `--accept-configuration-agreements`): the three missing ones, three prompts answered at
  once, "Configuration successfully applied." in 5.9 minutes. A third run: every unit applied, nothing installed,
  no prompt, 3.3 minutes.
- **Switched off by policy** (`HKLM\SOFTWARE\Policies\Microsoft\Windows\AppInstaller`,
  `EnableWindowsPackageManagerConfiguration` = 0, what the Group Policy setting writes): `winget configure -f`
  said "This operation is disabled by Group Policy: Enable Windows Package Manager Configuration", exit
  -1978335174 (`0x8A15003A`). With bat removed, `kitx pkg` printed `kitx: pkg: winget configure is off (This
  operation is disabled by Group Policy: Enable Windows Package Manager Configuration): installing one package at
  a time`, `sharkdp.bat: installed` and `ok` for the other 13, exit 0.
- `kitx pkg --dry`: 14 lines of `ok`. `kitx pkg vscode`: the six extensions `installed`, a second run six `ok`.
  `Get-KitToolRow`: a row a tool with its version (PowerShell 7.7.1 from its msix, Git 2.56.1, starship 1.28.1,
  atuin 18.29.0, wezterm 20240203, VS Code 1.151.1, the font in `C:\Windows\Fonts`).
- Over SSH (an administrator's session), winget couldn't open its source: "Data required by the source is
  missing" (`0x8a15000f`): `kitx pkg` is a desktop command on Windows.

**Linux** (2026-12-25): Ubuntu 26.10 server, amd64, a new user in group `sudo` (sudo-rs asks for the password),
nothing of the list on it but `git`, and no `curl`; `desktop = false` first, profile `homelab`, chezmoi 2.75.0
from its release.

- The first `chezmoi init --apply <the repository's URL>`: the files, then the packages script. One sudo prompt;
  the seven apt tools `installed`; the three release pins `couldn't: download ...: curl: not found`; exit 1. The
  installer now adds `curl` (and `ca-certificates` when missing) to its one apt install when a pin needs it and
  there is none.
- Again from nothing (chezmoi's source and state removed; the apt tools stayed): one sudo prompt, `curl:
  installed`, `powershell: installed 7.7.1`, `chezmoi: installed 2.75.0`, `atuin: installed 18.29.0`, exit 0, 32
  seconds. pwsh's profile block landed in the same apply (the profile script runs after the packages script).
- A second `chezmoi apply`: no prompt, nothing run, 5 seconds.
- `kitx doctor`: a row a tool with its version (starship 1.26.0, zoxide 0.10.0, fzf 0.74.1, ripgrep 15.2.0, fd
  10.4.2 as `fdfind`, bat 0.26.1 as `batcat`, eza 0.23.5 from apt), the three desktop ones `off`; the kit added
  1 ms to bash's start and 5 ms to pwsh's.
- `skip = ["packages"]`, `atuin` removed by hand: `chezmoi apply` ran no script and asked nothing; `kitx pkg`
  printed `kitx: pkg: skip has packages: the packages are a site's to install`, exit 0; `kitx doctor` said
  `tool atuin missing not on the PATH (skip has packages: a site's to install)`.
- `desktop = true`: one prompt, `atuin` back, `wezterm: installed 20240203-110809-5046fc22` (the Ubuntu 22.04
  .deb installs on 26.10), `code: installed 1.151.1`, `font: installed 3.5.1`, 43 seconds; the next apply nothing.
