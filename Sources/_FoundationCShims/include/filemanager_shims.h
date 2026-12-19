//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#ifndef CSHIMS_FILEMANAGER_H
#define CSHIMS_FILEMANAGER_H

#include "_CShimsMacros.h"
#include "_CShimsTargetConditionals.h"

// These headers are not currently included in the Glibc module
#if __has_include(<sys/param.h>)
#include <sys/param.h>
#endif

#if __has_include(<fts.h>)
#include <fts.h>
#endif

#if __has_include(<sys/xattr.h>)
#include <sys/xattr.h>
#endif

// This header is not currently included in the Darwin module
#if __has_include(<removefile.h>)
#include <removefile.h>
#endif

#if TARGET_OS_LINUX && __has_include(<linux/fs.h>)
#include <linux/fs.h>

static inline unsigned long _filemanager_shims_FICLONE(void) { return FICLONE; }
#endif

#if TARGET_OS_BSD
static inline unsigned int _filemanager_shims_COPY_FILE_RANGE_CLONE(void) {
#if defined(COPY_FILE_RANGE_CLONE)
  return COPY_FILE_RANGE_CLONE;
#else
  // Compiled against an older unistd.h, but presumably running on FreeBSD 15.0
  // or newer. SEE: https://github.com/freebsd/freebsd-src/blob/main/sys/sys/unistd.h
  return 0x00800000;
#endif
}
#endif

#endif // CSHIMS_FILEMANAGER_H
