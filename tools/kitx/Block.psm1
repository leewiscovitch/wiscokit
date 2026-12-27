# The kit's marked blocks: `# BEGIN wiscokit` ... `# END wiscokit`, only the text between the marks is ever replaced.
# home/.chezmoitemplates/block is the same rule for chezmoi's modify templates; tests/Apply.Tests.ps1 proves that
# both give the same bytes.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')

$script:Begin = '# BEGIN wiscokit'
$script:End = '# END wiscokit'

function Read-KitText([string]$Path) {
    # The file's text, its encoding (kept on write) and its line end. Bytes that are not UTF-8 are read as Latin-1,
    # which gives every byte back unchanged on write (the kit only adds ASCII).
    $bytes = [IO.File]::ReadAllBytes($Path)
    $strict = New-Object Text.UTF8Encoding($false, $true)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $enc = New-Object Text.UTF8Encoding($true, $true); $skip = 3
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $enc = New-Object Text.UnicodeEncoding($false, $true, $true); $skip = 2
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        $enc = New-Object Text.UnicodeEncoding($true, $true, $true); $skip = 2
    } else { $enc = $strict; $skip = 0 }
    try { $text = $enc.GetString($bytes, $skip, $bytes.Length - $skip) }
    catch [Text.DecoderFallbackException] {
        if ($skip -ne 0) { throw }
        $enc = [Text.Encoding]::Latin1; $text = $enc.GetString($bytes)
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    [pscustomobject]@{ Bytes = $bytes; Encoding = $enc; Text = $text; Nl = $nl }
}

function Find-KitMark([string]$Text) {
    # The marks' line numbers, and what is wrong when the marks are damaged ($null when they are not).
    $lines = $Text.Split("`n")
    $b = -1; $e = -1; $nb = 0; $ne = 0; $stack = [Collections.Generic.List[string]]::new()
    $inside = ''; $across = ''; $depthB = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i].TrimEnd("`r")
        if ($l -ceq $script:Begin) {
            $nb++
            if ($b -lt 0) { $b = $i; $depthB = $stack.Count; if ($stack.Count) { $inside = $stack[$stack.Count - 1] } }
        } elseif ($l -ceq $script:End) {
            $ne++
            # a block opened after our BEGIN and still open at our END: the marks cross it
            if ($e -lt 0) {
                $e = $i
                if ($b -ge 0 -and $stack.Count -gt $depthB -and -not $across) { $across = $stack[$stack.Count - 1] }
            }
        } elseif ($l -cmatch '^# BEGIN (.+)$' -or $l -cmatch '^# >>> (.+) >>>$') { $stack.Add($Matches[1]) }
        elseif ($l -cmatch '^# END (.+)$' -or $l -cmatch '^# <<< (.+) <<<$') {
            if ($stack.Count -and $stack[$stack.Count - 1] -ceq $Matches[1]) {
                # a block open at our BEGIN that closes before our END: the marks cross it
                if ($b -ge 0 -and $e -lt 0 -and $stack.Count -le $depthB -and -not $across) { $across = $Matches[1] }
                $stack.RemoveAt($stack.Count - 1)
            }
        }
    }
    $what = $null
    if ($nb -eq 1 -and $ne -eq 0) { $what = 'BEGIN without END' }
    elseif ($nb -eq 0 -and $ne -eq 1) { $what = 'END without BEGIN' }
    elseif (($nb + $ne) -gt 0 -and -not ($nb -eq 1 -and $ne -eq 1)) { $what = "$nb BEGIN and $ne END marks" }
    elseif ($nb -eq 1 -and $e -lt $b) { $what = 'END before BEGIN' }
    elseif ($inside) { $what = "inside the block '$inside'" }
    elseif ($across) { $what = "across the block '$across'" }
    [pscustomobject]@{ Lines = $lines; Begin = $b; End = $e; Damage = $what }
}

function Find-KitMarkOrStop([string]$Path, [string]$Text) {
    $m = Find-KitMark $Text
    if ($m.Damage) { Stop-Kit "edit $Path" "the marks are damaged: $($m.Damage)" 1 }
    $m
}

function Write-KitText($File, [string]$Path, [string]$Text) {
    $new = [byte[]]($File.Encoding.GetPreamble() + $File.Encoding.GetBytes($Text))
    if ($null -ne $File.Bytes -and [Linq.Enumerable]::SequenceEqual($new, [byte[]]$File.Bytes)) { return $false }
    [IO.File]::WriteAllBytes($Path, $new)
    $true
}

function Set-KitBlock {
    # Puts the kit's block holding $Lines into the file (at the end, or the top, when it has no marks yet).
    # Returns $true when the file changed. Encoding and line ends are kept; a missing file is made (UTF-8, LF).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseShouldProcessForStateChangingFunctions", "")]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Lines,
        [ValidateSet('End', 'Top')][string]$Where = 'End')
    if (Test-Path -LiteralPath $Path) { $f = Read-KitText $Path }
    else {
        $dir = Split-Path -Parent $Path
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $f = [pscustomobject]@{ Bytes = $null; Encoding = (New-Object Text.UTF8Encoding $false); Text = ''; Nl = "`n" }
    }
    $t = $f.Text; $nl = $f.Nl
    $block = $script:Begin + $nl + (($Lines | ForEach-Object { $_ + $nl }) -join '') + $script:End + $nl
    $m = Find-KitMarkOrStop $Path $t
    if ($m.Begin -lt 0) {
        if ($Where -eq 'Top') { $out = $block + $t }
        elseif ($t -eq '') { $out = $block }
        elseif ($t.EndsWith("`n")) { $out = $t + $block }
        else { $out = $t + $nl + $block }
    } else {
        $pre = ($m.Lines | Select-Object -First $m.Begin) -join "`n"
        if ($m.Begin -gt 0) { $pre += "`n" }
        $post = if ($m.End + 1 -lt $m.Lines.Count) { $m.Lines[($m.End + 1)..($m.Lines.Count - 1)] -join "`n" } else { '' }
        $out = $pre + $block + $post
    }
    Write-KitText $f $Path $out
}

function Get-KitBlock {
    # The lines between the marks, or $null when the file or the marks are not there.
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $m = Find-KitMarkOrStop $Path (Read-KitText $Path).Text
    if ($m.Begin -lt 0) { return $null }
    if ($m.End -eq $m.Begin + 1) { return @() }
    @($m.Lines[($m.Begin + 1)..($m.End - 1)] | ForEach-Object { $_.TrimEnd("`r") })
}

function Remove-KitBlock {
    # Takes the block and its marks out of the file; returns $true when the file changed.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseShouldProcessForStateChangingFunctions", "")]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $f = Read-KitText $Path
    $m = Find-KitMarkOrStop $Path $f.Text
    if ($m.Begin -lt 0) { return $false }
    $pre = ($m.Lines | Select-Object -First $m.Begin) -join "`n"
    if ($m.Begin -gt 0) { $pre += "`n" }
    $post = if ($m.End + 1 -lt $m.Lines.Count) { $m.Lines[($m.End + 1)..($m.Lines.Count - 1)] -join "`n" } else { '' }
    Write-KitText $f $Path ($pre + $post)
}

function Test-KitBlock {
    # The block's state against the lines it should hold: ok, missing (no file or no marks), stale (other lines,
    # or damaged marks); never stops.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Lines)
    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]@{ State = 'missing'; Detail = "no file $Path" } }
    $m = Find-KitMark (Read-KitText $Path).Text
    if ($m.Damage) { return [pscustomobject]@{ State = 'stale'; Detail = "the marks are damaged: $($m.Damage)" } }
    if ($m.Begin -lt 0) { return [pscustomobject]@{ State = 'missing'; Detail = "no block in $Path" } }
    $have = @(if ($m.End -gt $m.Begin + 1) { $m.Lines[($m.Begin + 1)..($m.End - 1)] | ForEach-Object { $_.TrimEnd("`r") } })
    if (($have -join "`n") -cne ($Lines -join "`n")) { return [pscustomobject]@{ State = 'stale'; Detail = "the block in $Path holds other lines" } }
    [pscustomobject]@{ State = 'ok'; Detail = $Path }
}

function Test-KitSignatureBlock {
    # $true when the file holds an Authenticode signature block (`# SIG # Begin signature block` .. its end mark).
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $null -ne (Find-KitSignature (Read-KitText $Path).Text)
}

function Find-KitSignature([string]$Text) {
    # The last signature block (`# SIG # Begin signature block`, lines of base64 after `# `, its end mark) as the
    # start and the end of the text to cut, with the empty line Set-AuthenticodeSignature puts before it; $null when
    # there is none. Lines another tool added after the block are not part of it.
    $ms = [regex]::Matches($Text, '(?m)^# SIG # Begin signature block\r?\n(?:# [A-Za-z0-9+/=]+\r?\n)+# SIG # End signature block(?:\r?\n|\z)')
    if (-not $ms.Count) { return $null }
    $m = $ms[$ms.Count - 1]
    $at = $m.Index
    $pre = $Text.Substring(0, $at)
    if ($pre.EndsWith("`n`r`n") -or $pre.EndsWith("`r`n`r`n")) { $at -= 2 }
    elseif ($pre.EndsWith("`n`n")) { $at -= 1 }
    , @($at, ($m.Index + $m.Length))
}

function Remove-KitSignature {
    # Takes the last signature block out (and the empty line signing put before it; lines after it stay); returns $true
    # when the file changed. The encoding and the line ends of the rest are kept.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseShouldProcessForStateChangingFunctions", "")]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $f = Read-KitText $Path
    $cut = Find-KitSignature $f.Text
    if ($null -eq $cut) { return $false }
    Write-KitText $f $Path ($f.Text.Substring(0, $cut[0]) + $f.Text.Substring($cut[1]))
}

function Set-KitProfileBlock {
    # The profile script's step: the kit's block into a profile. An edit breaks a signature on it, so a signature
    # is taken off first, and a line says the profile needs signing again. The lines to print; none when the block
    # is already as wanted (the signature then stays).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseShouldProcessForStateChangingFunctions", "")]
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Lines)
    if ((Test-KitBlock -Path $Path -Lines $Lines).State -eq 'ok') { return }
    $out = [Collections.Generic.List[string]]::new()
    if (Remove-KitSignature -Path $Path) { $out.Add("wiscokit: took the signature off $Path to edit the kit's block: sign it again (kitx sign --profile)") }
    if (Set-KitBlock -Path $Path -Lines $Lines) { $out.Add("wiscokit: the kit's block is in $Path") }
    $out.ToArray()
}

Export-ModuleMember -Function Set-KitBlock, Get-KitBlock, Remove-KitBlock, Test-KitBlock, Read-KitText, Write-KitText,
    Test-KitSignatureBlock, Remove-KitSignature, Set-KitProfileBlock
