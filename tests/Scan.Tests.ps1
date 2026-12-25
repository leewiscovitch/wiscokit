BeforeAll {
    $root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $root 'tools/kitx/Scan.psm1') -Force
    $script:dir = Join-Path ([IO.Path]::GetTempPath()) "scan-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:dir | Out-Null
    function script:Scan-Line([string]$Line) {
        $f = Join-Path $script:dir ([guid]::NewGuid().ToString() + '.txt')
        Set-Content -LiteralPath $f -Value $Line
        @(Invoke-KitScan -Paths $f)
    }
    $env:KIT_PRIVATE_PATTERNS = Join-Path $script:dir 'none'
}
AfterAll { Remove-Item -Recurse -Force $script:dir; Remove-Item Env:KIT_PRIVATE_PATTERNS -ErrorAction SilentlyContinue }

Describe 'Invoke-KitScan' {
    It 'passes a clean file' { (Scan-Line 'just text, version 1.2.3.4') | Should -BeNullOrEmpty }
    It 'hits <_>' -ForEach @('host 10.1.2.3', 'ip 192.168.0.4', 'ip 172.16.5.6', 'v6 fd00::1', 'mail someone@corp.example', '-----BEGIN OPENSSH PRIVATE KEY-----') {  # kit-scan:ok
        (Scan-Line $_).Count | Should -BeGreaterThan 0
    }
    It 'passes <_>' -ForEach @('user@example.com', 'noreply@anthropic.com', 'lee@wiscovitch.org', 'wiscokit', 'git@github-wiscokit:leewiscovitch/wiscokit.git', '8.8.8.8') {
        (Scan-Line $_) | Should -BeNullOrEmpty
    }
    It 'hits a private pattern and never prints it' {
        $pf = Join-Path $script:dir 'pp'
        Set-Content $pf @('# comment', 'secretword')
        $env:KIT_PRIVATE_PATTERNS = $pf
        try { $h = Scan-Line 'has secretword in it' } finally { $env:KIT_PRIVATE_PATTERNS = Join-Path $script:dir 'none' }
        $h.Count | Should -Be 1
        $h[0].Pattern | Should -Be '<private pattern 1>'
        ($h | Out-String) | Should -Not -Match 'secretword'
    }
    It 'skips binary files' {
        $f = Join-Path $script:dir 'b.bin'
        [IO.File]::WriteAllBytes($f, [byte[]](0, 1, 2) + [Text.Encoding]::ASCII.GetBytes('10.1.2.3'))  # kit-scan:ok
        @(Invoke-KitScan -Paths $f) | Should -BeNullOrEmpty
    }
    It 'reads commit messages' {
        $r = Join-Path $script:dir 'repo'
        New-Item -ItemType Directory $r | Out-Null
        Push-Location $r
        try {
            git init -q .; git config user.email a@example.com; git config user.name a
            git commit -q --allow-empty -m 'clean'
            git commit -q --allow-empty -m 'moved to 10.9.9.9'  # kit-scan:ok
            $h = @(Invoke-KitScan -Messages 'HEAD~1..HEAD')
            $h.Count | Should -Be 1
        } finally { Pop-Location }
    }
}
