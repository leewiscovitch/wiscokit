# WezTerm from a dated nightly, kept as the kit's own release asset (docs/wezterm-nightly.md), and the kit's own
# Windows releases (packages/windows.json) that `kitx pkg` and the apply install per user.
#   Invoke-KitWezTermTake    the day's nightly files from upstream, each checked against upstream's .sha256; it
#                            prints the pins and the `gh release create` line, and never uploads
#   Invoke-KitPkgWinRelease  a line a release: ok, would install, installed, couldn't: <cause>; the exit code last
# The functions throw with the cause; kitx.ps1 turns that into `kitx: <operation>: <cause>`.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')    # Copy-KitUrl
Import-Module (Join-Path $PSScriptRoot 'Machine.psm1')   # a machine-scope tool's state

# The files the kit keeps of each nightly: one .deb for every Ubuntu and Debian the kit supports (22.04's needs the
# oldest libc), and the Windows zip.
$script:KitWezAssets = @('wezterm-nightly.Ubuntu22.04.deb', 'WezTerm-windows-nightly.zip')
$script:KitWezApi = 'https://api.github.com/repos/wezterm/wezterm/releases/tags/nightly'

function Get-KitWezAssetName { $script:KitWezAssets }

function Get-KitSha256([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant() }

function Get-KitZipTop {
    # The zip's one top folder, or $null when it has none or more than one.
    param([Parameter(Mandatory)][string]$Path)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($Path)
    try { $tops = @($z.Entries | ForEach-Object { ($_.FullName -split '[/\\]')[0] } | Sort-Object -Unique) }
    finally { $z.Dispose() }
    if ($tops.Count -eq 1) { $tops[0] } else { $null }
}

function Invoke-KitWezTermTake {
    # Downloads the nightly's files of the given build day (UTC, yyyy-mm-dd) into $Out, each checked against
    # upstream's .sha256. Returns Version, Tag, Files and the Lines to print (the pins, the release line).
    param([Parameter(Mandatory)][string]$Date, [string]$Out, [string]$Api = $script:KitWezApi,
        [string]$Repo = 'leewiscovitch/wiscokit')
    if ($Date -notmatch '^\d{4}-\d{2}-\d{2}$') { throw "the date is yyyy-mm-dd (the build's day, UTC), not '$Date'" }
    if (-not $Out) { $Out = Join-Path ([IO.Path]::GetTempPath()) "wiscokit-wezterm-$Date" }
    $null = New-Item -ItemType Directory -Force $Out
    $text = if ($Api -match '^https?://') {
        try { (Invoke-WebRequest -Uri $Api -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).Content }
        catch { throw "read upstream's nightly ($Api): $($_.Exception.Message)" }
    } else { Get-Content -Raw -LiteralPath ($Api -replace '^file://', '') }
    $rel = $text | ConvertFrom-Json -DateKind String
    $files = [ordered]@{}
    foreach ($n in $script:KitWezAssets) {
        foreach ($want in $n, "$n.sha256") {
            $a = @($rel.assets | Where-Object name -CEQ $want)
            if (-not $a.Count) { throw "upstream's nightly has no $want" }
            $day = "$($a[0].updated_at)".Substring(0, 10)
            if ($day -ne $Date) { throw "upstream's $want is of $day, not ${Date}: upstream keeps only its latest build" }
            Copy-KitUrl $a[0].browser_download_url (Join-Path $Out $want)
        }
        $f = Join-Path $Out $n
        $line = (Get-Content -LiteralPath "$f.sha256" -TotalCount 1)
        if ("$line" -notmatch '^\s*([0-9a-fA-F]{64})\b') { throw "$n.sha256 holds no sha256" }
        $up = $Matches[1].ToLowerInvariant(); $got = Get-KitSha256 $f
        if ($got -ne $up) { throw "${n}: its sha256 is $got, upstream's .sha256 says $up" }
        $files[$n] = $got
    }
    $zip = $script:KitWezAssets | Where-Object { $_ -like '*.zip' }
    $top = Get-KitZipTop (Join-Path $Out $zip)
    if (-not $top -or $top -notmatch '^WezTerm-windows-(\d{8}-\d{6}-[0-9a-f]{8})$') { throw "${zip}: no folder WezTerm-windows-<version> at its top" }
    $v = $Matches[1]; $tag = "wezterm-$v"
    $base = "https://github.com/$Repo/releases/download/$tag"
    $deb = $script:KitWezAssets | Where-Object { $_ -like '*.deb' }
    $linux = [ordered]@{ url = "$base/$deb"; version = $v; sha256 = $files[$deb]; bin = 'wezterm'; into = 'deb' }
    $win = [ordered]@{ url = "$base/$zip"; version = $v; sha256 = $files[$zip]; dir = $top }
    $paths = foreach ($n in $script:KitWezAssets) { "'$(Join-Path $Out $n)'", "'$(Join-Path $Out "$n.sha256")'" }
    $lines = @(
        "version $v (upstream's nightly of $Date)"
        foreach ($n in $script:KitWezAssets) { "$($files[$n])  $n" }
        "files in $Out"
        ''
        'the release, by hand (kitx never uploads):'
        "  gh release create $tag --repo $Repo --title 'WezTerm nightly $v' --notes 'Upstream''s nightly of $Date, kept as the kit''s pin (docs/wezterm-nightly.md).' $($paths -join ' ')"
        ''
        'the pins:'
        "  packages/linux.json, the wezterm tool's release: $($linux | ConvertTo-Json -Compress)"
        "  packages/windows.json, the wezterm tool: $($win | ConvertTo-Json -Compress) (version, url, sha256, dir)"
    )
    [pscustomobject]@{ Version = $v; Tag = $tag; Files = $files; Linux = $linux; Windows = $win; Lines = $lines }
}

function Test-KitWingetHas {
    # Whether winget lists the id as installed; $false where winget is missing or can't tell.
    param([string]$Winget, [string]$Id)
    if (-not $Winget) { return $false }
    $out = @(& $Winget list --id $Id -e --source winget --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
    ($LASTEXITCODE -eq 0) -and (($out -join "`n") -match [regex]::Escape($Id))
}

function Install-KitWinRelease {
    # One tool of packages/windows.json, per user: the zip downloaded, its sha256 checked before anything is
    # unpacked, its folder `dir` into <Programs>\<into>, a stamp holding the sha256 (a moved pin installs again),
    # the folder on the user's PATH, a Start menu link. A runtime it needs (`needs`: a winget id and the file in
    # System32 that shows it is there) is installed by winget first; the winget package it replaces is uninstalled.
    # Returns the lines; the last is the tool's own.
    param([Parameter(Mandatory)]$Tool, [switch]$Dry,
        [string]$Programs = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs' }),
        [string]$State = (Join-Path $HOME '.local/share/wiscokit/pkg'),
        [string]$StartMenu = $(if ($env:APPDATA) { Join-Path $env:APPDATA 'Microsoft/Windows/Start Menu/Programs' }),
        [string]$Replaced = $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles 'WezTerm' }),
        [string]$System = $(if ($env:SystemRoot) { Join-Path $env:SystemRoot 'System32' }),
        [switch]$NoUserPath, [string]$Winget)
    $n = $Tool.name
    if (-not $Programs) { return "${n}: couldn't: no folder for programs (LOCALAPPDATA isn't set)" }
    $target = Join-Path $Programs $Tool.into
    $stamp = Join-Path $State $n
    $have = (Test-Path -LiteralPath (Join-Path $target $Tool.exe)) -and
        (Test-Path -LiteralPath $stamp) -and ((Get-Content -LiteralPath $stamp -TotalCount 1) -eq $Tool.sha256)
    # the winget package this replaces: seen by winget, or by its folder where winget can't list (an SSH session)
    $old = $Tool.PSObject.Properties['replaces'] -and $Tool.replaces -and
        ((Test-KitWingetHas $Winget $Tool.replaces) -or ($Replaced -and (Test-Path -LiteralPath $Replaced)))
    # a runtime is there when its file is in System32 (winget can't list from every session), else when winget lists it
    $missing = @(foreach ($d in @($Tool.needs)) {
        if ($d -and -not ($System -and (Test-Path -LiteralPath (Join-Path $System $d.file))) -and -not (Test-KitWingetHas $Winget $d.id)) { $d }
    })
    if ($have -and -not $old -and -not $missing) { return "${n}: ok" }
    if ($Dry) {
        foreach ($d in $missing) { "${n}: would install winget's $($d.id) (${n} needs it)" }
        if ($old) { "${n}: would uninstall winget's $($Tool.replaces) (the kit's build replaces it)" }
        if (-not $have) { "${n}: would install $($Tool.version)" } else { "${n}: ok" }
        return
    }
    foreach ($d in $missing) {
        if (-not $Winget) { return "${n}: couldn't: it needs winget's $($d.id) (no $($d.file)) and winget isn't here to install it" }
        "${n}: installing winget's $($d.id) (${n} needs it; Windows may ask for consent)"
        $out = @(& $Winget install --id $d.id -e --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) {
            $last = ($out | Where-Object { $_.Trim() } | Select-Object -Last 1)
            return "${n}: couldn't: winget install $($d.id) exited $LASTEXITCODE$(if ($last) { ": $($last.Trim())" })"
        }
        "${n}: installed winget's $($d.id)"
    }
    if ($old) {
        if (-not $Winget) { return "${n}: couldn't: winget's $($Tool.replaces) is installed and winget isn't here to remove it" }
        "${n}: uninstalling winget's $($Tool.replaces) (the kit's build replaces it; Windows may ask for consent)"
        $out = @(& $Winget uninstall --id $Tool.replaces -e --source winget --silent --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0 -or ($Replaced -and (Test-Path -LiteralPath (Join-Path $Replaced $Tool.exe)))) {
            $last = ($out | Where-Object { $_.Trim() } | Select-Object -Last 1)
            return "${n}: couldn't: winget uninstall $($Tool.replaces) exited $LASTEXITCODE$(if ($last) { ": $($last.Trim())" })"
        }
        "${n}: removed winget's $($Tool.replaces)"
    }
    if ($have) { return "${n}: ok" }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "wiscokit-$n-$([guid]::NewGuid())"
    $null = New-Item -ItemType Directory $tmp
    try {
        $zip = Join-Path $tmp ($Tool.url -split '[/\\]')[-1]
        try { Copy-KitUrl $Tool.url $zip } catch { return "${n}: couldn't: $($_.Exception.Message)" }
        $got = Get-KitSha256 $zip
        if ($got -ne $Tool.sha256) { return "${n}: couldn't: the download's sha256 is $got, the pin says $($Tool.sha256)" }
        try { Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x') -ErrorAction Stop }
        catch { return "${n}: couldn't: unpack $(Split-Path $zip -Leaf): $($_.Exception.Message)" }
        $src = Join-Path $tmp 'x' $Tool.dir
        if (-not (Test-Path -LiteralPath (Join-Path $src $Tool.exe))) { return "${n}: couldn't: no $($Tool.dir)/$($Tool.exe) in $(Split-Path $zip -Leaf)" }
        if (Test-Path -LiteralPath $target) {
            try { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction Stop }
            catch { return "${n}: couldn't: remove the old $target (is it running? close it and run kitx pkg again): $($_.Exception.Message)" }
        }
        $null = New-Item -ItemType Directory -Force $Programs
        Copy-Item -LiteralPath $src $target -Recurse
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    if ($Tool.path -and -not $NoUserPath) {
        $p = [Environment]::GetEnvironmentVariable('Path', 'User')
        $parts = @("$p" -split ';' | Where-Object { $_ })
        if ($parts -notcontains $target) {
            [Environment]::SetEnvironmentVariable('Path', (@($parts) + $target) -join ';', 'User')
            "${n}: $target is on the user's PATH (a new shell sees it)"
        }
    }
    if ($StartMenu -and $IsWindows) {
        $null = New-Item -ItemType Directory -Force $StartMenu
        $sh = New-Object -ComObject WScript.Shell
        $l = $sh.CreateShortcut((Join-Path $StartMenu "$($Tool.link).lnk"))
        $l.TargetPath = Join-Path $target $Tool.exe; $l.WorkingDirectory = $HOME; $l.Save()
    }
    $null = New-Item -ItemType Directory -Force $State
    Set-Content -LiteralPath $stamp $Tool.sha256
    "${n}: installed $($Tool.version)"
}

function Invoke-KitPkgWinRelease {
    # Every tool of packages/windows.json (desktop ones only with desktop on, a tool with a `key` only when that key
    # of the kit's data is "on"); the lines, then the exit code. A machine-scope tool is never installed here (no
    # elevation): its line says it is there, or the elevated command that installs it, and is no fault.
    param([switch]$Dry, [bool]$Desktop = $true, [Parameter(Mandatory)][string]$Path, [hashtable]$Options = @{},
        [hashtable]$Data = @{}, [hashtable]$Machine = @{})
    $j = Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json
    $rc = 0
    foreach ($t in $j.tools) {
        if ($t.desktop -and -not $Desktop) { "$($t.name): off: desktop only"; continue }
        if ($t.PSObject.Properties['key'] -and $t.key -and -not ($Data.ContainsKey($t.key) -and $Data[$t.key] -eq 'on')) { "$($t.name): off: $($t.key) isn't on"; continue }
        if ($t.PSObject.Properties['scope'] -and $t.scope -eq 'machine') {
            $row = Get-KitMachineRow -Tool $t @Machine | Select-Object -First 1
            if ($row.State -eq 'ok') { "$($t.name): ok" }
            else { "$($t.name): $(if ($row.State -eq 'stale') { "not the pin's $($t.version)" } else { 'not installed' }): run in PowerShell as administrator: kitx $($t.name) install" }
            continue
        }
        $lines = @(Install-KitWinRelease -Tool $t -Dry:$Dry @Options)
        $lines
        if ($lines.Count -and $lines[-1] -match '^[^:]+: couldn''t: ') { $rc = 1 }
    }
    $rc
}

Export-ModuleMember -Function Get-KitWezAssetName, Get-KitZipTop, Invoke-KitWezTermTake, Install-KitWinRelease, Invoke-KitPkgWinRelease
