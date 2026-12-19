<#
.SYNOPSIS
    Acceptance test for the Windows 11 sparse-package wiring in the MSI.

.DESCRIPTION
    Installs and uninstalls the built MSI for real and compares registry, file
    system, certificate store, Appx state and the App extensions switch across
    the phases. This is the only thing that can tell you the custom actions still work: the MSI does
    not capture what they print, they are Return="ignore", and a broken one
    costs the Windows 11 first-level context menu while everything else looks
    perfectly healthy.

        A  clean slate     uninstall any 7zSTAR, drop the package for all
                           users, old certificates and the App extensions
                           switch, so what is measured afterwards can only
                           have come from this MSI
        B  BEFORE          baseline snapshot
        C  install         msiexec /i, then check the package was staged and
                           registered, the switch set to 1 and nothing trusted
        C2 repair          switch 7zSTAR off (Enabled=0), msiexec /fa, check
                           it is still off
        C3 upgrade         with -UpgradeMsi only: install that .msi (another
                           build of the same product, e.g. a higher version)
                           over it, the switch still off; check the new
                           package version is registered, still is after
                           Windows had time to act, and the switch is still
                           off. Without -UpgradeMsi: SKIP
        D  uninstall       msiexec /x, then check for residue - including the
                           staged package and the switch
        E  SPARSE=0        install with the opt-out, check that the files are
                           laid down but nothing is staged or registered
        F  uninstall       residue check again
        G  reinstall       leaves the machine with 7zSTAR installed normally

    Phase D also covers the uninstall-time cleanup of this user's file
    associations, which means it really does delete the 7zSTAR.* ProgIDs set
    from Tools > Options > System. Phase A exports them and phase D puts
    them back as soon as it has checked they went, so the window in which they
    are absent is a few lines rather than the rest of the run. If something
    does interrupt it in there, the .reg files are in
    obj\sparse-test\assoc-backup and `reg import` on each one restores them;
    a re-run will not overwrite that backup with an empty one.

    Run it after any change to the Sparse* custom actions, to their
    conditions or sequencing, or to Setup-ShellIntegration.ps1. It relaunches
    itself through UAC - msiexec cannot install a per-machine package without
    elevation.

    What it does NOT cover, and no script can: whether the entry actually
    appears in the first-level menu. Right-click a file and look.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File installer\Test-SparseIntegration.ps1
    powershell -ExecutionPolicy Bypass -File installer\Test-SparseIntegration.ps1 -Msi dist\7zSTAR-26.06.1-x64.msi
#>
[CmdletBinding()]
param(
    # Defaults to the newest .msi in installer\dist.
    [string]$Msi,
    [string]$OutDir,

    # A second package of the same product for phase C3: a higher version, or
    # the same version rebuilt (it has its own ProductCode, so it installs as
    # a major upgrade). Not freshness-checked: it is a test build by nature.
    [string]$UpgradeMsi,

    # Install an .msi that carries no source stamp (a downloaded release, say)
    # or whose stamp no longer matches the source. Off by default: installing
    # and uninstalling an old package tests nothing about this tree. The skip
    # is logged to build\logs\freshness-skips.log.
    [switch]$SkipFreshnessCheck,

    # Internal to the UAC relaunch; not for callers. The unelevated run has
    # done the check (or logged the skip) and leaves a one-time handoff file in
    # OutDir holding this token and the .msi digest it saw. The elevated child
    # accepts the token only if it matches that file, and only installs an
    # .msi with that exact digest - so it neither repeats the check nor logs
    # the skip a second time, and a token alone cannot skip anything.
    [Parameter(DontShow)]
    [string]$FreshnessToken
)

$ErrorActionPreference = 'Stop'

$PackageName  = '7zSTAR'
# Nothing is trusted any more; these are what older builds trusted, which an
# install must leave (or make) absent.
$OldCertSubjects = @('CN=7zSTAR project', 'CN=7-ZSTar project')
$ShellExtId   = '{E9471EF7-A2B2-46B9-95AB-E4421B50C777}'
$InstallDir   = 'C:\Program Files\7zSTAR'
$ProgIdPrefix = '7zSTAR.'
$UserClasses  = 'Registry::HKEY_CURRENT_USER\Software\Classes'

# $PSScriptRoot is empty while parameter defaults are bound on PowerShell 5.1,
# so anything derived from this script's location is resolved here.
function Get-SelfPath {
    if ($PSCommandPath) { return $PSCommandPath }
    if ($MyInvocation.MyCommand.Path) { return $MyInvocation.MyCommand.Path }
    return $null
}
$self = Get-SelfPath
$selfDir = if ($self) { Split-Path -Parent $self } else { (Get-Location).Path }

# The unsigned package's family and its App extensions switch, derived from
# Setup-ShellIntegration.ps1 next to this script rather than copied: the
# publisher string and the HKCU root are read from it, and the family name is
# computed the way Windows does (and Setup's Get-FamilyName does) - the first
# 64 bits of SHA-256 over the UTF-16LE publisher, Crockford base32. Changing
# the publisher (installer\GUIDS.md) then needs no edit here.
$setupText = [IO.File]::ReadAllText((Join-Path $selfDir 'Setup-ShellIntegration.ps1'))
$publisher = [regex]::Match($setupText, "\`$PackagePublisher\s*=\s*'([^']+)'").Groups[1].Value
$menuRoot  = [regex]::Match($setupText, "\`$MenuChoiceRoot\s*=\s*'([^']+)'").Groups[1].Value
if (-not $publisher -or -not $menuRoot) { throw 'Could not read $PackagePublisher / $MenuChoiceRoot from Setup-ShellIntegration.ps1' }
$hash = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::Unicode.GetBytes($publisher))
$bits = (@(0..7 | ForEach-Object { [Convert]::ToString($hash[$_], 2).PadLeft(8, '0') }) -join '') + '0'
$Family = $PackageName + '_' + ((@(0..12 | ForEach-Object { '0123456789abcdefghjkmnpqrstvwxyz'[[Convert]::ToInt32($bits.Substring($_ * 5, 5), 2)] })) -join '')
$MenuChoiceKey = "$menuRoot\$Family"
if (-not $Msi) {
    # Newest .msi for THIS machine's architecture, not simply the newest one:
    # Build-Package.ps1 is usually run for all three in a row, so "newest"
    # is whichever was packaged last and would try to install an arm64
    # package on an x64 box.
    $hostArch = switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        'x86'   { 'x86' }
        default { 'x64' }
    }
    $Msi = (Get-ChildItem (Join-Path $selfDir 'dist') -Filter "*-$hostArch.msi" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
    if (-not $Msi) {
        throw ("No *-$hostArch.msi in installer\dist. Build one first: " +
               "pwsh installer\Build-Package.ps1 -Platform $hostArch")
    }
}
if (-not $OutDir) { $OutDir = Join-Path $selfDir 'obj\sparse-test' }
New-Item -ItemType Directory -Force $OutDir | Out-Null

# Before any UAC prompt or install: is this .msi the one the current source
# produces? The elevated child relaunched by this script holds the .msi to
# what the unelevated run checked instead (see -FreshnessToken).
. (Join-Path (Split-Path $selfDir -Parent) 'build\SourceStamp.ps1')
$handoff = ConvertTo-FullPath (Join-Path $OutDir 'freshness-handoff.json')
if ($FreshnessToken) {
    $rec = $null
    if (Test-Path -LiteralPath $handoff) {
        try { $rec = [IO.File]::ReadAllText($handoff) | ConvertFrom-Json } catch { $rec = $null }
        Remove-Item -LiteralPath $handoff -Force -ErrorAction SilentlyContinue   # one use only
    }
    if (-not $rec -or "$($rec.token)" -cne $FreshnessToken) {
        throw "-FreshnessToken is internal to the UAC relaunch and does not match $handoff. Run the script without it."
    }
    $have = if (Test-Path -LiteralPath $Msi) { Get-ArtifactDigest $Msi } else { $null }
    if (-not $have -or "$($rec.length)" -ne "$($have.length)" -or "$($rec.sha256)" -ne $have.sha256) {
        throw "$Msi is not the file the freshness check saw (replaced while UAC was waiting?). Run the script again."
    }
    $msiDigest = $have
} else {
    # Digest taken before the check: a file swapped in between fails the
    # child's comparison rather than being installed unverified.
    $msiDigest = if (Test-Path -LiteralPath $Msi) { Get-ArtifactDigest $Msi } else { $null }
    Assert-ArtifactFresh -Path $Msi -Skip:$SkipFreshnessCheck -Caller 'Test-SparseIntegration.ps1'
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Admin)) {
    Write-Host 'Not elevated - relaunching through UAC...'
    # A PowerShell 7 parent exports its own PSModulePath, which makes a 5.1
    # child load PS7 core modules and fail to autoload PKI.
    $env:PSModulePath = "$env:ProgramFiles\WindowsPowerShell\Modules;" +
                        "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules"
    # System32 powershell.exe, not the Store-provisioned pwsh: the WindowsApps
    # alias cannot be elevated and fails with a misleading "cancelled by user".
    $host51 = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    if (-not $msiDigest) { throw "MSI not found: $Msi" }
    $token = [guid]::NewGuid().ToString('N')
    $json = [ordered]@{ token = $token; length = $msiDigest.length; sha256 = $msiDigest.sha256 } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText($handoff, $json, (New-Object Text.UTF8Encoding $false))
    # Array form only; a single string gets re-parsed and paths keep quotes.
    # Full paths: the elevated child starts in System32, not in this directory,
    # and must find the same .msi and the handoff file.
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $self,
                 '-Msi', (ConvertTo-FullPath $Msi), '-OutDir', (ConvertTo-FullPath $OutDir),
                 '-FreshnessToken', $token)
    if ($UpgradeMsi) { $argList += @('-UpgradeMsi', (ConvertTo-FullPath $UpgradeMsi)) }
    try {
        $p = Start-Process -FilePath $host51 -Verb RunAs -ArgumentList $argList -Wait -PassThru
    } finally {
        # The child deletes it on use; this covers a cancelled UAC prompt.
        Remove-Item -LiteralPath $handoff -Force -ErrorAction SilentlyContinue
    }
    Write-Host "elevated child exit=$($p.ExitCode)"
    $report = Join-Path $OutDir 'report.txt'
    if (Test-Path -LiteralPath $report) { Get-Content -LiteralPath $report }
    exit $p.ExitCode
}

# --- elevated from here ----------------------------------------------------

$lines = New-Object Collections.Generic.List[string]
function Say($text) { Write-Host $text; $lines.Add($text) | Out-Null }

function Get-Snapshot {
    $pkg = Get-AppxPackage -Name $PackageName -ErrorAction SilentlyContinue
    $arp = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' `
                -ErrorAction SilentlyContinue |
           Where-Object { $_.DisplayName -eq '7zSTAR' } | Select-Object -First 1
    [ordered]@{
        # Recursive: Assets\ (the Settings icon) is a subfolder.
        files        = if (Test-Path $InstallDir) { @(Get-ChildItem $InstallDir -Recurse -Force | Where-Object { -not $_.PSIsContainer }).Count } else { 0 }
        assets       = if (Test-Path (Join-Path $InstallDir 'Assets')) { @(Get-ChildItem (Join-Path $InstallDir 'Assets') -Filter *.png).Count } else { 0 }
        msix         = Test-Path (Join-Path $InstallDir '7zSTAR.msix')
        cer          = Test-Path (Join-Path $InstallDir '7zSTAR.cer')
        setupScript  = Test-Path (Join-Path $InstallDir 'Setup-ShellIntegration.ps1')
        package      = if ($pkg) { $pkg.PackageFullName } else { '' }
        # Machine-wide: staged, or registered for any account.
        allUsers     = @(Get-AppxPackage -AllUsers -Name $PackageName -ErrorAction SilentlyContinue).Count
        menuChoice   = if (Test-Path -LiteralPath $MenuChoiceKey) {
                           "$((Get-ItemProperty -LiteralPath $MenuChoiceKey -ErrorAction SilentlyContinue).Enabled)" } else { '' }
        trustedCerts = @(Get-ChildItem Cert:\LocalMachine\TrustedPeople, Cert:\CurrentUser\TrustedPeople -ErrorAction SilentlyContinue |
                         Where-Object { $OldCertSubjects -contains $_.Subject }).Count
        clsidServer  = (Get-ItemProperty -LiteralPath "Registry::HKEY_CLASSES_ROOT\CLSID\$ShellExtId\InprocServer32" `
                            -ErrorAction SilentlyContinue).'(default)'
        # HKCR\*\... : the * is a real key name, not a wildcard, so this needs
        # -LiteralPath. Without it the provider enumerates the whole hive and
        # never returns.
        shellexFiles = (Get-ItemProperty -LiteralPath "Registry::HKEY_CLASSES_ROOT\*\shellex\ContextMenuHandlers\7zSTAR" `
                            -ErrorAction SilentlyContinue).'(default)'
        arpVersion   = if ($arp) { $arp.DisplayVersion } else { '' }
        startMenu    = Test-Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\7zSTAR"
        # The Default Programs registration - 270-odd rows the installer writes
        # machine-wide. Counted rather than listed, but counted here on purpose:
        # without these three the "back to BEFORE state" comparison would report
        # a clean uninstall while leaving every ProgID behind.
        progIds      = @(Get-ChildItem 'Registry::HKEY_LOCAL_MACHINE\Software\Classes' -ErrorAction SilentlyContinue |
                         Where-Object { $_.PSChildName -like '7zSTAR.*' }).Count
        capabilities = Test-Path 'Registry::HKEY_LOCAL_MACHINE\Software\7zSTAR\Capabilities'
        registeredApp = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\RegisteredApplications' `
                            -ErrorAction SilentlyContinue).'7zSTAR'
    }
}

function Show-Snapshot($name, $s) {
    Say "--- $name"
    foreach ($k in $s.Keys) { Say ("      {0,-14}{1}" -f $k, $s[$k]) }
}

function Invoke-Msi($mode, $logName, $extraArgs, $package = $Msi) {
    $log = Join-Path $OutDir $logName
    $argList = @($mode, $package) + @($extraArgs) + @('/qn', '/l*v', $log)
    $p = Start-Process msiexec.exe -ArgumentList $argList -Wait -PassThru
    Say ("    msiexec {0} {1}-> exit {2}   log={3}" -f $mode, (@($extraArgs) -join ' '), $p.ExitCode, $logName)
    return $p.ExitCode
}

$checks = [ordered]@{}
function Check($name, $ok) { $checks[$name] = [bool]$ok }

# What Setup-ShellIntegration.ps1 logged since $since, from both places it
# writes to (the SYSTEM actions' TEMP and this account's). Machine state alone
# cannot tell a working -Stage from the -Register fallback that succeeds here
# because this script runs elevated, nor a working -Unstage from Windows
# dropping a package nobody has registered any more; the log can.
function Get-ShellLog([datetime]$since) {
    $out = @()
    # SYSTEM writes one new file per run under the Windows directory's Temp;
    # every other account appends to its own %TEMP% file.
    $files = @(Get-ChildItem (Join-Path $env:SystemRoot 'Temp') -Filter '7zSTAR-shell-setup-*.log' -ErrorAction SilentlyContinue |
                ForEach-Object { $_.FullName }) + @(Join-Path $env:TEMP '7zSTAR-shell-setup.log')
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        foreach ($line in Get-Content -LiteralPath $f -Encoding utf8) {
            $t = [datetime]::MinValue
            if ($line.Length -ge 19 -and [datetime]::TryParse($line.Substring(0, 19), [ref]$t) -and $t -ge $since) { $out += $line }
        }
    }
    return $out
}

# Every run of Setup-ShellIntegration.ps1 writes "--- run <steps> | ... | pid N"
# and, on every way out, "--- end <steps> | pid N | exit <code>". Returns what is
# wrong: a run that failed, and a run that has no end line - killed, or thrown
# outside its own handling - which a search for failures alone would miss.
function Get-RunProblems([string[]]$log) {
    $bad = @()
    for ($i = 0; $i -lt $log.Count; $i++) {
        $m = [regex]::Match($log[$i], '\] --- run (?<s>.*?) \| .*\| pid (?<p>\d+)$')
        if (-not $m.Success) { continue }
        $end = $null
        for ($j = $i + 1; $j -lt $log.Count; $j++) {
            $e = [regex]::Match($log[$j], '\] --- end (?<s>.*?) \| pid (?<p>\d+) \| exit (?<c>\d+)')
            if ($e.Success -and $e.Groups['p'].Value -eq $m.Groups['p'].Value -and $e.Groups['s'].Value -eq $m.Groups['s'].Value) { $end = $e; break }
        }
        if (-not $end) { $bad += "$($m.Groups['s'].Value) (pid $($m.Groups['p'].Value)) has no end line" }
        elseif ($end.Groups['c'].Value -ne '0') { $bad += "$($m.Groups['s'].Value) exit $($end.Groups['c'].Value)" }
    }
    return $bad
}

function Get-ProgIdCount {
    @(Get-ChildItem $UserClasses -ErrorAction SilentlyContinue |
      Where-Object { $_.PSChildName -like "$ProgIdPrefix*" }).Count
}

# File types still naming a 7zSTAR ProgID that no longer exists. Counting the
# ProgIDs alone is not enough: deleting them while the extensions still point
# at them is precisely the blank-icon state the cleanup exists to avoid, and an
# earlier version of it did exactly that while this test reported green.
function Get-DanglingExtCount {
    $n = 0
    foreach ($k in Get-ChildItem $UserClasses -ErrorAction SilentlyContinue |
                   Where-Object { $_.PSChildName -like '.*' }) {
        $def = (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue).'(default)'
        if ($def -like "$ProgIdPrefix*" -and
            -not (Test-Path -LiteralPath (Join-Path $UserClasses $def))) { $n++ }
    }
    return $n
}

# The file associations under test are the ones the user set by hand in the
# file manager, and phase D really deletes them - that is the behaviour being
# checked. Export them first and put them back in phase G, so running the
# acceptance test is not a destructive act.
function Backup-Associations($dir) {
    New-Item -ItemType Directory -Force $dir | Out-Null
    # Never overwrite a backup with an empty one. If a previous run was
    # interrupted after phase D, the associations are already gone and the .reg
    # files sitting here are the only copy of them - clearing those and then
    # exporting the now-empty hive would destroy the user's associations for
    # good.
    if ((Get-ProgIdCount) -eq 0) {
        $existing = @(Get-ChildItem $dir -Filter *.reg -ErrorAction SilentlyContinue)
        if ($existing.Count -gt 0) {
            Write-Host ("    keeping the $($existing.Count) .reg file(s) already in $dir - " +
                        "nothing is registered now, so they are probably from an interrupted run")
            return $existing.Count
        }
    }
    Get-ChildItem $dir -Filter *.reg -ErrorAction SilentlyContinue | Remove-Item -Force
    $keys = @()
    foreach ($k in Get-ChildItem $UserClasses -ErrorAction SilentlyContinue) {
        if ($k.PSChildName -like "$ProgIdPrefix*") { $keys += $k.PSChildName; continue }
        if ($k.PSChildName -notlike '.*') { continue }
        $def = (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue).'(default)'
        $owp = Get-ItemProperty -LiteralPath (Join-Path $k.PSPath 'OpenWithProgids') -ErrorAction SilentlyContinue
        $hasOwp = $owp -and @($owp.PSObject.Properties | Where-Object { $_.Name -like "$ProgIdPrefix*" }).Count
        if (($def -like "$ProgIdPrefix*") -or $hasOwp) { $keys += $k.PSChildName }
    }
    $i = 0
    foreach ($k in $keys) {
        $null = & reg.exe export "HKCU\Software\Classes\$k" (Join-Path $dir ("k{0:d3}.reg" -f $i++)) /y 2>&1
    }
    return $keys.Count
}

function Restore-Associations($dir) {
    $n = 0
    foreach ($f in Get-ChildItem $dir -Filter *.reg -ErrorAction SilentlyContinue) {
        $null = & reg.exe import $f.FullName 2>&1
        $n++
    }
    return $n
}

Say "=== A. clean slate ==="
Say "    msi: $Msi"
$assocBackup = Join-Path $OutDir 'assoc-backup'
$progIdsBefore = Get-ProgIdCount
Say "    backing up $(Backup-Associations $assocBackup) association key(s), $progIdsBefore ProgID(s) -> $assocBackup"
foreach ($pkg in @(Get-AppxPackage -AllUsers -Name $PackageName -ErrorAction SilentlyContinue)) {
    if (-not $pkg) { continue }
    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers
    Say "    removed package $($pkg.PackageFullName) for all users"
}
Get-ChildItem Cert:\LocalMachine\TrustedPeople -ErrorAction SilentlyContinue |
    Where-Object { $OldCertSubjects -contains $_.Subject } |
    ForEach-Object { Remove-Item -LiteralPath $_.PSPath -Force; Say "    untrusted $($_.Thumbprint) ($($_.Subject))" }
if (Test-Path -LiteralPath $MenuChoiceKey) {
    Remove-Item -LiteralPath $MenuChoiceKey -Recurse -Force
    Say "    removed the App extensions switch for $Family"
}
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -eq '7zSTAR' } |
    ForEach-Object {
        $p = Start-Process msiexec.exe -ArgumentList @('/x', $_.PSChildName, '/qn') -Wait -PassThru
        Say "    uninstalled existing $($_.PSChildName) -> exit $($p.ExitCode)"
    }

Say ''
Say '=== B. snapshot BEFORE ==='
$before = Get-Snapshot
Show-Snapshot 'BEFORE' $before

Say ''
Say '=== C. install (default) ==='
$sinceC = (Get-Date).AddSeconds(-1)
Check 'install exit 0' ((Invoke-Msi '/i' 'install.log' @()) -eq 0)
$logC = @(Get-ShellLog $sinceC)
$logC | ForEach-Object { Say "      log: $_" }
$onC = Get-Snapshot
Show-Snapshot 'INSTALLED' $onC
Check 'msix installed'                 $onC.msix
Check 'no certificate installed'       (-not $onC.cer)
Check 'setup script installed'         $onC.setupScript
Check 'nothing trusted on install'     ($onC.trustedCerts -eq 0)
# Staged by SparseStage and registered from what was staged - not by
# -Register's elevated fallback, which only works because this run is elevated
# and would hide a broken SparseStage.
Check 'package staged on install'      ($onC.allUsers -ge 1 -and
                                        @($logC | Where-Object { $_ -match '\] --- run -Stage \|.*\(system\)' }).Count -ge 1 -and
                                        @($logC | Where-Object { $_ -match "\] staged $Family " }).Count -ge 1)
Check 'three logos in Assets\'         ($onC.assets -eq 3)
$badC = @(Get-RunProblems $logC)
$badC | ForEach-Object { Say "      ** $_" }
Check 'every install step ran to the end, exit 0' ($badC.Count -eq 0 -and @($logC | Where-Object { $_ -match '\] --- run ' }).Count -ge 4)
Check 'registered what was staged'     (@($logC | Where-Object { $_ -match 'registering the staged .* failed' }).Count -eq 0)
Check 'package registered on install'  ($onC.package -ne '')
Check 'App extensions switch set to 1' ($onC.menuChoice -eq '1')
Check 'classic menu still registered'  ($onC.shellexFiles -eq $ShellExtId)
Check 'ProgIDs registered machine-wide' ($onC.progIds -gt 0)
Check 'listed in Default apps'          ($onC.capabilities -and $onC.registeredApp)

Say ''
Say '=== C2. switched off, then repaired ==='
# What Settings > Personalization > Context menu > App extensions writes when
# the user turns 7zSTAR off. A repair must leave it off.
if (-not (Test-Path -LiteralPath $MenuChoiceKey)) { New-Item -Path $MenuChoiceKey -Force | Out-Null }
New-ItemProperty -LiteralPath $MenuChoiceKey -Name Enabled -PropertyType DWord -Value 0 -Force | Out-Null
Check 'repair exit 0' ((Invoke-Msi '/fa' 'repair.log' @()) -eq 0)
$onC2 = Get-Snapshot
Show-Snapshot 'REPAIRED' $onC2
Check 'switch still off after repair'   ($onC2.menuChoice -eq '0')
Check 'package registered after repair' ($onC2.package -ne '')

Say ''
Say '=== C3. upgrade over it, switched off ==='
# The installed package, for phase D: uninstalling the first .msi after an
# upgrade would find its ProductCode gone.
$installedMsi = $Msi
if ($UpgradeMsi) {
    $wi = New-Object -ComObject WindowsInstaller.Installer
    $db = $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @((ConvertTo-FullPath $UpgradeMsi), 0))
    $vw = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @("SELECT ``Value`` FROM ``Property`` WHERE ``Property`` = 'ProductVersion'"))
    $null = $vw.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $vw, $null)
    $rec = $vw.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $vw, $null)
    $upVersion = $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, @(1))
    $null = $vw.GetType().InvokeMember('Close', 'InvokeMethod', $null, $vw, $null)
    foreach ($o in $rec, $vw, $db, $wi) { $null = [Runtime.InteropServices.Marshal]::ReleaseComObject($o) }
    # Package versions have four fields (Build-Package.ps1).
    $upPackage = (@($upVersion -split '\.') + @('0', '0', '0', '0'))[0..3] -join '.'
    $sinceC3 = (Get-Date).AddSeconds(-1)
    $log3 = Join-Path $OutDir 'upgrade.log'
    $p3 = Start-Process msiexec.exe -ArgumentList @('/i', "`"$(ConvertTo-FullPath $UpgradeMsi)`"", '/qn', '/l*v', "`"$log3`"") -Wait -PassThru
    Say "    msiexec /i (upgrade to $upVersion) -> exit $($p3.ExitCode)   log=upgrade.log"
    $installedMsi = $UpgradeMsi
    Check 'upgrade exit 0' ($p3.ExitCode -eq 0)
    $onC3 = Get-Snapshot
    Show-Snapshot 'UPGRADED' $onC3
    # Windows drops a package once nobody has it registered, on its own time:
    # an old registration removed late must not take the new one with it.
    Start-Sleep 15
    $onC3b = Get-Snapshot
    $logC3 = @(Get-ShellLog $sinceC3)
    $logC3 | ForEach-Object { Say "      log: $_" }
    $badC3 = @(Get-RunProblems $logC3)
    $badC3 | ForEach-Object { Say "      ** $_" }
    Check 'one 7zSTAR installed after upgrade'      ($onC3b.arpVersion -eq $upVersion)
    Check 'new package registered after upgrade'    ($onC3.package -match ('^7zSTAR_' + [regex]::Escape($upPackage) + '_'))
    Check 'still registered 15 s later'             ($onC3b.package -eq $onC3.package -and $onC3b.allUsers -ge 1)
    Check 'switch still off after upgrade'          ($onC3b.menuChoice -eq '0')
    Check 'upgrade registered what was staged'      (@($logC3 | Where-Object { $_ -match 'registering the staged .* failed' }).Count -eq 0)
    Check 'every upgrade step ran to the end, exit 0' ($badC3.Count -eq 0 -and @($logC3 | Where-Object { $_ -match '\] --- run ' }).Count -ge 4)
} else {
    Say '    SKIP: no -UpgradeMsi given (build one with a higher version to test a same-family upgrade)'
}

Say ''
Say '=== D. uninstall ==='
$sinceD = (Get-Date).AddSeconds(-1)
Check 'uninstall exit 0' ((Invoke-Msi '/x' 'uninstall.log' @() $installedMsi) -eq 0)
$logD = @(Get-ShellLog $sinceD)
$logD | ForEach-Object { Say "      log: $_" }
$onD = Get-Snapshot
Show-Snapshot 'UNINSTALLED' $onD
Check 'package gone after uninstall'    ($onD.package -eq '')
# Windows may drop a package once its last user unregisters it, so an empty
# list alone does not show SparseUnstage ran; its own log line does.
Check 'package gone for all users'      ($onD.allUsers -eq 0)
# By the run headers the script writes, plus the step's own result line.
Check 'SparseUnstage ran'               (@($logD | Where-Object { $_ -match '\] --- run -Unstage \|.*\(system\)' }).Count -ge 1 -and
                                         @($logD | Where-Object { $_ -match 'for all users$' -and $_ -match '\] (removed |no package to remove)' }).Count -ge 1)
Check 'SparseForgetMenuChoice ran'      (@($logD | Where-Object { $_ -match '\] --- run -ForgetMenuChoice \|' }).Count -ge 1 -and
                                         @($logD | Where-Object { $_ -match '\] (forgot menu choice|no menu choice to forget)' }).Count -ge 1)
$badD = @(Get-RunProblems $logD)
$badD | ForEach-Object { Say "      ** $_" }
Check 'every uninstall step ran to the end, exit 0' ($badD.Count -eq 0 -and @($logD | Where-Object { $_ -match '\] --- run ' }).Count -ge 4)
Check 'switch gone after uninstall'     ($onD.menuChoice -eq '')
Check 'nothing trusted after uninstall' ($onD.trustedCerts -eq 0)
Check 'files gone after uninstall'      ($onD.files -eq 0)
Check 'clsid gone after uninstall'      ([string]::IsNullOrEmpty($onD.clsidServer))
Check 'ARP gone after uninstall'        ($onD.arpVersion -eq '')
Check 'ProgIDs gone after uninstall'    ($onD.progIds -eq 0)
Check 'Default apps entry gone'         (-not $onD.capabilities -and -not $onD.registeredApp)
Check 'back to BEFORE state'            (($onD | ConvertTo-Json -Compress) -eq ($before | ConvertTo-Json -Compress))
# Only meaningful when there were associations to clear in the first place.
$progIdsAfterD = Get-ProgIdCount
$danglingAfterD = Get-DanglingExtCount
Say "    7zSTAR ProgIDs: $progIdsBefore before -> $progIdsAfterD after uninstall"
Say "    file types left pointing at a missing ProgID: $danglingAfterD"
if ($progIdsBefore -gt 0) {
    Check 'user associations removed on uninstall' ($progIdsAfterD -eq 0)
    Check 'no file type left pointing at a deleted ProgID' ($danglingAfterD -eq 0)
} else {
    Say '    (no associations were set, so those checks are skipped)'
}

# Restored here, immediately, and not at the end of the run. Everything after
# this point is more msiexec, and anything that stops the script in the middle
# of it - a hang, Ctrl-C, a reboot - would otherwise leave the user's file
# associations deleted with only the .reg files to show for it.
if ($progIdsBefore -gt 0) {
    Say "    re-imported $(Restore-Associations $assocBackup) association key(s)"
    $progIdsRestored = Get-ProgIdCount
    Say "    7zSTAR ProgIDs restored: $progIdsRestored (was $progIdsBefore)"
    Check 'associations restored after the check' ($progIdsRestored -eq $progIdsBefore)
}

Say ''
Say '=== E. install with SPARSE=0 (the documented opt-out) ==='
Check 'SPARSE=0 install exit 0' ((Invoke-Msi '/i' 'install-sparse0.log' @('SPARSE=0')) -eq 0)
$onE = Get-Snapshot
Show-Snapshot 'INSTALLED (SPARSE=0)' $onE
Check 'SPARSE=0 still installs the program' ($onE.files -gt 0)
Check 'SPARSE=0 keeps the classic menu'     ($onE.shellexFiles -eq $ShellExtId)
Check 'SPARSE=0 trusts nothing'             ($onE.trustedCerts -eq 0)
Check 'SPARSE=0 stages nothing'             ($onE.allUsers -eq 0)
Check 'SPARSE=0 registers nothing'          ($onE.package -eq '')
Check 'SPARSE=0 sets no switch'             ($onE.menuChoice -eq '')

Say ''
Say '=== F. uninstall after SPARSE=0 ==='
# KEEPASSOC=1: the association cleanup was already exercised in phase D, and
# there is nothing left to clear. Passing it here also covers the opt-out
# reaching the elevated half of the install (it is in SecureCustomProperties).
Check 'SPARSE=0 uninstall exit 0' ((Invoke-Msi '/x' 'uninstall-sparse0.log' @('KEEPASSOC=1')) -eq 0)
$onF = Get-Snapshot
Show-Snapshot 'UNINSTALLED (after SPARSE=0)' $onF
Check 'SPARSE=0 leaves no residue' (($onF | ConvertTo-Json -Compress) -eq ($before | ConvertTo-Json -Compress))

Say ''
Say '=== verdict ==='
$fail = 0
foreach ($k in $checks.Keys) {
    if (-not $checks[$k]) { $fail++ }
    Say ("  [{0}] {1}" -f $(if ($checks[$k]) { 'PASS' } else { 'FAIL' }), $k)
}
Say ("  {0}/{1} checks passed" -f ($checks.Count - $fail), $checks.Count)
Say '  (the first-level menu itself is not machine-checkable: right-click a file)'

Say ''
Say '=== G. reinstall, leaving the machine with 7zSTAR installed ==='
$null = Invoke-Msi '/i' 'reinstall.log' @()
Say "    7zSTAR ProgIDs: $(Get-ProgIdCount) (was $progIdsBefore before the run)"
Show-Snapshot 'FINAL' (Get-Snapshot)

$lines | Set-Content (Join-Path $OutDir 'report.txt') -Encoding utf8
exit $fail
