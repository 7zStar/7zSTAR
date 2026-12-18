<#
.SYNOPSIS
    Register (or remove) the sparse MSIX package that puts 7zSTAR in the
    Windows 11 first-level context menu.

.DESCRIPTION
    Installed next to the program and driven by the MSI's custom actions. It can
    also be run by hand - to repair the integration for a second user account,
    for instance, since package registration is per user and the MSI only ever
    runs it for whoever installed.

    Four steps, which combine, and run in this order whatever order they are
    written in:

      -TrustCert    import 7zSTAR.cer into LocalMachine\TrustedPeople (or
                    -CertStore for per-user installs).
                    Needs elevation for LocalMachine. Appx deployment refuses
                    a package whose chain does not end in a trusted root, and
                    CurrentUser\TrustedPeople is not consulted: measured, with
                    the certificate there Add-AppxPackage still fails
                    0x800B0109. Re-measured 2026-10-17 on Windows 11 26200 as
                    the installing user, unelevated, in the interactive
                    session - the case one Microsoft page documents as working
                    - with the same result, while adding the same certificate
                    to LocalMachine\TrustedPeople made the same unelevated
                    registration succeed. So -CertStore with a CurrentUser
                    store is accepted but does not make registration work.
                    TrustedPeople rather than Root on purpose - a certificate
                    there is trusted for signed content only, not as a
                    general-purpose issuer.
      -Register     Add-AppxPackage -ExternalLocation <install folder>.
                    Per user, no elevation.
      -Unregister   Remove-AppxPackage. Per user.
      -UntrustCert  drop the certificate again. Needs elevation for
                    LocalMachine; with a CurrentUser -CertStore it removes
                    only the user's own copy, never LocalMachine's.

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

    -TrustCert and -Register also remove what 7-ZSTar 26.05.1 left if it is
    still there: a certificate with the old subject in the same store, and a
    package with the old name for this user. The old MSI's own uninstall, which
    runs during the upgrade, normally removes both first; this is the backstop.

    The four sparse-package steps are no-ops below Windows 11 (build 22000):
    older systems have no first-level menu, and the classic shellex
    registration the MSI writes keeps working there unchanged.
    -RemoveAssociations and -Status run on every version, since file
    associations are not a Windows 11 feature.

    Nothing here removes the classic registration. Both are meant to coexist -
    that is what makes the entry survive the "restore classic context menu"
    registry tweak.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Status
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -TrustCert -Register
    powershell -ExecutionPolicy Bypass -File Setup-ShellIntegration.ps1 -Unregister -UntrustCert
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$TrustCert,
    [switch]$Register,
    [switch]$Unregister,
    [switch]$UntrustCert,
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
    [string]$CerPath,
    # Constrained for the same reason as $ClassesRoot: -TrustCert imports into
    # this store, and a slip to Root would trust the self-signed certificate
    # as a general-purpose issuer (see -TrustCert above).
    [ValidateSet('Cert:\LocalMachine\TrustedPeople', 'Cert:\CurrentUser\TrustedPeople')]
    [string]$CertStore = 'Cert:\LocalMachine\TrustedPeople',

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

# Must match Identity/@Name in sparse\AppxManifest.xml.
$PackageName = '7zSTAR'
# Must match Identity/@Publisher, which is the signing certificate's subject,
# and $SigningCertSubject in Build-Package.ps1. See installer\GUIDS.md.
$CertSubject = 'CN=7zSTAR project'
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
$LegacyFolders = @(
    $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles '7-ZSTar' }),
    $(if (${env:ProgramFiles(x86)}) { Join-Path ${env:ProgramFiles(x86)} '7-ZSTar' }),
    # A 32-bit PowerShell on 64-bit Windows (x86 MSI) sees ProgramFiles as the
    # x86 folder; ProgramW6432 is the real 64-bit one.
    $(if ($env:ProgramW6432) { Join-Path $env:ProgramW6432 '7-ZSTar' }),
    $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs\7-ZSTar' })
) | Where-Object { $_ }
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
if (-not $CerPath)  { $CerPath  = Join-Path $InstallFolder '7zSTAR.cer' }

function Test-Win11 {
    [Environment]::OSVersion.Version.Build -ge $MinBuild
}

function Get-TrustedCerts([string]$Store = $CertStore, [string]$Subject = $CertSubject) {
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
function Get-OwnUserCerts([string]$StoreName, [string]$Subject = $CertSubject) {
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

function Get-Package {
    Get-AppxPackage -Name $PackageName -ErrorAction SilentlyContinue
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
# %TEMP% because it is the one location writable in every context this runs
# in: the elevated half lands in C:\Windows\Temp, the per-user half in the
# user's own temp directory. Program Files is not writable by the
# unelevated custom action.
$LogPath = Join-Path $env:TEMP '7zSTAR-shell-setup.log'

# Write-Host, not Write-Output: on the output stream these progress notes
# would end up mixed into the functions' return values below.
function Write-Step($text) {
    $line = "[7zSTAR shell] $text"
    Write-Host $line
    try {
        Add-Content -LiteralPath $LogPath -Encoding utf8 `
            -Value ("{0} {1}" -f (Get-Date -Format 's'), $line)
    } catch {
        # Logging must never be the reason shell integration fails.
    }
}

function Get-StoreCerts([string]$Subject) {
    # A CurrentUser store also lists LocalMachine's copies (Get-OwnUserCerts
    # above), and those belong to a per-machine install or to whoever trusted
    # the certificate by hand: only the user's own are ours to drop.
    if ($CertStore -like 'Cert:\CurrentUser\*') {
        Get-OwnUserCerts (Split-Path -Leaf $CertStore) $Subject
    } else {
        Get-TrustedCerts $CertStore $Subject
    }
}

# 7-ZSTar 26.05.1's certificate, if its own uninstall did not remove it.
function Remove-LegacyCerts {
    foreach ($c in @(Get-StoreCerts $LegacyCertSubject)) {
        Remove-Item -LiteralPath $c.PSPath -Force
        Write-Step "untrusted $($c.Thumbprint) ($LegacyCertSubject, left by 7-ZSTar 26.05.1)"
    }
}

function Invoke-TrustCert {
    Remove-LegacyCerts
    if (-not (Test-Path -LiteralPath $CerPath)) {
        Write-Step "certificate not found: $CerPath"
        return 1
    }
    # Re-importing the same certificate is harmless, but skipping keeps the
    # store free of duplicates across repair and upgrade runs.
    $thumb = (New-Object Security.Cryptography.X509Certificates.X509Certificate2 $CerPath).Thumbprint
    if (Get-TrustedCerts | Where-Object { $_.Thumbprint -eq $thumb }) {
        Write-Step "certificate $thumb already trusted"
        return 0
    }
    $imported = Import-Certificate -FilePath $CerPath -CertStoreLocation $CertStore
    Write-Step "trusted $($imported.Thumbprint) ($($imported.Subject))"
    return 0
}

function Invoke-UntrustCert {
    $found = @(Get-StoreCerts $CertSubject)
    foreach ($c in $found) {
        Remove-Item -LiteralPath $c.PSPath -Force
        Write-Step "untrusted $($c.Thumbprint)"
    }
    if ($found.Count -eq 0) { Write-Step 'no certificate to remove' }
    return 0
}

# Whether this process can see a signed-in desktop: session 0 never has one
# (services, and an install run over SSH or remote PowerShell), and a session
# without this user's Explorer is not one somebody is using. ZST-294.
function Get-SessionNote {
    $sid = (Get-Process -Id $PID).SessionId
    $shell = @(Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sid })
    if ($sid -eq 0 -or $shell.Count -eq 0) {
        return "session $sid has no desktop (no Explorer running in it)"
    }
    return ''
}

# 7-ZSTar 26.05.1's package, if its own uninstall did not remove it. Both
# packages would add the same verb to the menu.
function Remove-LegacyPackage {
    $old = Get-AppxPackage -Name $LegacyPackageName -ErrorAction SilentlyContinue
    foreach ($p in @($old)) {
        if (-not $p) { continue }
        try {
            Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop
            Write-Step "removed $($p.PackageFullName) (left by 7-ZSTar 26.05.1)"
        } catch {
            Write-Step "could not remove $($p.PackageFullName): $($_.Exception.Message)"
        }
    }
}

function Invoke-Register {
    Remove-LegacyPackage
    if (-not (Test-Path -LiteralPath $MsixPath)) {
        Write-Step "package not found: $MsixPath"
        return 1
    }
    $note = Get-SessionNote
    # No -ForceApplicationShutdown. It was here at one point to head off a
    # "the DLL is in use" failure that has never actually been observed - the
    # first manual registration and every run since worked without it - and it
    # gives deployment permission to close the user's windows. An error message
    # is the better failure.
    try {
        Add-AppxPackage -Path $MsixPath -ExternalLocation $InstallFolder -ErrorAction Stop
    } catch {
        # Reported, not thrown: the classic context menu is already in place by
        # the time this runs, so a failure here costs the Windows 11
        # first-level entry and nothing else.
        Write-Step "registration failed: $($_.Exception.Message)"
        if ($note) { Write-NoDesktopHint $note }
        return 1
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
    if ($note) { Write-Step "note: $note; registered anyway" }
    return 0
}

function Write-NoDesktopHint([string]$note) {
    Write-Step ("the Windows 11 first-level menu entry was not set up because $note. " +
                "Signed in at the desktop, repair 7zSTAR (Settings > Apps > Installed apps > 7zSTAR > Modify > Repair) " +
                "or run: powershell -ExecutionPolicy Bypass -File `"$InstallFolder\Setup-ShellIntegration.ps1`" -Register")
}

function Invoke-Unregister {
    $pkg = Get-Package
    if (-not $pkg) {
        Write-Step 'package not registered for this user'
        return 0
    }
    try {
        Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
        Write-Step "removed $($pkg.PackageFullName)"
    } catch {
        Write-Step "removal failed: $($_.Exception.Message)"
        return 1
    }
    return 0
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
    # null path, an error on Windows 7 without WMF (ZST-301). 3.0 and later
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

$doAny = $TrustCert -or $Register -or $Unregister -or $UntrustCert -or $RemoveAssociations -or $RemoveLegacyAssociations
if ($Machine -and ($TrustCert -or $Register -or $Unregister -or $UntrustCert)) {
    throw '-Machine goes with -RemoveAssociations or -RemoveLegacyAssociations only'
}

if ($Status -or -not $doAny) {
    Write-Step "os build      : $([Environment]::OSVersion.Version.Build) (needs >= $MinBuild)"
    Write-Step "installFolder : $InstallFolder"
    Write-Step "msix          : $MsixPath (exists=$(Test-Path -LiteralPath $MsixPath))"
    Write-Step "cer           : $CerPath (exists=$(Test-Path -LiteralPath $CerPath))"
    Write-Step "trusted (LM)  : $(@(Get-TrustedCerts 'Cert:\LocalMachine\TrustedPeople').Count) matching '$CertSubject' in LocalMachine\TrustedPeople"
    Write-Step "trusted (CU)  : $(@(Get-OwnUserCerts 'TrustedPeople').Count) matching '$CertSubject' in this user's own CurrentUser\TrustedPeople (LocalMachine copies not counted)"
    Write-Step "log           : $LogPath"
    Write-Step "associations  : $(@(Get-OurProgIds).Count) '$ProgIdPrefix*' and $(@(Get-OurProgIds $LegacyProgIdPrefix).Count) '$LegacyProgIdPrefix*' ProgIDs under $Hive\$ClassesRoot"
    # Get-AppxPackage does not exist before Windows 8 (measured on Windows 7).
    $pkg = if (Test-Win11) { Get-Package } else { $null }
    if (-not (Test-Win11)) {
        Write-Step "package       : not applicable below build $MinBuild"
    } elseif ($pkg) {
        Write-Step "package       : $($pkg.PackageFullName)  status=$($pkg.Status)"
    } else {
        Write-Step "package       : not registered for $env:USERNAME"
    }
    if (-not $doAny) { exit 0 }
}

$rc = 0

# File associations are not a Windows 11 feature, so this runs above the build
# gate: a Windows 10 uninstall has exactly the same stale-ProgID problem.
if ($RemoveAssociations) { $rc = [Math]::Max($rc, (Invoke-RemoveAssociations)) }
if ($RemoveLegacyAssociations) { $rc = [Math]::Max($rc, (Invoke-RemoveAssociations $LegacyProgIdPrefix)) }

$sparseWanted = $TrustCert -or $Register -or $Unregister -or $UntrustCert
if ($sparseWanted -and -not (Test-Win11)) {
    Write-Step ("Windows build $([Environment]::OSVersion.Version.Build) is below $MinBuild " +
                "- no sparse package to manage, the classic context menu registration " +
                "covers this system")
    exit $rc
}

# Fixed order, so that -TrustCert -Register and -Unregister -UntrustCert each
# do their two halves the only way round that works.
if ($TrustCert)   { $rc = [Math]::Max($rc, (Invoke-TrustCert)) }
if ($Register)    { $rc = [Math]::Max($rc, (Invoke-Register)) }
if ($Unregister)  { $rc = [Math]::Max($rc, (Invoke-Unregister)) }
if ($UntrustCert) { $rc = [Math]::Max($rc, (Invoke-UntrustCert)) }
exit $rc
