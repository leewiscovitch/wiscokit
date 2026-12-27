BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:root 'tools/kitx/Block.psm1') -Force
    Import-Module (Join-Path $script:root 'tools/kitx/Sign.psm1') -Force
    $script:dir = Join-Path ([IO.Path]::GetTempPath()) "sign-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:dir | Out-Null
    function script:NewFile([string]$Text, [string]$Name = "$([guid]::NewGuid()).ps1", [string]$In = $script:dir) {
        if (-not (Test-Path $In)) { New-Item -ItemType Directory $In | Out-Null }
        $f = Join-Path $In $Name
        [IO.File]::WriteAllBytes($f, [Text.UTF8Encoding]::new($false).GetBytes($Text))
        $f
    }
    # a signature block as Set-AuthenticodeSignature writes it (the text only: Remove-KitSignature reads no crypto)
    $script:sig = "`r`n# SIG # Begin signature block`r`n# MIIFhQYJKoZIhvcNAQcCoIIFdjCCBXICAQExDzANBglghkgBZQMEAgEFADB5Bgor`r`n# SIG # End signature block`r`n"
    $script:blocks = Get-Content -Raw (Join-Path $script:root 'home/.chezmoidata/blocks.json') | ConvertFrom-Json
}
AfterAll { Remove-Item -Recurse -Force $script:dir }

Describe 'Remove-KitSignature' {
    It 'takes the block and the empty line before it out, and gives back the text as it was' {
        $f = NewFile ("a`nb`n" + $script:sig)
        Test-KitSignatureBlock $f | Should -BeTrue
        Remove-KitSignature $f | Should -BeTrue
        [IO.File]::ReadAllText($f) | Should -BeExactly "a`nb`n"
        Test-KitSignatureBlock $f | Should -BeFalse
    }
    It 'keeps CRLF line ends' {
        $f = NewFile ("a`r`nb`r`n" + $script:sig)
        Remove-KitSignature $f | Should -BeTrue
        [IO.File]::ReadAllText($f) | Should -BeExactly "a`r`nb`r`n"
    }
    It 'leaves a file with no signature as it is' {
        $f = NewFile "a`n# SIG # Begin signature block is only a line here`n"
        Remove-KitSignature $f | Should -BeFalse
    }
    It 'leaves marks with no signature between them alone' {
        $f = NewFile "# SIG # Begin signature block`nWrite-Output 1`n# SIG # End signature block`n"
        Remove-KitSignature $f | Should -BeFalse
    }
    It 'takes out a signature that another tool''s lines follow, and keeps those lines' {
        $f = NewFile ("a`n" + $script:sig + "Set-Alias x y`n")
        Remove-KitSignature $f | Should -BeTrue
        [IO.File]::ReadAllText($f) | Should -BeExactly "a`nSet-Alias x y`n"
    }
}

Describe 'Set-KitProfileBlock' {
    It 'takes a signature off before it edits, and says the profile needs signing again' {
        $f = NewFile ("Write-Output mine`n" + $script:sig)
        $lines = Set-KitProfileBlock -Path $f -Lines @('one')
        $lines[0] | Should -Match 'took the signature off .*kitx sign --profile'
        $lines[1] | Should -Match "the kit's block is in"
        $t = [IO.File]::ReadAllText($f)
        $t | Should -Not -Match 'SIG # Begin'
        $t | Should -BeExactly "Write-Output mine`n# BEGIN wiscokit`none`n# END wiscokit`n"
    }
    It 'touches nothing, the signature included, when the block is already as wanted' {
        $f = NewFile ("# BEGIN wiscokit`none`n# END wiscokit`n" + $script:sig)
        $before = [IO.File]::ReadAllBytes($f)
        @(Set-KitProfileBlock -Path $f -Lines @('one')).Count | Should -Be 0
        [IO.File]::ReadAllBytes($f) | Should -Be $before
    }
}

Describe 'Select-KitSignCert' {
    BeforeAll {
        function script:Cert([string]$T, [bool]$Key = $true) { [pscustomobject]@{ Thumbprint = $T; HasPrivateKey = $Key } }
    }
    It 'takes the only certificate with a key' {
        (Select-KitSignCert -Certificates @((Cert 'AA'), (Cert 'BB' $false))).Thumbprint | Should -Be 'AA'
    }
    It 'says how many there are when none has a key' {
        { Select-KitSignCert -Certificates @() } | Should -Throw "0 code-signing certificates with a key in the user's store"
    }
    It 'says how many there are when more than one has a key and none is named' {
        { Select-KitSignCert -Certificates @((Cert 'AA'), (Cert 'BB')) } | Should -Throw "2 code-signing certificates with a key in the user's store"
    }
    It 'takes the one named by thumbprint' {
        (Select-KitSignCert -Certificates @((Cert 'AA'), (Cert 'BB')) -Thumbprint 'BB').Thumbprint | Should -Be 'BB'
    }
    It 'refuses a thumbprint it has no key for' {
        { Select-KitSignCert -Certificates @((Cert 'AA'), (Cert 'BB' $false)) -Thumbprint 'BB' } | Should -Throw '*thumbprint BB*'
    }
}

Describe 'Get-KitVouch' {
    It 'names each block and counts the lines outside them, the old signature left out' {
        $f = NewFile ("# BEGIN wiscokit`na`nb`n# END wiscokit`n# >>> conda initialize >>>`nc`n# <<< conda initialize <<<`nmine`n`n" + $script:sig)
        Get-KitVouch $f | Should -Be @("the block 'wiscokit' (2 lines)", "the block 'conda initialize' (1 line)", '1 line outside any block (whoever wrote them)')
    }
}

Describe 'Get-KitPwshBlockLine' {
    It 'loads kit.ps1 from ps-signed with sign on, from ps without' {
        (Get-KitPwshBlockLine -Blocks $script:blocks.kit_blocks -Sign $true) -join "`n" | Should -Match 'ps-signed/kit\.ps1'
        (Get-KitPwshBlockLine -Blocks $script:blocks.kit_blocks -Sign $false) -join "`n" | Should -Match 'ps/kit\.ps1'
        (Get-KitPwshBlockLine -Blocks $script:blocks.kit_blocks -Sign $false) -join "`n" | Should -Not -Match 'ps-signed'
    }
}

Describe 'kitx sign with a certificate' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=wiscokit test signing' -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddDays(1)
        $script:src = Join-Path $script:dir 'ps'
        $script:dst = Join-Path $script:dir 'ps-signed'
        NewFile "Write-Output 'kit'`n" 'kit.ps1' $script:src | Out-Null
        NewFile "Write-Output 'keys'`n" 'keys.generated.ps1' $script:src | Out-Null
        function script:Manifest { Get-Content -Raw (Join-Path $script:dst 'manifest.json') | ConvertFrom-Json -AsHashtable }
    }
    AfterAll { if ($script:cert) { Remove-Item "Cert:\CurrentUser\My\$($script:cert.Thumbprint)" -Force } }

    It 'signs a copy of each file and keeps the manifest' {
        $out = Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert
        $out | Should -Be @('signed keys.generated.ps1 (no signed copy)', 'signed kit.ps1 (no signed copy)')
        (Get-KitSignatureState (Join-Path $script:dst 'kit.ps1')).Thumbprint | Should -Be $script:cert.Thumbprint
        (Manifest)['kit.ps1'].thumbprint | Should -Be $script:cert.Thumbprint
        (Manifest)['kit.ps1'].source_sha256 | Should -Be (Get-FileHash (Join-Path $script:src 'kit.ps1')).Hash.ToLowerInvariant()
        [IO.File]::ReadAllText((Join-Path $script:src 'kit.ps1')) | Should -Not -Match 'SIG # Begin'
    }
    It 'leaves an unchanged source alone: the manifest keeps its time' {
        $at = (Manifest)['kit.ps1'].signed_at
        $out = Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert
        @($out).Count | Should -Be 0
        (Manifest)['kit.ps1'].signed_at | Should -Be $at
        @(Test-KitSigned -Source $script:src -Dest $script:dst | Where-Object Kind -ne 'untrusted').Count | Should -Be 0
    }
    It 'signs a changed source again, and only that one' {
        $before = (Manifest)['keys.generated.ps1'].signed_at
        @(Test-KitSigned -Source $script:src -Dest $script:dst | Where-Object Kind -ne 'untrusted').Count | Should -Be 0
        Add-Content (Join-Path $script:src 'kit.ps1') "Write-Output 'more'"
        (Test-KitSigned -Source $script:src -Dest $script:dst | Where-Object Kind -eq 'stale').Name | Should -Be 'kit.ps1'
        Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert -Dry | Should -Be @('would sign kit.ps1 (its source changed)')
        Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert | Should -Be @('signed kit.ps1 (its source changed)')
        (Manifest)['keys.generated.ps1'].signed_at | Should -Be $before
    }
    It 'finds a byte changed in a signed copy' {
        $c = Join-Path $script:dst 'keys.generated.ps1'
        $t = [IO.File]::ReadAllText($c); [IO.File]::WriteAllText($c, $t.Replace("'keys'", "'KEYS'"))
        $p = @(Test-KitSigned -Source $script:src -Dest $script:dst | Where-Object Kind -ne 'untrusted')
        $p.Kind | Should -Be 'broken'
        $p.Name | Should -Be 'keys.generated.ps1'
        Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert | Should -Be @('signed keys.generated.ps1 (the copy is broken)')
    }
    It 'takes out a copy whose source is gone' {
        Remove-Item (Join-Path $script:src 'keys.generated.ps1')
        (Test-KitSigned -Source $script:src -Dest $script:dst | Where-Object Kind -eq 'stale').Name | Should -Be 'keys.generated.ps1'
        Invoke-KitSign -Source $script:src -Dest $script:dst -Certificate $script:cert | Should -Be @('removed keys.generated.ps1 (its source is gone)')
        (Manifest).ContainsKey('keys.generated.ps1') | Should -BeFalse
    }
    It 'finds a signed profile edited by one appended line' {
        $p = NewFile "# BEGIN wiscokit`n. kit`n# END wiscokit`n" 'profile.ps1' (Join-Path $script:dir 'profile')
        Test-KitProfileSigned $p | ForEach-Object Kind | Should -Be 'unsigned'
        Invoke-KitSignProfile -Path $p -Certificate $script:cert
        @(Test-KitProfileSigned $p | Where-Object Kind -ne 'untrusted').Count | Should -Be 0
        Add-Content $p 'Set-Alias x y'
        (Test-KitProfileSigned $p).Kind | Should -Be 'broken'
    }
    It 'leaves a signed profile with no signature when the profile script edits it, and says so' {
        $p = NewFile "Write-Output mine`n" 'profile2.ps1' (Join-Path $script:dir 'profile')
        Invoke-KitSignProfile -Path $p -Certificate $script:cert
        Test-KitSignatureBlock $p | Should -BeTrue
        $lines = Set-KitProfileBlock -Path $p -Lines @('. kit')
        $lines[0] | Should -Match 'kitx sign --profile'
        Test-KitSignatureBlock $p | Should -BeFalse
        (Get-KitSignatureState $p).State | Should -Be 'unsigned'
        [IO.File]::ReadAllText($p) | Should -BeExactly "Write-Output mine`n# BEGIN wiscokit`n. kit`n# END wiscokit`n"
    }
}

Describe 'kitx sign, the command' {
    It 'says how many certificates it found, with no certificate in a store of its own' -Skip:(-not $IsWindows) {
        # a user with no code-signing certificate: an empty list stands in for the store
        { Select-KitSignCert -Certificates @() } | Should -Throw "0 code-signing certificates with a key in the user's store"
    }
    It 'prints its usage' {
        $out = & pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') sign --help
        $LASTEXITCODE | Should -Be 0
        $out -join "`n" | Should -Match 'usage: kitx sign'
    }
    It 'refuses an unknown option with exit 2' {
        & pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') sign --nope 2>$null
        $LASTEXITCODE | Should -Be 2
    }
    It 'exits 1 with one line where there is no certificate store' -Skip:$IsWindows {
        $err = & pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') sign 2>&1
        $LASTEXITCODE | Should -Be 1
        ($err -join "`n") | Should -Match "^kitx: sign: the certificate store is Windows's"
    }
}
