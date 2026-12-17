<#
.SYNOPSIS
    Check that Setup-ShellIntegration.ps1 -RemoveAssociations removes exactly
    this product's file associations and nothing else.

.DESCRIPTION
    Runs the real script - through its -ClassesRoot hook - against a scratch
    key under HKCU, because the live version deletes every 7zSTAR.* ProgID it
    finds and cannot be exercised against the real hive without destroying the
    user's own associations.

    Both halves matter. Removing too little leaves a file type pointing at a
    ProgID whose icon and command are a deleted executable, which Explorer
    draws as a blank icon - the bug this cleanup exists to fix, and one an
    earlier implementation shipped: Remove-ItemProperty cannot delete a key's
    unnamed (default) value, and fails at it silently. Removing too much takes
    away an association the user has since given to another program.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File installer\Test-RemoveAssociations.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# $PSScriptRoot is not populated during parameter binding on 5.1, so this is
# resolved in the body.
$selfDir = if ($PSCommandPath) { Split-Path -Parent $PSCommandPath }
           elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path }
           else { (Get-Location).Path }
$script = Join-Path $selfDir 'Setup-ShellIntegration.ps1'
if (-not (Test-Path -LiteralPath $script)) { throw "not found: $script" }

$root   = 'Software\7zSTAR-assoc-test'
$rootPs = "Registry::HKEY_CURRENT_USER\$root"

function New-Key($rel, $default) {
    $p = "$rootPs\$rel"
    New-Item -Path $p -Force | Out-Null
    if ($null -ne $default) { Set-ItemProperty -LiteralPath $p -Name '(default)' -Value $default }
    return $p
}

Remove-Item -LiteralPath $rootPs -Recurse -Force -ErrorAction SilentlyContinue
New-Item -Path $rootPs -Force | Out-Null

# Stand-ins for this install and for a portable copy elsewhere, each with a
# 7zFM.exe: which of the two a ProgID's open command names decides its fate.
$tmpBase = Join-Path $env:TEMP '7zSTAR-assoc-test'
$inst = Join-Path $tmpBase 'install'
$port = Join-Path $tmpBase 'portable'
# Shares $inst's name as a prefix: outside the install all the same.
$adj  = Join-Path $tmpBase 'install2'
Remove-Item -LiteralPath $tmpBase -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $inst, $port, $adj | Out-Null
foreach ($f in (Join-Path $inst '7zFM.exe'), (Join-Path $port '7zFM.exe'),
               (Join-Path $adj '7zFM.exe'), (Join-Path $port 'other.exe')) {
    Set-Content -LiteralPath $f -Value ''
}
function New-ProgId($name, $exe) {
    New-Key $name '7zSTAR archive' | Out-Null
    New-Key "$name\shell\open\command" "`"$exe`" `"%1`"" | Out-Null
}

# .keep7z  ours outright                  -> must go, key and all
# .other   someone else's, but we are in
#          its OpenWithProgids            -> only our value may go
# .mixed   nothing to do with us          -> must not be touched
New-Key '.keep7z' '7zSTAR.keep7z' | Out-Null
$other = New-Key '.other' 'OtherApp.other'
New-Item -Path "$other\OpenWithProgids" -Force | Out-Null
# Empty REG_SZ, which is the shape Explorer writes: OpenWithProgids carries
# meaning in its value *names*, and the values themselves are empty.
Set-ItemProperty -LiteralPath "$other\OpenWithProgids" -Name '7zSTAR.other' -Value '' -Type String
Set-ItemProperty -LiteralPath "$other\OpenWithProgids" -Name 'OtherApp.other' -Value '' -Type String
New-Key '.mixed' 'OtherApp.mixed' | Out-Null
New-Key '7zSTAR.keep7z' '7zSTAR archive' | Out-Null
New-Key '7zSTAR.other'  '7zSTAR archive' | Out-Null
New-Key 'OtherApp.other' 'Other app file' | Out-Null
New-Key 'OtherApp.mixed' 'Other app file' | Out-Null
# .here    ours, command into this install -> must go
# .port    a portable copy's, still there  -> must stay, with its file type,
#          and as a candidate in .other's OpenWithProgids
# .adj     the same, in install2\          -> must stay (prefix is not parent)
# .gone    command names a missing program -> must go (dangling)
# .notfm   names an existing program that
#          is not 7zFM.exe                 -> must go
New-Key '.here' '7zSTAR.here' | Out-Null
New-Key '.port' '7zSTAR.port' | Out-Null
New-Key '.adj' '7zSTAR.adj' | Out-Null
New-Key '.gone' '7zSTAR.gone' | Out-Null
New-Key '.notfm' '7zSTAR.notfm' | Out-Null
New-ProgId '7zSTAR.here' (Join-Path $inst '7zFM.exe')
New-ProgId '7zSTAR.port' (Join-Path $port '7zFM.exe')
New-ProgId '7zSTAR.adj' (Join-Path $adj '7zFM.exe')
New-ProgId '7zSTAR.gone' (Join-Path $tmpBase 'missing\7zFM.exe')
New-ProgId '7zSTAR.notfm' (Join-Path $port 'other.exe')
Set-ItemProperty -LiteralPath "$other\OpenWithProgids" -Name '7zSTAR.port' -Value '' -Type String

# 7-ZSTar 26.05.1's prefix, for -RemoveLegacyAssociations. The old install
# folder is simulated under a LOCALAPPDATA the child process is given, which
# makes <it>\Programs\7-ZSTar one of the script's legacy folders.
# .lgone   old ProgID, program removed      -> must go
# .lold    old ProgID, old install folder
#          still holding a 7zFM.exe (locked
#          file survived the upgrade)        -> must go
# .lport   old ProgID, an old portable copy
#          that still exists                -> must stay
$lad = Join-Path $tmpBase 'lad'
$oldInst = Join-Path $lad 'Programs\7-ZSTar'
New-Item -ItemType Directory -Force $oldInst | Out-Null
Set-Content -LiteralPath (Join-Path $oldInst '7zFM.exe') -Value ''
function New-LegacyProgId($name, $exe) {
    New-Key $name '7-ZSTar archive' | Out-Null
    New-Key "$name\shell\open\command" "`"$exe`" `"%1`"" | Out-Null
}
New-Key '.lgone' '7-ZSTar.lgone' | Out-Null
New-Key '.lold' '7-ZSTar.lold' | Out-Null
New-Key '.lport' '7-ZSTar.lport' | Out-Null
# .ldang   names an old ProgID that no longer
#          exists (26.05.1's own, removed by
#          its uninstall)                    -> must go
New-Key '.ldang' '7-ZSTar.ldang' | Out-Null
# With -KeepUnreachable (what -Machine turns on, running as SYSTEM):
# .lnet    old ProgID, program on a UNC path  -> must stay, never probed
# .ldrv    old ProgID, program on a drive this
#          account does not have             -> must stay; without the switch,
#                                                 like any missing program, it goes
$noDrive = @('Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z') | Where-Object { -not (Test-Path -LiteralPath "${_}:\") } | Select-Object -First 1
if (-not $noDrive) { throw 'no unused drive letter between Q and Z for the .ldrv case' }
New-Key '.lnet' '7-ZSTar.lnet' | Out-Null
New-Key '.ldrv' '7-ZSTar.ldrv' | Out-Null
New-LegacyProgId '7-ZSTar.lnet' '\\7zstar-test-nonexistent\share\7-ZSTar\7zFM.exe'
New-LegacyProgId '7-ZSTar.ldrv' "${noDrive}:\Tools\7-ZSTar\7zFM.exe"
New-LegacyProgId '7-ZSTar.lgone' (Join-Path $tmpBase 'missing-old\7zFM.exe')
New-LegacyProgId '7-ZSTar.lold' (Join-Path $oldInst '7zFM.exe')
New-LegacyProgId '7-ZSTar.lport' (Join-Path $port '7zFM.exe')
Set-ItemProperty -LiteralPath "$other\OpenWithProgids" -Name '7-ZSTar.lgone' -Value '' -Type String

Write-Host '--- before'
Get-ChildItem $rootPs | ForEach-Object {
    Write-Host ("    {0,-16} default='{1}'" -f $_.PSChildName,
                (Get-ItemProperty -LiteralPath $_.PSPath).'(default)')
}

Write-Host '--- running Setup-ShellIntegration.ps1 -RemoveAssociations against the scratch root'
& powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -Command "& '$script' -RemoveAssociations -ClassesRoot '$root' -InstallFolder '$inst'" |
    ForEach-Object { Write-Host "    $_" }

Write-Host '--- after'
$after = @{}
Get-ChildItem $rootPs | ForEach-Object {
    $d = (Get-ItemProperty -LiteralPath $_.PSPath).'(default)'
    $after[$_.PSChildName] = $d
    Write-Host ("    {0,-16} default='{1}'" -f $_.PSChildName, $d)
}
$owp = Get-ItemProperty -LiteralPath "$rootPs\.other\OpenWithProgids" -ErrorAction SilentlyContinue
$owpNames = if ($owp) { @($owp.PSObject.Properties |
                          Where-Object { $_.Name -notlike 'PS*' } |
                          ForEach-Object { $_.Name }) } else { @() }
Write-Host "    .other\OpenWithProgids = $($owpNames -join ', ')"
$afterNew = $after.Clone()

Write-Host '--- running Setup-ShellIntegration.ps1 -RemoveLegacyAssociations -KeepUnreachable'
$t0 = Get-Date
& powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -Command "`$env:LOCALAPPDATA = '$lad'; & '$script' -RemoveLegacyAssociations -KeepUnreachable -ClassesRoot '$root' -InstallFolder '$inst'" |
    ForEach-Object { Write-Host "    $_" }
$keepSecs = ((Get-Date) - $t0).TotalSeconds
$after = @{}
Get-ChildItem $rootPs | ForEach-Object { $after[$_.PSChildName] = (Get-ItemProperty -LiteralPath $_.PSPath).'(default)' }
$afterKeep = $after.Clone()

# The same without the switch, minus the UNC entry (probing a server that
# does not exist waits for a network timeout): the missing drive is now just a
# missing program.
Remove-Item -LiteralPath "$rootPs\.lnet", "$rootPs\7-ZSTar.lnet" -Recurse -Force
Write-Host '--- running -RemoveLegacyAssociations without -KeepUnreachable'
& powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -Command "`$env:LOCALAPPDATA = '$lad'; & '$script' -RemoveLegacyAssociations -ClassesRoot '$root' -InstallFolder '$inst'" |
    ForEach-Object { Write-Host "    $_" }
$after = @{}
Get-ChildItem $rootPs | ForEach-Object { $after[$_.PSChildName] = (Get-ItemProperty -LiteralPath $_.PSPath).'(default)' }
$owp = Get-ItemProperty -LiteralPath "$rootPs\.other\OpenWithProgids" -ErrorAction SilentlyContinue
$owpLegacy = if ($owp) { @($owp.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { $_.Name }) } else { @() }

# Nothing of the old prefix is left to do: the run that found nothing. On
# PowerShell 2.0 this case used to throw (ZST-301); here, at least, it must
# print the "no ProgIDs" line and write nothing to stderr.
Write-Host '--- running -RemoveLegacyAssociations again, with nothing to remove'
$emptyErr = Join-Path $tmpBase 'empty-stderr.txt'
$emptyOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -Command "`$env:LOCALAPPDATA = '$lad'; & '$script' -RemoveLegacyAssociations -ClassesRoot '$root\none' -InstallFolder '$inst'" 2> $emptyErr
$emptyOut | ForEach-Object { Write-Host "    $_" }
$emptyErrText = (Get-Content -LiteralPath $emptyErr -Raw -ErrorAction SilentlyContinue)

$checks = [ordered]@{
    'new-prefix run left every 7-ZSTar.* alone' = ($afterNew.ContainsKey('7-ZSTar.lgone') -and $afterNew.ContainsKey('7-ZSTar.lold') -and $afterNew.ContainsKey('7-ZSTar.lport') -and $afterNew['.lgone'] -eq '7-ZSTar.lgone')
    'legacy: 7-ZSTar.lgone gone (program missing)'  = (-not $after.ContainsKey('7-ZSTar.lgone'))
    'legacy: .lgone key gone entirely'              = (-not $after.ContainsKey('.lgone'))
    'legacy: 7-ZSTar.lold gone (old install folder)' = (-not $after.ContainsKey('7-ZSTar.lold'))
    'legacy: .lold key gone entirely'               = (-not $after.ContainsKey('.lold'))
    'legacy: 7-ZSTar.lport kept (portable exists)'  = $after.ContainsKey('7-ZSTar.lport')
    'legacy: .lport default kept'                   = ($after['.lport'] -eq '7-ZSTar.lport')
    'legacy: .ldang (ProgID already gone) cleared'  = (-not $after.ContainsKey('.ldang'))
    'keep-unreachable: UNC program kept (.lnet)'    = ($afterKeep.ContainsKey('7-ZSTar.lnet') -and $afterKeep['.lnet'] -eq '7-ZSTar.lnet')
    'keep-unreachable: unseen drive kept (.ldrv)'   = ($afterKeep.ContainsKey('7-ZSTar.ldrv') -and $afterKeep['.ldrv'] -eq '7-ZSTar.ldrv')
    'keep-unreachable: UNC path never probed (<15 s)' = ($keepSecs -lt 15)
    'keep-unreachable: still removed the rest (.lgone)' = (-not $afterKeep.ContainsKey('7-ZSTar.lgone'))
    'without the switch the unseen drive goes (.ldrv)' = (-not $after.ContainsKey('7-ZSTar.ldrv') -and -not $after.ContainsKey('.ldrv'))
    'new-prefix run left .ldang alone'              = ($afterNew['.ldang'] -eq '7-ZSTar.ldang')
    "legacy: .other's OpenWithProgids lost 7-ZSTar.lgone" = ($owpLegacy -notcontains '7-ZSTar.lgone')
    'legacy run left 7zSTAR.port alone'            = ($after['.port'] -eq '7zSTAR.port' -and $after.ContainsKey('7zSTAR.port'))
    'empty run: says there is nothing'              = (($emptyOut -join "`n") -match "no '7-ZSTar\.\*' ProgIDs")
    'empty run: nothing on stderr'                  = ([string]::IsNullOrWhiteSpace($emptyErrText))
}
$after = $afterNew

$more = [ordered]@{
    '.keep7z key gone entirely'            = (-not $after.ContainsKey('.keep7z'))
    '.other kept, default untouched'       = ($after['.other'] -eq 'OtherApp.other')
    ".other's OpenWithProgids lost ours"   = ($owpNames -notcontains '7zSTAR.other')
    ".other's OpenWithProgids kept theirs" = ($owpNames -contains 'OtherApp.other')
    '.mixed untouched'                     = ($after['.mixed'] -eq 'OtherApp.mixed')
    '7zSTAR.keep7z ProgID gone'           = (-not $after.ContainsKey('7zSTAR.keep7z'))
    '7zSTAR.other ProgID gone'            = (-not $after.ContainsKey('7zSTAR.other'))
    'OtherApp.other ProgID kept'           = $after.ContainsKey('OtherApp.other')
    'OtherApp.mixed ProgID kept'           = $after.ContainsKey('OtherApp.mixed')
    '7zSTAR.here ProgID gone (this install)'      = (-not $after.ContainsKey('7zSTAR.here'))
    '.here key gone entirely'                      = (-not $after.ContainsKey('.here'))
    '7zSTAR.port ProgID kept (other copy exists)' = $after.ContainsKey('7zSTAR.port')
    '.port default kept'                           = ($after['.port'] -eq '7zSTAR.port')
    ".other's OpenWithProgids kept the other copy's" = ($owpNames -contains '7zSTAR.port')
    '7zSTAR.adj ProgID kept (install2 is not install)' = $after.ContainsKey('7zSTAR.adj')
    '.adj default kept'                            = ($after['.adj'] -eq '7zSTAR.adj')
    '7zSTAR.gone ProgID gone (program missing)'   = (-not $after.ContainsKey('7zSTAR.gone'))
    '.gone key gone entirely'                      = (-not $after.ContainsKey('.gone'))
    '7zSTAR.notfm ProgID gone (not 7zFM.exe)'     = (-not $after.ContainsKey('7zSTAR.notfm'))
    '.notfm key gone entirely'                     = (-not $after.ContainsKey('.notfm'))
    # The one an earlier implementation failed: ProgIDs deleted, file types
    # left naming them.
    'no dangling 7zSTAR.* default left'   = (@($after.Values | Where-Object { $_ -like '7zSTAR.*' -and -not $after.ContainsKey($_) }).Count -eq 0)
}
foreach ($k in $more.Keys) { $checks[$k] = $more[$k] }

Write-Host '--- verdict'
$fail = 0
foreach ($k in $checks.Keys) {
    if (-not $checks[$k]) { $fail++ }
    Write-Host ("  [{0}] {1}" -f $(if ($checks[$k]) { 'PASS' } else { 'FAIL' }), $k)
}
Write-Host ("  {0}/{1} passed" -f ($checks.Count - $fail), $checks.Count)

Remove-Item -LiteralPath $rootPs -Recurse -Force
Remove-Item -LiteralPath $tmpBase -Recurse -Force
exit $fail
