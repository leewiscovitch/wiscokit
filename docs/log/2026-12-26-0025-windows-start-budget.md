# 2026-12-26 00:25 UTC · the start budget on Windows

## Done

- The owner's choice on Task 4's open point (2026-12-26: "Raise the budget"; "I'll want to revisit it later, but for
  now just raise limit"): the kit may add 800 ms to a shell's start on Windows, 300 ms elsewhere; Starship and
  zoxide stay. `kitx doctor` takes its budget from `Get-KitStartBudget`, with a test. The rule in `AGENTS.md`, the
  plan's Global Constraints and Task 4's status note, `docs/shell.md` and `docs/install.md` say so; the plan keeps
  it as an open item for the owner to revisit.
- Task 4's status note: the Linux numbers corrected to the measured range with atuin on (bash 45 to 75 ms, pwsh 207
  to 348 ms).

## Checked

`pwsh tests/run.ps1` (below), `kitx scan`.

## Not run

The start measure again on the Windows test machine (the code measured is unchanged; only the budget it is held
against).

## Next

Task 5 (the terminals, and the look), model opus, when the owner gives the word.
