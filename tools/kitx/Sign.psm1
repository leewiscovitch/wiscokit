# kitx sign: signed copies of the kit's PowerShell files, the profiles signed whole, and their state
# (docs/signing.md). The kit holds no certificate and no key: the machine's user store does.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'Block.psm1')

$script:Manifest = 'manifest.json'

function Get-KitSignDir {
    # The kit's PowerShell files as chezmoi writes them, and the folder of their signed copies.
    $home_ = if ($IsWindows) { $env:USERPROFILE } else { $env:HOME }
    [pscustomobject]@{
        Source = [IO.Path]::Combine($home_, '.local', 'share', 'wiscokit', 'ps')
        Dest = [IO.Path]::Combine($home_, '.local', 'share', 'wiscokit', 'ps-signed')
    }
}

function Get-KitPwshBlockLine {
    # The pwsh profile's block: it loads kit.ps1 from ps-signed/ when sign is on, else from ps/.
    [OutputType([string[]])]
    param([Parameter(Mandatory)]$Blocks, [bool]$Sign)
    if ($Sign) { [string[]]$Blocks.pwsh_signed } else { [string[]]$Blocks.pwsh }
}

function Select-KitSignCert {
    # The one certificate to sign with, of $Certificates (the user's code-signing certificates): the one with a
    # private key and the thumbprint $Thumbprint, or the only one with a private key. Throws the cause otherwise.
    param([AllowEmptyCollection()][object[]]$Certificates = @(), [string]$Thumbprint)
    $withKey = @($Certificates | Where-Object { $_.HasPrivateKey })
    if ($Thumbprint) {
        $m = @($withKey | Where-Object { $_.Thumbprint -eq $Thumbprint })
        if ($m.Count -ne 1) { throw "no code-signing certificate with a key and the thumbprint $Thumbprint in the user's store" }
        return $m[0]
    }
    if ($withKey.Count -ne 1) { throw "$($withKey.Count) code-signing certificates with a key in the user's store" }
    $withKey[0]
}

function Get-KitSignCert {
    # The certificate kitx signs with, from Cert:\CurrentUser\My; throws the cause when there is none or more than one.
    param([string]$Thumbprint)
    if (-not $IsWindows) { throw "the certificate store is Windows's: on Linux sign with osslsigncode (docs/signing.md, part 7)" }
    Select-KitSignCert -Certificates @(Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert) -Thumbprint $Thumbprint
}

function Get-KitSignatureState {
    # A file's signature: State unsigned, broken (changed after signing), untrusted (whole, but its chain doesn't
    # end in a trusted root here) or valid; the signer's thumbprint and Windows's own words.
    param([Parameter(Mandatory)][string]$Path)
    $s = Get-AuthenticodeSignature -LiteralPath $Path
    $state = switch ($s.Status.ToString()) {
        'Valid' { 'valid' }
        # text added after a signature block hides it from Windows: that is a signed file changed, not an unsigned one
        'NotSigned' { if (Select-String -LiteralPath $Path -Pattern '^# SIG # Begin signature block\r?$' -CaseSensitive -Quiet) { 'broken' } else { 'unsigned' } }
        'HashMismatch' { 'broken' }
        default { if ($s.SignerCertificate) { 'untrusted' } else { 'broken' } }
    }
    [pscustomobject]@{ State = $state; Thumbprint = $(if ($s.SignerCertificate) { $s.SignerCertificate.Thumbprint }); Message = $s.StatusMessage }
}

function Get-KitFileHash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

function Read-KitManifest([string]$Dest) {
    $p = Join-Path $Dest $script:Manifest
    if (-not (Test-Path -LiteralPath $p)) { return @{} }
    try { $m = Get-Content -Raw -LiteralPath $p | ConvertFrom-Json -AsHashtable }
    catch { throw "read ${p}: not JSON ($($_.Exception.Message))" }
    $m.Remove('_generated'); $m
}

function Write-KitManifest([string]$Dest, [hashtable]$Entries) {
    $o = [ordered]@{ _generated = 'by kitx sign from ps/: the signed copies beside it; never edited by hand' }
    foreach ($k in ($Entries.Keys | Sort-Object)) { $o[$k] = [ordered]@{ source_sha256 = $Entries[$k].source_sha256; signed_at = $Entries[$k].signed_at; thumbprint = $Entries[$k].thumbprint } }
    $text = (ConvertTo-Json -InputObject $o -Depth 3) + "`n"
    [IO.File]::WriteAllText((Join-Path $Dest $script:Manifest), $text.Replace("`r`n", "`n"))
}

function Get-KitSourceFile([string]$Source) {
    if (-not (Test-Path -LiteralPath $Source)) { return @() }
    @(Get-ChildItem -LiteralPath $Source -File -Filter '*.ps1' | Sort-Object Name)
}

function Set-KitFileSignature {
    # Signs $Path with $Certificate (SHA-256; the timestamp server when given); throws when Windows didn't sign it.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Certificate, [string]$Timestamp)
    $a = @{ LiteralPath = $Path; Certificate = $Certificate; HashAlgorithm = 'SHA256' }
    if ($Timestamp) { $a.TimestampServer = $Timestamp }
    $r = Set-AuthenticodeSignature @a -ErrorAction Stop
    if (-not $r.SignerCertificate -or $r.Status.ToString() -in 'NotSigned', 'HashMismatch') { throw "sign ${Path}: $($r.StatusMessage)" }
}

function Invoke-KitSign {
    # Signs a copy in $Dest of each *.ps1 of $Source whose source changed since (or whose copy is missing,
    # unsigned, broken or by another certificate), takes out copies whose source is gone, and keeps the manifest.
    # One line a file signed, removed, or (-Dry) that would be; nothing when every copy is current.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Dest, [Parameter(Mandatory)]$Certificate,
        [string]$Timestamp, [switch]$Dry)
    $files = @(Get-KitSourceFile $Source)
    if (-not $files.Count) { throw "no kit files in $Source (chezmoi apply first)" }
    $man = Read-KitManifest $Dest
    $out = [Collections.Generic.List[string]]::new()
    if (-not $Dry -and -not (Test-Path -LiteralPath $Dest)) { New-Item -ItemType Directory -Force $Dest | Out-Null }
    foreach ($f in $files) {
        $hash = Get-KitFileHash $f.FullName
        $copy = Join-Path $Dest $f.Name
        $e = if ($man.ContainsKey($f.Name)) { $man[$f.Name] } else { $null }
        $why = $null
        if (-not $e -or -not (Test-Path -LiteralPath $copy)) { $why = 'no signed copy' }
        elseif ($e.source_sha256 -ne $hash) { $why = 'its source changed' }
        elseif ($e.thumbprint -ne $Certificate.Thumbprint) { $why = 'signed by another certificate' }
        else {
            $s = Get-KitSignatureState $copy
            if ($s.State -in 'unsigned', 'broken') { $why = "the copy is $($s.State)" }
            elseif ($s.Thumbprint -ne $Certificate.Thumbprint) { $why = 'signed by another certificate' }
        }
        if (-not $why) { continue }
        if ($Dry) { $out.Add("would sign $($f.Name) ($why)"); continue }
        # Set-AuthenticodeSignature picks the format by the extension: the temporary copy ends in .ps1 too
        $tmp = Join-Path $Dest ".tmp-$($f.Name)"
        Copy-Item -LiteralPath $f.FullName -Destination $tmp -Force
        try { Set-KitFileSignature -Path $tmp -Certificate $Certificate -Timestamp $Timestamp }
        catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction Ignore; throw }
        Move-Item -LiteralPath $tmp -Destination $copy -Force
        $man[$f.Name] = @{ source_sha256 = $hash; signed_at = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); thumbprint = $Certificate.Thumbprint }
        $out.Add("signed $($f.Name) ($why)")
    }
    $names = @($files | ForEach-Object Name)
    $gone = @(if (Test-Path -LiteralPath $Dest) { Get-ChildItem -LiteralPath $Dest -File -Filter '*.ps1' | Where-Object { $_.Name -notin $names -and -not $_.Name.StartsWith('.tmp-') } })
    foreach ($g in $gone) {
        if ($Dry) { $out.Add("would remove $($g.Name) (its source is gone)"); continue }
        Remove-Item -LiteralPath $g.FullName -Force; $out.Add("removed $($g.Name) (its source is gone)")
    }
    foreach ($k in @($man.Keys)) { if ($k -notin $names) { $man.Remove($k) } }
    if (-not $Dry -and $out.Count) { Write-KitManifest $Dest $man }
    $out.ToArray()
}

function Test-KitSigned {
    # The signed copies against their sources: one object a problem (Kind stale, unsigned, broken, or untrusted,
    # which is only a note: the copy is whole), Name, Line. Nothing when every copy is current.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Dest)
    $man = Read-KitManifest $Dest
    $files = @(Get-KitSourceFile $Source)
    $names = @($files | ForEach-Object Name)
    foreach ($f in $files) {
        $copy = Join-Path $Dest $f.Name
        $p = { param($k, $l) [pscustomobject]@{ Kind = $k; Name = $f.Name; Line = "$($f.Name): $l" } }
        if (-not (Test-Path -LiteralPath $copy)) { & $p 'unsigned' 'no signed copy (kitx sign)'; continue }
        $s = Get-KitSignatureState $copy
        if ($s.State -eq 'unsigned') { & $p 'unsigned' 'the copy has no signature (kitx sign)'; continue }
        if ($s.State -eq 'broken') { & $p 'broken' "the copy was changed after it was signed (kitx sign): $($s.Message)"; continue }
        if (-not $man.ContainsKey($f.Name) -or $man[$f.Name].source_sha256 -ne (Get-KitFileHash $f.FullName)) {
            & $p 'stale' 'its source changed since it was signed (kitx sign)'; continue
        }
        if ($s.Thumbprint -ne $man[$f.Name].thumbprint) { & $p 'broken' 'signed by another certificate than the manifest says (kitx sign)'; continue }
        if ($s.State -eq 'untrusted') { & $p 'untrusted' "signed, but not trusted here: $($s.Message)" }
    }
    if (Test-Path -LiteralPath $Dest) {
        foreach ($g in Get-ChildItem -LiteralPath $Dest -File -Filter '*.ps1' | Where-Object { $_.Name -notin $names -and -not $_.Name.StartsWith('.tmp-') }) {
            [pscustomobject]@{ Kind = 'stale'; Name = $g.Name; Line = "$($g.Name): its source is gone (kitx sign removes it)" }
        }
    }
}

function Test-KitProfileSigned {
    # A profile's signature as a problem object (Kind unsigned, broken or untrusted; Line), or nothing when it is valid
    # or the file isn't there.
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $s = Get-KitSignatureState $Path
    switch ($s.State) {
        'unsigned' { [pscustomobject]@{ Kind = 'unsigned'; Name = $Path; Line = "${Path}: not signed (kitx sign --profile)" } }
        'broken' { [pscustomobject]@{ Kind = 'broken'; Name = $Path; Line = "${Path}: changed after it was signed (kitx sign --profile)" } }
        'untrusted' { [pscustomobject]@{ Kind = 'untrusted'; Name = $Path; Line = "${Path}: signed, but not trusted here: $($s.Message)" } }
    }
}

function Get-KitVouch {
    # What signing the file vouches for, a line each: every marked block (its name and size) and the lines outside
    # any block; an old signature block is left out (signing replaces it).
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Path)
    $lines = (Read-KitText $Path).Text.Split("`n") | ForEach-Object { $_.TrimEnd("`r") }
    $out = [Collections.Generic.List[string]]::new()
    $open = $null; $n = 0; $outside = 0; $inSig = $false
    foreach ($l in $lines) {
        if ($inSig) { if ($l -ceq '# SIG # End signature block') { $inSig = $false }; continue }
        if ($l -ceq '# SIG # Begin signature block') { $inSig = $true; continue }
        if (-not $open) {
            if ($l -cmatch '^# BEGIN (.+)$' -or $l -cmatch '^# >>> (.+) >>>$') { $open = $Matches[1]; $n = 0 }
            elseif ($l.Trim()) { $outside++ }
            continue
        }
        if ($l -ceq "# END $open" -or $l -ceq "# <<< $open <<<") { $out.Add("the block '$open' ($n line$(if ($n -ne 1) { 's' }))"); $open = $null; continue }
        $n++
    }
    if ($open) { $out.Add("the block '$open' ($n line$(if ($n -ne 1) { 's' }), no end mark)") }
    if ($outside) { $out.Add("$outside line$(if ($outside -ne 1) { 's' }) outside any block (whoever wrote them)") }
    $out.ToArray()
}

function Invoke-KitSignProfile {
    # Signs a profile whole as it stands (an old signature is replaced). The caller has said what it vouches for.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Certificate, [string]$Timestamp)
    Set-KitFileSignature -Path $Path -Certificate $Certificate -Timestamp $Timestamp
}

Export-ModuleMember -Function Get-KitSignDir, Get-KitPwshBlockLine, Select-KitSignCert, Get-KitSignCert, Get-KitSignatureState,
    Invoke-KitSign, Test-KitSigned, Test-KitProfileSigned, Get-KitVouch, Invoke-KitSignProfile
