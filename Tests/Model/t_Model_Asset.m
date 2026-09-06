/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEMediaAsset: creation, defaults,
 * serialization round trip. Headless, Foundation only. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEMediaAsset.h"

static VEMediaAsset *populatedAsset(void)
{
  VEMediaAsset *a = [VEMediaAsset new];
  a.uniqueID = @"A1111111-2222-3333-4444-555555555555";
  a.name = @"beach-day";
  a.fileURL = [NSURL fileURLWithPath: @"/media/beach.mp4"];
  a.mediaType = VEMediaTypeVideo;
  a.durationSeconds = 12.5;
  a.width = 1920;
  a.height = 1080;
  a.framesPerSecond = 29.97;
  a.hasAudio = YES;
  a.audioSampleRate = 48000;
  a.audioChannels = 2;
  a.thumbnailPath = @"/cache/beach.png";
  a.fileSizeBytes = 123456789LL;
  a.creationDate = [NSDate dateWithTimeIntervalSinceReferenceDate: 700000000.0];
  a.metadata = @{ @"codec": @"h264", @"bitrate": @8000000 };
  return a;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- defaults --- */
  {
    VEMediaAsset *d = [VEMediaAsset new];
    PASS([d.uniqueID length] == 36, "fresh asset gets UUID uniqueID");
    PASS(d.mediaType == VEMediaTypeVideo, "default media type is video");
    PASS(EQ(d.durationSeconds, 0.0), "default duration is zero");
    PASS(d.width == 0 && d.height == 0, "dimensions default to zero");
    PASS(EQ(d.framesPerSecond, 0.0), "fps defaults to zero");
    PASS(d.hasAudio == NO, "no audio by default");
    PASS(d.audioSampleRate == 0 && d.audioChannels == 0,
         "audio properties default to zero");
    PASS(d.fileSizeBytes == 0, "file size defaults to zero");
    PASS(d.metadata != nil && [d.metadata count] == 0,
         "metadata is non-nil empty dictionary");
  }

  /* --- property storage --- */
  {
    VEMediaAsset *a = populatedAsset();
    PASS([a.name isEqual: @"beach-day"], "name stored");
    PASS(a.mediaType == VEMediaTypeVideo, "media type stored");
    PASS(EQ(a.durationSeconds, 12.5), "duration stored");
    PASS(a.width == 1920 && a.height == 1080, "dimensions stored");
    PASS(EQ(a.framesPerSecond, 29.97), "fps stored");
    PASS(a.hasAudio == YES, "hasAudio stored");
    PASS(a.audioSampleRate == 48000 && a.audioChannels == 2,
         "audio properties stored");
    PASS(a.fileSizeBytes == 123456789LL, "file size stored");

    NSMutableDictionary *md =
      [NSMutableDictionary dictionaryWithObject: @"x" forKey: @"k"];
    VEMediaAsset *b = [VEMediaAsset new];
    b.metadata = md;
    [md setObject: @"y" forKey: @"k2"];
    PASS([b.metadata count] == 1, "metadata stored as copy");
  }

  /* --- serialization round trip --- */
  {
    VEMediaAsset *a = populatedAsset();
    NSDictionary *ser = [a serializedRepresentation];
    PASS(ser != nil, "serializedRepresentation returns a dictionary");
    VEMediaAsset *b = [VEMediaAsset assetWithSerializedRepresentation: ser];

    PASS([b.uniqueID isEqual: a.uniqueID], "uniqueID survives round trip");
    PASS([b.name isEqual: a.name], "name survives round trip");
    PASS([b.fileURL isEqual: a.fileURL], "fileURL survives round trip");
    PASS(b.mediaType == a.mediaType, "media type survives round trip");
    PASS(EQ(b.durationSeconds, a.durationSeconds),
         "duration survives round trip");
    PASS(b.width == a.width && b.height == a.height,
         "dimensions survive round trip");
    PASS(EQ(b.framesPerSecond, a.framesPerSecond), "fps survives round trip");
    PASS(b.hasAudio == a.hasAudio, "hasAudio survives round trip");
    PASS(b.audioSampleRate == a.audioSampleRate
         && b.audioChannels == a.audioChannels,
         "audio properties survive round trip");
    PASS([b.thumbnailPath isEqual: a.thumbnailPath],
         "thumbnail path survives round trip");
    PASS(b.fileSizeBytes == a.fileSizeBytes, "file size survives round trip");
    PASS(EQ([b.creationDate timeIntervalSinceReferenceDate],
            [a.creationDate timeIntervalSinceReferenceDate]),
         "creation date survives round trip");
    PASS([b.metadata isEqual: a.metadata], "metadata survives round trip");
  }

  /* --- audio asset variant round trips too --- */
  {
    VEMediaAsset *a = [VEMediaAsset new];
    a.mediaType = VEMediaTypeAudio;
    a.durationSeconds = 90.25;
    NSDictionary *ser = [a serializedRepresentation];
    VEMediaAsset *b = [VEMediaAsset assetWithSerializedRepresentation: ser];
    PASS(b.mediaType == VEMediaTypeAudio && EQ(b.durationSeconds, 90.25),
         "audio asset round trip keeps type and duration");
  }

  /* --- nil-able fields stay nil-safe through serialization --- */
  {
    VEMediaAsset *a = [VEMediaAsset new];
    NSDictionary *ser = [a serializedRepresentation];
    VEMediaAsset *b = [VEMediaAsset assetWithSerializedRepresentation: ser];
    PASS_RUNS(PASS(YES, "empty asset serializes without raising"), "");
    PASS(b != nil, "empty asset deserializes to an instance");
    PASS(b.fileURL == nil && b.thumbnailPath == nil,
         "unset URL fields stay nil after round trip");
  }

  [arp release];
  return 0;
}
