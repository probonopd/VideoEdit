/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadStore.h"
#import "VEUploadErrors.h"
#include <fcntl.h>
#include <stdint.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString * const kClientIDDefault = @"VEUploadClientID";
static NSString * const kSecretFile = @"client.plist";

@implementation VEUploadStore

+ (instancetype)userStore
{
  NSArray *paths = NSSearchPathForDirectoriesInDomains(
    NSApplicationSupportDirectory, NSUserDomainMask, YES);
  if ([paths count] == 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"no Application Support directory"];
  NSString *directory = [[[paths objectAtIndex: 0]
    stringByAppendingPathComponent: @"VideoEdit"]
    stringByAppendingPathComponent: @"Upload"];
  return [[[self alloc] initWithDirectory: directory] autorelease];
}

- (instancetype)initWithDirectory:(NSString *)directory
{
  self = [super init];
  if (self != nil)
    _directory = [directory copy];
  return self;
}

- (void)dealloc
{
  [_directory release];
  [super dealloc];
}

- (NSString *)pathOfFileNamed:(NSString *)name
{
  return [_directory stringByAppendingPathComponent: name];
}

- (BOOL)prepare:(NSError **)error
{
  if (![[NSFileManager defaultManager]
         createDirectoryAtPath: _directory
   withIntermediateDirectories: YES
                    attributes: nil
                         error: NULL]
      || chmod([_directory fileSystemRepresentation], 0700) != 0)
    {
      if (error != NULL)
        *error = VEUploadMakeError(VEUploadErrorStorage, _directory);
      return NO;
    }
  return YES;
}

- (NSDictionary *)plistNamed:(NSString *)name
{
  NSData *data = [NSData dataWithContentsOfFile: [self pathOfFileNamed: name]];
  if (data == nil)
    return nil;
  id plist = [NSPropertyListSerialization propertyListWithData: data
                                                       options: 0
                                                        format: NULL
                                                         error: NULL];
  return [plist isKindOfClass: [NSDictionary class]] ? plist : nil;
}

- (BOOL)writePlist:(NSDictionary *)plist
             named:(NSString *)name
             error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: plist
                  format: NSPropertyListXMLFormat_v1_0
                 options: 0
                   error: NULL];
  if (data == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"%@ is no property list", name];

  if (![self prepare: error])
    return NO;

  /* Created 0600 and only then filled, so that nobody else can ever open
   * it, and renamed, so that the old one is whole until the new one is. */
  NSString *path = [self pathOfFileNamed: name];
  NSString *temporary = [path stringByAppendingFormat: @".%d.new", getpid()];
  const char *file = [temporary fileSystemRepresentation];
  unlink(file);
  int fd = open(file, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  BOOL done = fd >= 0;
  const char *bytes = [data bytes];
  size_t left = [data length];
  while (done && left > 0)
    {
      ssize_t wrote = write(fd, bytes, left);
      if (wrote <= 0)
        done = NO;
      else
        {
          bytes += wrote;
          left -= (size_t)wrote;
        }
    }
  if (fd >= 0)
    {
      if (done && fsync(fd) != 0)
        done = NO;
      if (close(fd) != 0)
        done = NO;
    }
  if (done && rename(file, [path fileSystemRepresentation]) != 0)
    done = NO;
  if (!done)
    {
      unlink(file);
      *error = VEUploadMakeError(VEUploadErrorStorage, path);
    }
  return done;
}

- (void)removeFileNamed:(NSString *)name
{
  unlink([[self pathOfFileNamed: name] fileSystemRepresentation]);
}

@end

@implementation VEUploadClient

- (void)dealloc
{
  [_clientID release];
  [_clientSecret release];
  [super dealloc];
}

+ (NSString *)problemWithClientID:(NSString *)clientID
{
  if ([clientID length] == 0)
    return UL(@"Enter the client ID.");
  NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
    @"abcdefghijklmnopqrstuvwxyz0123456789-."];
  if (![clientID hasSuffix: @".apps.googleusercontent.com"]
      || [[clientID stringByTrimmingCharactersInSet: allowed] length] > 0)
    return UL(@"This is not a client ID. It ends in "
              @".apps.googleusercontent.com and is shown in the Google "
              @"Cloud console under Clients. Copy all of it.");
  return nil;
}

+ (instancetype)clientFromJSONFile:(NSString *)path error:(NSError **)error
{
  NSData *data = [NSData dataWithContentsOfFile: path];
  id json = data == nil ? nil
    : [NSJSONSerialization JSONObjectWithData: data options: 0 error: NULL];
  NSDictionary *installed = [json isKindOfClass: [NSDictionary class]]
    ? [json objectForKey: @"installed"] : nil;
  NSString *clientID = [installed isKindOfClass: [NSDictionary class]]
    ? [installed objectForKey: @"client_id"] : nil;
  NSString *problem = nil;
  if (json == nil)
    problem = UL(@"This file is not the one from the Google Cloud console. "
                 @"There, open the client and click Download JSON.");
  else if ([json isKindOfClass: [NSDictionary class]]
           && [json objectForKey: @"web"] != nil)
    problem = UL(@"This client is of the type \"Web application\". "
                 @"VideoEdit needs one of the type \"Desktop app\": "
                 @"create a new client with that type.");
  else if (![clientID isKindOfClass: [NSString class]])
    problem = UL(@"This file holds no client of the type \"Desktop app\". "
                 @"In the Google Cloud console, open the client and click "
                 @"Download JSON.");
  else
    problem = [self problemWithClientID: clientID];
  if (problem != nil)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEUploadErrorDomain
                                     code: VEUploadErrorNoClientID
                                 userInfo: @{ NSLocalizedDescriptionKey:
          UL(@"The client ID could not be read from the file."),
          NSLocalizedRecoverySuggestionErrorKey: problem }];
      return nil;
    }
  VEUploadClient *client = [[[self alloc] init] autorelease];
  client.clientID = clientID;
  id secret = [installed objectForKey: @"client_secret"];
  if ([secret isKindOfClass: [NSString class]] && [secret length] > 0)
    client.clientSecret = secret;
  return client;
}

+ (instancetype)currentClientInStore:(VEUploadStore *)store
{
  NSString *clientID = [[NSUserDefaults standardUserDefaults]
                         stringForKey: kClientIDDefault];
  if ([clientID length] > 0)
    {
      VEUploadClient *client = [[[self alloc] init] autorelease];
      client.clientID = clientID;
      NSDictionary *kept = [store plistNamed: kSecretFile];
      if ([[kept objectForKey: @"clientID"] isEqual: clientID])
        client.clientSecret = [kept objectForKey: @"clientSecret"];
      return client;
    }
  for (NSString *library in NSSearchPathForDirectoriesInDomains(
         NSLibraryDirectory, NSAllDomainsMask, YES))
    {
      NSString *path = [library stringByAppendingPathComponent:
                                  @"VideoEdit/Upload/client.json"];
      if (![[NSFileManager defaultManager] fileExistsAtPath: path])
        continue;
      VEUploadClient *client = [self clientFromJSONFile: path error: NULL];
      if (client != nil)
        return client;
    }
  return nil;
}

+ (BOOL)saveClientID:(NSString *)clientID
              secret:(NSString *)secret
             inStore:(VEUploadStore *)store
               error:(NSError **)error
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [store removeFileNamed: kSecretFile];
  if ([clientID length] == 0)
    {
      [defaults removeObjectForKey: kClientIDDefault];
      return YES;
    }
  if ([secret length] > 0
      && ![store writePlist: @{ @"clientID": clientID,
                                @"clientSecret": secret }
                      named: kSecretFile
                      error: error])
    return NO;
  [defaults setObject: clientID forKey: kClientIDDefault];
  return YES;
}

@end

/* SHA-256 after FIPS 180-4, written for this file. */
static const uint32_t kRound[64] = {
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

static inline uint32_t Rotate(uint32_t x, int n)
{
  return (x >> n) | (x << (32 - n));
}

static void Block(uint32_t state[8], const unsigned char *p)
{
  uint32_t w[64];
  for (int i = 0; i < 16; i++)
    w[i] = ((uint32_t)p[4 * i] << 24) | ((uint32_t)p[4 * i + 1] << 16)
      | ((uint32_t)p[4 * i + 2] << 8) | (uint32_t)p[4 * i + 3];
  for (int i = 16; i < 64; i++)
    {
      uint32_t s0 = Rotate(w[i - 15], 7) ^ Rotate(w[i - 15], 18)
        ^ (w[i - 15] >> 3);
      uint32_t s1 = Rotate(w[i - 2], 17) ^ Rotate(w[i - 2], 19)
        ^ (w[i - 2] >> 10);
      w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
  uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
  uint32_t e = state[4], f = state[5], g = state[6], h = state[7];
  for (int i = 0; i < 64; i++)
    {
      uint32_t s1 = Rotate(e, 6) ^ Rotate(e, 11) ^ Rotate(e, 25);
      uint32_t t1 = h + s1 + ((e & f) ^ (~e & g)) + kRound[i] + w[i];
      uint32_t s0 = Rotate(a, 2) ^ Rotate(a, 13) ^ Rotate(a, 22);
      uint32_t t2 = s0 + ((a & b) ^ (a & c) ^ (b & c));
      h = g; g = f; f = e; e = d + t1;
      d = c; c = b; b = a; a = t1 + t2;
    }
  state[0] += a; state[1] += b; state[2] += c; state[3] += d;
  state[4] += e; state[5] += f; state[6] += g; state[7] += h;
}

@implementation VEUploadSecrets

+ (NSData *)sha256:(NSData *)data
{
  uint32_t state[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
  NSMutableData *padded = [NSMutableData dataWithData: data];
  unsigned char one = 0x80;
  [padded appendBytes: &one length: 1];
  while ([padded length] % 64 != 56)
    [padded increaseLengthBy: 1];
  uint64_t bits = (uint64_t)[data length] * 8;
  unsigned char length[8];
  for (int i = 0; i < 8; i++)
    length[i] = (unsigned char)(bits >> (56 - 8 * i));
  [padded appendBytes: length length: 8];
  const unsigned char *p = [padded bytes];
  for (NSUInteger at = 0; at < [padded length]; at += 64)
    Block(state, p + at);
  unsigned char digest[32];
  for (int i = 0; i < 8; i++)
    {
      digest[4 * i] = (unsigned char)(state[i] >> 24);
      digest[4 * i + 1] = (unsigned char)(state[i] >> 16);
      digest[4 * i + 2] = (unsigned char)(state[i] >> 8);
      digest[4 * i + 3] = (unsigned char)state[i];
    }
  return [NSData dataWithBytes: digest length: 32];
}

+ (NSString *)base64URL:(NSData *)data
{
  NSMutableString *text = [NSMutableString stringWithString:
    [data base64EncodedStringWithOptions: 0]];
  [text replaceOccurrencesOfString: @"+" withString: @"-" options: 0
                             range: NSMakeRange(0, [text length])];
  [text replaceOccurrencesOfString: @"/" withString: @"_" options: 0
                             range: NSMakeRange(0, [text length])];
  [text replaceOccurrencesOfString: @"=" withString: @"" options: 0
                             range: NSMakeRange(0, [text length])];
  return text;
}

+ (NSString *)randomToken
{
  unsigned char bytes[32];
  int fd = open("/dev/urandom", O_RDONLY);
  size_t got = 0;
  while (fd >= 0 && got < sizeof bytes)
    {
      ssize_t n = read(fd, bytes + got, sizeof bytes - got);
      if (n <= 0)
        break;
      got += (size_t)n;
    }
  if (fd >= 0)
    close(fd);
  /* Never a weaker source instead. */
  if (got != sizeof bytes)
    [NSException raise: NSInternalInconsistencyException
                format: @"/dev/urandom gives no random bytes"];
  return [self base64URL: [NSData dataWithBytes: bytes length: sizeof bytes]];
}

+ (NSString *)challengeForVerifier:(NSString *)verifier
{
  return [self base64URL:
    [self sha256: [verifier dataUsingEncoding: NSASCIIStringEncoding]]];
}

@end
