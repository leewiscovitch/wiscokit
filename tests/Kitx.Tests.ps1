BeforeAll {
    $script:kitx = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools/kitx.ps1'
    function script:Run([string[]]$A) {
        $out = & pwsh -NoProfile -File $script:kitx @A 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}
Describe 'kitx' {
    It 'prints usage with --help' { $r = Run '--help'; $r.Code | Should -Be 0; $r.Out | Should -Match 'usage: kitx' }
    It 'refuses an unknown command with exit 2' {
        $r = Run 'nope'; $r.Code | Should -Be 2
        $r.Out | Should -Be "kitx: run a command: no command 'nope'"
    }
    It 'scan --help works' { (Run 'scan', '--help').Code | Should -Be 0 }
    It 'scan --self-test passes' { (Run 'scan', '--self-test').Code | Should -Be 0 }
    It 'scan exits 1 on a hit' {
        $f = Join-Path ([IO.Path]::GetTempPath()) "k-$([guid]::NewGuid()).txt"
        Set-Content $f 'x 10.0.0.1'  # kit-scan:ok
        try { $r = Run 'scan', $f; $r.Code | Should -Be 1; $r.Out | Should -Match ':1: private IPv4' }
        finally { Remove-Item $f }
    }
    It 'scan --messages without a range is a wrong use' { (Run 'scan', '--messages').Code | Should -Be 2 }
}
