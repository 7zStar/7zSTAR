# 7zSTAR installer GUIDs

These identities are what Windows and the shell use to tell 7zSTAR apart
from official 7-Zip. **Do not regenerate them.**

| GUID | Role | Where |
|---|---|---|
| `{C4AA06AB-755E-4E98-97EA-41D19AB37E21}` | **UpgradeCode (per-machine)** | `7zSTAR.wxs` |
| `{28B840BD-C033-4E68-B8CD-2B9ABAFEC520}` | **UpgradeCode (per-user)** | `7zSTAR.wxs` |
| `{E9471EF7-A2B2-46B9-95AB-E4421B50C777}` | **Shell extension CLSID** | `7zSTAR.wxs`, `sparse/AppxManifest.xml`, `CPP/7zip/Guid.txt`, `CPP/7zip/UI/Explorer/` |

The sparse MSIX package that carries the Windows 11 context menu has an
identity of its own, which is a name and a publisher rather than a GUID — but
it behaves like one of these, so it belongs here:

| Value | Role | Where |
|---|---|---|
| `7zSTAR` | MSIX `Identity/@Name` | `sparse/AppxManifest.xml`, `Setup-ShellIntegration.ps1` (`$PackageName`) |
| `CN=7zSTAR project, OID.2.25.311729368913984317654407730594956997722=1` | MSIX `Identity/@Publisher` (unsigned package) | `Build-Package.ps1` (`$UnsignedPublisher`), `Setup-ShellIntegration.ps1` (`$PackagePublisher`); `build/Test-Smoke.ps1` checks the two are identical and carry the OID; `Test-SparseIntegration.ps1` reads Setup's copy |
| `7zSTAR_pnwy0e3ybam96` | package family name that follows from the two | `Setup-ShellIntegration.ps1` computes it (`Get-FamilyName`), and so do `Test-SparseIntegration.ps1` (`$Family`, `$MenuChoiceKey`) and `build/Test-Smoke.ps1`, which checks it against this table; it keys the user's App extensions switch under `Setup-ShellIntegration.ps1`'s `$MenuChoiceRoot` |

The package is not signed. The OID attribute is what Windows requires of an
unsigned package's publisher
(<https://learn.microsoft.com/windows/msix/package/unsigned-package>), so the
two strings above must stay identical. Changing the publisher changes the
family name, and with it every user's App extensions switch and any
registration a second account made by hand. Up to the 26.06.1 test builds the
package was signed with a self-signed `CN=7zSTAR project` (family
`7zSTAR_279qz9cd4ta6r`); `Setup-ShellIntegration.ps1` removes that package and
certificate when it finds them. Moving to a CA-issued or Store signature later
means a publisher equal to that certificate's subject, without the OID - a new
family again.

## Why not upstream's

Upstream derives every installer identity from one prefix:

```
BaseId      = 23170F69-40C1-270<CpuId>
ProductId   = <BaseId>-<MmHex>-<VerBuild>0001000000
UpgradeCode = <BaseId>-0000-000004000000
```

`23170F69-40C1-...` is Igor Pavlov's. Reusing any of it would make Windows
Installer treat 7zSTAR and 7-Zip as **the same product**: installing one
would offer to upgrade or remove the other, and uninstalling one could strip
the other's registry entries. The whole point of this fork is that the two
coexist, so 7zSTAR carries its own family.

The shell extension CLSID matters for the same reason at the Explorer level:
a shared CLSID means whichever product registered last owns the context menu
for both.

## Rules

- **UpgradeCode is permanent.** It is how a future 7zSTAR recognises an
  existing install to upgrade in place. Changing it makes new versions
  install *alongside* old ones instead of replacing them. Each install scope
  (per-machine vs per-user) carries its own permanently-fixed UpgradeCode so
  Windows Installer never treats the two variants as the same product.
- **ProductCode is deliberately not pinned.** WiX generates a fresh one per
  build, which is what `MajorUpgrade` wants: each version is a distinct
  product row that replaces its predecessor.
- **Component GUIDs are mostly not pinned.** WiX v4+ derives them
  deterministically: from the install location for a file-keyed component, so
  they stay stable as long as files keep their paths, and from root, key and
  value name for a registry-keyed one.
- **Except the registry-keyed components of the per-user package.** Their
  keys are authored as `HKMU` or `HKCR`, identically in both packages, so the
  automatic GUIDs came out the same in the per-machine and the per-user MSI —
  and Windows Installer counts a component's clients across install contexts.
  With both scopes installed, uninstalling either one kept those components
  ("since another client exists") and left their registry values behind,
  including the `Path` value the other scope's package checks to refuse a
  side-by-side install. So the per-user package carries fixed GUIDs of its
  own for them, in `ComponentGuids.wxi`, and the per-machine package keeps the
  automatic ones it always had. There is one set for the 32-bit package and
  one for the 64-bit ones (x64 and arm64), because a 32-bit and a 64-bit
  component must not share a component code. They stay fixed as long as their
  key paths do.
  **They were replaced once, in 26.06.1.** The rename from 7-ZSTar changed the
  key path of every one of them (`Software\7-ZSTar` became `Software\7zSTAR`,
  `...\ContextMenuHandlers\7-ZSTar` became `...\7zSTAR`, the ProgIDs' prefix
  `7-ZSTar.` became `7zSTAR.`), and a component whose key path changes must get
  a new GUID: Windows Installer identifies a component by its GUID and expects
  the same resource behind it. Keeping the old GUIDs would have let the
  upgrade's removal of 26.05.1 and the install of 26.06.1 disagree about what
  each component owns. 26.05.1's values, for anyone reading an old log:
  x64/arm64 `{002D4F52-…}`, `{9C06E266-…}`, `{95DD3E4D-…}`, `{7E8ED003-…}`,
  `{59FB4C34-…}`, `{8831AD71-…}`, `{98F59B89-…}`, `{A8DBA1B5-…}`,
  `{1C2897A5-…}`; x86 `{E2FB7B8D-…}`, `{09DA7E0D-…}`, `{80655B82-…}`,
  `{2CECE114-…}`, `{66FCCB15-…}`, `{91FDB448-…}`, `{7E1231DA-…}`,
  `{99A03418-…}`, `{92043236-…}` (full values in git history).
  A new registry-keyed component needs an entry there too;
  `Test-MsiRegistry.ps1` fails when the two packages share any component GUID,
  but only when it is given both scopes' packages of an architecture (the
  default, every `.msi` in `dist\`, does that once both have been built); for
  a package given without its partner it warns that the check did not run.

| Per-user, x64 and arm64 | Per-user, x86 | Component |
|---|---|---|
| `{4CE4AE9E-A5D4-4BD9-B3B7-1B287C93B2A9}` | `{05DEEB66-B59D-4EC8-A9F0-8150E560731D}` | install path (`Software\7zSTAR` `Path`, `Path64`) |
| `{C8D4EE4C-0859-430F-B8AE-ADADAAC379F6}` | `{3A3CA973-20DB-4401-8169-237D217A0A51}` | `*\shellex\ContextMenuHandlers\7zSTAR` |
| `{18BE7421-047D-4E16-8FA3-7EBD27CAEBB2}` | `{18D1A732-DAFE-41E0-AB58-53179193F41C}` | `Directory\shellex\ContextMenuHandlers\7zSTAR` |
| `{A19FF0EA-36B4-4DF7-9E3E-DA47C55FFC6A}` | `{C9EE1FD8-D864-498A-8D19-E202F650C580}` | `Folder\shellex\ContextMenuHandlers\7zSTAR` |
| `{E3E60C6A-C4C8-4058-BC07-1115890D2594}` | `{41721898-BD82-450E-A01A-A5D9C21D2FC7}` | `Directory\shellex\DragDropHandlers\7zSTAR` |
| `{F695D47A-79A1-48D8-97EA-E08FC69678B9}` | `{726AA742-E0FA-4F54-94CA-EC723144CD10}` | `Drive\shellex\DragDropHandlers\7zSTAR` |
| `{2BFEDED9-CEE7-4D48-9CE3-102798729C4F}` | `{F714F1C4-DA4E-49EE-93B2-3C258CDD340B}` | `AssocProgIds` (generated by `Build-Package.ps1`) |
| `{306CF781-288C-4386-B2DC-A5491A357030}` | `{0B280EEA-4602-422A-9362-212F5C21DB29}` | `AssocOpenWith` (generated) |
| `{DBEAACDB-F8A6-4953-96AE-1BF6B998D942}` | `{38ECD666-F47F-4EE2-AB58-DFF7D096E484}` | `AssocCapabilities` (generated) |
- If the shell extension CLSID ever changes, it must change in **both**
  `7zSTAR.wxs` and the C++ side (`CPP/7zip/Guid.txt` and the Explorer
  project), or the installer will register a CLSID that no DLL implements
  and the context menu will silently not appear.
