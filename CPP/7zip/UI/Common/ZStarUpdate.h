// ZStarUpdate.h -- 7zSTAR's own file, not upstream's.
//
// ZST-306: adding to an existing tar.zst (or tar.gz, tar.xz, ... - the
// TarChain family) cannot work, because that format can be written but not
// opened for update: CPP/7zip/Archive/TarChain/TarChainRegister.cpp's Open()
// always declines, and ZstdHandler opens the file instead. Upstream reports
// the failed open as S_FALSE, which Windows formats as "Incorrect function"
// (ERROR_INVALID_FUNCTION is also 1). Update.cpp asks this header whether the
// target is one of ours and, if so, says what is going on. MAINTAINING.md
// Part 3.18.

#ifndef ZIP7_INC_ZSTAR_UPDATE_H
#define ZIP7_INC_ZSTAR_UPDATE_H

#include "LoadCodecs.h"

static const char * const kZStar_UpdateTarChain =
  "Adding to an existing tar.zst (tar.gz, tar.xz and the like) is not supported. "
  "Choose a new archive name, or delete the existing file first";

// True when the archive format the update writes is one of the TarChain
// formats. They are the only formats whose names start with "tar."; upstream
// has none.
inline bool ZStar_IsTarChainFormat(const CCodecs *codecs, int formatIndex)
{
  if (!codecs || formatIndex < 0 || (unsigned)formatIndex >= codecs->Formats.Size())
    return false;
  return codecs->Formats[(unsigned)formatIndex].Name.IsPrefixedBy_Ascii_NoCase("tar.");
}

// True when the archive's name ends in one of those formats' names
// (".tar.zst", ".tar.gz", ...). Needed besides the format test: without -t
// the format is inferred from the last extension alone, which for
// "x.tar.zst" is plain zstd.
inline bool ZStar_IsTarChainName(const CCodecs *codecs, const UString &arcPath)
{
  if (!codecs)
    return false;
  FOR_VECTOR (i, codecs->Formats)
  {
    const UString &name = codecs->Formats[i].Name;
    if (!name.IsPrefixedBy_Ascii_NoCase("tar."))
      continue;
    UString tail (L".");
    tail += name;
    if (arcPath.Len() > tail.Len()
        && StringsAreEqualNoCase(arcPath.Ptr(arcPath.Len() - tail.Len()), tail))
      return true;
  }
  return false;
}

#endif
