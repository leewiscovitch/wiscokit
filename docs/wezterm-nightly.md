# WezTerm from a dated nightly

The kit's WezTerm is **one nightly build, kept as a release of this repository**, not upstream's stable. This page
is the why, what the kit installs, taking a newer nightly by hand, and the way back to stable.

## Why

- Upstream's last stable is `20240203-110809-5046fc22`, almost three years old. `main` has moved on since: Windows
  fixes (window buttons with a backdrop, two stack overflows, a newer bundled ConPTY), SSH agent forwarding for the
  mux, `wezterm.serde`, `tmux -CC`.
- Upstream's `nightly` release is rebuilt from `main` every day under one name, so its files have no version in
  their URL and their checksum changes daily. Upstream's words on that release: "These builds may be unstable or
  unusable". Taken straight, the kit's rule (a version and a SHA-256 for every tool not from apt) couldn't hold
  and no two machines would be sure to have the same build.
- So the kit takes one day's build, checks it against upstream's own `.sha256` files, uploads the files it uses
  as assets of a release of this repository (tag `wezterm-<version>`), and pins their URLs and SHA-256s. A newer
  nightly comes only by a commit that moves the pins.

## What the kit installs (the pin of 2026-12-27)

The build of upstream's nightly of 2026-12-27, version `20261223-231546-5bd1a6af` (`main`'s commit `5bd1a6af`
of 2026-12-23), release
[`wezterm-20261223-231546-5bd1a6af`](https://github.com/leewiscovitch/wiscokit/releases/tag/wezterm-20261223-231546-5bd1a6af):

| File | SHA-256 | Where |
|---|---|---|
| `wezterm-nightly.Ubuntu22.04.deb` | `0cd3feab04f53b5afe748054bc50f604947b83a68efc3f5155218ecdf5193be2` | Linux: `packages/linux.json`, `apt-get install ./<file>` |
| `WezTerm-windows-nightly.zip` | `7439fa51da1bc36369d811f1608a76bd32bc593f0f676ecd93c971b020a8d7f2` | Windows: `packages/windows.json`, unpacked per user |

- **Linux:** the 22.04 `.deb` (package `wezterm-nightly`), as the stable pin was: it needs only libc 2.35, so it
  installs on Ubuntu 26.04 and later and on Debian 13. Its package conflicts with the stable one (`wezterm`) and
  the other way round, so apt removes the one that is there: the installer says
  `wezterm: removed wezterm (the new package conflicts with it)`.
- **Windows:** no administrator. The zip's folder `WezTerm-windows-<version>` goes to
  `%LOCALAPPDATA%\Programs\WezTerm`, the folder onto the user's PATH (a new shell sees `wezterm`), and a Start menu
  link `WezTerm` to `wezterm-gui.exe`. winget's `wez.wezterm` (the stable, machine-wide) is uninstalled first: its
  folder in `C:\Program Files` comes earlier on the PATH than any user folder. Windows asks for consent once for
  that uninstall. The SHA-256 is checked before anything is unpacked.
- **The Microsoft Visual C++ runtime is installed first** (`Microsoft.VCRedist.2015+.x64` by winget, machine-wide:
  one more consent prompt), when `vcruntime140.dll` isn't in `System32`. Every exe of the zip imports
  `VCRUNTIME140.dll`, and the zip doesn't carry it; the stable's installer did, in its own folder, so it went with
  the uninstall. Seen 2026-12-27 on a fresh Windows 11: `wezterm-gui.exe` stopped at start with "The code execution
  cannot proceed because VCRUNTIME140.dll was not found", and `wezterm.exe --version` printed nothing. Check by
  hand: `Test-Path $env:SystemRoot\System32\vcruntime140.dll`; install by hand:
  `winget install --id Microsoft.VCRedist.2015+.x64 -e` (it asks for consent). `packages/windows.json`'s `needs`
  holds it.
- **The Windows files carry no Authenticode signature** (seen 2026-12-27: `osslsigncode verify` on `wezterm-gui.exe`
  and `wezterm.exe` says "No signature found"). The stable's installer is upstream's, unsigned too. The kit's
  SHA-256 is what vouches for the files.
- `winget configure` with `packages/windows.dsc.yaml` no longer installs WezTerm. The apply does it
  (`home/.chezmoiscripts/run_onchange_after_releases.ps1.tmpl`, again whenever `windows.json` changes), and so does
  `kitx pkg`, after winget's packages.
- `kitx doctor`'s row `tool wezterm` says `ok` for the pin's version and **`warn`** for any other build (a stable
  one too), with the command that moves it: `kitx pkg`. A `warn` doesn't fail doctor's exit code.

### What changed against stable, for the kit's files

Checked 2026-12-27 with the nightly's `wezterm show-keys`, `show-keys --lua` and `ls-fonts` on the kit's config,
`WEZTERM_LOG=warn`:

- No deprecation line for the kit's `wezterm.lua`: it sets none of the deprecated or renamed keys (the mouse
  wheel's `mouse_scroll_factor`, `alternate_buffer_wheel_scroll_speed`, `show_update_window`).
  `front_end = 'WebGpu'` stays on Windows.
- Three of WezTerm's own defaults that `keys/wezterm.json` records are printed differently, and moved to the
  nightly's: Shift+PageUp and Shift+PageDown are `ScrollByPage(-1.0)` and `ScrollByPage(1.0)` (stable:
  `NotNan(...)` around the number), and copy mode's `y` now scrolls to the bottom as it leaves
  (`Multiple([CopyTo(ClipboardAndPrimarySelection), Multiple([ScrollToBottom, CopyMode(Close)])])`).
- `show-keys` prints the leader as `Leader: CTRL Char('a') 1.5s` (stable: `Char('a') CTRL`); the tests take both.

## A newer nightly, by hand

From the clone's root, on any machine with PowerShell 7 and `gh` signed in to an account that can write this
repository:

```sh
pwsh tools/kitx.ps1 wezterm take 2027-01-15 --dir /tmp/wezterm-take
```

- The date is the day upstream built it (UTC), as its release page shows; upstream keeps only its latest build, so
  a take of another day stops: `kitx: take the nightly: upstream's <file> is of <day>, not <date>: upstream keeps
  only its latest build`.
- It downloads the two files and their `.sha256` files, checks each, reads the version from the zip's folder name,
  and prints: the version, the SHA-256s, a `gh release create` line, and the two pins. **It never uploads.**
- Then, by hand:
  1. Run the printed `gh release create ...` line. Check: the release page lists four files.
  2. Put the printed pins into `packages/linux.json` (the `wezterm` tool's `release`) and `packages/windows.json`
     (the `wezterm` tool's `url`, `version`, `sha256`, `dir`); the `why` of both says the new day.
  3. The whole check against the new build, unpacked (CI does the same from the pins):
     `dpkg-deb -x <the .deb> /tmp/wez && KIT_WEZTERM=/tmp/wez/usr/bin/wezterm pwsh tests/run.ps1`. A default of
     WezTerm's that moved shows as a failure of "each default is in show-keys": correct it in `keys/wezterm.json`,
     then `kitx keys render`.
  4. This page's table and "What changed"; `kitx scan`; commit; CI green.
- On each machine: `kitx pkg` (or the next `chezmoi update`). Check: `kitx doctor`'s `tool wezterm` is `ok`.

## The way back to stable

Stable comes back by putting the old pins back from git, not by a switch of the kit's:

1. `packages/linux.json`'s `wezterm` tool as it was before the nightly (`git show 1f401f8:packages/linux.json`):
   upstream's `wezterm-20240203-110809-5046fc22.Ubuntu22.04.deb`, its SHA-256
   `86358dab5794a4fb63f7c91dd68d4fdc3da58faad648a58fc77d2bd51c7b0686`, `"winget": "wez.wezterm"`, no `pin`.
2. `packages/windows.dsc.yaml` gets its `WezTerm` unit back (`wez.wezterm`), and `packages/windows.json` loses
   the `wezterm` tool (`"tools": []`).
3. `keys/wezterm.json`'s three defaults above back to stable's text, `kitx keys render`.
4. On Linux, `kitx pkg`: the stamp's SHA-256 differs, so the stable `.deb` installs and apt removes
   `wezterm-nightly` (`wezterm: removed wezterm-nightly (the new package conflicts with it)`). On Windows,
   `kitx pkg` installs `wez.wezterm` by winget; remove the per-user copy by hand:
   `Remove-Item -Recurse "$env:LOCALAPPDATA\Programs\WezTerm"`, its Start menu link
   (`"$env:APPDATA\Microsoft\Windows\Start Menu\Programs\WezTerm.lnk"`), its folder from the user's PATH
   (System, Environment Variables), and the stamp `~\.local\share\wiscokit\pkg\wezterm`.

Check: `wezterm --version` says `20240203-110809-5046fc22`.
