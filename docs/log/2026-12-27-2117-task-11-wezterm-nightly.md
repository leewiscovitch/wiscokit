# 2026-12-27 21:17 UTC · Task 11: WezTerm from a dated nightly

## Done

- **`kitx wezterm take <yyyy-mm-dd> [--dir <folder>]`** (`tools/kitx/WezTerm.psm1`): upstream's `nightly`
  release read, the day's `.deb` and zip downloaded and checked against upstream's `.sha256` files, the version
  from the zip's folder; it prints the pins and the `gh release create` line, and never uploads.
- **The pin:** `20261223-231546-5bd1a6af` (upstream's `main` at `5bd1a6af`, built 2026-12-27), uploaded as release
  `wezterm-20261223-231546-5bd1a6af` of this repository with both files and their `.sha256`.
- **Linux:** `packages/linux.json`'s `wezterm` points at that release's 22.04 `.deb` (`pin: true`). The two
  packages conflict, so apt removes the other one; `pkg-linux.sh` says `removed <pkgs> (the new package conflicts
  with it)`.
- **Windows:** `packages/windows.json` (and its schema) replaces winget's `wez.wezterm`. The zip is unpacked per
  user into `%LOCALAPPDATA%\Programs\WezTerm`, the folder goes on the user's PATH, and a Start menu link is made.
  The steps run in this order:
  1. the Visual C++ runtime is installed first (`needs`);
  2. winget's stable is removed;
  3. the SHA-256 is checked before anything is unpacked.

  It runs from the apply (`run_onchange_after_releases.ps1.tmpl`) and from `kitx pkg`. The DSC file no longer
  holds WezTerm (13 ids).
- **Doctor:** `warn` (exit code untouched) for a WezTerm that isn't the pin's, with the command to move.
- **CI** reads both pins from the JSON files.
- **Keys:** the nightly prints `ScrollByPage(-1.0)`, copy mode's `y` as a `Multiple`, and the leader as
  `CTRL Char('a')`. The defaults are updated and the tests take both leader forms.
- **`pkg-linux.sh`:**
  - each tool downloads into its own folder, cleared before the next;
  - a font archive extracts only its glob;
  - an unpack failure says tar's or unzip's cause.
- **`docs/wezterm-nightly.md`:** why, what is installed, the unsigned Windows files, what changed against
  stable, a newer nightly by hand, the way back to stable.
- **Tests:** the shell comparison test reads stdout and stderr apart. It had failed once on the Ubuntu runner
  only because of the order of the two streams.
- **Commits:** `75ca1c4`, `cd64520`, `efcba8b`, `a8e9f73`, `7460a75`, `33af5d6`, and this entry's.

## Found

- **Upstream's Windows files carry no Authenticode signature** (`osslsigncode verify`: "No signature found"). The
  zip ships `mesa/opengl32.dll`.
- **The zip's exes import `VCRUNTIME140.dll`, and the zip doesn't carry it.** The stable's installer had it in its
  own folder, so it left with the uninstall. On a fresh Windows 11, `wezterm-gui.exe` stopped with "VCRUNTIME140.dll
  was not found". The fix is `needs`: `Microsoft.VCRedist.2015+.x64` by winget, seen by
  `System32\vcruntime140.dll`. It asks for consent once.
- **Ubuntu 26.04's cloud image mounts `/tmp` as a tmpfs with a per-user quota.** The font's archive failed with
  "Disk quota exceeded" behind a misleading line, which led to the per-tool folder and the glob.
- The kit's config under the nightly with `WEZTERM_LOG=warn` (`ls-fonts`, `show-keys --lua`) prints no
  deprecation line.

## Checked

- **Linux:** the whole suite, 254 passed, 0 failed, 14 skipped; the analyzer clean; `kitx scan` clean.
- **CI:** green on `7460a75` and `33af5d6`, on both runners.
- **A fresh Ubuntu 26.04 guest**, first run from the README: exit 0 in 338 s, every tool installed (wezterm at
  the pin, the font 3.5.1). Doctor: `tool wezterm ok`; `show-keys` gives `Leader: CTRL Char('a') 1.5s` and 27
  LEADER lines.
- **The way back walked on that guest:** stable installed, the nightly removed, then the nightly again.
- **A fresh Windows 11 test machine:**
  - `chezmoi init --apply` removed winget's stable, installed the nightly and said so;
  - `chezmoi update` with the fix installed the runtime;
  - WezTerm started from the Start menu;
  - `Leader |`, `Leader -` and `Leader z` worked (seen on screen);
  - `wezterm --version` gave `20261223-231546-5bd1a6af`;
  - `kitx doctor` gave `tool wezterm ok wezterm 20261223-231546-5bd1a6af` from the per-user folder.

## Not run

- **The README's whole first winget configure on Windows** (13 tools, about an hour on a small VM). The test
  machine got PowerShell 7, chezmoi, Git and the stable WezTerm by winget. So WezTerm's window said the Nerd Font
  is missing: that font comes from that configure, and the message was expected.
- **Doctor's other rows on that machine**, for the same reason.

## Next

Task L6 in the lab's plan (the close).
