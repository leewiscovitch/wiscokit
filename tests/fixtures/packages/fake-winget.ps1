# A stand-in for winget in tests (KIT_WINGET): the installed ids live in $env:FAKE_WINGET_STATE (one a line).
# FAKE_WINGET_CONFIGURE: 'ok' installs every id of the file, 'policy' refuses as a policy does, 'off' as a fresh
# machine does. FAKE_WINGET_FAIL: an id whose install (or uninstall) fails. FAKE_WINGET_DIR: the folder an
# uninstall removes (the package's own place).
$state = $env:FAKE_WINGET_STATE
$have = @(if (Test-Path $state) { Get-Content $state | Where-Object { $_ } })
switch ($args[0]) {
    'export' {
        $o = $args[[array]::IndexOf($args, '-o') + 1]
        @{ Sources = @(@{ Packages = @($have | ForEach-Object { @{ PackageIdentifier = $_ } }) }) } | ConvertTo-Json -Depth 5 | Set-Content $o
        exit 0
    }
    'configure' {
        switch ($env:FAKE_WINGET_CONFIGURE) {
            'policy' { 'This operation is disabled by Group Policy : Enable Windows Package Manager Configuration'; exit -1978335231 }
            'off' { 'Configuration is not enabled. Run `winget configure --enable` to enable it.'; exit -1978335127 }
            default {
                $f = $args[[array]::IndexOf($args, '-f') + 1]
                $ids = foreach ($l in Get-Content $f) { if ($l -match '^\s+id:\s*(\S+)') { $Matches[1] } }
                $ids | Where-Object { $_ -ne $env:FAKE_WINGET_FAIL } | Add-Content $state
                if ($env:FAKE_WINGET_FAIL) { 'Some of the configuration units failed while testing their state.'; exit -1978286075 }
                exit 0
            }
        }
    }
    'list' {
        $id = $args[[array]::IndexOf($args, '--id') + 1]
        if ($id -in $have) { 'Name    Id    Version'; "Package $id 1.0"; exit 0 }
        'No installed package found matching input criteria.'; exit -1978335212
    }
    'uninstall' {
        $id = $args[[array]::IndexOf($args, '--id') + 1]
        if ($id -eq $env:FAKE_WINGET_FAIL) { 'Uninstall failed with exit code: 1603'; exit -1978335226 }
        Set-Content $state -Value @($have | Where-Object { $_ -ne $id })
        if ($env:FAKE_WINGET_DIR) { Remove-Item -Recurse -Force $env:FAKE_WINGET_DIR -ErrorAction SilentlyContinue }
        'Successfully uninstalled'; exit 0
    }
    'install' {
        $id = $args[[array]::IndexOf($args, '--id') + 1]
        if ($id -eq $env:FAKE_WINGET_FAIL) { 'Installer failed with exit code: 1603'; exit -1978335226 }
        Add-Content $state $id; 'Successfully installed'; exit 0
    }
}
exit 1
