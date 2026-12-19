<#
.SYNOPSIS
    Register (or remove) the sparse MSIX package that puts 7zSTAR in the
    Windows 11 first-level context menu.

.DESCRIPTION
    Installed next to the program and driven by the MSI's custom actions. It can
    also be run by hand - to repair the integration for a second user account,
    for instance, since package registration is per user and the MSI only ever
    runs it for whoever installed.

    The package is unsigned: its publisher carries the unsigned-package OID
    (learn.microsoft.com/windows/msix/package/unsigned-package), so there is
    no certificate to trust. Six steps, which combine, and run in this order
    whatever order they are written in:

      -RemoveOldCerts
                    drop the certificates earlier builds trusted: 7-ZSTar
                    26.05.1's (CN=7-ZSTar project) and the self-signed
                    CN=7zSTAR project of 26.06.1 test builds, from
                    LocalMachine\TrustedPeople (needs elevation) and from the
                    running account's own CurrentUser\TrustedPeople. The MSI
                    runs it as SYSTEM, so there it clears LocalMachine only;
                    the installing user's own copies are removed by -Register,
                    which runs as that user.
      -Stage        Add-AppxPackage -AllowUnsigned -ExternalLocation <install
                    folder> -Stage: puts the package on the machine without
                    registering it for anyone. Needs elevation - Windows
                    accepts an unsigned package with executable content only
                    from an elevated caller (0x80073D2B otherwise; measured
                    2026-12-18 on Windows 11 26300). The per-machine install
                    runs it as SYSTEM.
      -Register     register the staged package for this user
                    (Add-AppxPackage -RegisterByFamilyName), which works
                    unelevated - the install's impersonated action is not
                    elevated when msiexec was started unelevated and went
                    through UAC (measured: medium integrity). Not staged, it
                    falls back to the .msix, which needs elevation. An older
                    7zSTAR package with another publisher - a signed test
                    build - is removed first.
                    Then switches 7zSTAR on under Settings > Personalization >
                    Context menu > App extensions, by writing Enabled=1 for
                    the package family - only if no value is there yet, so a
                    user who switched it off keeps it off through repair and
                    upgrade. Windows' default for a new extension is off.
      -Unregister   Remove-AppxPackage. Per user. Leaves the switch alone:
                    an upgrade unregisters too. When this was the last
                    account registered, Windows takes the package off the
                    machine as well (measured 2026-12-19 on Windows 11
                    26300): registering it again then needs -Stage first.
      -ForgetMenuChoice
                    delete that switch. Run only by a real uninstall.
      -Unstage      Remove-AppxPackage -AllUsers: take the package off the
                    machine. Elevated; run only by a real uninstall.

    And one step that is not about the sparse package at all:

      -RemoveAssociations
                    delete this user's 7zSTAR.* ProgIDs and the file-type
                    entries still pointing at them. Tools > Options > System in
                    the file manager writes these, per user. The per-machine
                    MSI's own ProgIDs are in HKLM and out of reach here; the
                    per-user MSI's are in this same HKCU\Software\Classes, so
                    on a per-user install this removes those too. At uninstall
                    that is harmless; run by hand there, it takes 7zSTAR out
                    of Default apps and Open with for every format until the
                    install is repaired. Leaving them behind after an uninstall
                    points every associated extension at a ProgID whose icon
                    and command are a deleted executable, which Explorer draws
                    as a blank icon. Only entries that still name one of our
                    ProgIDs are touched, so an extension handed to another
                    program in the meantime is left alone. So is a ProgID whose
                    open command names a 7zFM.exe outside this install that
                    still exists: another copy of 7zSTAR - a portable one, say
                    - writes the same names, and its associations are not this
                    install's to remove. (When the per-user MSI is uninstalled,
                    Windows Installer deletes the open command of its own
                    ProgIDs - the same names - before this runs, so those are
                    removed whoever wrote them last.)

      -RemoveLegacyAssociations
                    the same cleanup for the ProgIDs of 7-ZSTar 26.05.1 and
                    earlier ("7-ZSTar.*"), which this product was called
                    before. The old MSI deliberately keeps associations on an
                    upgrade, and after the rename they point at the deleted
                    Program Files\7-ZSTar\7zFM.exe: a blank icon for every
                    associated type. The install runs this for the installing
                    user; anything under one of the old install folders counts
                    as the old install's, and a ProgID naming a 7zFM.exe that
                    still exists elsewhere (an old portable copy) is kept.
      -Machine      with either of the two above: work on
                    HKLM\Software\Classes instead of this user's - where the
                    file manager's "all users" column writes. Needs elevation.

    -Status reports what is in place and changes nothing.

    -RemoveOldCerts and -Register also remove what 7-ZSTar 26.05.1 left if it
    is still there: a certificate with the old subject, and a package with the
    old name for this user. The old MSI's own uninstall, which runs during the
    upgrade, normally removes both first; this is the backstop.

    The six sparse-package steps are no-ops below Windows 11 (build 22000):
    older systems have no first-level menu, and the classic shellex
    registration the MSI writes keeps working there unchanged.
    -RemoveAssociations and -Status run on every version, since file
    associations are not a Windows 11 feature.

    Nothing here removes the classic registration. Both are meant to coexist -
    that is what makes the entry survive the "restore classic context menu"
    registry tweak.

    -Register, -Unregister and -ForgetMenuChoice act on the account running
    the script. An administrator's PowerShell opened with another account's
    credentials therefore registers the package for that other account: a
    standard user has an administrator run -Stage once for the machine and
    then runs -Register in their own, unelevated PowerShell.

    Every step logs what it did and its own failure, and returns 1 instead of
    throwing; a failed step does not stop the ones after it, and the exit
    code is the worst of them. Each run starts with a "--- run" line naming
    the steps, the account and its integrity level. The log is
    %TEMP%\7zSTAR-shell-setup.log - except as SYSTEM, which writes a new file
    per run under the Windows directory's Temp (see $LogPath below for why).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Status

    Elevated, once per machine; then, in each account's own unelevated PowerShell:
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Stage
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Register

    Undo for one account; then, elevated, take the package off the machine:
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Unregister -ForgetMenuChoice
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Unstage
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$RemoveOldCerts,
    [switch]$Stage,
    [switch]$Register,
    [switch]$Unregister,
    [switch]$ForgetMenuChoice,
    [switch]$Unstage,
    [switch]$RemoveAssociations,
    [switch]$RemoveLegacyAssociations,
    [switch]$Machine,
    # On with -Machine: keep a ProgID whose program is on a network path or a
    # drive this account cannot see (Test-OtherCopyProgId). Settable alone so
    # that Test-RemoveAssociations.ps1 can exercise it against HKCU.
    [switch]$KeepUnreachable,
    [switch]$Status,

    # Where the program is installed - becomes the package's external location.
    # Resolved from this script's own directory when not given, which is what
    # the MSI custom actions rely on: a deferred custom action cannot expand
    # [INSTALLFOLDER] into its own command line.
    [string]$InstallFolder,
    [string]$MsixPath,

    # Testability hook, not for normal use: which key under HKCU holds the
    # ProgIDs. -RemoveAssociations deletes every 7zSTAR.* ProgID it finds, so
    # it cannot be exercised against the live hive without destroying the
    # user's real associations. Pointing it at a scratch key lets the actual
    # code be tested rather than a copy of it.
    # Constrained because this decides which subtree -RemoveAssociations
    # deletes from: a typo here is a typo with a Remove-Item behind it.
    [ValidatePattern('^Software\\[^\\]')]
    [string]$ClassesRoot = 'Software\Classes'
)

$ErrorActionPreference = 'Stop'

# Who runs this, and - as SYSTEM - no module path from the environment.
# The per-machine MSI's SYSTEM actions get the installing account's TEMP
# (measured), so its other environment variables may reach them as well, and
# PSModulePath decides where PowerShell loads cmdlets from: pinned here,
# before the first cmdlet, to the modules next to powershell.exe. .NET and
# built-in variables only up to this line, for the same reason. Nothing
# outside $PSHOME is needed: the Appx and certificate cmdlets live there.
$Me = [Security.Principal.WindowsIdentity]::GetCurrent()
$IsSystem = $Me.IsSystem
$SystemDir = [Environment]::SystemDirectory
if ($IsSystem) { $env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules') }

# Must match Identity/@Name in sparse\AppxManifest.xml.
$PackageName = '7zSTAR'
# Must match Identity/@Publisher, $UnsignedPublisher in Build-Package.ps1.
# A 7zSTAR package with any other publisher is an older, signed build.
$PackagePublisher = 'CN=7zSTAR project, OID.2.25.311729368913984317654407730594956997722=1'
# Certificates earlier builds put into TrustedPeople: the self-signed one of the
# 26.06.1 test builds (the package was signed until then). Removed, never added;
# goes with the 26.05.1 migration code (MAINTAINING.md Part 3.17).
$OldCertSubject = 'CN=7zSTAR project'
# Where Settings > Personalization > Context menu > App extensions keeps each
# user's switch, one subkey per package family name (measured 2026-12-18 on
# Windows 11 26300 with the redesigned context menu; not documented).
$MenuChoiceRoot = 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\ContextMenu\Preferences\extensions'
# The ProgID prefix the file manager writes when you tick a format under
# Tools > Options > System. Chosen in M1 precisely so that 7zSTAR and
# official 7-Zip ("7-Zip.*") never share one.
$ProgIdPrefix = '7zSTAR.'
# What the same things were called up to 26.05.1, when the product was 7-ZSTar.
# Only exact matches are ever removed. Drop these, -RemoveLegacyAssociations and
# its custom actions together, once 26.05.1 is old enough (MAINTAINING.md Part 3.17).
$LegacyPackageName  = '7-ZSTar'
$LegacyCertSubject  = 'CN=7-ZSTar project'
$LegacyProgIdPrefix = '7-ZSTar.'
# Where 26.05.1 installed. The Program Files folders come from the registry
# values Windows itself sets, not from environment variables, which as SYSTEM
# could be the installing account's: they decide which HKLM associations may
# be deleted. ProgramW6432Dir is the 64-bit folder a 32-bit PowerShell (the
# x86 MSI) would otherwise not see. The per-user folder only as that user:
# as SYSTEM it is nobody's.
$LegacyFolders = @()
foreach ($v in 'ProgramFilesDir', 'ProgramFilesDir (x86)', 'ProgramW6432Dir') {
    $d = [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion', $v, $null)
    if ($d) { $LegacyFolders += [IO.Path]::Combine($d, '7-ZSTar') }
}
if (-not $IsSystem -and $env:LOCALAPPDATA) { $LegacyFolders += [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs\7-ZSTar') }
$LegacyFolders = @($LegacyFolders | Select-Object -Unique)
$Hive         = if ($Machine) { 'HKEY_LOCAL_MACHINE' } else { 'HKEY_CURRENT_USER' }
if ($Machine) { $KeepUnreachable = $true }
$UserClasses  = "Registry::$Hive\$ClassesRoot"
$MinBuild    = 22000

# $PSScriptRoot is not populated while parameter defaults are bound on
# PowerShell 5.1 (measured: empty, which made an earlier version die inside
# Join-Path), so paths are resolved here instead.
# Taken at script scope: inside a function $MyInvocation describes the function,
# and PowerShell 2.0 has no $PSCommandPath - measured on Windows 7, a hand run
# resolved the install folder to the current directory (C:\Windows\system32).
$ScriptPath = $MyInvocation.MyCommand.Path
function Get-SelfDir {
    if ($PSCommandPath) { return (Split-Path -Parent $PSCommandPath) }
    if ($ScriptPath) { return (Split-Path -Parent $ScriptPath) }
    return (Get-Location).Path
}

if (-not $InstallFolder) { $InstallFolder = Get-SelfDir }
$InstallFolder = $InstallFolder.TrimEnd('\')
if (-not $MsixPath) { $MsixPath = Join-Path $InstallFolder '7zSTAR.msix' }

function Test-Win11 {
    [Environment]::OSVersion.Version.Build -ge $MinBuild
}

function Get-TrustedCerts([string]$Store, [string]$Subject) {
    @(Get-ChildItem $Store -ErrorAction SilentlyContinue |
      Where-Object { $_.Subject -eq $Subject })
}

# Cert:\CurrentUser\<store> is a logical view that also lists every
# certificate in the LocalMachine store of the same name - measured: with one
# copy in each TrustedPeople store, Cert:\CurrentUser\TrustedPeople listed the
# certificate twice. -Status wants the user's own copies, which live in the
# user's profile - under HKCU\Software\Microsoft\SystemCertificates for most
# stores, but as files under AppData for some (measured: CurrentUser\My is
# file-backed) - so both places are checked.
function Get-OwnUserCerts([string]$StoreName, [string]$Subject) {
    $reg  = "Registry::HKEY_CURRENT_USER\Software\Microsoft\SystemCertificates\$StoreName\Certificates"
    # Empty for an account without a profile; Join-Path would throw on it and
    # take the rest of -Status down with it.
    $appData = [Environment]::GetFolderPath('ApplicationData')
    $file = if ($appData) { Join-Path $appData "Microsoft\SystemCertificates\$StoreName\Certificates" }
    @(Get-TrustedCerts "Cert:\CurrentUser\$StoreName" $Subject |
      Where-Object { (Test-Path -LiteralPath (Join-Path $reg $_.Thumbprint)) -or
                     ($file -and (Test-Path -LiteralPath (Join-Path $file $_.Thumbprint))) } |
      Sort-Object Thumbprint -Unique)
}

# Ours: the unsigned package. A 7zSTAR package with another publisher is a
# signed test build of 26.06.1 and a different package family.
function Get-Package {
    @(Get-AppxPackage -Name $PackageName -ErrorAction SilentlyContinue) |
        Where-Object { $_ -and $_.Publisher -eq $PackagePublisher }
}
function Get-OtherPackages {
    @(Get-AppxPackage -Name $PackageName -ErrorAction SilentlyContinue) |
        Where-Object { $_ -and $_.Publisher -ne $PackagePublisher }
}

# The package family name, from the name and publisher alone: the publisher
# id is the first 64 bits of SHA-256 over the UTF-16LE publisher string, in
# Crockford base32 (13 characters). Computed rather than asked for because an
# unelevated caller cannot list the machine-wide staged package. Checked
# against what Windows reported: 7zSTAR_pnwy0e3ybam96 for $PackagePublisher,
# 7zSTAR_279qz9cd4ta6r for the signed test builds' 'CN=7zSTAR project'.
function Get-FamilyName {
    $hash = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::Unicode.GetBytes($PackagePublisher))
    $alphabet = '0123456789abcdefghjkmnpqrstvwxyz'
    $bits = ''
    for ($i = 0; $i -lt 8; $i++) { $bits += [Convert]::ToString($hash[$i], 2).PadLeft(8, '0') }
    $bits += '0'
    $id = ''
    for ($i = 0; $i -lt 65; $i += 5) { $id += $alphabet[[Convert]::ToInt32($bits.Substring($i, 5), 2)] }
    return "${PackageName}_$id"
}

# The App extensions switch for a package family: 1 on, 0 off, $null when the
# user has never set it and nothing wrote it.
function Get-MenuChoice([string]$Family) {
    $key = Join-Path $MenuChoiceRoot $Family
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    $item = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    if ($item -and ($item.PSObject.Properties.Match('Enabled').Count -gt 0)) { return $item.Enabled }
    return $null
}

# Measured, Windows 11 25H2 (26200): the Appx cmdlets used below work from a
# 32-bit PowerShell on 64-bit Windows - -Status, -Register and -Unregister were
# all run through SysWOW64\...\powershell.exe and behaved identically. That
# matters because the x86 MSI's custom actions run under WOW64, where a bare
# "powershell.exe" resolves to the 32-bit host, and because Windows 11 has no
# 32-bit edition, every x86 install is that case. No Sysnative re-launch is
# needed; if a future Windows breaks this, that is where the fix goes.
# (Still untested end to end: an actual x86 MSI installing on 64-bit Windows.)

# The MSI does NOT capture what a Directory-type custom action writes to
# stdout - measured: none of these lines reach an /l*v log. Since the custom
# actions are Return="ignore" so that a failed Windows 11 registration cannot
# fail the whole install, this file is the only trace of what happened.
#
# Where depends on who runs this:
#   - as SYSTEM (the per-machine MSI's Impersonate="no" actions): a new file
#     in the Windows directory's Temp, named after the steps, the time and a
#     random string, e.g. C:\Windows\Temp\7zSTAR-shell-setup-Stage-
#     20261218-193020-1a2b3c4d.log. Never %TEMP%: measured 2026-12-18 on
#     Windows 11 26300, msiexec hands the installing account's TEMP on to its
#     SYSTEM actions, and that directory - like the TEMP variable itself - is
#     the account's to control; appending to a name there would let it point
#     SYSTEM's writes anywhere (a link planted under the expected name). The
#     directory comes from the system directory API, not from the
#     environment, and the file is opened with CreateNew, which fails if
#     anything - a file, a link - already has that name; it then stays open
#     for the rest of the run, so nothing is looked up by name again.
#   - as anyone else: %TEMP%\7zSTAR-shell-setup.log, appended to. That is
#     the account's own directory and nobody else's to redirect, and Program
#     Files is not writable by the unelevated custom action.
# The steps asked for: in the run header, the end line and the SYSTEM file name.
$requested = (@($PSBoundParameters.Keys | Where-Object { $PSBoundParameters[$_] -is [System.Management.Automation.SwitchParameter] }) |
              Sort-Object | ForEach-Object { "-$_" }) -join ' '
if (-not $requested) { $requested = '-Status' }
if ($IsSystem) {
    $logTag = ($requested -replace '[^A-Za-z0-9]+', '-').Trim('-')
    $LogPath = Join-Path (Join-Path (Split-Path -Parent $SystemDir) 'Temp') (
        '7zSTAR-shell-setup-{0}-{1}-{2}.log' -f $logTag, (Get-Date -Format 'yyyyMMdd-HHmmss'),
        [Guid]::NewGuid().ToString('N').Substring(0, 8))
} else {
    $LogPath = Join-Path $env:TEMP '7zSTAR-shell-setup.log'
}
$script:LogWriter = $null


# Write-Host, not Write-Output: on the output stream these progress notes
# would end up mixed into the functions' return values below.
function Write-Step($text) {
    $line = "[7zSTAR shell] $text"
    Write-Host $line
    $stamped = "{0} {1}" -f (Get-Date -Format 's'), $line
    try {
        if ($IsSystem) {
            if (-not $script:LogWriter) {
                $fs = New-Object IO.FileStream($LogPath, [IO.FileMode]::CreateNew,
                                               [IO.FileAccess]::Write, [IO.FileShare]::Read)
                $script:LogWriter = New-Object IO.StreamWriter($fs, (New-Object Text.UTF8Encoding $false))
                $script:LogWriter.AutoFlush = $true
            }
            $script:LogWriter.WriteLine($stamped)
        } else {
            Add-Content -LiteralPath $LogPath -Encoding utf8 -Value $stamped
        }
    } catch {
        # Logging must never be the reason shell integration fails. A SYSTEM
        # log whose name is already taken is simply not written.
    }
}

# Certificates earlier builds trusted and this one no longer needs: 7-ZSTar
# 26.05.1's (if its own uninstall did not remove it) and the self-signed one
# the 26.06.1 test builds signed their package with.
# Returns @{ Removed; Failed }, the counts.
function Remove-OldCertsFrom([object[]]$Found, [string]$Subject) {
    $r = @{ Removed = 0; Failed = 0 }
    foreach ($c in $Found) {
        if (-not $c) { continue }
        try {
            Remove-Item -LiteralPath $c.PSPath -Force -ErrorAction Stop
            Write-Step "untrusted $($c.Thumbprint) ($Subject, $($c.PSParentPath -replace '^.*::',''))"
            $r.Removed++
        } catch {
            Write-Step "could not untrust $($c.Thumbprint) ($Subject): $($_.Exception.Message)"
            $r.Failed++
        }
    }
    return $r
}

# This account's own copies in CurrentUser\TrustedPeople - never LocalMachine's,
# which Cert:\CurrentUser also lists (Get-OwnUserCerts above). Needs no
# elevation, so -Register does it for the installing user: the MSI's
# -RemoveOldCerts runs as SYSTEM, whose CurrentUser is SYSTEM's own.
function Remove-OldUserCerts {
    $sum = @{ Removed = 0; Failed = 0 }
    foreach ($subject in @($LegacyCertSubject, $OldCertSubject)) {
        $r = Remove-OldCertsFrom @(Get-OwnUserCerts 'TrustedPeople' $subject) $subject
        $sum.Removed += $r.Removed; $sum.Failed += $r.Failed
    }
    return $sum
}

# LocalMachine\TrustedPeople (needs elevation; the per-machine install runs
# this as SYSTEM), plus the running account's own CurrentUser copies - which,
# inside the MSI, are SYSTEM's: the installing user's are -Register's job.
function Invoke-RemoveOldCerts {
    $sum = Remove-OldUserCerts
    foreach ($subject in @($LegacyCertSubject, $OldCertSubject)) {
        $r = Remove-OldCertsFrom @(Get-TrustedCerts 'Cert:\LocalMachine\TrustedPeople' $subject) $subject
        $sum.Removed += $r.Removed; $sum.Failed += $r.Failed
    }
    if ($sum.Removed -eq 0 -and $sum.Failed -eq 0) { Write-Step 'no old certificate to remove' }
    if ($sum.Failed) { return 1 }
    return 0
}

# Whether this process can see a signed-in desktop: session 0 never has one
# (services, and an install run over SSH or remote PowerShell), and a session
# without this user's Explorer is not one somebody is using.
function Get-SessionNote {
    $sid = (Get-Process -Id $PID).SessionId
    $shell = @(Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sid })
    if ($sid -eq 0 -or $shell.Count -eq 0) {
        return "session $sid has no desktop (no Explorer running in it)"
    }
    return ''
}

# Removes each package and logs it as "removed <full name> <tail>"; returns how
# many could not be removed. With -AllUsers, for every account (elevated).
function Remove-Packages([object[]]$Packages, [string]$Tail, [switch]$AllUsers) {
    $failed = 0
    foreach ($p in $Packages) {
        if (-not $p) { continue }
        try {
            if ($AllUsers) { Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop }
            else { Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop }
            Write-Step "removed $($p.PackageFullName) $Tail"
        } catch {
            Write-Step "could not remove $($p.PackageFullName) ${Tail}: $($_.Exception.Message)"
            $failed++
        }
    }
    return $failed
}

# 7-ZSTar 26.05.1's package, if its own uninstall did not remove it. Both
# packages would add the same verb to the menu.
function Remove-LegacyPackage {
    return (Remove-Packages @(Get-AppxPackage -Name $LegacyPackageName -ErrorAction SilentlyContinue) '(left by 7-ZSTar 26.05.1)')
}

# A signed 7zSTAR package from a 26.06.1 test build: a different family, so
# left in place it would add a second 7zSTAR entry to the menu.
function Remove-OtherPackages {
    return (Remove-Packages @(Get-OtherPackages) '(signed by another publisher, an older build)')
}

# The integrity level this runs at, for the log: registering an unsigned
# package needs High (S-1-16-12288). From the token's mandatory label SID, so
# it reads the same on every display language. whoami, because
# WindowsIdentity.Groups leaves the label out (measured: no S-1-16 entry); by
# full path from the system directory API, since a SYSTEM action's PATH may
# come from the installing account's environment.
function Get-IntegrityNote {
    try {
        $m = [regex]::Match((& (Join-Path $SystemDir 'whoami.exe') /groups | Out-String), 'S-1-16-\d+')
        $names = @{ 'S-1-16-4096' = 'low'; 'S-1-16-8192' = 'medium'; 'S-1-16-8448' = 'medium plus';
                    'S-1-16-12288' = 'high'; 'S-1-16-16384' = 'system' }
        $sid = if ($m.Success) { $m.Value } else { 'none' }
        $name = if ($names.ContainsKey($sid)) { $names[$sid] } else { 'unknown' }
        return "$sid ($name), user $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
    } catch {
        return "unknown ($($_.Exception.Message))"
    }
}

# Switch 7zSTAR on under App extensions unless this user already has a value
# for it: Windows' own default for a new extension is off, and a value that
# is there - 0 included - is the user's choice, which repair and upgrade must
# not override. Returns 0, or 1 when the value could not be written: the
# package is then registered but sits in the App extensions submenu.
function Set-DefaultMenuChoice([string]$Family) {
    $current = Get-MenuChoice $Family
    if ($null -ne $current) {
        Write-Step "menu choice for $Family already set (Enabled=$current), left alone"
        return 0
    }
    try {
        $key = Join-Path $MenuChoiceRoot $Family
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name Enabled -PropertyType DWord -Value 1 -Force | Out-Null
        Write-Step "menu choice for $Family set to Enabled=1"
        return 0
    } catch {
        Write-Step "could not set the menu choice for ${Family}: $($_.Exception.Message)"
        return 1
    }
}

# -AllowUnsigned is added through splatting so the script still parses where
# Add-AppxPackage lacks it. Without it the package cannot be deployed at all,
# so that is said in the log and the caller fails, rather than letting
# Add-AppxPackage report a signature error that hides the real cause.
function Get-AddArgs([hashtable]$Extra) {
    if (-not (Get-Command Add-AppxPackage).Parameters.ContainsKey('AllowUnsigned')) {
        Write-Step ("Add-AppxPackage has no -AllowUnsigned on Windows build " +
                    "$([Environment]::OSVersion.Version.Build); the unsigned package cannot be deployed here")
        return $null
    }
    $a = @{ Path = $MsixPath; ExternalLocation = $InstallFolder; ErrorAction = 'Stop'; AllowUnsigned = $true }
    foreach ($k in $Extra.Keys) { $a[$k] = $Extra[$k] }
    return $a
}

# Elevated, machine-wide (the per-machine install runs it as SYSTEM): put the
# package on the machine without registering it for anyone. Windows accepts an
# unsigned package with executable content only from an elevated caller, and
# the install's impersonated actions are not elevated when msiexec was started
# unelevated and elevated itself through UAC - measured 2026-12-18 on Windows
# 11 26300: medium integrity (S-1-16-8192), 0x80073D2B. Once it is staged,
# -Register can register it for the user at medium integrity.
function Invoke-Stage {
    if (-not (Test-Path -LiteralPath $MsixPath)) {
        Write-Step "package not found: $MsixPath"
        return 1
    }
    $addArgs = Get-AddArgs @{ Stage = $true }
    if (-not $addArgs) { return 1 }
    try {
        Add-AppxPackage @addArgs
        Write-Step "staged $(Get-FamilyName) -> $InstallFolder"
    } catch {
        Write-Step "staging failed: $($_.Exception.Message)"
        return 1
    }
    return 0
}

# Elevated: take the package off the machine for every account. A real
# uninstall only - the files it points at are about to go.
function Invoke-Unstage {
    # Lists a package that is only staged, registered for nobody, too
    # (measured 2026-12-19 on Windows 11 26300: S-1-5-18 Staged), so an
    # install whose registration failed is cleaned up as well.
    $all = @(Get-AppxPackage -AllUsers -Name $PackageName -ErrorAction Stop | Where-Object { $_ })
    if ($all.Count -eq 0) {
        Write-Step 'no package to remove for all users'
        return 0
    }
    if (Remove-Packages $all 'for all users' -AllUsers) { return 1 }
    return 0
}

# Returns 1 when the package could not be registered, and also when it was
# but something around it failed - an old package or certificate left behind
# (a second 7zSTAR entry), the App extensions switch not written: each is
# logged, and the registration itself still goes ahead.
function Invoke-Register {
    $rc = 0
    if (Remove-LegacyPackage) { $rc = 1 }
    if (Remove-OtherPackages) { $rc = 1 }
    if ((Remove-OldUserCerts).Failed) { $rc = 1 }
    $note = Get-SessionNote
    $family = Get-FamilyName
    # No -ForceApplicationShutdown. It was here at one point to head off a
    # "the DLL is in use" failure that has never actually been observed - the
    # first manual registration and every run since worked without it - and it
    # gives deployment permission to close the user's windows. An error message
    # is the better failure.
    # First the package -Stage put on the machine, which works unelevated;
    # then, if it is not staged (a hand run without -Stage), from the .msix,
    # which works only elevated.
    $done = $false
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage $family -ErrorAction Stop
        $done = $true
    } catch {
        Write-Step "registering the staged $family failed: $($_.Exception.Message)"
    }
    if (-not $done) {
        if (-not (Test-Path -LiteralPath $MsixPath)) {
            Write-Step "package not found: $MsixPath"
            return 1
        }
        $addArgs = Get-AddArgs @{}
        if (-not $addArgs) { return 1 }
        try {
            Add-AppxPackage @addArgs
        } catch {
            # Reported, not thrown: the classic context menu is already in place by
            # the time this runs, so a failure here costs the Windows 11
            # first-level entry and nothing else.
            Write-Step "registration failed: $($_.Exception.Message)"
            # Not staged and not elevated: the .msix route cannot work, and
            # the one thing that will is an administrator's -Stage. The usual
            # reason it is not staged any more: Windows takes the package off
            # the machine when the last account registered for it unregisters
            # (measured 2026-12-19).
            if (-not (New-Object Security.Principal.WindowsPrincipal $Me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
                Write-Step ("the package is not staged on this machine: an administrator runs this script with " +
                            "-Stage first (or repairs 7zSTAR), then this account runs -Register again")
            }
            if ($note) { Write-NoDesktopHint $note }
            return 1
        }
    }
    $pkg = Get-Package
    if ($pkg) {
        Write-Step "registered $($pkg.PackageFullName) -> $InstallFolder"
    } else {
        # Add-AppxPackage reported success and the package is not there: worth
        # saying so rather than logging a blank name.
        Write-Step "registration reported success but no package is registered"
        if ($note) { Write-NoDesktopHint $note }
        return 1
    }
    if (Set-DefaultMenuChoice $pkg.PackageFamilyName) { $rc = 1 }
    if ($note) { Write-Step "note: $note; registered anyway" }
    return $rc
}

function Write-NoDesktopHint([string]$note) {
    Write-Step ("the Windows 11 first-level menu entry was not set up because $note. " +
                "Signed in at the desktop, repair 7zSTAR (Settings > Apps > Installed apps > 7zSTAR > Modify > Repair), " +
                "or run in this account's own, unelevated PowerShell: powershell -ExecutionPolicy Bypass -File " +
                "`"$InstallFolder\Setup-ShellIntegration.ps1`" -Register (if that reports the package is not staged, " +
                "an administrator runs the same script with -Stage first)")
}

# Every 7zSTAR family's switch: ours and that of a signed test build. By name,
# because by the time an uninstall runs this the package is already gone and
# its family name cannot be asked for. Package family names are the package
# name, an underscore and a 13-character publisher hash.
function Invoke-ForgetMenuChoice {
    $n = 0
    $rc = 0
    if (Test-Path -LiteralPath $MenuChoiceRoot) {
        foreach ($k in @(Get-ChildItem -LiteralPath $MenuChoiceRoot -ErrorAction SilentlyContinue)) {
            if ($k -and $k.PSChildName -match ('^' + [regex]::Escape($PackageName) + '_[0-9a-z]{13}$')) {
                try {
                    Remove-Item -LiteralPath $k.PSPath -Recurse -Force -ErrorAction Stop
                    Write-Step "forgot menu choice $($k.PSChildName)"
                    $n++
                } catch {
                    Write-Step "could not forget menu choice $($k.PSChildName): $($_.Exception.Message)"
                    $rc = 1
                }
            }
        }
    }
    if ($n -eq 0 -and $rc -eq 0) { Write-Step 'no menu choice to forget' }
    return $rc
}

# Returns 1 when our package or an older one could not be removed.
function Invoke-Unregister {
    $rc = 0
    if (Remove-OtherPackages) { $rc = 1 }
    $pkg = Get-Package
    if (-not $pkg) {
        Write-Step 'package not registered for this user'
        return $rc
    }
    if (Remove-Packages @($pkg) '(registration of this account)') { return 1 }
    # Measured 2026-12-19 on Windows 11 26300: with the last account's
    # registration Windows takes the package off the machine altogether, so
    # registering it again takes an administrator's -Stage.
    Write-Step 'if no other account has it registered, Windows has removed the package from the machine: -Stage (elevated) before the next -Register'
    return $rc
}

# The subkey names under the classes root, read through .NET: the registry
# provider takes minutes to list HKLM\Software\Classes (measured on Windows 11,
# thousands of keys), and -Machine runs inside the install.
function Get-ClassNames {
    $base = if ($Machine) { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $rk = $base.OpenSubKey($ClassesRoot)
    if (-not $rk) { return @() }
    try { return @($rk.GetSubKeyNames()) } finally { $rk.Close() }
}

function Get-OurProgIds([string]$Prefix = $ProgIdPrefix) {
    @(Get-ClassNames | Where-Object { $_ -like "$Prefix*" } |
      ForEach-Object { Get-Item -LiteralPath "$UserClasses\$_" -ErrorAction SilentlyContinue })
}

# The program a ProgID's open command starts, or '' when it has none. The file
# manager writes "<folder>\7zFM.exe" "%1".
function Get-OpenCommandExe([string]$ProgIdPath) {
    $cmd = (Get-ItemProperty -LiteralPath "$ProgIdPath\shell\open\command" -ErrorAction SilentlyContinue).'(default)'
    if (-not $cmd) { return '' }
    $cmd = $cmd.Trim()
    if ($cmd.StartsWith('"')) {
        $end = $cmd.IndexOf('"', 1)
        if ($end -gt 1) { return $cmd.Substring(1, $end - 1) }
        return ''
    }
    return ($cmd -split '\s+', 2)[0]
}

# Every copy of 7zSTAR writes the same ProgID names - the installed one and a
# portable one alike - so a name says nothing about whose it is; the open
# command does. One naming a 7zFM.exe outside this install that is still there
# belongs to another copy, and the user set it up with that copy: left alone.
# Pointing into this install, at a file that is gone, or at anything else, it
# is ours or dangling, and goes.
#
# One existence check per program, not per ProgID: a copy sets up dozens of
# types that all name the same 7zFM.exe, and on a network share that is offline
# each check can wait for a connection timeout.
$OtherCopyExists = @{}
function Test-OtherCopyProgId($Key) {
    $exe = Get-OpenCommandExe $Key.PSPath
    if (-not $exe -or (Split-Path -Leaf $exe) -ne '7zFM.exe') { return $false }
    try {
        $full = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($exe))
        $mine = [IO.Path]::GetFullPath($InstallFolder).TrimEnd('\') + '\'
    } catch {
        return $false
    }
    if ($full.StartsWith($mine, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    # The folders 7-ZSTar 26.05.1 installed to: whatever is left there belongs
    # to the install this one replaced, even if a locked file survived it.
    foreach ($f in $LegacyFolders) {
        if ($full.StartsWith($f.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    # -Machine runs as SYSTEM, which does not see the user's mapped network
    # drives or subst drives, nor shares that need the user's credentials: a
    # copy there would look gone and lose its all-users associations. Kept
    # instead, unchecked.
    if ($KeepUnreachable) {
        $why = $null
        if ($full.StartsWith('\\')) {
            $why = 'a network path'
        } else {
            $root = [IO.Path]::GetPathRoot($full)
            if (-not $root -or -not (Test-Path -LiteralPath $root)) { $why = "drive $root, which this account cannot see" }
        }
        if ($why) {
            Write-Step "kept $($Key.PSChildName): $full is on $why, so whether it still exists cannot be told from here"
            return $true
        }
    }
    if (-not $OtherCopyExists.ContainsKey($full)) {
        $OtherCopyExists[$full] = Test-Path -LiteralPath $full -PathType Leaf
    }
    return $OtherCopyExists[$full]
}

# Remove-ItemProperty cannot delete a key's unnamed (default) value. Measured
# on 5.1 and on 7: it returns without an error and the value is still there,
# so the ProgID would go while every file type kept pointing at it - exactly
# the dangling state this whole step exists to prevent. The .NET API does it,
# and it has to be a real deletion rather than setting the value to "", or the
# "is the key empty now" test below never fires.
function Remove-DefaultValue([string]$SubKeyUnderHkcu) {
    $base = if ($Machine) { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $rk = $base.OpenSubKey($SubKeyUnderHkcu, $true)
    if (-not $rk) { return $false }
    try {
        $rk.DeleteValue('', $false)   # $false: do not throw when it is absent
        return $true
    } finally {
        $rk.Close()
    }
}

function Invoke-RemoveAssociations([string]$Prefix = $ProgIdPrefix) {
    # @(): on PowerShell 2.0 a function that outputs nothing hands back a plain
    # $null, which the pipeline below then iterates once - Remove-Item on a
    # null path, an error on Windows 7 without WMF. 3.0 and later
    # return an empty result that does not iterate; @() makes both the same.
    $all = @(Get-OurProgIds $Prefix)
    $keptNames = @($all | Where-Object { Test-OtherCopyProgId $_ } | ForEach-Object { $_.PSChildName })
    foreach ($k in $keptNames) {
        Write-Step "kept $k (opens $(Get-OpenCommandExe "$UserClasses\$k"), another copy's)"
    }
    $progIds = @($all | Where-Object { $keptNames -notcontains $_.PSChildName })
    $names = @($progIds | ForEach-Object { $_.PSChildName })
    $where = if ($Machine) { 'for all users (HKLM)' } else { 'for this user' }

    # File types still naming one of ours, found through .NET (Get-ClassNames).
    # Besides the ProgIDs above, a file type naming a ProgID of ours that no
    # longer exists counts too: 7-ZSTar 26.05.1's per-machine MSI registered
    # its own 7-ZSTar.* ProgIDs in HKLM and its uninstall removes them, while
    # the "all users" column of its file manager pointed HKLM's .tar and the
    # like at those same names - which stay behind, dangling.
    $classNames = @(Get-ClassNames)
    $existing = @{}
    foreach ($n in $classNames) { $existing[$n] = $true }
    $base = if ($Machine) { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $classesKey = $base.OpenSubKey($ClassesRoot)
    $candidates = @()
    if ($classesKey) {
        try {
            foreach ($e in @($classNames | Where-Object { $_ -like '.*' })) {
                $ek = $classesKey.OpenSubKey($e)
                if (-not $ek) { continue }
                try {
                    $d = [string]$ek.GetValue('')
                    $hit = $d -and $d -like "$Prefix*" -and $keptNames -notcontains $d
                    if (-not $hit) {
                        $ow = $ek.OpenSubKey('OpenWithProgids')
                        if ($ow) {
                            try { $hit = @($ow.GetValueNames() | Where-Object { $_ -like "$Prefix*" -and $keptNames -notcontains $_ }).Count -gt 0 }
                            finally { $ow.Close() }
                        }
                    }
                    if ($hit) { $candidates += $e }
                } finally { $ek.Close() }
            }
        } finally { $classesKey.Close() }
    }

    if ($names.Count -eq 0 -and $candidates.Count -eq 0) {
        Write-Step "no '$Prefix*' ProgIDs of this install registered $where ($($keptNames.Count) kept)"
        return 0
    }

    # Extensions before ProgIDs, deliberately. Deleting the ProgID keys while a
    # file type still names one leaves that type pointing at nothing, and an
    # extension whose ProgID does not resolve is exactly the blank icon this
    # step exists to prevent.
    $exts = 0
    foreach ($k in @($candidates | ForEach-Object { Get-Item -LiteralPath "$UserClasses\$_" -ErrorAction SilentlyContinue })) {
        $touched = $false

        # Only when it still names one of ours, or one of ours that is gone: an
        # extension the user has since given to another program must be left
        # exactly as it is.
        $def = (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue).'(default)'
        $dangling = $def -and $def -like "$Prefix*" -and $keptNames -notcontains $def -and -not $existing.ContainsKey($def)
        if ($def -and (($names -contains $def) -or $dangling)) {
            if ($PSCmdlet.ShouldProcess("$($k.PSChildName) (default = $def)", 'Clear file type')) {
                $null = Remove-DefaultValue "$ClassesRoot\$($k.PSChildName)"
            }
            $touched = $true
        }

        # OpenWithProgids only lists us as a candidate rather than the default,
        # but a candidate that no longer exists still shows up in "Open with".
        # Any of ours except another copy's - including a name whose ProgID is
        # already gone, once there is anything of this install's to clear.
        $owp = Join-Path $k.PSPath 'OpenWithProgids'
        $vals = Get-ItemProperty -LiteralPath $owp -ErrorAction SilentlyContinue
        if ($vals) {
            foreach ($p in @($vals.PSObject.Properties |
                             Where-Object { $_.Name -like "$Prefix*" -and $keptNames -notcontains $_.Name })) {
                if ($PSCmdlet.ShouldProcess("$($k.PSChildName)\OpenWithProgids\$($p.Name)", 'Remove')) {
                    Remove-ItemProperty -LiteralPath $owp -Name $p.Name -Force -ErrorAction SilentlyContinue
                }
                $touched = $true
            }
        }

        if ($touched) {
            $exts++
            # Drop the extension key itself only once it holds nothing at all,
            # so any other program's entries under it survive.
            $owpKey = Get-Item -LiteralPath $owp -ErrorAction SilentlyContinue
            if ($owpKey -and $owpKey.ValueCount -eq 0 -and $owpKey.SubKeyCount -eq 0 -and
                $PSCmdlet.ShouldProcess("$($k.PSChildName)\OpenWithProgids (now empty)", 'Remove key')) {
                Remove-Item -LiteralPath $owp -Force -ErrorAction SilentlyContinue
            }
            $key = Get-Item -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ($key -and $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0 -and
                $PSCmdlet.ShouldProcess("$($k.PSChildName) (now empty)", 'Remove key')) {
                Remove-Item -LiteralPath $k.PSPath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    foreach ($p in $progIds) {
        if ($PSCmdlet.ShouldProcess($p.PSChildName, 'Remove ProgID')) {
            Remove-Item -LiteralPath $p.PSPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # Counted as candidates, not as completed deletions, so the figure means
    # the same thing under -WhatIf as it does in a real run.
    Write-Step "'$Prefix*' $where`: $($names.Count) ProgID(s), $exts file type entr(ies), $($keptNames.Count) kept"
    return 0
}

# --- dispatch --------------------------------------------------------------

$sparseWanted = $RemoveOldCerts -or $Stage -or $Register -or $Unregister -or $ForgetMenuChoice -or $Unstage
$doAny = $sparseWanted -or $RemoveAssociations -or $RemoveLegacyAssociations

# Every run has one header line and one end line with the same pid, so a log
# that several custom actions (and hand runs) write to says which run each
# line belongs to, and a header without an end line means the run died. All
# ways out go through Exit-Run; the trap covers whatever is thrown outside
# Invoke-Safely.
function Exit-Run([int]$Code, [string]$Why) {
    Write-Step ("--- end $requested | pid $PID | exit $Code" + $(if ($Why) { " ($Why)" }))
    exit $Code
}
trap {
    Exit-Run 1 "unhandled: $($_.Exception.Message)"
}
Write-Step "--- run $requested | $(Get-IntegrityNote) | pid $PID"

if ($Machine -and $sparseWanted) {
    throw '-Machine goes with -RemoveAssociations or -RemoveLegacyAssociations only'
}

# Each step logs its own failure and returns 1 rather than throwing. Should
# one throw anyway, this catches it, logs it and goes on with the next step:
# the steps are independent (the uninstall's Unstage must still run when
# ForgetMenuChoice could not delete a value), and the exit code is the worst
# of them. The MSI ignores it (Return="ignore"); it is for the log and for
# hand runs.
function Invoke-Safely([string]$Name, [scriptblock]$Step) {
    try {
        $r = @(& $Step)
        if ($r.Count -eq 0) { return 0 }
        return [int]$r[-1]
    } catch {
        Write-Step "$Name failed: $($_.Exception.Message)"
        return 1
    }
}

if ($Status -or -not $doAny) {
    Write-Step "os build      : $([Environment]::OSVersion.Version.Build) (needs >= $MinBuild)"
    Write-Step "installFolder : $InstallFolder"
    Write-Step "msix          : $MsixPath (exists=$(Test-Path -LiteralPath $MsixPath))"
    foreach ($subject in @($LegacyCertSubject, $OldCertSubject)) {
        Write-Step ("old cert      : $(@(Get-TrustedCerts 'Cert:\LocalMachine\TrustedPeople' $subject).Count) '$subject' in LocalMachine\TrustedPeople, " +
                    "$(@(Get-OwnUserCerts 'TrustedPeople' $subject).Count) in this user's own CurrentUser\TrustedPeople")
    }
    Write-Step "log           : $LogPath"
    Write-Step "SYSTEM logs   : $(Join-Path (Split-Path -Parent $SystemDir) 'Temp')\7zSTAR-shell-setup-*.log, one per run of the MSI's SYSTEM steps (readable only elevated)"
    Write-Step "associations  : $(@(Get-OurProgIds).Count) '$ProgIdPrefix*' and $(@(Get-OurProgIds $LegacyProgIdPrefix).Count) '$LegacyProgIdPrefix*' ProgIDs under $Hive\$ClassesRoot"
    # Get-AppxPackage does not exist before Windows 8 (measured on Windows 7).
    if (-not (Test-Win11)) {
        Write-Step "package       : not applicable below build $MinBuild"
    } else {
        $pkg = Get-Package
        if ($pkg) {
            Write-Step "package       : $($pkg.PackageFullName)  status=$($pkg.Status)"
            $choice = Get-MenuChoice $pkg.PackageFamilyName
            $shown = if ($null -eq $choice) { 'not set (Windows default: off)' } else { "Enabled=$choice" }
            Write-Step "family        : $($pkg.PackageFamilyName)  App extensions switch: $shown"
        } else {
            Write-Step "package       : not registered for $env:USERNAME (family $(Get-FamilyName))"
        }
        foreach ($p in @(Get-OtherPackages)) {
            if ($p) { Write-Step "other package : $($p.PackageFullName) (publisher $($p.Publisher))" }
        }
        # The machine-wide state - staged, and for which accounts - is what
        # tells "staged but not registered" (the usual half-success) apart
        # from "not there at all"; listing it needs elevation.
        $admin = (New-Object Security.Principal.WindowsPrincipal $Me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if ($admin) {
            $all = @(Get-AppxPackage -AllUsers -Name $PackageName -ErrorAction SilentlyContinue)
            if ($all.Count -eq 0 -or -not $all[0]) {
                Write-Step 'machine       : not staged, not registered for any account'
            }
            foreach ($p in $all) {
                if (-not $p) { continue }
                $users = @($p.PackageUserInformation | ForEach-Object { "$($_.UserSecurityId.Username)=$($_.InstallState)" }) -join ', '
                if (-not $users) { $users = 'staged only, no account' }
                Write-Step "machine       : $($p.PackageFullName): $users"
            }
        } else {
            Write-Step 'machine       : run elevated to see whether the package is staged and for which accounts'
        }
    }
    if (-not $doAny) { Exit-Run 0 }
}

$rc = 0

# File associations are not a Windows 11 feature, so this runs above the build
# gate: a Windows 10 uninstall has exactly the same stale-ProgID problem.
if ($RemoveAssociations) { $rc = [Math]::Max($rc, (Invoke-Safely 'RemoveAssociations' { Invoke-RemoveAssociations })) }
if ($RemoveLegacyAssociations) { $rc = [Math]::Max($rc, (Invoke-Safely 'RemoveLegacyAssociations' { Invoke-RemoveAssociations $LegacyProgIdPrefix })) }

if ($sparseWanted -and -not (Test-Win11)) {
    Write-Step ("Windows build $([Environment]::OSVersion.Version.Build) is below $MinBuild " +
                "- no sparse package to manage, the classic context menu registration " +
                "covers this system")
    Exit-Run $rc
}

# Fixed order: old certificates go and the package is staged before
# registering; the switch is forgotten, and the package taken off the
# machine, only once it is unregistered. A failed step does not stop the
# next one (see Invoke-Safely): Register still tries what may already be
# staged, and Unstage still runs after a failed Unregister or Forget.
if ($RemoveOldCerts)   { $rc = [Math]::Max($rc, (Invoke-Safely 'RemoveOldCerts'   { Invoke-RemoveOldCerts })) }
if ($Stage)            { $rc = [Math]::Max($rc, (Invoke-Safely 'Stage'            { Invoke-Stage })) }
if ($Register)         { $rc = [Math]::Max($rc, (Invoke-Safely 'Register'         { Invoke-Register })) }
if ($Unregister)       { $rc = [Math]::Max($rc, (Invoke-Safely 'Unregister'       { Invoke-Unregister })) }
if ($ForgetMenuChoice) { $rc = [Math]::Max($rc, (Invoke-Safely 'ForgetMenuChoice' { Invoke-ForgetMenuChoice })) }
if ($Unstage)          { $rc = [Math]::Max($rc, (Invoke-Safely 'Unstage'          { Invoke-Unstage })) }
Exit-Run $rc
