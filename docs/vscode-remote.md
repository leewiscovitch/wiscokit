# VS Code on another machine (Remote-SSH)

One VS Code window, the files on another machine. The window (the UI) runs here; a small server runs there and does
the rest: the files, the terminal, the language servers, the extensions that need the files. Everything on this page
was seen on 2026-12-27: VS Code 1.151.1 and Remote-SSH 0.128.0 on a fresh Windows 11 (build 26300, the kit
applied), the host a fresh Ubuntu 26.04 cloud image with nothing of the kit on it.

## The hosts: `~/.ssh/config`, one list

Remote-SSH asks nobody for hosts: it reads `~/.ssh/config`, the same file `ssh` reads. The kit puts one block at
its top, `Include config.d/*.conf` ([install.md](install.md) "What the kit touches"), so a host is a file of its
own in `~/.ssh/config.d/`:

```text
# ~/.ssh/config.d/devbox.conf
Host devbox
    HostName devbox.example.org
    User me
```

- **Check:** `ssh devbox true` in a terminal works first. Remote-SSH runs that same `ssh` (on Windows, Windows'
  own `C:\Windows\System32\OpenSSH\ssh.exe`) with that same file; what fails there fails in VS Code.
- The host appears in "Remote-SSH: Connect to Host..." (or the `><` button at the bottom left, then "Connect to
  Host..."): a `Host` in a `config.d` file is listed like one in `~/.ssh/config` (seen).
- "Add New SSH Host..." in that list writes into `~/.ssh/config` itself, below the kit's block. Fine, or move the
  lines into a `config.d` file.

## The key and Windows' ssh-agent

A key with a passphrase is typed once per login when the agent holds it. On a new Windows the agent's service is
off: `Get-Service ssh-agent` said `Stopped`, start-up type `Disabled`.

**Run in PowerShell as administrator** (once per machine):

```powershell
Get-Service ssh-agent | Set-Service -StartupType Automatic
Start-Service ssh-agent
```

Then, in a normal prompt:

```powershell
ssh-keygen -t ed25519            # a passphrase: yes; the file: the default, ~\.ssh\id_ed25519
ssh-add                          # asks the passphrase once; the agent keeps the key across logins
ssh-add -l                       # check: the key's fingerprint
```

- Seen: after these, `ssh-add -l` printed the key, and Remote-SSH connected with no prompt.
- The public half, `~\.ssh\id_ed25519.pub`, goes into the host's `~/.ssh/authorized_keys` (one line).
- In PowerShell 7.3 and later an empty passphrase on the command line is `-N ''`. `-N '""'` sets the passphrase
  to two quote characters (seen: `ssh-add` then waited for it).

## The first connect

1. "Remote-SSH: Connect to Host...", the host. A new window opens.
2. **"Select the platform of the remote host"**: Linux (asked once per host; the answer is kept in the user
   settings as `"remote.SSH.remotePlatform": {"devbox": "linux"}`). A connect that fails before the end asks again.
3. **"Do you trust the authors of the files in this folder?"** when a folder is opened: VS Code's workspace trust,
   per folder. "Trust Folder & Continue" for your own files.
4. The kit's `remote.SSH.showLoginTerminal: true` shows the connect's log in a terminal panel ("install - Local"):
   where it stopped when it fails. It ends with `<id>: end`.
5. A new terminal (Ctrl+Shift+`) in the connected window is a shell on the host, the user's login shell (seen:
   `uname -sn` printed the host's name, `$SHELL` `/bin/bash`).

What it put on the host (listed after the first connect, a host with internet):

| Where on the host | What |
|---|---|
| `~/.vscode-server/cli/servers/Stable-<commit>/` | the server itself (node and VS Code's server code), one folder per VS Code version |
| `~/.vscode-server/code-<commit>` | the small CLI that starts it |
| `~/.vscode-server/extensions/` | the extensions that run on the host (below) |
| `~/.vscode-server/data/Machine/settings.json` | the host's settings (Remote Settings, below); created the first time it is opened |
| `~/.vscode-server/data/logs/<time>/` | the server's logs; `exthost*/<extension>/` one folder per extension |
| `~/.vscode-server/data/User/` | state: history, workspace storage |
| `~/.copilot/`, `~/.config/Code/agent-host/` | VS Code's own chat (Copilot) starts its runtime on the host, signed in or not |

- 563 MB after the first connect, before any extension; 1.5 GB with the kit's (Claude Code alone 342 MB, PowerShell 302 MB).
- One folder per VS Code version under `cli/servers`: an old one stays after an update.

## Which extensions run where

An extension runs either with the window (here) or with the files (on the host). The Extensions view says which:

- **"Local - Installed"** and **"SSH: devbox - Installed"**: two lists while connected.
- Right after the first connect the host's list was empty (0). The kit's workspace extensions (Claude Code,
  EditorConfig, PowerShell...) stood greyed in the local list, with a warning sign and a button
  **"Install in SSH: devbox"**: installed here, but they need the files, so they don't run here.
- Once on the host they show in its list with a small remote badge on their icon; the local copy stays, greyed,
  with an info sign.
- Remote-SSH itself (and its two helpers, Remote Explorer and "Remote - SSH: Editing Configuration Files") is only
  in the local list: it runs with the window.

The kit's list says which is which: `packages/vscode-extensions.json`, `where`: `ui` (here) or `workspace` (on the
host). `kitx pkg vscode` installs them all here.

### `remote.SSH.defaultExtensions`: the host's extensions

A list of extension ids in the user settings (here): installed on every host at each connect, when missing.
**The kit writes it:** the ids of `packages/vscode-extensions.json` whose `where` is `workspace`, merged into
`settings.json` like the kit's other settings ([install.md](install.md) "What the kit touches"). Seen: `chezmoi update` on the
Windows machine wrote the line with the five ids and kept a key an extension had added (`claudeCode.newLook`).

Seen: with the list set and the window reloaded ("Developer: Reload Window"), the host's
`~/.vscode-server/extensions/` filled in about two minutes: the five, plus what Python brings along (Pylance,
debugpy, Python Environments). A second reload showed "SSH: devbox - Installed" with 8.

### `remote.extensionKind`: moving one

A map in the user settings, extension id to `["ui"]` or `["workspace"]`: where it runs, against what the extension
itself asks for. Seen: `"remote.extensionKind": {"editorconfig.editorconfig": ["ui"]}`, the window reloaded:
EditorConfig moved to the top of "Local - Installed", no longer greyed, and ran here. Only for an extension that
works both ways; the kit sets none.

## The settings' layers

Each layer wins over the one above it:

| Layer | Where | Opened by |
|---|---|---|
| User | here: `%APPDATA%\Code\User\settings.json` (Windows), `~/.config/Code/User/settings.json` (Linux) | "Preferences: Open User Settings (JSON)" |
| Remote (the host) | on the host: `~/.vscode-server/data/Machine/settings.json` (seen: the editor's title showed that path, and the file appeared on the host with `{ }`) | "Preferences: Open Remote Settings (JSON) (SSH: devbox)" |
| Workspace | the folder's `.vscode/settings.json`, on the host with the files | "Preferences: Open Workspace Settings (JSON)" |

- The kit writes only the user layer, here. A host gets nothing of the kit's VS Code settings.
- Settings about the window itself (font, keys, `remote.SSH.*`, `remote.extensionKind`) are read here only.
  `keybindings.json` has no remote layer.
- **Profiles** sit on the user layer: the kit writes the default profile's `settings.json` and `keybindings.json`;
  a profile made from Default reads those same files ([keyboard-first.md](keyboard-first.md) "Profiles", seen there).
  Remote and workspace settings apply under any profile.

## A host with no internet

Seen with the host's outgoing ports 80 and 443 refused and `~/.vscode-server` deleted: the connect still worked,
in about 2 minutes. The log's `didLocalDownload==1`: VS Code downloaded the server on this machine and copied it
over SSH (Remote-SSH's `remote.SSH.localServerDownload`, `auto` by default, does this when the host can't fetch it).
The default extensions came the same way, through this machine (their folders on the host then lack the
`-linux-x64` part of the name; Claude Code's
`resources/native-binary/claude` was still the Linux one, checked with `file`).

## What goes wrong

| What you see | Why | What to do |
|---|---|---|
| "Could not establish connection to "devbox": Connecting with SSH timed out." | `ssh` couldn't reach the host (seen with the way to the host down) | `ssh devbox true` in a terminal; fix that first, then "Retry" |
| asked again for the platform | the first connect failed before its end | answer again; it is kept once a connect gets through |
| a terminal says "This shell is running on your local machine, NOT on the connected remote machine" | a terminal opened before the connect finished | close it; open a new one once the status bar says "SSH: devbox" |
| an extension greyed in the local list with "Install in SSH: devbox" | a workspace extension not yet on the host | the button, or `remote.SSH.defaultExtensions` (the kit's) and a reload |

## A stale server

A server left running from before (an older VS Code, a hung extension host): **"Remote-SSH: Kill VS Code Server
on Host..."**, then the host. Seen: the server's processes on the host stopped (8 down to 2: the SSH session's
own), `~/.vscode-server` stayed as it was, and the open window said "Reconnecting to SSH: devbox..." and started a
fresh one. Nothing is downloaded again. To start from nothing (the server and the host's extensions), close the
window, then on the host `rm -rf ~/.vscode-server`.

## Not seen yet

Written when seen, not before: a host whose login shell isn't bash, and an empty profile (not from Default) in a
remote window.
