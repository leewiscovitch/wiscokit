# kitx pkg: the kit's packages (docs/packages.md). Windows: `winget configure` with the kit's file, else
# `winget install` line by line where configure is switched off; Linux: tools/pkg-linux.sh with the list made from
# packages/linux.json; `vscode`: the extensions. A line a package: ok, installed, couldn't: <cause>.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')

function Get-KitPkgPath([string]$Name) { Join-Path (Get-KitRoot) 'packages' $Name }

function Read-KitJson([string]$Path) {
    # A data file as an object; a missing or bad file stops with a line naming it.
    if (-not (Test-Path -LiteralPath $Path)) { Stop-Kit 'read the packages' "no file $Path" }
    try { Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -Depth 10 }
    catch { Stop-Kit 'read the packages' "$Path is no JSON: $($_.Exception.Message)" }
}

function Get-KitWingetId {
    # The winget ids of a DSC v3 file of the kit's, in file order (each resource's `id:` under `properties:`).
    param([Parameter(Mandatory)][string]$Path)
    $ids = foreach ($l in Get-Content -LiteralPath $Path) { if ($l -match '^\s+id:\s*(\S+)\s*$') { $Matches[1] } }
    @($ids)
}

function Test-KitSecretsTool($Tool) {
    # A tool of linux.json that is there only with [data.kit] secrets = "bitwarden" (its optional `secrets`).
    [bool]($Tool.PSObject.Properties['secrets'] -and $Tool.secrets)
}

function Get-KitLinuxList {
    # The lines tools/pkg-linux.sh reads, from linux.json: the same text the chezmoi script renders.
    param([string]$Path = (Get-KitPkgPath 'linux.json'), [bool]$Desktop = $false, [bool]$Secrets = $false)
    $j = Read-KitJson $Path
    foreach ($t in $j.tools) {
        $cmds = if (@($t.cmd).Count -gt 0) { @($t.cmd) -join ',' } else { '-' }
        if ($t.desktop -and -not $Desktop) { "off $($t.name) desktop only" }
        elseif ((Test-KitSecretsTool $t) -and -not $Secrets) { "off $($t.name) secrets is off" }
        elseif ($t.apt) { "apt $($t.name) $($t.apt) $cmds" }
        else { $r = $t.release; "rel $($t.name) $($r.into) $($r.url) $($r.sha256) $($r.version) $($r.bin) $cmds" }
    }
}

function Get-KitWinget {
    # winget's path: KIT_WINGET (tests: a script standing in for it), else the PATH's; $null when neither.
    if ($env:KIT_WINGET) { return $env:KIT_WINGET }
    $c = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $c.Source } else { $null }
}

function Get-KitWingetInstalled([string]$Winget) {
    # The ids winget sees installed (from the winget source), by `winget export`; $null when export fails.
    $f = Join-Path ([IO.Path]::GetTempPath()) "kitx-export-$([guid]::NewGuid()).json"
    try {
        & $Winget export -o $f --source winget --accept-source-agreements --disable-interactivity *> $null
        if (-not (Test-Path -LiteralPath $f)) { return $null }
        $j = Get-Content -Raw -LiteralPath $f | ConvertFrom-Json
        # the comma keeps an empty list (nothing installed yet) a list: $null means export failed
        return , @($j.Sources | ForEach-Object { $_.Packages } | ForEach-Object { $_.PackageIdentifier })
    } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

function Invoke-KitPkgWindows {
    # Returns the exit code (0 all there, 1 any couldn't). Prints a line a package.
    param([switch]$Dry, [string[]]$Files = @((Get-KitPkgPath 'windows.dsc.yaml')))
    $w = Get-KitWinget
    if (-not $w) { Stop-Kit 'install the packages' "winget isn't installed (App Installer, from the Store)" }
    $ids = @($Files | ForEach-Object { Get-KitWingetId $_ })
    $before = Get-KitWingetInstalled $w
    if ($null -eq $before) { Stop-Kit 'install the packages' "winget couldn't list what is installed (winget export)" }
    $missing = @($ids | Where-Object { $_ -notin $before })
    if ($Dry) {
        foreach ($i in $ids) { if ($i -in $missing) { "${i}: would install" } else { "${i}: ok" } }
        return 0
    }
    if ($missing.Count -eq 0) { foreach ($i in $ids) { "${i}: ok" }; return 0 }

    $causes = @{}
    $configured = $true
    foreach ($f in $Files) {
        $out = @(& $w configure -f $f --accept-configuration-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
        $text = $out -join "`n"
        if ($code -ne 0 -and $text -match 'not enabled|disabled by (group )?policy|blocked by policy|Group Policy') {
            $why = ($out | Where-Object { $_ -match 'not enabled|policy' } | Select-Object -First 1).Trim()
            "kitx: pkg: winget configure is off ($why): installing one package at a time"
            $configured = $false; break
        }
        if ($code -ne 0) { $causes['*'] = "winget configure exited $code" }
    }
    if (-not $configured) {
        foreach ($i in $missing) {
            $out = @(& $w install --id $i -e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
            if ($LASTEXITCODE -ne 0) {
                $last = ($out | Where-Object { $_.Trim() } | Select-Object -Last 1)
                $causes[$i] = "winget install exited $LASTEXITCODE$(if ($last) { ": $($last.Trim())" })"
            }
        }
    }
    $after = Get-KitWingetInstalled $w
    if ($null -eq $after) { $after = @() }
    $rc = 0
    foreach ($i in $ids) {
        if ($i -notin $missing) { "${i}: ok" }
        elseif ($i -in $after) { "${i}: installed" }
        else {
            $c = if ($causes.ContainsKey($i)) { $causes[$i] } elseif ($causes.ContainsKey('*')) { $causes['*'] } else { 'not installed after the run' }
            "${i}: couldn't: $c"; $rc = 1
        }
    }
    $rc
}

function Invoke-KitPkgLinux {
    # Feeds the list to tools/pkg-linux.sh; its lines are printed as they come. Returns its exit code.
    param([switch]$Dry, [bool]$Desktop = $false, [bool]$Secrets = $false, [string[]]$List)
    if (-not $PSBoundParameters.ContainsKey('List')) { $List = @(Get-KitLinuxList -Desktop $Desktop -Secrets $Secrets) }
    $sh = Join-Path (Get-KitRoot) 'tools' 'pkg-linux.sh'
    $saved = $env:KIT_PKG_DRY
    try {
        $env:KIT_PKG_DRY = if ($Dry) { '1' } else { $null }
        $List | & sh $sh | ForEach-Object { $_ }
        $LASTEXITCODE
    } finally { $env:KIT_PKG_DRY = $saved }
}

function Get-KitCode {
    if ($env:KIT_CODE) { return $env:KIT_CODE }
    $c = Get-Command code -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $c.Source } else { $null }
}

function Invoke-KitPkgVscode {
    # VS Code's extensions from packages/vscode-extensions.json, each id not yet there. Returns the exit code.
    param([switch]$Dry, [string]$Path = (Get-KitPkgPath 'vscode-extensions.json'))
    $code = Get-KitCode
    if (-not $code) { Stop-Kit 'install the extensions' "VS Code's code command isn't on the PATH" }
    $want = @((Read-KitJson $Path).extensions | ForEach-Object { $_.id })
    $have = @(& $code --list-extensions 2>$null | ForEach-Object { "$_".Trim().ToLowerInvariant() })
    $rc = 0
    foreach ($id in $want) {
        if ($id.ToLowerInvariant() -in $have) { "${id}: ok"; continue }
        if ($Dry) { "${id}: would install"; continue }
        $out = @(& $code --install-extension $id 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -eq 0) { "${id}: installed" }
        else { "${id}: couldn't: $((($out | Where-Object { $_.Trim() } | Select-Object -Last 1) ?? "code exited $LASTEXITCODE").Trim())"; $rc = 1 }
    }
    $rc
}

function Get-KitToolRow {
    # kitx doctor's rows for the tools: the command's first line of --version, or missing / off.
    param([hashtable]$Data, [string]$Path = (Get-KitPkgPath 'linux.json'))
    $j = Read-KitJson $Path
    foreach ($t in $j.tools) {
        $name = "tool $($t.name)"
        $desktop = if ($Data.ContainsKey('desktop')) { [bool]$Data.desktop } else { $false }
        if ($t.desktop -and -not $desktop) { [pscustomobject]@{ Name = $name; State = 'off'; Detail = 'desktop only' }; continue }
        $secrets = $Data.ContainsKey('secrets') -and $Data.secrets -eq 'bitwarden'
        if ((Test-KitSecretsTool $t) -and -not $secrets) { [pscustomobject]@{ Name = $name; State = 'off'; Detail = 'secrets is off' }; continue }
        if (@($t.cmd).Count -eq 0) {
            $found = Test-KitFont 'JetBrainsMono'
            $s = if ($found) { 'ok' } else { 'missing' }
            [pscustomobject]@{ Name = $name; State = $s; Detail = $(if ($found) { $found } else { 'no JetBrainsMono Nerd Font files: kitx pkg' }) }
            continue
        }
        $c = $null
        foreach ($n in @($t.cmd)) { $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c) { break } }
        if (-not $c) {
            $hint = if ($Data.ContainsKey('skip') -and @($Data.skip) -contains 'packages') { "not on the PATH (skip has packages: a site's to install)" } else { 'not on the PATH: kitx pkg' }
            [pscustomobject]@{ Name = $name; State = 'missing'; Detail = $hint }; continue
        }
        # the first line with a digit (eza prints its description first), cut to 60 characters
        $v = "$(& $c.Source --version 2>$null | Where-Object { "$_" -match '\d' } | Select-Object -First 1)".Trim()
        if ($v.Length -gt 60) { $v = $v.Substring(0, 60) }
        # a tool the kit holds to its pin: another build is a warning (kitx pkg moves it to the pin)
        if ($t.PSObject.Properties['pin'] -and $t.pin -and $t.release -and $v -notmatch [regex]::Escape($t.release.version)) {
            [pscustomobject]@{ Name = $name; State = 'warn'; Detail = "$v, the kit's pin is $($t.release.version): kitx pkg ($($c.Source))" }
            continue
        }
        [pscustomobject]@{ Name = $name; State = 'ok'; Detail = "$v ($($c.Source))" }
    }
}

function Test-KitFont([string]$Prefix) {
    # A font file of the kit's Nerd Font: the folder it lands in, or $null.
    $dirs = if ($IsWindows) { @((Join-Path $env:WINDIR 'Fonts'), (Join-Path $env:LOCALAPPDATA 'Microsoft/Windows/Fonts')) }
            else { @((Join-Path $HOME '.local/share/fonts'), '/usr/share/fonts', '/usr/local/share/fonts') }
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $f = Get-ChildItem -LiteralPath $d -Recurse -File -Filter "${Prefix}NerdFont*" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { return $f.DirectoryName }
    }
    $null
}

Export-ModuleMember -Function Get-KitWingetId, Get-KitWinget, Get-KitLinuxList, Invoke-KitPkgWindows, Invoke-KitPkgLinux, Invoke-KitPkgVscode, Get-KitToolRow, Test-KitFont, Read-KitJson
