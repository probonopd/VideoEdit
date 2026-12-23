/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE   /* pipe2 */
#endif

#import "SRPrivate.h"

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

extern char **environ;

NSString * const SRErrorDomain = @"SpeechRecognition";
NSString * const SRErrorDetailKey = @"SRErrorDetail";

NSError *SRMakeError(SRErrorCode code, NSString *text, NSString *detail)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  info[NSLocalizedDescriptionKey] = text;
  if ([detail length] > 0)
    info[SRErrorDetailKey] = detail;
  return [NSError errorWithDomain: SRErrorDomain code: code userInfo: info];
}

NSArray *SRRunLoopModes(void)
{
  /* The names of the AppKit, which is not used here. */
  return @[ NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode",
            @"NSEventTrackingRunLoopMode" ];
}

#pragma mark - Lines

NSString *SRLineFromFields(NSArray<NSString *> *fields)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (NSString *field in fields)
    {
      NSMutableString *part = [[field mutableCopy] autorelease];
      NSArray *pairs = @[ @[ @"\\", @"\\\\" ], @[ @"\t", @"\\t" ],
                          @[ @"\n", @"\\n" ], @[ @"\r", @"\\r" ] ];
      for (NSArray *pair in pairs)
        [part replaceOccurrencesOfString: pair[0] withString: pair[1]
          options: NSLiteralSearch range: NSMakeRange(0, [part length])];
      [parts addObject: part];
    }
  return [parts componentsJoinedByString: @"\t"];
}

NSArray<NSString *> *SRFieldsFromLine(NSString *line)
{
  NSMutableArray *fields = [NSMutableArray array];
  for (NSString *part in [line componentsSeparatedByString: @"\t"])
    {
      if ([part rangeOfString: @"\\"].location == NSNotFound)
        {
          [fields addObject: part];
          continue;
        }
      NSMutableString *field = [NSMutableString string];
      NSUInteger length = [part length];
      for (NSUInteger i = 0; i < length; i++)
        {
          unichar c = [part characterAtIndex: i];
          if (c == '\\' && i + 1 < length)
            {
              c = [part characterAtIndex: ++i];
              c = c == 't' ? '\t' : c == 'n' ? '\n' : c == 'r' ? '\r' : c;
            }
          [field appendString: [NSString stringWithCharacters: &c length: 1]];
        }
      [fields addObject: field];
    }
  return fields;
}

NSString *SRTextFromSeconds(double seconds)
{
  long long thousandths = llround(fabs(seconds) * 1000.0);
  return [NSString stringWithFormat: @"%@%lld.%03lld",
                   seconds < 0 && thousandths > 0 ? @"-" : @"",
                   thousandths / 1000, thousandths % 1000];
}

BOOL SRSecondsFromText(NSString *text, double *seconds)
{
  const char *c = [text UTF8String];
  BOOL negative = *c == '-', digit = NO, point = NO;
  double value = 0.0, step = 1.0;
  if (negative)
    c++;
  for (; *c != '\0'; c++)
    {
      if (*c == '.' && !point)
        {
          point = YES;
          continue;
        }
      if (*c < '0' || *c > '9')
        return NO;
      digit = YES;
      if (point)
        value += (*c - '0') * (step /= 10.0);
      else
        value = value * 10.0 + (*c - '0');
    }
  if (digit)
    *seconds = negative ? -value : value;
  return digit;
}

#pragma mark - SHA-256 (FIPS 180-4)

typedef struct
{
  uint32_t state[8];
  uint64_t length;
  uint8_t block[64];
} SRHash;

static const uint32_t kHashStart[8] = {
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
};

static const uint32_t kHashRounds[64] = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

static inline uint32_t SRRotate(uint32_t x, int n)
{
  return x >> n | x << (32 - n);
}

static void SRHashBlock(uint32_t *state, const uint8_t *p)
{
  uint32_t w[64], v[8];
  for (int i = 0; i < 16; i++)
    w[i] = (uint32_t)p[i * 4] << 24 | (uint32_t)p[i * 4 + 1] << 16
      | (uint32_t)p[i * 4 + 2] << 8 | p[i * 4 + 3];
  for (int i = 16; i < 64; i++)
    {
      uint32_t a = w[i - 15], b = w[i - 2];
      w[i] = w[i - 16] + w[i - 7]
        + (SRRotate(a, 7) ^ SRRotate(a, 18) ^ a >> 3)
        + (SRRotate(b, 17) ^ SRRotate(b, 19) ^ b >> 10);
    }
  memcpy(v, state, sizeof v);
  for (int i = 0; i < 64; i++)
    {
      uint32_t one = v[7] + kHashRounds[i] + w[i]
        + (SRRotate(v[4], 6) ^ SRRotate(v[4], 11) ^ SRRotate(v[4], 25))
        + ((v[4] & v[5]) ^ (~v[4] & v[6]));
      uint32_t two
        = (SRRotate(v[0], 2) ^ SRRotate(v[0], 13) ^ SRRotate(v[0], 22))
        + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
      memmove(v + 1, v, 7 * sizeof *v);
      v[4] += one;
      v[0] = one + two;
    }
  for (int i = 0; i < 8; i++)
    state[i] += v[i];
}

static void SRHashAdd(SRHash *hash, const uint8_t *bytes, size_t count)
{
  size_t filled = hash->length % 64;
  hash->length += count;
  while (count > 0)
    {
      if (filled == 0 && count >= 64)
        {
          SRHashBlock(hash->state, bytes);
          bytes += 64;
          count -= 64;
          continue;
        }
      size_t part = MIN(64 - filled, count);
      memcpy(hash->block + filled, bytes, part);
      filled += part;
      bytes += part;
      count -= part;
      if (filled == 64)
        {
          SRHashBlock(hash->state, hash->block);
          filled = 0;
        }
    }
}

static NSString *SRHashText(SRHash *hash)
{
  uint64_t bits = hash->length * 8;
  uint8_t end[72] = { 0x80 };
  size_t filled = hash->length % 64;
  size_t padding = (filled < 56 ? 56 : 120) - filled;
  for (int i = 0; i < 8; i++)
    end[padding + i] = bits >> (56 - 8 * i);
  SRHashAdd(hash, end, padding + 8);
  NSMutableString *text = [NSMutableString string];
  for (int i = 0; i < 8; i++)
    [text appendFormat: @"%08x", hash->state[i]];
  return text;
}

NSString *SRChecksumOfFile(NSString *path, volatile BOOL *shouldStop)
{
  int file = open([path fileSystemRepresentation], O_RDONLY | O_CLOEXEC);
  if (file < 0)
    return nil;
  SRHash hash = { .length = 0 };
  memcpy(hash.state, kHashStart, sizeof hash.state);
  NSMutableData *buffer = [NSMutableData dataWithLength: 1 << 20];
  ssize_t count;
  while ((count = read(file, [buffer mutableBytes], [buffer length])) != 0)
    {
      if (shouldStop != NULL && *shouldStop)
        break;
      if (count < 0 && errno == EINTR)
        continue;
      if (count < 0)
        break;
      SRHashAdd(&hash, [buffer bytes], count);
    }
  close(file);
  return count == 0 ? SRHashText(&hash) : nil;
}

#pragma mark - Programs

/* A pipe whose ends are not 0, 1 or 2, even when an application was started
 * without these. */
static BOOL SRMakePipe(int ends[2])
{
  if (pipe2(ends, O_CLOEXEC) != 0)
    return NO;
  for (int i = 0; i < 2; i++)
    if (ends[i] < 3)
      {
        int higher = fcntl(ends[i], F_DUPFD_CLOEXEC, 3);
        close(ends[i]);
        ends[i] = higher;
      }
  return YES;
}

pid_t SRStartProgram(NSString *path, NSArray<NSString *> *arguments,
                     int *input, int *output)
{
  int in[2], out[2];
  if (!SRMakePipe(in))
    return -1;
  if (!SRMakePipe(out))
    {
      close(in[0]);
      close(in[1]);
      return -1;
    }

  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, in[0], 0);
  posix_spawn_file_actions_adddup2(&actions, out[1], 1);
  posix_spawnattr_t attributes;
  posix_spawnattr_init(&attributes);
  sigset_t set;
  sigemptyset(&set);
  posix_spawnattr_setsigmask(&attributes, &set);
  int normal[] = { SIGPIPE, SIGHUP, SIGTERM, SIGINT, SIGCHLD };
  for (size_t i = 0; i < sizeof normal / sizeof *normal; i++)
    sigaddset(&set, normal[i]);
  posix_spawnattr_setsigdefault(&attributes, &set);
  posix_spawnattr_setpgroup(&attributes, 0);
  posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP
                           | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);

  const char *file = [path fileSystemRepresentation];
  NSUInteger count = [arguments count];
  char *words[count + 2];
  words[0] = (char *)file;
  for (NSUInteger i = 0; i < count; i++)
    words[i + 1] = (char *)[arguments[i] UTF8String];
  words[count + 1] = NULL;
  pid_t process;
  int problem = posix_spawn(&process, file, &actions, &attributes, words,
                            environ);
  posix_spawn_file_actions_destroy(&actions);
  posix_spawnattr_destroy(&attributes);
  close(in[0]);
  close(out[1]);
  if (problem != 0)
    {
      close(in[1]);
      close(out[0]);
      errno = problem;
      return -1;
    }
  *input = in[1];
  *output = out[0];
  return process;
}
