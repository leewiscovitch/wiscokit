BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:block = Join-Path $script:root 'tools/kitx/Block.psm1'
    Import-Module $script:block -Force
    $script:dir = Join-Path ([IO.Path]::GetTempPath()) "block-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:dir | Out-Null
    $script:fixtures = Join-Path $PSScriptRoot 'fixtures/homes'
    function script:NewFile([string]$Text, [Text.Encoding]$Encoding = (New-Object Text.UTF8Encoding $false)) {
        $f = Join-Path $script:dir ([guid]::NewGuid().ToString() + '.txt')
        [IO.File]::WriteAllBytes($f, [byte[]]($Encoding.GetPreamble() + $Encoding.GetBytes($Text)))
        $f
    }
    function script:Text([string]$Path) { [IO.File]::ReadAllText($Path) }
    function script:Hash([string]$Path) { (Get-FileHash -Algorithm SHA256 $Path).Hash }
    # Stop-Kit ends the process, so a damaged file is edited by a child pwsh.
    function script:InChild([string]$Path) {
        $cmd = "Import-Module '$($script:block)'; Set-KitBlock -Path '$Path' -Lines @('x') | Out-Null"
        $out = & pwsh -NoProfile -Command $cmd 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:dir }

Describe 'Set-KitBlock' {
    It 'adds the block at the end of a file with no marks' {
        $f = NewFile "a`nb`n"
        Set-KitBlock -Path $f -Lines @('one', 'two') | Should -BeTrue
        Text $f | Should -BeExactly "a`nb`n# BEGIN wiscokit`none`ntwo`n# END wiscokit`n"
    }
    It 'adds a line end before the block when the last line has none' {
        $f = NewFile 'a'
        Set-KitBlock -Path $f -Lines @('one') | Out-Null
        Text $f | Should -BeExactly "a`n# BEGIN wiscokit`none`n# END wiscokit`n"
    }
    It 'adds the block at the top with -Where Top' {
        $f = NewFile "Host a`n  User b`n"
        Set-KitBlock -Path $f -Lines @('Include config.d/*.conf') -Where Top | Should -BeTrue
        Text $f | Should -BeExactly "# BEGIN wiscokit`nInclude config.d/*.conf`n# END wiscokit`nHost a`n  User b`n"
    }
    It 'creates a missing file and its folder' {
        $f = Join-Path $script:dir 'new/sub/profile.ps1'
        Set-KitBlock -Path $f -Lines @('x') | Should -BeTrue
        Text $f | Should -BeExactly "# BEGIN wiscokit`nx`n# END wiscokit`n"
    }
    It 'returns $false and leaves the bytes on a second call with the same lines' {
        $f = NewFile "a`n"
        Set-KitBlock -Path $f -Lines @('one') | Out-Null
        $h = Hash $f
        Set-KitBlock -Path $f -Lines @('one') | Should -BeFalse
        Hash $f | Should -Be $h
    }
    It 'replaces only the text between the marks; foreign text stays byte for byte' {
        $before = "first`r`n  odd   spacing`t`n# BEGIN wiscokit`nold`n# END wiscokit`nlast line, no end"
        $f = NewFile $before
        Set-KitBlock -Path $f -Lines @('new') | Should -BeTrue
        Text $f | Should -BeExactly "first`r`n  odd   spacing`t`n# BEGIN wiscokit`r`nnew`r`n# END wiscokit`r`nlast line, no end"
    }
    It 'fills empty marks written by someone else in place, not at the end' {
        $f = NewFile "a`n# BEGIN wiscokit`n# END wiscokit`n# BEGIN other`nz`n# END other`n"
        Set-KitBlock -Path $f -Lines @('k') | Should -BeTrue
        Text $f | Should -BeExactly "a`n# BEGIN wiscokit`nk`n# END wiscokit`n# BEGIN other`nz`n# END other`n"
    }
    It 'keeps CRLF line ends' {
        $f = NewFile "a`r`nb`r`n"
        Set-KitBlock -Path $f -Lines @('one') | Out-Null
        Text $f | Should -BeExactly "a`r`nb`r`n# BEGIN wiscokit`r`none`r`n# END wiscokit`r`n"
    }
    It 'keeps a UTF-8 mark (BOM)' {
        $f = NewFile "é`n" (New-Object Text.UTF8Encoding $true)
        Set-KitBlock -Path $f -Lines @('one') -Where Top | Out-Null
        $b = [IO.File]::ReadAllBytes($f)
        $b[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        [Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) | Should -BeExactly "# BEGIN wiscokit`none`n# END wiscokit`né`n"
    }
    It 'keeps a UTF-16 LE file with CRLF UTF-16 LE, every other byte the same (Review Focus 1)' {
        $src = Join-Path $script:fixtures 'utf16-profile/profile.ps1'
        $f = Join-Path $script:dir 'utf16.ps1'; Copy-Item $src $f
        $old = [IO.File]::ReadAllBytes($f)
        Set-KitBlock -Path $f -Lines @('. kit.ps1') | Should -BeTrue
        $new = [IO.File]::ReadAllBytes($f)
        $new[0..1] | Should -Be @(0xFF, 0xFE)
        $add = [Text.Encoding]::Unicode.GetBytes("# BEGIN wiscokit`r`n. kit.ps1`r`n# END wiscokit`r`n")
        $new.Length | Should -Be ($old.Length + $add.Length)
        [Linq.Enumerable]::SequenceEqual([byte[]]$new[0..($old.Length - 1)], [byte[]]$old) | Should -BeTrue
        Set-KitBlock -Path $f -Lines @('. kit.ps1') | Should -BeFalse
    }
    It 'keeps bytes that are not UTF-8 (an ANSI file of Windows PowerShell 5.1)' {
        $f = Join-Path $script:dir 'ansi.ps1'
        [IO.File]::WriteAllBytes($f, [byte[]](0x23, 0x20, 0xE9, 0x0D, 0x0A))   # "# e-acute" in code page 1252, CRLF
        Set-KitBlock -Path $f -Lines @('x') | Out-Null
        $b = [IO.File]::ReadAllBytes($f)
        $b[0..4] | Should -Be @(0x23, 0x20, 0xE9, 0x0D, 0x0A)
    }
    It 'stops on <Name> with exit 1, the file unchanged (Review Focus 2)' -ForEach @(
        @{ Name = 'BEGIN without END'; Text = "a`n# BEGIN wiscokit`nb`n"; Want = 'BEGIN without END' }
        @{ Name = 'END without BEGIN'; Text = "a`n# END wiscokit`n"; Want = 'END without BEGIN' }
        @{ Name = 'two pairs'; Text = "# BEGIN wiscokit`n# END wiscokit`n# BEGIN wiscokit`n# END wiscokit`n"; Want = '2 BEGIN and 2 END marks' }
        @{ Name = 'END before BEGIN'; Text = "# END wiscokit`n# BEGIN wiscokit`n"; Want = 'END before BEGIN' }
        @{ Name = "marks inside another tool's block"; Text = "# BEGIN ANSIBLE MANAGED BLOCK`n# BEGIN wiscokit`n# END wiscokit`n# END ANSIBLE MANAGED BLOCK`n"; Want = "inside the block 'ANSIBLE MANAGED BLOCK'" }
        @{ Name = 'marks inside a conda-style block'; Text = "# >>> conda initialize >>>`n# BEGIN wiscokit`n# END wiscokit`n# <<< conda initialize <<<`n"; Want = "inside the block 'conda initialize'" }
        @{ Name = 'marks across another block'; Text = "# BEGIN wiscokit`n# BEGIN other`n# END wiscokit`n# END other`n"; Want = "across the block 'other'" }
    ) {
        $f = NewFile $Text
        $h = Hash $f
        $r = InChild $f
        $r.Code | Should -Be 1
        $r.Out | Should -BeExactly "kitx: edit ${f}: the marks are damaged: $Want"
        Hash $f | Should -Be $h
    }
    It 'stops on the damaged-marks fixture home' {
        $f = Join-Path $script:dir 'damaged.bashrc'
        Copy-Item (Join-Path $script:fixtures 'damaged-marks/.bashrc') $f
        (InChild $f).Code | Should -Be 1
    }
}

Describe 'Get-KitBlock and Remove-KitBlock' {
    It 'reads the lines between the marks, $null with none' {
        Get-KitBlock (NewFile "a`r`n# BEGIN wiscokit`r`nx`r`ny`r`n# END wiscokit`r`n") | Should -Be @('x', 'y')
        Get-KitBlock (NewFile "a`n") | Should -BeNullOrEmpty
    }
    It 'removes the block and its marks, the rest unchanged' {
        $f = NewFile "a`n# BEGIN wiscokit`nx`n# END wiscokit`nb`n"
        Remove-KitBlock $f | Should -BeTrue
        Text $f | Should -BeExactly "a`nb`n"
        Remove-KitBlock $f | Should -BeFalse
    }
    It 'gives back the original bytes after Set then Remove' {
        $f = Join-Path $script:dir 'roundtrip.bashrc'
        Copy-Item (Join-Path $script:fixtures 'foreign-blocks/.bashrc') $f
        $h = Hash $f
        Set-KitBlock $f @('x') | Out-Null
        Remove-KitBlock $f | Out-Null
        Hash $f | Should -Be $h
    }
}
