# The private-values scan: generic rules built in, a site's words from a private-patterns file.
Set-StrictMode -Version Latest

# Addresses that are placeholders or the owner's public identity, never hits.
$script:AllowedAddress = '^(?:[^@\s]+@(?:example\.(?:com|org|net)|localhost)|noreply@anthropic\.com|lee@wiscovitch\.org)$'

$script:Rules = @(
    @{ Name = 'private IPv4 (10/8)';      Regex = '(?<![\d.])10\.\d{1,3}\.\d{1,3}\.\d{1,3}(?![\d.])' }
    @{ Name = 'private IPv4 (172.16/12)'; Regex = '(?<![\d.])172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}(?![\d.])' }
    @{ Name = 'private IPv4 (192.168/16)'; Regex = '(?<![\d.])192\.168\.\d{1,3}\.\d{1,3}(?![\d.])' }
    @{ Name = 'link-local IPv4';          Regex = '(?<![\d.])169\.254\.\d{1,3}\.\d{1,3}(?![\d.])' }
    @{ Name = 'unique-local IPv6';        Regex = '(?<![\w:])f[cd][0-9a-f]{2}:[0-9a-f:]*:[0-9a-f]{1,4}(?![\w:])' }
    @{ Name = 'link-local IPv6';          Regex = '(?<![\w:])fe80:[0-9a-f:]+' }
    @{ Name = 'private key header';       Regex = '-----BEGIN [A-Z ]*PRIVATE KEY-----' }
)
$script:AddressRegex = '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+|[A-Za-z0-9._%+-]+@localhost'

function Get-PrivatePattern {
    $path = $env:KIT_PRIVATE_PATTERNS
    if (-not $path) { $path = Join-Path $HOME '.config/wiscokit/private-patterns' }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
    @(Get-Content -LiteralPath $path | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') })
}

function Test-KitText {
    param([string]$File, [string[]]$Lines)
    $private = @(Get-PrivatePattern)
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $text = $Lines[$i]
        # A line that says kit-scan:ok is a deliberate example (the scan's own fixtures).
        if ($text -match 'kit-scan:ok') { continue }
        foreach ($r in $script:Rules) {
            if ($text -match $r.Regex) {
                [pscustomobject]@{ File = $File; Line = $i + 1; Pattern = $r.Name; Text = $text.Trim() }
            }
        }
        foreach ($m in [regex]::Matches($text, $script:AddressRegex)) {
            if ($m.Value -notmatch $script:AllowedAddress) {
                [pscustomobject]@{ File = $File; Line = $i + 1; Pattern = 'address'; Text = $text.Trim() }
            }
        }
        for ($n = 0; $n -lt $private.Count; $n++) {
            if ($text -match $private[$n]) {
                # The pattern itself is never printed, nor the line that holds its word.
                [pscustomobject]@{ File = $File; Line = $i + 1; Pattern = "<private pattern $($n + 1)>"; Text = '<hidden>' }
            }
        }
    }
}

function Test-BinaryFile {
    param([string]$Path)
    $fs = [IO.File]::OpenRead($Path)
    try {
        $buf = New-Object byte[] 4096
        $read = $fs.Read($buf, 0, $buf.Length)
        # UTF-16 with a mark is text.
        if ($read -ge 2 -and (($buf[0] -eq 0xFF -and $buf[1] -eq 0xFE) -or ($buf[0] -eq 0xFE -and $buf[1] -eq 0xFF))) { return $false }
        return ($buf[0..([Math]::Max($read, 1) - 1)] -contains 0) -and $read -gt 0
    } finally { $fs.Dispose() }
}

function Invoke-KitScan {
    [CmdletBinding()]
    param([string[]]$Paths = @(), [switch]$Staged, [string]$Messages)
    $root = (& git rev-parse --show-toplevel 2>$null)
    if ($Messages) {
        $log = & git log --format='%H%n%B%x00' $Messages 2>&1
        if ($LASTEXITCODE -ne 0) { throw "can't read the commits of '$Messages': $log" }
        foreach ($chunk in (($log -join "`n") -split "`0")) {
            $lines = $chunk -split "`n" | Where-Object { $_ -ne '' }
            if (-not $lines) { continue }
            Test-KitText -File ("commit " + $lines[0].Substring(0, [Math]::Min(8, $lines[0].Length))) -Lines $lines
        }
        return
    }
    $files = @()
    if ($Staged) {
        $files = @(& git diff --cached --name-only --diff-filter=ACM | ForEach-Object { Join-Path $root $_ })
    } elseif ($Paths.Count -gt 0) {
        foreach ($p in $Paths) {
            if (Test-Path -LiteralPath $p -PathType Container) {
                $files += Get-ChildItem -LiteralPath $p -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } | ForEach-Object FullName
            } else { $files += $p }
        }
    } else {
        Push-Location $root
        try { $files = @(& git ls-files) | ForEach-Object { Join-Path $root $_ } } finally { Pop-Location }
    }
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        if (Test-BinaryFile $f) { continue }
        $rel = $f
        if ($root -and $f.StartsWith($root)) { $rel = $f.Substring($root.Length).TrimStart('/', '\') }
        Test-KitText -File $rel -Lines ([IO.File]::ReadAllLines($f))
    }
}

Export-ModuleMember -Function Invoke-KitScan
