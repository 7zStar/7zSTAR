# Help/ provenance

`7-zip.chm` is **upstream 7-Zip's compiled help file, shipped verbatim**. It is
not built here and not written here.

## Why it is vendored rather than built

Upstream keeps the HTML the help file is compiled from **outside** the source
tree. `DOC/7zip.hhp` (the HTML Help project) is in the repository and lists
`start.htm`, `general\*.htm`, `cmdline\**\*.htm` and so on - but none of those
files exist here, in the source release, or in the git repository. Only the
compiled `.chm` in upstream's **binary** packages contains them. That is the
same situation as `Lang/`, and it has the same consequence: vendor, or ship
nothing.

## Where this came from

| | |
|---|---|
| Version | 7-Zip **26.06** (2026-11-06) - the same release this fork is based on |
| Source | `https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.msi` |
| MSI SHA-256 | `6dc822569e777d9a3ecd5ffcbc22b55600af87e6c5d9810a64e8566cf5a4af9f` |
| Extracted with | `msiexec /a <msi> /qn TARGETDIR=<dir>` (administrative install - unpacks only, installs nothing) |
| File | `Files\7-Zip\7-zip.chm`, 127,444 bytes |
| File SHA-256 | `ead6f6a6b36c7bc39563d9eec1ea76f08c03c3e654e41c5e8804cbda35253b95` |

The same download that `Lang/UPSTREAM.md` documents - one unpack supplies both.

`Lang/` can be re-checked against upstream with `rebrand.py --check`; a compiled
`.chm` has no such tool, so the hash above is the check:

```powershell
(Get-FileHash Help\7-zip.chm -Algorithm SHA256).Hash
```

## What was changed

**Nothing.** The file is byte-identical to upstream's. A `.chm` is a compiled
container; the `Lang/rebrand.py` trick of rewriting the product name is not
available here, and decompiling to rebrand would mean maintaining a fork of
7-Zip's entire manual.

## What that means for readers

The help file describes **7-Zip's** interface and options, and says "7-Zip"
throughout. Everything it documents that 7-ZSTar inherited behaves the same
way; what this fork adds - zstd/brotli/lz4/lz5/lizard compression, the
one-step `tar.*` formats - it does not mention at all. `README.md` and
`CHANGELOG.md` are the reference for those, and the README's *Documentation*
section says so.

## Keeping it in step

Re-vendor from the matching release whenever the fork rebases onto a new
upstream version, exactly as for `Lang/`. If a future release ever ships the
HTML sources in-tree, build it instead: `DOC/7zip.hhp` is ready to compile
with `hhc.exe` from HTML Help Workshop.

## How it is used

`CPP/7zip/UI/FileManager/HelpUtils.cpp` opens `<directory of the running
module>\7-zip.chm`, so the file has to sit next to `7zFM.exe` - which is why
`installer/Build-Package.ps1` stages it into the package root rather than a
subfolder. When it is absent (someone copied only the .exe out of the zip),
the same function falls back to the project's online documentation instead of
handing `HtmlHelp()` a path that cannot resolve.
