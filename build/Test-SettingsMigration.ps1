<#
.SYNOPSIS
    Check the one-time copy of user settings from HKCU\Software\7-ZSTar to
    HKCU\Software\7zSTAR (CPP/7zip/UI/Common/ZStarMigrate.h).

.DESCRIPTION
    Compiles build\ZStarMigrateDriver.cpp - which includes the real header, not
    a copy of its logic - and runs it against a scratch key under HKCU, so the
    user's own settings are never read or written. The scratch key is removed
    afterwards, also on failure.

    Needs the same Visual Studio Build Tools as build\Build.ps1. It compiles,
    so on a machine with a one-compile-at-a-time rule it counts as a build.

    Exit 0 when every check passes, 1 otherwise.

.EXAMPLE
    pwsh build\Test-SettingsMigration.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$selfDir = if ($PSCommandPath) { Split-Path -Parent $PSCommandPath }
           elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path }
           else { (Get-Location).Path }
$driverSrc = Join-Path $selfDir 'ZStarMigrateDriver.cpp'

$root   = 'Software\7zSTAR-migration-test'
$rootPs = "Registry::HKEY_CURRENT_USER\$root"
$old    = "$rootPs\Software\7-ZSTar"
$new    = "$rootPs\Software\7zSTAR"

# --- compile ----------------------------------------------------------------
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found: $vswhere" }
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) { throw 'No Visual Studio installation with MSVC found' }
$vcvars = Join-Path $vsPath 'VC\Auxiliary\Build\vcvarsall.bat'
$work = Join-Path ([IO.Path]::GetTempPath()) ('7zstar-migrate-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$exe = Join-Path $work 'driver.exe'
# Through a .cmd file rather than cmd /c: the quoted paths with spaces survive
# exactly one parser that way, instead of PowerShell's and cmd's both.
$bat = Join-Path $work 'compile.cmd'
Set-Content -LiteralPath $bat -Encoding ascii -Value @(
    '@echo off',
    "call `"$vcvars`" x64 >nul",
    "cd /d `"$work`"",
    "cl /nologo /W4 /WX /EHsc /DUNICODE /D_UNICODE /Fe`"$exe`" `"$driverSrc`" advapi32.lib"
)
$out = & cmd.exe /c $bat 2>&1
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) {
    $out | ForEach-Object { "  $_" }
    throw "compiling the driver failed (exit $LASTEXITCODE)"
}

# --- helpers ----------------------------------------------------------------
$script:failed = 0
$script:passed = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if ($ok) { $script:passed++; "  PASS  $name" }
    else     { $script:failed++; "  FAIL  $name $detail" }
}
function Get-Val([string]$key, [string]$name) {
    $p = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    if ($null -eq $p) { return $null }
    $prop = $p.PSObject.Properties[$name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}
function Invoke-Driver {
    $r = & $exe $root
    if ($LASTEXITCODE -ne 0) { throw "driver exit $LASTEXITCODE" }
    return ($r | Select-Object -Last 1).Trim()
}
function Reset-Root {
    if (Test-Path -LiteralPath $rootPs) { Remove-Item -LiteralPath $rootPs -Recurse -Force }
    New-Item -Path $rootPs -Force | Out-Null
}

try {
    # --- 1. a 26.05.1 user upgrading with the per-user MSI ------------------
    "1. old settings, new key holding only what the per-user MSI wrote"
    Reset-Root
    New-Item -Path "$old\FM" -Force | Out-Null
    New-Item -Path "$old\Options" -Force | Out-Null
    New-Item -Path "$old\Compression\Options\7z" -Force | Out-Null
    New-Item -Path "$old\Capabilities\FileAssociations" -Force | Out-Null
    Set-ItemProperty -LiteralPath $old -Name Lang -Value 'ja'
    Set-ItemProperty -LiteralPath $old -Name Path -Value 'C:\old\7-ZSTar\'
    Set-ItemProperty -LiteralPath $old -Name Path64 -Value 'C:\old\7-ZSTar\'
    New-ItemProperty -LiteralPath "$old\FM" -Name ListMode -PropertyType DWord -Value 3 | Out-Null
    New-ItemProperty -LiteralPath "$old\FM" -Name Columns -PropertyType Binary -Value ([byte[]](1,2,3,4,5)) | Out-Null
    New-ItemProperty -LiteralPath "$old\FM" -Name FolderHistory -PropertyType MultiString -Value @('C:\a', 'D:\b') | Out-Null
    New-ItemProperty -LiteralPath "$old\Options" -Name ContextMenu -PropertyType DWord -Value 0x1234 | Out-Null
    New-ItemProperty -LiteralPath "$old\Compression\Options\7z" -Name Level -PropertyType DWord -Value 9 | Out-Null
    Set-ItemProperty -LiteralPath "$old\Capabilities\FileAssociations" -Name '.7z' -Value '7-ZSTar.7z'
    New-Item -Path "$new\FM" -Force | Out-Null
    Set-ItemProperty -LiteralPath $new -Name Path -Value 'C:\new\7zSTAR\'
    New-ItemProperty -LiteralPath "$new\FM" -Name ListMode -PropertyType DWord -Value 1 | Out-Null

    $r = Invoke-Driver
    Check 'driver reports a copy' ($r -eq 'copied') "(got '$r')"
    Check 'top-level value copied (Lang)' ((Get-Val $new 'Lang') -eq 'ja')
    Check "the MSI's Path is not overwritten" ((Get-Val $new 'Path') -eq 'C:\new\7zSTAR\') "(got '$(Get-Val $new 'Path')')"
    Check 'Path64 is not copied' ($null -eq (Get-Val $new 'Path64'))
    Check 'Capabilities is not copied' (-not (Test-Path -LiteralPath "$new\Capabilities"))
    Check 'an existing value is not overwritten (FM\ListMode)' ((Get-Val "$new\FM" 'ListMode') -eq 1) "(got '$(Get-Val "$new\FM" 'ListMode')')"
    $cols = Get-Val "$new\FM" 'Columns'
    Check 'REG_BINARY copied byte for byte' ($null -ne $cols -and (($cols -join ',') -eq '1,2,3,4,5'))
    $hist = Get-Val "$new\FM" 'FolderHistory'
    Check 'REG_MULTI_SZ copied' ($null -ne $hist -and (($hist -join '|') -eq 'C:\a|D:\b'))
    Check 'REG_DWORD in a sibling key copied (Options\ContextMenu)' ((Get-Val "$new\Options" 'ContextMenu') -eq 0x1234)
    Check 'nested key copied (Compression\Options\7z\Level)' ((Get-Val "$new\Compression\Options\7z" 'Level') -eq 9)
    Check 'MigratedFrom written' ((Get-Val $new 'MigratedFrom') -eq '7-ZSTar')
    Check 'old key left in place' ((Get-Val $old 'Lang') -eq 'ja' -and (Test-Path -LiteralPath "$old\Capabilities"))

    # --- 2. second run does nothing ----------------------------------------
    "2. a second run, after the user has changed a migrated setting"
    Set-ItemProperty -LiteralPath $new -Name Lang -Value 'de'
    Remove-ItemProperty -LiteralPath "$new\Options" -Name ContextMenu
    $r = Invoke-Driver
    Check 'driver skips' ($r -eq 'skipped') "(got '$r')"
    Check "the user's change survives" ((Get-Val $new 'Lang') -eq 'de')
    Check 'a value deleted since is not brought back' ($null -eq (Get-Val "$new\Options" 'ContextMenu'))

    # --- 3. nobody ever ran 7-ZSTar ----------------------------------------
    "3. no old key"
    Reset-Root
    $r = Invoke-Driver
    Check 'driver skips' ($r -eq 'skipped') "(got '$r')"
    Check 'new key not created' (-not (Test-Path -LiteralPath $new))

    # --- 4. per-machine upgrade: no new key yet -----------------------------
    "4. old settings, no new key at all"
    Reset-Root
    New-Item -Path "$old\FM" -Force | Out-Null
    New-ItemProperty -LiteralPath "$old\FM" -Name ListMode -PropertyType DWord -Value 2 | Out-Null
    $r = Invoke-Driver
    Check 'driver reports a copy' ($r -eq 'copied') "(got '$r')"
    Check 'FM\ListMode copied' ((Get-Val "$new\FM" 'ListMode') -eq 2)
    Check 'no Path appears' ($null -eq (Get-Val $new 'Path'))

    # --- 5. a copy that fails is retried next time -------------------------
    # An old subkey this account may not read stands in for any failed call.
    "5. one old subkey unreadable, then readable again"
    Reset-Root
    New-Item -Path "$old\FM" -Force | Out-Null
    New-Item -Path "$old\Options" -Force | Out-Null
    New-ItemProperty -LiteralPath "$old\FM" -Name ListMode -PropertyType DWord -Value 2 | Out-Null
    New-ItemProperty -LiteralPath "$old\Options" -Name ContextMenu -PropertyType DWord -Value 7 | Out-Null
    # Deny only what KEY_READ needs to open it, not ReadPermissions: denying
    # that too (as 'ReadKey' does) stops the ACL being read back, and the
    # scratch key could then not be cleaned up. The owner keeps WRITE_DAC.
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $deny = New-Object Security.AccessControl.RegistryAccessRule($me, 'QueryValues, EnumerateSubKeys', 'Deny')
    $optRel = "$root\Software\7-ZSTar\Options"
    $perm = [Security.AccessControl.RegistryRights]'ChangePermissions, ReadPermissions'
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($optRel, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $perm)
    $acl = $k.GetAccessControl(); $acl.AddAccessRule($deny); $k.SetAccessControl($acl); $k.Close()
    try {
        $r = Invoke-Driver
    } finally {
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($optRel, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $perm)
        $acl = $k.GetAccessControl(); $null = $acl.RemoveAccessRule($deny); $k.SetAccessControl($acl); $k.Close()
    }
    Check 'driver reports an incomplete copy' ($r -eq 'incomplete') "(got '$r')"
    Check 'no MigratedFrom after a failure' ($null -eq (Get-Val $new 'MigratedFrom'))
    Check 'what could be copied was (FM\ListMode)' ((Get-Val "$new\FM" 'ListMode') -eq 2)
    $r = Invoke-Driver
    Check 'next run reports a copy' ($r -eq 'copied') "(got '$r')"
    Check 'the missing part arrived (Options\ContextMenu)' ((Get-Val "$new\Options" 'ContextMenu') -eq 7)
    Check 'MigratedFrom written once complete' ((Get-Val $new 'MigratedFrom') -eq '7-ZSTar')
} finally {
    if (Test-Path -LiteralPath $rootPs) { Remove-Item -LiteralPath $rootPs -Recurse -Force }
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

""
"$($script:passed) passed, $($script:failed) failed"
if ($script:failed) { exit 1 }
exit 0
