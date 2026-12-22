/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESafeFile.h"

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString * const VESafeFileErrorDomain = @"VESafeFileErrorDomain";

/* What failed, as an error the user can act on; the system's own words are
 * kept as the cause. */
static NSError *ErrorFor(NSString *path, int number)
{
  VESafeFileError code = VESafeFileErrorWriteFailed;
  NSString *suggestion = _(@"The file could not be written to this place. "
                           @"Try another folder or disk.");
  if (number == ENOSPC || number == EDQUOT)
    {
      code = VESafeFileErrorDiskFull;
      suggestion = _(@"There is no room left on the disk. Make some room or "
                     @"choose another disk.");
    }
  else if (number == EACCES || number == EPERM || number == EROFS)
    {
      code = VESafeFileErrorNotAllowed;
      suggestion = _(@"Files cannot be changed in this folder. Choose "
                     @"another one.");
    }
  NSError *cause = [NSError errorWithDomain: NSPOSIXErrorDomain
                                       code: number
                                   userInfo:
    @{ NSLocalizedDescriptionKey:
         [NSString stringWithUTF8String: strerror(number)] }];
  return [NSError errorWithDomain: VESafeFileErrorDomain
                             code: code
                         userInfo:
    @{ NSLocalizedDescriptionKey:
         [NSString stringWithFormat: _(@"\"%@\" could not be saved."),
                                     [path lastPathComponent]],
       NSLocalizedRecoverySuggestionErrorKey: suggestion,
       NSUnderlyingErrorKey: cause }];
}

/* 0, or the number of the error. */
static int WriteAll(int file, NSData *data)
{
  const char *bytes = [data bytes];
  size_t left = [data length];
  while (left > 0)
    {
      ssize_t written = write(file, bytes, left);
      if (written < 0 && errno == EINTR)
        continue;
      if (written < 0)
        return errno;
      bytes += written;
      left -= (size_t)written;
    }
  return fsync(file) == 0 ? 0 : errno;
}

/* The permissions of the file that is replaced, or those of a new one. */
static mode_t PermissionsFor(const char *path)
{
  struct stat old;
  if (stat(path, &old) == 0)
    return old.st_mode & 07777;
  mode_t mask = umask(0);
  umask(mask);
  return 0666 & ~mask;
}

@implementation VESafeFile

+ (BOOL)writeData:(NSData *)data
           toPath:(NSString *)path
            error:(NSError **)error
{
  /* The file a link points at is replaced, not the link. */
  NSString *target = [path stringByResolvingSymlinksInPath];
  NSString *folder = [target stringByDeletingLastPathComponent];
  NSString *pattern = [folder stringByAppendingPathComponent:
    [NSString stringWithFormat: @".%@.XXXXXX", [target lastPathComponent]]];
  char *working = strdup([pattern fileSystemRepresentation]);
  const char *final = [target fileSystemRepresentation];

  int number = 0;
  int file = mkstemp(working);
  if (file < 0)
    number = errno;
  else
    {
      number = WriteAll(file, data);
      if (number == 0 && fchmod(file, PermissionsFor(final)) != 0)
        number = errno;
      /* Some disks only say here that there was no room. */
      if (close(file) != 0 && number == 0)
        number = errno;
      if (number == 0 && rename(working, final) != 0)
        number = errno;
      if (number != 0)
        unlink(working);
    }
  free(working);

  if (number != 0)
    {
      if (error != NULL)
        *error = ErrorFor(path, number);
      return NO;
    }

  /* The new name has to reach the disk too. The file is in place by now, so
   * a disk that cannot do this is no reason to report a failure. */
  int directory = open([folder fileSystemRepresentation], O_RDONLY);
  if (directory >= 0)
    {
      fsync(directory);
      close(directory);
    }
  return YES;
}

@end
