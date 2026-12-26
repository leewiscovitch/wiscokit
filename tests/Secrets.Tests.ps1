# Secrets (docs/secrets.md): the worked example ~/.config/wiscokit/example-token, read from Bitwarden by chezmoi's
# `bitwarden` function, against a stand-in `bw` on the PATH that records its calls. chezmoi's scripts are left out
# (`--exclude scripts`): they are proved in Apply.Tests.ps1, and the stand-in PATH would change what they find.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "secrets-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:value = 'kit-stub-value-7Q2x'
    $script:item = 'wiscokit-example'

    function script:StubBw([string]$State = 'unlocked') {
        # A folder holding a stand-in bw: `status` prints the state, `get item` the item when unlocked, else
        # "Vault is locked." and exit 1. Every call is a line in the folder's calls.log.
        $d = Join-Path $script:tmp "bw-$([guid]::NewGuid())"; New-Item -ItemType Directory $d | Out-Null
        $log = Join-Path $d 'calls.log'
        $status = "{`"serverUrl`":`"https://vault.example.test`",`"status`":`"$State`"}"
        $item = "{`"id`":`"1`",`"name`":`"$script:item`",`"login`":{`"username`":`"kit`",`"password`":`"$script:value`"},`"fields`":[]}"
        $get = if ($State -eq 'unlocked') { $item } else { $null }
        if ($IsWindows) {
            $lines = @('@echo off', "echo %*>>`"$log`"",
                'if "%1"=="status" (', "  echo $status", '  exit /b 0', ')')
            $lines += if ($get) { @('if "%1"=="get" (', "  echo $get", '  exit /b 0', ')') }
                      else { @('if "%1"=="get" (', '  echo Vault is locked.1>&2', '  exit /b 1', ')') }
            $lines += 'exit /b 2'
            Set-Content -LiteralPath (Join-Path $d 'bw.cmd') -Value $lines -Encoding ascii
        } else {
            $getLine = if ($get) { "  get) printf '%s\n' '$get' ;;" } else { "  get) echo 'Vault is locked.' >&2; exit 1 ;;" }
            $sh = @('#!/bin/sh', "echo `"`$*`" >> '$log'", 'case "$1" in', "  status) printf '%s\n' '$status' ;;", $getLine, '  *) exit 2 ;;', 'esac')
            Set-Content -LiteralPath (Join-Path $d 'bw') -Value $sh
            & chmod +x (Join-Path $d 'bw')
        }
        [pscustomobject]@{ Dir = $d; Log = $log }
    }
    function script:Calls($Stub) { if (Test-Path -LiteralPath $Stub.Log) { @(Get-Content -LiteralPath $Stub.Log) } else { @() } }
    function script:NewHome {
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString()); New-Item -ItemType Directory $h | Out-Null; $h
    }
    function script:Config([string]$Secrets) {
        $lines = Get-Content (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml')
        $lines = $lines -replace '^(\s*)secrets = .*$', "`$1secrets = `"$Secrets`""
        $f = Join-Path $script:tmp "$([guid]::NewGuid()).toml"; Set-Content -LiteralPath $f -Value $lines; $f
    }
    function script:WithEnv([hashtable]$Env, [scriptblock]$Do) {
        $saved = @{}
        foreach ($k in $Env.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $Env[$k]) }
        try { & $Do } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    }
    function script:Cz([string]$Home_, [string]$Cfg, [string[]]$A, [hashtable]$Env = @{}) {
        # chezmoi on a throwaway home with the stand-in's folder (or none) first on the PATH.
        $all = @('--source', $script:root, '--destination', $Home_, '--config', $Cfg,
            '--persistent-state', "$Home_.state", '--cache', "$Home_.cache", '--no-tty') + $A
        if ($A[0] -in 'apply', 'diff', 'status') { $all += @('--exclude', 'scripts') }
        $e = @{ HOME = $Home_; XDG_CONFIG_HOME = (Join-Path $Home_ '.config'); BW_SESSION = $null }
        foreach ($k in $Env.Keys) { $e[$k] = $Env[$k] }
        WithEnv $e {
            $out = & $script:cz @all 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
        }
    }
    function script:StubPath($Stub) { "$($Stub.Dir)$([IO.Path]::PathSeparator)$env:PATH" }
    function script:Token([string]$Home_) { Join-Path $Home_ '.config/wiscokit/example-token' }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the example secret' {
    It 'with secrets off: no file, and bw is never called' {
        $s = StubBw; $h = NewHome; $c = Config 'off'
        $r = Cz $h $c @('apply') @{ PATH = (StubPath $s); BW_SESSION = 'stub-session' }
        $r.Code | Should -Be 0 -Because $r.Out
        Test-Path -LiteralPath (Token $h) | Should -BeFalse
        Calls $s | Should -BeNullOrEmpty
        (Cz $h $c @('diff') @{ PATH = (StubPath $s); BW_SESSION = 'stub-session' }).Code | Should -Be 0
        Calls $s | Should -BeNullOrEmpty
    }
    It 'with bitwarden and bw unlocked: the file holds the item''s password, mode 0600' {
        $s = StubBw 'unlocked'; $h = NewHome; $c = Config 'bitwarden'
        $r = Cz $h $c @('apply') @{ PATH = (StubPath $s); BW_SESSION = 'stub-session' }
        $r.Code | Should -Be 0 -Because $r.Out
        (Get-Content -Raw -LiteralPath (Token $h)).TrimEnd("`r", "`n") | Should -BeExactly $script:value
        if (-not $IsWindows) { (& stat -c '%a' (Token $h)) | Should -Be '600' }
        Calls $s | Should -Contain "get item $script:item"
        (Cz $h $c @('status') @{ PATH = (StubPath $s); BW_SESSION = 'stub-session' }).Out | Should -BeNullOrEmpty
    }
    It 'with bitwarden and no BW_SESSION: the apply stops naming the item, and writes no file' {
        $s = StubBw 'locked'; $h = NewHome; $c = Config 'bitwarden'
        $r = Cz $h $c @('apply') @{ PATH = (StubPath $s) }
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "the item $script:item can't be read, bw is locked"
        Test-Path -LiteralPath (Token $h) | Should -BeFalse
        Calls $s | Should -Not -Contain "get item $script:item"
    }
    It 'with bitwarden and a session bw calls locked: the apply stops naming the item, and writes no file' {
        $s = StubBw 'locked'; $h = NewHome; $c = Config 'bitwarden'
        $r = Cz $h $c @('apply') @{ PATH = (StubPath $s); BW_SESSION = 'stale-session' }
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "get item $script:item"
        Test-Path -LiteralPath (Token $h) | Should -BeFalse
    }
    It 'with bitwarden and no bw: the apply stops naming the item, and writes no file' {
        $h = NewHome; $c = Config 'bitwarden'
        $empty = Join-Path $script:tmp "nobw-$([guid]::NewGuid())"; New-Item -ItemType Directory $empty | Out-Null
        $r = Cz $h $c @('apply', (Token $h)) @{ PATH = $empty; BW_SESSION = 'stub-session' }
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "the item $script:item can't be read, bw is not on the PATH"
        Test-Path -LiteralPath (Token $h) | Should -BeFalse
    }
    It 'chezmoi diff --skip-secrets shows no value and doesn''t ask bw for it' {
        $s = StubBw 'unlocked'; $h = NewHome; $c = Config 'bitwarden'
        $r = Cz $h $c @('diff', '--skip-secrets', '--no-pager') @{ PATH = (StubPath $s); BW_SESSION = 'stub-session' }
        $r.Code | Should -Be 0
        $r.Out | Should -Not -Match ([regex]::Escape($script:value))
        $r.Out | Should -Not -Match 'example-token'
        Calls $s | Should -Not -Contain "get item $script:item"
    }
}

Describe 'kitx with secrets on' {
    BeforeAll {
        $script:h2 = NewHome
        New-Item -ItemType Directory (Join-Path $script:h2 '.config/chezmoi') -Force | Out-Null
        $cfg = Get-Content (Config 'bitwarden')
        Set-Content (Join-Path $script:h2 '.config/chezmoi/chezmoi.toml') (@("sourceDir = `"$($script:root.Replace('\', '/'))`"") + $cfg)
        function script:Kitx($Stub, [string[]]$A, [hashtable]$Env = @{}) {
            $e = @{ HOME = $script:h2; XDG_CONFIG_HOME = (Join-Path $script:h2 '.config'); KIT_CHEZMOI = $script:cz; BW_SESSION = $null
                PATH = $(if ($Stub) { StubPath $Stub } else { $env:PATH }) }
            if ($IsWindows) { $e.USERPROFILE = $script:h2 }
            foreach ($k in $Env.Keys) { $e[$k] = $Env[$k] }
            WithEnv $e {
                $out = & pwsh -NoProfile -File $script:kitx @A 2>&1
                [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
            }
        }
    }
    It 'kitx status works with bw locked, never asks bw for the item, and says the secrets were not read' {
        $s = StubBw 'locked'
        $r = Kitx $s @('status')
        $r.Out | Should -Not -Match 'error calling'
        $r.Out | Should -Match 'secrets not read'
        Calls $s | Should -Not -Contain "get item $script:item"
    }
    It 'kitx doctor has a secrets row: the server and the state, never an item (<State>)' -ForEach @(
        @{ State = 'unlocked'; Want = 'ok' }, @{ State = 'locked'; Want = 'ok' }, @{ State = 'unauthenticated'; Want = 'missing' }) {
        $s = StubBw $State
        $rows = (Kitx $s @('doctor', '--json')).Out | ConvertFrom-Json
        $row = $rows | Where-Object Name -EQ 'secrets'
        $row.State | Should -Be $Want
        $row.Detail | Should -Match 'vault\.example\.test'
        $row.Detail | Should -Match $State
        ($rows | ConvertTo-Json -Depth 5) | Should -Not -Match ([regex]::Escape($script:value))
        Calls $s | Should -Not -Contain "get item $script:item"
    }
}
