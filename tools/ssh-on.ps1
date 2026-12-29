# Turns on remote access over SSH on a fresh Windows 10 or 11, reachable from its own network only.
# In PowerShell as administrator:
#   irm https://github.com/leewiscovitch/wiscokit/raw/main/tools/ssh-on.ps1 | iex
# With a public key put in at once:
#   & ([scriptblock]::Create((irm https://github.com/leewiscovitch/wiscokit/raw/main/tools/ssh-on.ps1))) -Key '<line>'
# Safe to run again. ASCII only, no exit: Windows PowerShell 5.1 runs this text inside the open window.
param([string]$Key)

function Enable-KitSsh {
    [CmdletBinding()]
    param([string]$Key)
    $ErrorActionPreference = 'Stop'

    $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'SSH was not turned on: this window is not an administrator''s. Right-click Start, Terminal (Admin), and run it again.'
    }
    if ($Key -and $Key -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-\S+|sk-\S+) [A-Za-z0-9+/]+=*( .*)?$') {
        throw 'SSH was not turned on: -Key is not one line of a public key.'
    }

    if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
        Write-Host 'Installing the SSH server from Windows Update (a few minutes)...'
        $got = Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0'
        if ($got.RestartNeeded) { throw 'The SSH server needs a restart first. Restart, then run this again.' }
    }

    # The firewall comes before the service: Windows' own rule lets any address in
    Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Disable-NetFirewallRule
    if (-not (Get-NetFirewallRule -Name 'kitx-ssh-on' -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -Name 'kitx-ssh-on' -DisplayName 'SSH from the local network (ssh-on)' -Direction Inbound `
            -Protocol TCP -LocalPort 22 -RemoteAddress LocalSubnet -Profile Any -Action Allow | Out-Null
    }

    # The first start makes the host keys and C:\ProgramData\ssh
    Set-Service sshd -StartupType Automatic
    Start-Service sshd

    $reg = 'HKLM:\SOFTWARE\OpenSSH'
    if (-not (Test-Path $reg)) { New-Item $reg | Out-Null }
    New-ItemProperty $reg -Name DefaultShell -PropertyType String -Force `
        -Value "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" | Out-Null

    if ($Key) {
        # sshd reads this file for administrators, and only while nobody else may write it (SIDs: any language)
        $file = "$env:ProgramData\ssh\administrators_authorized_keys"
        $lines = @(Get-Content $file -ErrorAction SilentlyContinue | Where-Object { $_ })
        if ($lines -notcontains $Key) { Set-Content $file -Encoding ascii -Value ($lines + $Key) }
        icacls.exe $file /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "The key was not made safe to use: icacls ended with $LASTEXITCODE." }
    }

    $print = & "$env:SystemRoot\System32\OpenSSH\ssh-keygen.exe" -lf "$env:ProgramData\ssh\ssh_host_ed25519_key.pub"
    Write-Host "`nSSH is on.`n"
    Write-Host "  name         $([Net.Dns]::GetHostName())"
    Write-Host "  account      $env:USERNAME"
    Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' } |
        ForEach-Object { Write-Host "  address      $($_.IPAddress)  ($($_.InterfaceAlias))" }
    Write-Host "  fingerprint  $print`n"
}

Enable-KitSsh -Key $Key
