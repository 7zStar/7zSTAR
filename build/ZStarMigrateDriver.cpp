// Driver for build\Test-SettingsMigration.ps1: runs the real settings migration
// (CPP/7zip/UI/Common/ZStarMigrate.h) under a scratch key instead of
// HKEY_CURRENT_USER itself, so the test never touches the user's own settings.
//
//   ZStarMigrateDriver.exe <scratch key under HKCU>
// prints "copied" or "skipped"; exit 0, or 3 when the scratch key cannot be opened.

#include <windows.h>
#include <stdio.h>

#include "../CPP/7zip/UI/Common/ZStarMigrate.h"

int wmain(int argc, wchar_t **argv)
{
  if (argc != 2)
    return 2;
  HKEY root;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, argv[1], 0, NULL, 0, KEY_READ | KEY_WRITE, NULL, &root, NULL) != ERROR_SUCCESS)
    return 3;
  const bool copied = NZStarMigrate::MigrateUnder(root, NZStarMigrate::kOldKey, NZStarMigrate::kNewKey);
  RegCloseKey(root);
  wprintf(L"%ls\n", copied ? L"copied" : L"skipped");
  return 0;
}
