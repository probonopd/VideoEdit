/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SRPrivate.h"

/* The files of https://huggingface.co/ggerganov/whisper.cpp in one certain
 * state, so that the checksums stay true. */
static NSString * const kBaseAddress = @"https://huggingface.co/ggerganov/"
  @"whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/";

/* From small to large; of one size the smaller file comes later. */
static const struct SRModelEntry kEntries[] = {
  { "tiny", "Tiny", 77691713,
    "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21" },
  { "tiny.en", "Tiny (English)", 77704715,
    "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f" },
  { "tiny-q5_1", "Tiny (5-bit)", 32152673,
    "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7" },
  { "tiny-q8_0", "Tiny (8-bit)", 43537433,
    "c2085835d3f50733e2ff6e4b41ae8a2b8d8110461e18821b09a15c40c42d1cca" },
  { "tiny.en-q5_1", "Tiny (English, 5-bit)", 32166155,
    "c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b" },
  { "tiny.en-q8_0", "Tiny (English, 8-bit)", 43550795,
    "5bc2b3860aa151a4c6e7bb095e1fcce7cf12c7b020ca08dcec0c6d018bb7dd94" },
  { "base", "Base", 147951465,
    "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe" },
  { "base.en", "Base (English)", 147964211,
    "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002" },
  { "base-q5_1", "Base (5-bit)", 59707625,
    "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898" },
  { "base-q8_0", "Base (8-bit)", 81768585,
    "c577b9a86e7e048a0b7eada054f4dd79a56bbfa911fbdacf900ac5b567cbb7d9" },
  { "base.en-q5_1", "Base (English, 5-bit)", 59721011,
    "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f" },
  { "base.en-q8_0", "Base (English, 8-bit)", 81781811,
    "a4d4a0768075e13cfd7e19df3ae2dbc4a68d37d36a7dad45e8410c9a34f8c87e" },
  { "small", "Small", 487601967,
    "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b" },
  { "small.en", "Small (English)", 487614201,
    "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d" },
  { "small-q5_1", "Small (5-bit)", 190085487,
    "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb" },
  { "small-q8_0", "Small (8-bit)", 264464607,
    "49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f" },
  { "small.en-q5_1", "Small (English, 5-bit)", 190098681,
    "bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30" },
  { "small.en-q8_0", "Small (English, 8-bit)", 264477561,
    "67a179f608ea6114bd3fdb9060e762b588a3fb3bd00c4387971be4d177958067" },
  { "medium", "Medium", 1533763059,
    "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208" },
  { "medium.en", "Medium (English)", 1533774781,
    "cc37e93478338ec7700281a7ac30a10128929eb8f427dda2e865faa8f6da4356" },
  { "medium-q5_0", "Medium (5-bit)", 539212467,
    "19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f" },
  { "medium-q8_0", "Medium (8-bit)", 823369779,
    "42a1ffcbe4167d224232443396968db4d02d4e8e87e213d3ee2e03095dea6502" },
  { "medium.en-q5_0", "Medium (English, 5-bit)", 539225533,
    "76733e26ad8fe1c7a5bf7531a9d41917b2adc0f20f2e4f5531688a8c6cd88eb0" },
  { "medium.en-q8_0", "Medium (English, 8-bit)", 823382461,
    "43fa2cd084de5a04399a896a9a7a786064e221365c01700cea4666005218f11c" },
  { "large-v3-turbo", "Large Turbo", 1624555275,
    "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69" },
  { "large-v3-turbo-q5_0", "Large Turbo (5-bit)", 574041195,
    "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2" },
  { "large-v3-turbo-q8_0", "Large Turbo (8-bit)", 874188075,
    "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1" },
  { "large-v3", "Large", 3095033483,
    "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2" },
  { "large-v3-q5_0", "Large (5-bit)", 1081140203,
    "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1" },
};

static const NSUInteger kEntryCount = sizeof kEntries / sizeof *kEntries;

/* What was downloaded: path -> modification date of the file. */
static NSString * const kListName = @"Downloaded.plist";

static NSString *gBaseAddress = nil;
static NSString *gWhisperFolder = nil;
static NSString *gOwnFolder = nil;

static void SRSetGlobal(NSString **global, NSString *value)
{
  @synchronized ([SRModel class])
    {
      [*global autorelease];
      *global = [value copy];
    }
}

static BOOL SRIsFolder(NSString *path)
{
  BOOL folder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath: path
                                              isDirectory: &folder] && folder;
}

@implementation SRModel

#pragma mark Which there are

- (instancetype)initWithEntry:(const struct SRModelEntry *)entry
{
  self = [super init];
  if (self != nil)
    _entry = entry;
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  return [self retain];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass: [SRModel class]]
    && ((SRModel *)other)->_entry == _entry;
}

- (NSUInteger)hash
{
  return (NSUInteger)(_entry - kEntries);
}

- (NSString *)description
{
  return [NSString stringWithFormat: @"<SRModel %s>", _entry->identifier];
}

+ (NSArray<SRModel *> *)allModels
{
  NSMutableArray *all = [NSMutableArray array];
  for (NSUInteger i = 0; i < kEntryCount; i++)
    [all addObject: [[[SRModel alloc] initWithEntry: &kEntries[i]]
                      autorelease]];
  return all;
}

+ (SRModel *)modelWithIdentifier:(NSString *)identifier
{
  for (NSUInteger i = 0; i < kEntryCount; i++)
    if ([identifier isEqualToString: @(kEntries[i].identifier)])
      return [[[SRModel alloc] initWithEntry: &kEntries[i]] autorelease];
  return nil;
}

/* From the measurements in README.md. */
+ (SRModel *)recommendedModel
{
  NSProcessInfo *computer = [NSProcessInfo processInfo];
  unsigned long long memory = [computer physicalMemory];
  NSUInteger processors = [computer processorCount];
  const unsigned long long gigabyte = 1000000000ULL;
  if (processors >= 4 && memory >= 3 * gigabyte)
    return [self modelWithIdentifier: @"small-q8_0"];
  if (processors >= 2 && memory >= gigabyte)
    return [self modelWithIdentifier: @"base-q8_0"];
  return [self modelWithIdentifier: @"tiny-q8_0"];
}

- (NSString *)identifier
{
  return @(_entry->identifier);
}

- (NSString *)name
{
  return @(_entry->name);
}

- (unsigned long long)size
{
  return _entry->size;
}

- (NSString *)checksum
{
  return @(_entry->checksum);
}

- (BOOL)isEnglishOnly
{
  return strstr(_entry->identifier, ".en") != NULL;
}

- (NSString *)fileName
{
  return [NSString stringWithFormat: @"ggml-%s.bin", _entry->identifier];
}

- (NSURL *)address
{
  NSString *base = kBaseAddress;
  @synchronized ([SRModel class])
    {
      if (gBaseAddress != nil)
        base = [[gBaseAddress retain] autorelease];
    }
  return [NSURL URLWithString: [base stringByAppendingString: self.fileName]];
}

+ (void)setBaseAddress:(NSString *)address
{
  SRSetGlobal(&gBaseAddress, address);
}

#pragma mark Where they are

static NSString *SRSupportFolder(void)
{
  return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
    NSUserDomainMask, YES) objectAtIndex: 0];
}

+ (NSString *)whisperFolder
{
  @synchronized ([SRModel class])
    {
      if (gWhisperFolder != nil)
        return [[gWhisperFolder retain] autorelease];
    }
  return [SRSupportFolder() stringByAppendingPathComponent:
                              @"Whisper/Models"];
}

+ (void)setWhisperFolder:(NSString *)path
{
  SRSetGlobal(&gWhisperFolder, path);
}

+ (NSString *)ownFolder
{
  @synchronized ([SRModel class])
    {
      if (gOwnFolder != nil)
        return [[gOwnFolder retain] autorelease];
    }
  return [[SRSupportFolder() stringByAppendingPathComponent:
             [[NSProcessInfo processInfo] processName]]
           stringByAppendingPathComponent: @"Speech Models"];
}

+ (void)setOwnFolder:(NSString *)path
{
  SRSetGlobal(&gOwnFolder, path);
}

/* All folders where a file of this model may be. */
- (NSArray<NSString *> *)folders
{
  NSMutableArray *folders = [NSMutableArray arrayWithObjects:
    [SRModel whisperFolder], [SRModel ownFolder], nil];
  for (NSString *support in NSSearchPathForDirectoriesInDomains(
         NSApplicationSupportDirectory,
         NSLocalDomainMask | NSNetworkDomainMask | NSSystemDomainMask, YES))
    [folders addObject:
               [support stringByAppendingPathComponent: @"Whisper/Models"]];
  NSString *resources = [[NSBundle mainBundle] resourcePath];
  if (resources != nil)
    [folders addObject:
               [resources stringByAppendingPathComponent: @"SpeechModels"]];
  /* Where the packages of distributions put them. */
  for (NSString *share in @[ @"/usr/share", @"/usr/local/share",
                             @"/usr/pkg/share" ])
    for (NSString *name in @[ @"whisper.cpp/models", @"whisper.cpp",
           @"whisper-cpp/models", @"whisper-cpp",
           [@"whisper.cpp-model-" stringByAppendingString:
                                    self.identifier] ])
      [folders addObject: [share stringByAppendingPathComponent: name]];
  return folders;
}

/* Another program may still be writing the file, or was interrupted. */
- (BOOL)isWholeAtPath:(NSString *)path
{
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: [path stringByResolvingSymlinksInPath] error: NULL];
  return attributes != nil && [attributes fileSize] == _entry->size
    && [[NSFileManager defaultManager] isReadableFileAtPath: path];
}

- (NSString *)path
{
  for (NSString *folder in [self folders])
    {
      NSString *path = [folder stringByAppendingPathComponent: self.fileName];
      if ([self isWholeAtPath: path])
        return path;
    }
  return nil;
}

- (BOOL)isInstalled
{
  return self.path != nil;
}

- (NSString *)destination
{
  NSString *whisper = [SRModel whisperFolder];
  NSString *folder = SRIsFolder(whisper)
    && [[NSFileManager defaultManager] isWritableFileAtPath: whisper]
    ? whisper : [SRModel ownFolder];
  NSString *path = [folder stringByAppendingPathComponent: self.fileName];
  /* What another program has begun to write there is left to it. */
  if (![folder isEqualToString: [SRModel ownFolder]]
      && [[NSFileManager defaultManager] fileExistsAtPath: path])
    path = [[SRModel ownFolder] stringByAppendingPathComponent: self.fileName];
  return path;
}

#pragma mark Coming and going

+ (NSString *)listPath
{
  return [[self ownFolder] stringByAppendingPathComponent: kListName];
}

static NSString *SRDateOfFile(NSString *path)
{
  NSDate *date = [[[NSFileManager defaultManager]
    attributesOfItemAtPath: path error: NULL] fileModificationDate];
  return date == nil ? nil : [NSString stringWithFormat: @"%lld",
                                (long long)[date timeIntervalSince1970]];
}

+ (NSDictionary *)downloadedFiles
{
  NSDictionary *list =
    [NSDictionary dictionaryWithContentsOfFile: [self listPath]];
  return list != nil ? list : @{};
}

+ (void)setDownloadedFiles:(NSDictionary *)list
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [self ownFolder]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [list writeToFile: [self listPath] atomically: YES];
}

+ (void)noteDownloadedFile:(NSString *)path
{
  @synchronized ([SRModel class])
    {
      NSMutableDictionary *list =
        [[[self downloadedFiles] mutableCopy] autorelease];
      NSString *date = SRDateOfFile(path);
      if (date == nil)
        return;
      list[path] = date;
      [self setDownloadedFiles: list];
    }
}

- (BOOL)isSharedWithWhisper
{
  return [[self.path stringByDeletingLastPathComponent]
           isEqualToString: [SRModel whisperFolder]];
}

- (BOOL)canBeRemoved
{
  NSString *path = self.path;
  NSString *noted = path == nil ? nil : [SRModel downloadedFiles][path];
  return noted != nil && [noted isEqual: SRDateOfFile(path)];
}

- (SRDownload *)downloadWithDelegate:(id<SRDownloadDelegate>)delegate
{
  return [[[SRDownload alloc] initWithModel: self delegate: delegate]
           autorelease];
}

- (BOOL)remove:(NSError **)error
{
  NSString *path = self.path;
  if (path == nil)
    return YES;
  if (!self.canBeRemoved)
    {
      if (error != NULL)
        *error = SRMakeError(SRErrorNotOurs,
          @"The speech model belongs to the system or to another application.",
          path);
      return NO;
    }
  NSError *problem = nil;
  if (![[NSFileManager defaultManager] removeItemAtPath: path
                                                  error: &problem])
    {
      if (error != NULL)
        *error = SRMakeError(SRErrorFailed,
          @"The speech model could not be removed.",
          [problem localizedDescription]);
      return NO;
    }
  @synchronized ([SRModel class])
    {
      NSMutableDictionary *list =
        [[[SRModel downloadedFiles] mutableCopy] autorelease];
      [list removeObjectForKey: path];
      [SRModel setDownloadedFiles: list];
    }
  return YES;
}

@end
