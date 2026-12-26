# wiscokit: instructions for agents and people

This repository is public. `CLAUDE.md` imports this file.

## Rules

- **No site value, anywhere:** no host name, address, account, domain or employer in a file, a commit message,
  a fixture or a CI log. Exceptions: the owner's GitHub account name and his public commit identity.
  `kitx scan` passes before every commit (the hook: `git config core.hooksPath .githooks`), with the machine's
  `private-patterns` when it has one.
- A line holding `kit-scan:ok` is skipped by the scan: only for the scan's own fixtures, never for a real value.
- **Non-interactive shells are untouched.** What the kit adds to a shell runs only when it is interactive and
  returns at once when `CLAUDECODE`, `CI` or `KIT_OFF` is set. At most 300 ms added to shell start (800 ms on Windows).
- **Whole files or marked blocks, nothing else.** The marks are exactly `# BEGIN wiscokit` and `# END wiscokit`.
  Damaged marks stop the apply with a line; a file's encoding and line ends are kept.
- **No silent fix-ups:** an unknown key or value, a missing item or a bad JSON file stops with one line.
- **Error lines:** `kitx: <the operation, lowercase>: <the cause>`; `couldn't`, `can't`; no period at the end.
  Exit codes: 0 done, 1 a check failed, 2 wrong use.
- **Data files are JSON;** generated files carry a first line saying they are generated and from what.
- Every Linux tool not from apt has a version and a SHA-256 in `packages/linux.json`.
- Every step a person can do by hand is on a page with its command, why, and what to check; a command that needs
  an elevated prompt is marked and kept apart.

## Layout

```
README.md  AGENTS.md  CLAUDE.md   .chezmoiroot -> home
home/        chezmoi's source: only what lands in a home directory
packages/    windows.dsc.yaml, linux.json, vscode-extensions.json
keys/        the cheat sheet as data, one JSON file per app, schema.json
tools/       kitx.ps1 and kitx/*.psm1
docs/        pages, the log (docs/log/, one file per entry), superpowers/ (design, plans)
tests/       Pester tests; run all: pwsh tests/run.ps1
.github/workflows/check.yml   Windows and Ubuntu runners
.githooks/pre-commit          the values scan
```

## The log

One file per entry in `docs/log/`, named `<UTC date>-<HHMM>-<slug>.md`: done, checked, not run, next. The newest
three are read first in a new session. Never rewrite an entry.

## Never

- A site's value; a key or certificate; a signed file.
- Force-push or rewrite history.
