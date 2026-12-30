# kitx doctor: one row a thing the kit relies on (name, state ok/missing/off/stale/warn, detail). A warn row
# doesn't fail the exit code.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'Block.psm1')
Import-Module (Join-Path $PSScriptRoot 'Pkg.psm1')
Import-Module (Join-Path $PSScriptRoot 'Sign.psm1')
Import-Module (Join-Path $PSScriptRoot 'Machine.psm1')
Import-Module (Join-Path $PSScriptRoot 'Wt.psm1')
Import-Module (Join-Path $PSScriptRoot 'Console.psm1')

function ConvertTo-KitRow([string]$Name, [string]$State, [string]$Detail) {
    [pscustomobject]@{ Name = $Name; State = $State; Detail = $Detail }
}

function Get-KitEffectiveData {
    # The values in force (check-data's JSON) as a hashtable, or the error line when [data.kit] is wrong.
    $cz = Get-KitChezmoi
    $out = & $cz execute-template '{{ includeTemplate "check-data" . }}' 2>&1
    if ($LASTEXITCODE -ne 0) {
        $line = ($out | Select-Object -Last 1).ToString()
        $cause = if ($line -match 'error calling fail: (.*)$') { $Matches[1] } else { $line }
        return [pscustomobject]@{ Data = $null; Error = $cause }
    }
    [pscustomobject]@{ Data = (($out -join "`n") | ConvertFrom-Json -AsHashtable); Error = $null }
}

function Get-KitProfilePath([string]$Shell) {
    # The shell's own $PROFILE.CurrentUserAllHosts (its folder moves with Documents on Windows).
    $p = & $Shell -NoLogo -NoProfile -NonInteractive -Command '$PROFILE.CurrentUserAllHosts' 2>$null | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0 -or -not $p) { return $null }
    $p
}

function Measure-KitStart([string]$Exe, [string[]]$Arguments, [string[]]$OffArguments = $Arguments, [int]$Runs = 5) {
    # Milliseconds the kit adds to an interactive shell's start: the median with the kit, less the median with
    # KIT_OFF set (and $OffArguments: pwsh's baseline imports PSReadLine, which an interactive pwsh loads anyway
    # and the kit's block only loads first). CLAUDECODE and CI are taken away for the children (they turn the kit
    # off too). The child gets an empty stdin: over SSH it would wait on the session's.
    $saved = @{}
    foreach ($n in 'CLAUDECODE', 'CI', 'KIT_OFF') { $saved[$n] = [Environment]::GetEnvironmentVariable($n); [Environment]::SetEnvironmentVariable($n, $null) }
    try {
        $median = {
            param([string[]]$A)
            $t = foreach ($i in 1..$Runs) {
                $sw = [Diagnostics.Stopwatch]::StartNew(); $null | & $Exe @A *> $null; $sw.Stop(); $sw.Elapsed.TotalMilliseconds
            }
            ($t | Sort-Object)[[int][math]::Floor($Runs / 2)]
        }
        $on = & $median $Arguments
        [Environment]::SetEnvironmentVariable('KIT_OFF', '1')
        $off = & $median $OffArguments
        [int][math]::Max(0, [math]::Round($on - $off))
    } finally {
        foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    }
}

function Get-KitStartBudget([bool]$Windows = $IsWindows) {
    # Milliseconds the kit may add to a shell's start: 300, and 800 on Windows, where Starship's and zoxide's init
    # alone take 200 to 300 ms on the test machine and the owner chose to keep them (the plan, Task 4).
    if ($Windows) { 800 } else { 300 }
}

function Get-KitSecretsRow {
    # The secrets row: off, or bw's server and state from `bw status` (which reads no item). Locked is ok (an
    # apply needs `bw unlock` first); not logged in is missing.
    param([hashtable]$Data)
    if (-not ($Data.ContainsKey('secrets') -and $Data.secrets -eq 'bitwarden')) { return (ConvertTo-KitRow 'secrets' 'off' 'secrets is off') }
    $bw = Get-Command bw -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $bw) { return (ConvertTo-KitRow 'secrets' 'missing' 'bw is not on the PATH: kitx pkg') }
    $out = @(& $bw.Source status 2>$null | ForEach-Object { "$_" })
    $line = $out | Where-Object { $_.TrimStart().StartsWith('{') } | Select-Object -Last 1
    $j = $null
    if ($line) { try { $j = $line | ConvertFrom-Json } catch { $j = $null } }
    if (-not $j -or -not $j.PSObject.Properties['status']) { return (ConvertTo-KitRow 'secrets' 'stale' "bw status gave no answer ($($bw.Source))") }
    $server = if ($j.PSObject.Properties['serverUrl'] -and $j.serverUrl) { $j.serverUrl } else { 'bitwarden.com' }
    switch ($j.status) {
        'unlocked' { ConvertTo-KitRow 'secrets' 'ok' "bw: $server, unlocked" }
        'locked' { ConvertTo-KitRow 'secrets' 'ok' "bw: $server, locked (bw unlock before chezmoi apply)" }
        'unauthenticated' { ConvertTo-KitRow 'secrets' 'missing' "bw: $server, unauthenticated (bw login)" }
        default { ConvertTo-KitRow 'secrets' 'stale' "bw: $server, $($j.status)" }
    }
}

function Get-KitPolicyRow {
    # The execution policy per scope and the one in force (information: the kit doesn't set it). Off on Linux.
    if (-not $IsWindows) { return (ConvertTo-KitRow 'policy' 'off' "execution policies are Windows's") }
    $list = @(Get-ExecutionPolicy -List | Where-Object { $_.ExecutionPolicy.ToString() -ne 'Undefined' } | ForEach-Object { "$($_.Scope) $($_.ExecutionPolicy)" })
    $set = if ($list.Count) { $list -join ', ' } else { 'every scope Undefined' }
    ConvertTo-KitRow 'policy' 'ok' "$(Get-ExecutionPolicy) in force ($set)"
}

function Get-KitSignRow {
    # The policy row, then with sign on: the signed copies against their sources, and each profile's signature.
    param([hashtable]$Data)
    Get-KitPolicyRow
    if (-not ($Data.ContainsKey('sign') -and $Data.sign)) { return (ConvertTo-KitRow 'sign' 'off' 'sign is off') }
    if (-not $IsWindows) { return (ConvertTo-KitRow 'sign' 'off' "sign is on, but signatures are Windows's") }
    $dir = Get-KitSignDir
    try { $p = @(Test-KitSigned -Source $dir.Source -Dest $dir.Dest) } catch { return (ConvertTo-KitRow 'sign' 'stale' $_.Exception.Message) }
    $bad = @($p | Where-Object Kind -ne 'untrusted')
    if ($bad.Count) { ConvertTo-KitRow 'sign' 'stale' "$($bad.Count) copy problem(s), first: $($bad[0].Line)" }
    elseif ($p.Count) { ConvertTo-KitRow 'sign' 'stale' $p[0].Line }
    else { ConvertTo-KitRow 'sign' 'ok' "the signed copies in $($dir.Dest) are current" }
    foreach ($sh in 'pwsh', 'powershell.exe') {
        if (-not (Get-Command $sh -CommandType Application -ErrorAction SilentlyContinue)) { continue }
        $path = Get-KitProfilePath $sh
        if (-not $path -or -not (Test-Path -LiteralPath $path)) { continue }
        $q = Test-KitProfileSigned $path
        if (-not $q) { ConvertTo-KitRow "signed $sh profile" 'ok' $path }
        elseif ($q.Kind -eq 'unsigned') { ConvertTo-KitRow "signed $sh profile" 'missing' $q.Line }
        else { ConvertTo-KitRow "signed $sh profile" 'stale' $q.Line }
    }
}

function Get-KitMachineToolRow {
    # The machine-scope tools of packages/windows.json (Windows only): off by their key or desktop, else
    # Get-KitMachineRow's rows.
    param([hashtable]$Data, [string]$Path = (Join-Path (Get-KitRoot) 'packages/windows.json'), [hashtable]$Machine = @{})
    if (-not $IsWindows -and -not $Machine.Count) { return }
    foreach ($t in @((Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json).tools | Where-Object scope -EQ 'machine')) {
        $desktop = -not $Data.ContainsKey('desktop') -or [bool]$Data.desktop
        if ($t.desktop -and -not $desktop) { Get-KitMachineRow -Tool $t -Off -OffWhy 'desktop only' @Machine; continue }
        if ($t.key -and -not ($Data.ContainsKey($t.key) -and $Data[$t.key] -eq 'on')) { Get-KitMachineRow -Tool $t -Off -OffWhy "$($t.key) isn't on" @Machine; continue }
        Get-KitMachineRow -Tool $t @Machine
    }
}

function Get-KitDoctorRow {
    # Every row; callers print them and exit 1 when one is missing or stale.
    [CmdletBinding()]
    param([int]$BudgetMs = (Get-KitStartBudget))
    $root = Get-KitRoot
    $rows = [Collections.Generic.List[object]]::new()
    $cz = Get-KitChezmoi
    if (-not $cz) { $rows.Add((ConvertTo-KitRow 'chezmoi' 'missing' 'not on the PATH (and KIT_CHEZMOI not set)')); return $rows }
    $v = (& $cz --version 2>&1 | Select-Object -First 1) -replace '^chezmoi version (v\S+?),.*$', '$1'
    $rows.Add((ConvertTo-KitRow 'chezmoi' 'ok' $v))

    $eff = Get-KitEffectiveData
    if ($eff.Error -match 'check-data: no such file|cannot find the file') {
        $rows.Add((ConvertTo-KitRow 'data' 'missing' "chezmoi's source is not the kit: chezmoi init --source <the kit's clone>")); return $rows
    }
    if ($eff.Error -match 'profile is not set') { $rows.Add((ConvertTo-KitRow 'data' 'missing' 'no [data.kit]: chezmoi init')); return $rows }
    if ($eff.Error) { $rows.Add((ConvertTo-KitRow 'data' 'stale' $eff.Error)); return $rows }
    $d = $eff.Data
    $rows.Add((ConvertTo-KitRow 'data' 'ok' "profile $($d.profile)"))

    $blocks = (Get-Content -Raw (Join-Path $root 'home/.chezmoidata/blocks.json') | ConvertFrom-Json).kit_blocks
    $home_ = if ($IsWindows) { $env:USERPROFILE } else { $env:HOME }
    $want = @(
        @{ Name = 'block ~/.bashrc'; Skip = 'bash'; Lines = $blocks.bash; Path = (Join-Path $home_ '.bashrc'); Os = -not $IsWindows }
        @{ Name = 'block ~/.ssh/config'; Skip = 'ssh'; Lines = $blocks.ssh; Path = (Join-Path $home_ '.ssh/config'); Os = $true }
    )
    foreach ($w in $want) {
        if (-not $w.Os) { continue }
        if ($d.skip -contains $w.Skip) { $rows.Add((ConvertTo-KitRow $w.Name 'off' "skip has $($w.Skip): a site keeps it")); continue }
        $s = Test-KitBlock -Path $w.Path -Lines ([string[]]$w.Lines)
        $rows.Add((ConvertTo-KitRow $w.Name $s.State $s.Detail))
    }
    $shells = @(@{ Shell = 'pwsh'; Lines = (Get-KitPwshBlockLine -Blocks $blocks -Sign ([bool]$d.sign)) })
    if ($IsWindows) { $shells += @{ Shell = 'powershell.exe'; Lines = $blocks.powershell } }
    foreach ($sh in $shells) {
        $name = "block $($sh.Shell) profile"
        if ($d.skip -contains 'powershell') { $rows.Add((ConvertTo-KitRow $name 'off' 'skip has powershell: a site keeps it')); continue }
        if (-not (Get-Command $sh.Shell -ErrorAction SilentlyContinue)) { $rows.Add((ConvertTo-KitRow $name 'off' "$($sh.Shell) is not installed")); continue }
        $p = Get-KitProfilePath $sh.Shell
        if (-not $p) { $rows.Add((ConvertTo-KitRow $name 'stale' "$($sh.Shell) gave no profile path")); continue }
        $s = Test-KitBlock -Path $p -Lines ([string[]]$sh.Lines)
        $rows.Add((ConvertTo-KitRow $name $s.State $s.Detail))
    }

    if (Test-Path (Join-Path $root '.git')) {
        $hp = & git -C $root config --get core.hooksPath 2>$null
        if ($hp -eq '.githooks') { $rows.Add((ConvertTo-KitRow 'hook' 'ok' 'core.hooksPath is .githooks')) }
        else { $rows.Add((ConvertTo-KitRow 'hook' 'missing' "in $root run: git config core.hooksPath .githooks")) }
    } else { $rows.Add((ConvertTo-KitRow 'hook' 'off' "$root is no git clone")) }

    $pp = if ($env:KIT_PRIVATE_PATTERNS) { $env:KIT_PRIVATE_PATTERNS } else { Join-Path $home_ '.config/wiscokit/private-patterns' }
    if (Test-Path -LiteralPath $pp) {
        $n = @(Get-Content -LiteralPath $pp | Where-Object { $_ -and $_ -notmatch '^\s*#' }).Count
        $rows.Add((ConvertTo-KitRow 'patterns' 'ok' "$n pattern(s) in $pp"))
    } else { $rows.Add((ConvertTo-KitRow 'patterns' 'off' "none ($pp, optional)")) }

    foreach ($r in Get-KitToolRow -Data $d) { $rows.Add($r) }
    foreach ($r in Get-KitMachineToolRow -Data $d) { $rows.Add($r) }
    if ($IsWindows) { $rows.Add((Get-KitWtProfileRow -Data $d)); $rows.Add((Get-KitConsoleRow -Data $d)) }
    $rows.Add((Get-KitSecretsRow -Data $d))
    foreach ($r in Get-KitSignRow -Data $d) { $rows.Add($r) }

    $starts = @()
    if (-not $IsWindows -and ($d.skip -notcontains 'bash') -and (Get-Command bash -ErrorAction SilentlyContinue)) {
        $starts += @{ Name = 'start bash'; Exe = 'bash'; Args = @('-i', '-c', 'exit'); OffArgs = @('-i', '-c', 'exit') }
    }
    if (($d.skip -notcontains 'powershell') -and (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $starts += @{ Name = 'start pwsh'; Exe = 'pwsh'; Args = @('-NoLogo', '-NoExit', '-Command', 'exit')
            OffArgs = @('-NoLogo', '-NoExit', '-Command', 'Import-Module PSReadLine; exit') }
    }
    foreach ($s in $starts) {
        $ms = Measure-KitStart -Exe $s.Exe -Arguments $s.Args -OffArguments $s.OffArgs
        $state = if ($ms -le $BudgetMs) { 'ok' } else { 'stale' }
        $rows.Add((ConvertTo-KitRow $s.Name $state "$ms ms added by the kit (budget $BudgetMs ms)"))
    }
    $rows
}

Export-ModuleMember -Function Get-KitDoctorRow, Get-KitMachineToolRow, Get-KitSecretsRow, Get-KitSignRow, Get-KitPolicyRow, Get-KitEffectiveData, Get-KitProfilePath, Get-KitStartBudget, Measure-KitStart
