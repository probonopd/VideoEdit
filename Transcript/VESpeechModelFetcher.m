/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechModelFetcher.h"

#import "VENumberText.h"
#import "VESpeechQueue.h"
#import "VESpeechRecognizer.h"
#import "VETranscriptTexts.h"

NSString * const VESpeechModelFetcherDidChangeNotification =
  @"VESpeechModelFetcherDidChangeNotification";

@interface VESpeechModelFetcher () <VESpeechDownloadDelegate>
@end

@implementation VESpeechModelFetcher
{
  id<VESpeechDownload> _download;
  NSString *_modelID;
  double _progress;
  NSError *_error;
}

@synthesize modelID = _modelID;
@synthesize progress = _progress;
@synthesize error = _error;

+ (instancetype)sharedFetcher
{
  static VESpeechModelFetcher *shared = nil;
  if (shared == nil)
    shared = [VESpeechModelFetcher new];
  return shared;
}

+ (NSString *)textOfSize:(unsigned long long)bytes
{
  if (bytes < 1000000000ULL)
    return [NSString stringWithFormat: TL(@"%.0f MB"), bytes / 1e6];
  return [VENumberText stringWithFormat: TL(@"%.1f GB"), bytes / 1e9];
}

- (void)tell
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VESpeechModelFetcherDidChangeNotification
                  object: self];
}

- (void)fetchModelID:(NSString *)modelID
{
  if (_download != nil || modelID == nil)
    return;
  DESTROY(_error);
  ASSIGNCOPY(_modelID, modelID);
  _progress = 0.0;
  _download = [(id)[[VESpeechQueue sharedQueue].service
    downloadModelWithID: modelID delegate: self] retain];
  [self tell];
}

- (void)end
{
  [(id)_download autorelease];
  _download = nil;
  DESTROY(_modelID);
}

- (void)cancel
{
  if (_download == nil)
    return;
  [_download cancel];
  [self end];
  [self tell];
}

- (void)speechDownload:(id)download didReach:(double)part
{
  (void)download;
  _progress = part;
  [self tell];
}

- (void)speechDownload:(id)download didEndWithError:(NSError *)error
{
  (void)download;
  ASSIGN(_error, error);
  if (error != nil)
    NSLog(@"Speech model: %@", error);
  [self end];
  if (error == nil)
    [[VESpeechQueue sharedQueue] lookAgain];
  [self tell];
}

@end
