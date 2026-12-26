# Secrets

How a file the kit writes can hold a secret from Bitwarden or a self-hosted Vaultwarden, and the rules around it.
The kit needs no secret itself: this is the mechanism, with one worked example, for a site or a person who wants a
token in a file without keeping it in a repository.

## The rule

- **Off unless asked.** Only with `secrets = "bitwarden"` in `[data.kit]` ([install.md](install.md)). With it off,
  every file that would hold a secret is left out (`home/.chezmoiignore`), so `bw` is never called, and its
  template renders nothing even if reached.
- **Read only at apply.** chezmoi's `bitwarden` function runs `bw get item <name>` when it renders the file:
  at `chezmoi apply`, never when a shell starts. The value lands in a file of mode 0600 (`private_`) and nowhere
  else.
- **Never an empty value.** `bw` missing, or locked (no `BW_SESSION`), stops the apply with one line naming the
  item, before `bw` is asked; nothing is written. A session `bw` refuses stops it the same way, with `bw`'s line.
- **Never in a log.** `chezmoi diff` and `chezmoi status` render every template, so **a plain `chezmoi diff` prints
  the secret** (seen: the new file's text, the value in it). Anything whose output is kept or shown (a CI log, a
  shared terminal, a pasted diff) uses `--skip-secrets`: chezmoi then leaves out each file whose template calls
  `bitwarden`, and `bw` isn't asked. `kitx status` always does, and says so in its last line: `secrets not read`.
  The tests prove `chezmoi diff --skip-secrets` shows neither the value nor the file.
- **What a workplace may forbid.** A password manager's CLI on a work machine, or a personal vault holding a work
  secret: the `work` profile asks `secrets` with a line saying so, and the answer is the workplace's rules, not the
  kit's.

## Setting it up by hand

On the machine, once (`bw` comes with the kit's packages when `secrets = "bitwarden"`: `kitx pkg`):

```sh
bw config server https://<your server>     # a self-hosted Vaultwarden or Bitwarden; skip for bitwarden.com
bw login <your account's mail>             # asks the master password (and a second factor if the account has one)
```

Before each apply that should read a secret:

```sh
export BW_NOINTERACTION=true                # bw never asks on its own in the middle of an apply
export BW_SESSION="$(bw unlock --raw)"     # asks the master password; prints the session key
chezmoi apply
bw lock                                     # when done; the session key is no longer good
```

PowerShell: `$env:BW_NOINTERACTION = 'true'; $env:BW_SESSION = bw unlock --raw`, then `chezmoi apply`, then `bw lock`.

What to check: `kitx doctor`'s row `secrets` says the server and `unlocked` (`locked` is fine between applies;
`unauthenticated` means `bw login` first). It runs `bw status`, which reads no item.

What goes wrong:

- `the item <name> can't be read, bw is locked (no BW_SESSION ...)`: `BW_SESSION` isn't set in this shell; unlock
  as above.
- `error calling bitwarden: ... bw get item <name>: exit status 1`, with `bw`'s own line above it: the session key is
  stale (`Vault is locked.`), or the item doesn't exist (`Not found.`), or two items share the name (`More than one
  result was found.`). Unlock again, or name the item exactly.
- `the item <name> can't be read, bw is not on the PATH`: `kitx pkg`, or `secrets` is on where it shouldn't be.

## The worked example

`home/dot_config/wiscokit/private_example-token.tmpl` writes `~/.config/wiscokit/example-token` (mode 0600)
holding the password of the login item named `wiscokit-example`. To try it: make a login item of that name in
your vault, set `secrets = "bitwarden"`, unlock, `chezmoi apply`, and read the file. Delete the item and the file
afterwards if you don't want them.

## Adding one

1. A template named `private_<file>.tmpl` in the right folder of `home/` (`private_` makes it 0600).
2. Copy the example's head: the `check-data` line, the `secrets` test, the two checks (`lookPath "bw"`,
   `env "BW_SESSION"`) skipped under `--skip-secrets`, then the value:
   `(bitwarden "item" "<name>").login.password`, or a custom field:
   `(bitwardenFields "item" "<name>").<field>.value`.
3. A line in `home/.chezmoiignore` that leaves the file out when `secrets` isn't `bitwarden`, as the example's.
4. A test in `tests/Secrets.Tests.ps1` with the stand-in `bw`.

## Proved

- The tests (`tests/Secrets.Tests.ps1`, a stand-in `bw` on the PATH that records its calls): secrets off writes no
  file and never calls `bw`; on and unlocked writes the stand-in's value, mode 0600, and a second apply has nothing
  to do; no `BW_SESSION`, no `bw`, or a session `bw` refuses each stop the apply naming the item, with no file;
  `chezmoi diff --skip-secrets` shows no value; `kitx status` works with `bw` locked; `kitx doctor`'s row shows the
  server and the state, never a value.
- **For real** (2026-12-26, a Linux machine, a throwaway home, chezmoi 2.75.0): the server a **self-hosted
  Vaultwarden** (1.37; its `/api/config` answers version 2026.6.0), a throwaway account with one login item
  `wiscokit-example`, deleted afterwards. `bw` the kit's own pin, put in the throwaway home by `tools/pkg-linux.sh`
  (`bw: installed 2026.11.2`; with another `bw` already on the PATH it says `ok: not the kit's` and leaves it). As
  run:
  - `bw config server https://<the server>`, `bw login <mail> --passwordenv BW_PASSWORD --raw` (the session key):
    `bw config server` is all Vaultwarden needs; Bitwarden's page is right for it.
  - `chezmoi diff --skip-secrets`: the value not in it. `chezmoi apply`: exit 0 in 1.8 s; the file mode 600, 25
    bytes, the item's value (compared, not shown); `chezmoi status` empty after.
  - No `BW_SESSION`: `error calling fail: wiscokit: the item wiscokit-example can't be read, bw is locked (no
    BW_SESSION, see docs/secrets.md)`, no file.
  - `bw lock`, the old key still set: `Vault is locked.` and `error calling bitwarden: .../bw get item
    wiscokit-example: exit status 1`, no file. With `BW_NOINTERACTION=true` set (not
    tried without it, where `bw` on a terminal may ask for the master password instead).
  - `kitx doctor`'s row: `secrets ok bw: https://<the server>, locked (bw unlock before chezmoi apply)`.
