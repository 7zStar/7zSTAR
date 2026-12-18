// ZStarMigrate.h -- 7zSTAR: new file
//
// One-time copy of a user's settings from HKCU\Software\7-ZSTar, where
// 7-ZSTar 26.05.1 and earlier kept them, to HKCU\Software\7zSTAR. Header-only
// so that no makefile has to list a new object; every caller is one line in
// an upstream file, marked "// 7zSTAR:". MAINTAINING.md Part 3.17 says when
// this can go.
//
// Rules:
// - Runs when the old key exists and the new key has no MigratedFrom value.
//   Not "when the new key is missing": the per-user MSI writes
//   HKCU\Software\7zSTAR\Path at install, before any program has run.
// - Copies every value and subkey that the new key does not have yet; never
//   overwrites. Skips the MSI's own entries at the top level (Path, Path32,
//   Path64, Capabilities) - copying Path would make the per-machine package
//   believe a per-user install is present (OTHERSCOPEDETECTED).
// - Writes MigratedFrom = "7-ZSTar" when everything was copied; if anything
//   failed it writes no marker, and the next run tries again. Leaves the old
//   key alone: an old portable copy may still be using it.
// - Once per module and process. Two processes migrating at the same time is
//   harmless: neither overwrites, so they write the same values.

#ifndef ZIP7_INC_ZSTAR_MIGRATE_H
#define ZIP7_INC_ZSTAR_MIGRATE_H

namespace NZStarMigrate {

static const wchar_t * const kOldKey = L"Software\\7-ZSTar";
static const wchar_t * const kNewKey = L"Software\\7zSTAR";
static const wchar_t * const kMarker = L"MigratedFrom";
static const wchar_t * const kMarkerValue = L"7-ZSTar";
static const unsigned kMaxDepth = 16;
static const DWORD kMaxName = 256;

inline bool IsTopLevelSkip(const wchar_t *name, bool isKey)
{
  if (isKey)
    return lstrcmpiW(name, L"Capabilities") == 0;
  return lstrcmpiW(name, L"Path") == 0
      || lstrcmpiW(name, L"Path32") == 0
      || lstrcmpiW(name, L"Path64") == 0
      || lstrcmpiW(name, kMarker) == 0;
}

// Returns false when anything that should have been copied was not; the
// caller then leaves the marker unwritten so that the next run tries again
// (what was copied stays, and is not copied twice: nothing is overwritten).
inline bool CopyMissing(HKEY src, HKEY dest, bool top, unsigned depth)
{
  if (depth > kMaxDepth)
    return true; // none of ours is this deep
  bool ok = true;
  for (DWORD i = 0;; i++)
  {
    wchar_t name[kMaxName];
    DWORD nameLen = kMaxName;
    DWORD type = 0, size = 0;
    const LONG res = RegEnumValueW(src, i, name, &nameLen, NULL, &type, NULL, &size);
    if (res == ERROR_NO_MORE_ITEMS)
      break;
    if (res == ERROR_MORE_DATA)
      continue; // a name longer than kMaxName: none of ours is
    if (res != ERROR_SUCCESS)
    {
      ok = false; // e.g. ERROR_KEY_DELETED: it would never end
      break;
    }
    if (top && IsTopLevelSkip(name, false))
      continue;
    const LONG there = RegQueryValueExW(dest, name, NULL, NULL, NULL, NULL);
    if (there == ERROR_SUCCESS)
      continue; // already there: never overwrite
    if (there != ERROR_FILE_NOT_FOUND)
    {
      ok = false;
      continue;
    }
    BYTE *data = new BYTE[size + 2];
    DWORD size2 = size;
    if (RegQueryValueExW(src, name, NULL, &type, data, &size2) != ERROR_SUCCESS
        || RegSetValueExW(dest, name, 0, type, data, size2) != ERROR_SUCCESS)
      ok = false;
    delete []data;
  }
  for (DWORD i = 0;; i++)
  {
    wchar_t name[kMaxName];
    DWORD nameLen = kMaxName;
    const LONG res = RegEnumKeyExW(src, i, name, &nameLen, NULL, NULL, NULL, NULL);
    if (res == ERROR_NO_MORE_ITEMS)
      break;
    if (res == ERROR_MORE_DATA)
      continue;
    if (res != ERROR_SUCCESS)
    {
      ok = false;
      break;
    }
    if (top && IsTopLevelSkip(name, true))
      continue;
    HKEY srcSub;
    if (RegOpenKeyExW(src, name, 0, KEY_READ, &srcSub) != ERROR_SUCCESS)
    {
      ok = false;
      continue;
    }
    HKEY destSub;
    if (RegCreateKeyExW(dest, name, 0, NULL, 0, KEY_READ | KEY_WRITE, NULL, &destSub, NULL) == ERROR_SUCCESS)
    {
      if (!CopyMissing(srcSub, destSub, false, depth + 1))
        ok = false;
      RegCloseKey(destSub);
    }
    else
      ok = false;
    RegCloseKey(srcSub);
  }
  return ok;
}

enum EMigrateResult
{
  k_Migrate_Skipped,    // no old key, or the marker is already there
  k_Migrate_Copied,     // copied everything and wrote the marker
  k_Migrate_Incomplete  // something failed: no marker, the next run tries again
};

// The whole migration, under any root: HKEY_CURRENT_USER in the programs, a
// scratch key in build\Test-SettingsMigration.ps1.
inline EMigrateResult MigrateUnder(HKEY root, const wchar_t *oldPath, const wchar_t *newPath)
{
  HKEY oldKey;
  if (RegOpenKeyExW(root, oldPath, 0, KEY_READ, &oldKey) != ERROR_SUCCESS)
    return k_Migrate_Skipped;
  EMigrateResult result = k_Migrate_Skipped;
  HKEY newKey;
  if (RegCreateKeyExW(root, newPath, 0, NULL, 0, KEY_READ | KEY_WRITE, NULL, &newKey, NULL) == ERROR_SUCCESS)
  {
    if (RegQueryValueExW(newKey, kMarker, NULL, NULL, NULL, NULL) == ERROR_FILE_NOT_FOUND)
    {
      result = k_Migrate_Incomplete;
      if (CopyMissing(oldKey, newKey, true, 0)
          && RegSetValueExW(newKey, kMarker, 0, REG_SZ, (const BYTE *)kMarkerValue,
              (DWORD)((lstrlenW(kMarkerValue) + 1) * sizeof(wchar_t))) == ERROR_SUCCESS)
        result = k_Migrate_Copied;
    }
    RegCloseKey(newKey);
  }
  RegCloseKey(oldKey);
  return result;
}

} // namespace NZStarMigrate

// Called once per program before the first read of the user's settings, from
// four places: FM.cpp's WinMain2, RegistryUtils.cpp's SaveCuString and
// ReadCuString (Lang), and ZipRegistry.cpp's GetKeyPath. Other readers
// (ViewSettings.cpp and the rest of RegistryUtils.cpp) do not call it; they
// rely on one of those having run first, so a new reader of the 7zSTAR key
// under HKCU that can run before them must call it too. Cheap after the first
// call: one load of a static.
inline void ZStar_MigrateUserSettings()
{
  // 0 = not started, 1 = running, 2 = done. A function-local static in an
  // inline function is one object per module, however many files include it.
  // Every read goes through an interlocked call as well: on ARM64 a plain
  // volatile load has no ordering guarantee (MSVC warning C4746, an error
  // under -WX). Comparing 2 with 2 reads the value without changing it.
  static volatile LONG s_state = 0;
  if (InterlockedCompareExchange(&s_state, 2, 2) == 2)
    return;
  if (InterlockedCompareExchange(&s_state, 1, 0) != 0)
  {
    // Another thread is copying; wait so this one does not read defaults.
    while (InterlockedCompareExchange(&s_state, 2, 2) != 2)
      Sleep(1);
    return;
  }
  // The state must reach 2 on every way out, an exception included (a failed
  // "new" in CopyMissing throws): otherwise the next caller would wait for
  // 2 forever, and in Explorer's 7-zip.dll that is a hung UI thread.
  struct CDone
  {
    volatile LONG *p;
    explicit CDone(volatile LONG *state): p(state) {}
    ~CDone() { InterlockedExchange(p, 2); }
  } done(&s_state);
  NZStarMigrate::MigrateUnder(HKEY_CURRENT_USER, NZStarMigrate::kOldKey, NZStarMigrate::kNewKey);
}

#endif
