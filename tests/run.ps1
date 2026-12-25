#!/usr/bin/env pwsh
# Pester over tests/*.Tests.ps1 and PSScriptAnalyzer over tools/; exit 1 on any failure.
$root = Split-Path $PSScriptRoot -Parent
$fail = 0
Import-Module Pester -MinimumVersion 5.0
$cfg = New-PesterConfiguration
$cfg.Run.Path = Join-Path $root 'tests'
$cfg.Run.PassThru = $true
$cfg.Output.Verbosity = 'Normal'
$res = Invoke-Pester -Configuration $cfg
if ($res.FailedCount -gt 0 -or $res.Result -ne 'Passed') { $fail = 1 }
Import-Module PSScriptAnalyzer
$issues = @(Invoke-ScriptAnalyzer -Path (Join-Path $root 'tools') -Recurse -Severity Warning, Error -ExcludeRule PSAvoidUsingWriteHost)
$issues | Format-Table RuleName, Severity, ScriptName, Line, Message -AutoSize | Out-String | Write-Host
if ($issues.Count -gt 0) { $fail = 1 }
exit $fail
