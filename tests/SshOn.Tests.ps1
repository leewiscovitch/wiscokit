BeforeAll {
    $script:file = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools/ssh-on.ps1'
    $script:text = Get-Content $script:file -Raw
}
Describe 'ssh-on.ps1' {
    It 'parses and is ASCII, for irm | iex in Windows PowerShell 5.1' {
        $errs = $null
        [void][Management.Automation.Language.Parser]::ParseInput($script:text, [ref]$null, [ref]$errs)
        $errs | Should -BeNullOrEmpty
        $script:text | Should -Not -Match '[^\x00-\x7F]'
    }
    It 'never closes the window it runs in' {
        $tokens = $null
        [void][Management.Automation.Language.Parser]::ParseInput($script:text, [ref]$tokens, [ref]$null)
        @($tokens | Where-Object Kind -EQ 'Exit').Count | Should -Be 0
    }
    It 'opens port 22 to the local network only, and turns the open rule off' {
        $script:text | Should -Match '-RemoteAddress LocalSubnet'
        $script:text | Should -Match "OpenSSH-Server-In-TCP.*\| Disable-NetFirewallRule"
    }
}
