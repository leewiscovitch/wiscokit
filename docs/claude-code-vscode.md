# Claude Code in VS Code

Claude Code two ways in one editor: the extension (a panel of its own) and the `claude` CLI in the integrated
terminal. This page says what each is, where it runs when the window is on another machine
([vscode-remote.md](vscode-remote.md)), and what the kit does about it (little: one extension in the list, one
key). Seen on 2026-12-27 with the extension 2.1.358, VS Code 1.151.1, Remote-SSH 0.128.0, a fresh Windows 11 as
the window and a fresh Ubuntu 26.04 as the host.

## The extension and the CLI

| | The extension (`anthropic.claude-code`) | The CLI (`claude`) in the integrated terminal |
|---|---|---|
| Installed by | the kit's list: `kitx pkg vscode` here, `remote.SSH.defaultExtensions` on a host | its own installer, on each machine where it is typed; not the kit's |
| The program | its own copy, inside the extension: `<extension>/resources/native-binary/claude` | the one on the PATH |
| Shows | a panel (the Claude icon in the activity bar, "Claude Code" in the status bar) | the terminal; `/ide` connects it to the open window (Claude Code's own help; not seen here) |
| New line in the prompt | the panel's own | Shift+Enter: the kit's key sends Esc+Enter in VS Code's terminal (`keys/vscode.json`, `vscode.terminal-new-line`) |

Seen on the host: the extension started its own copy
(`Spawning Claude ... /home/<you>/.vscode-server/extensions/anthropic.claude-code-2.1.358-linux-x64/resources`)
while `command -v claude` on that host found nothing. The extension needs no CLI; the CLI in the terminal needs
its own install.

## With Remote-SSH: on which machine it runs

The extension is a workspace extension (`where: workspace` in `packages/vscode-extensions.json`): with the window
connected to a host, **it runs on the host**, beside the files.

Seen, the window on Windows, connected to the Linux host:

- On the host, the extension's log `~/.vscode-server/data/logs/<time>/exthost*/Anthropic.claude-code/Claude
  VSCode.log`: "Claude code extension is now active", then the program started from the host's extension folder,
  `cwd: /home/<you>`.
- On Windows, no Claude process and no `~/.claude`, before and after.
- **The login is the host's.** The panel asked "How do you want to sign in?" (Claude.ai subscription, Anthropic
  Console, API key, Bedrock/Foundry/Vertex): the host had none. Opening the panel created `~/.claude/` and
  `~/.claude.json` **on the host**.
- **The settings are the host's.** The program's log names the files it looked for:
  `/etc/claude-code/managed-settings.json` (the machine's managed settings) and `/home/<you>/.claude/settings.json`
  (the user's), both on the host.
- **The IDE link is on the host:** `~/.claude/ide/<port>.lock` there, holding the window's folder
  (`"workspaceFolders":["/home/<you>"]`, `"ideName":"Visual Studio Code"`). The window's terminal runs on the
  host too (seen: a new terminal was the host's bash), so a `claude` typed there is on the same machine as that
  file (its `/ide`, not seen here).
- **Workspace trust** counts: in a folder not yet trusted the log said "Claude Code has no trust record for
  /home/<you>: background processes run without the folder's setting sources".

So a host used from VS Code needs Claude Code's login on the host, once (the panel's sign-in, or `claude` in its
terminal), and its instruction files (`~/.claude/CLAUDE.md`, the project's `CLAUDE.md` or `AGENTS.md`) are the
host's files. Nothing about Claude Code is carried from the window's machine.

## One writer per folder

The panel, a `claude` in the terminal and a session on another machine can all work in one clone at the same time,
and none of them knows what the others change. Keep one writer per working tree: a second session works in a
second clone or a `git worktree`, and commits are pulled between them. This is how a repository is shared between
people too; the panel is not special.

## Where Claude Code isn't installed

Nothing of the kit changes. The kit asks for no login, installs no `claude`, and checks none in `kitx doctor`; the
extension in the list is one line of `packages/vscode-extensions.json`, to be taken out there by a site that
doesn't want it. The kit's shells return at once when `CLAUDECODE` is set (a shell started by Claude Code), so a
session's commands see a plain shell ([shell.md](shell.md)).

## Not seen yet

These need a signed-in Claude Code, and a throwaway host gets no login: to be seen on a machine of one's own, then
written here.

- The shared history: a session started in the panel resumed with `claude --resume` in the terminal of the same
  host, and the other way.
- `/remote-control` and the setting "Enable Remote Control for all sessions"; whether a session goes offline when
  VS Code closes.
- The instruction files picked up in a session (`/memory` lists them).
