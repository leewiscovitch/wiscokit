# wiscokit's part of an interactive pwsh, loaded by the kit's block in the profile (from home/dot_local/share/wiscokit/ps/kit.ps1).
if ($env:CLAUDECODE -or $env:CI -or $env:KIT_OFF) { return }
# pwsh reads the profile also for -Command, -File and -EncodedCommand: those shells are not interactive unless -NoExit
$kitNonInteractive = $false; $kitNoExit = $false
foreach ($kitArg in [Environment]::GetCommandLineArgs() | Select-Object -Skip 1) {
    if ($kitArg -notmatch '^(-|--|/)([A-Za-z]+)$') { continue }
    $kitName = $Matches[2].ToLower()
    if ($kitName.Length -ge 3 -and 'noexit'.StartsWith($kitName)) { $kitNoExit = $true }
    elseif ('command'.StartsWith($kitName) -or 'file'.StartsWith($kitName) -or $kitName -in 'e', 'ec', 'cwa', 'commandwithargs' -or
        ($kitName.Length -ge 2 -and 'encodedcommand'.StartsWith($kitName)) -or ($kitName.Length -ge 4 -and 'noninteractive'.StartsWith($kitName))) {
        $kitNonInteractive = $true
    }
}
# (not [Environment]::UserInteractive: it is false in an SSH session on Windows, which is interactive all the same)
if ($kitNonInteractive -and -not $kitNoExit) {
    Remove-Variable kitNonInteractive, kitNoExit, kitArg, kitName -ErrorAction SilentlyContinue; return
}
Remove-Variable kitNonInteractive, kitNoExit, kitArg, kitName -ErrorAction SilentlyContinue
