/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A film that needs something this system does not have is not shown or
 * exported without it: the engine says what is missing. And everything
 * the engine tells MLT is something MLT knows, because a property with
 * another name is ignored without a word.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <framework/mlt.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Engine/VEMediaFeatures.h"
#import "../../Model/VEAudioEffect.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEDuckingEffect.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VESubtitle.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"

static VEProject *film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  return project;
}

static VEClip *clipOf(VEProject *project, NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  return clip;
}

static BOOL names(NSError *error, NSString *what)
{
  return error != nil
    && [error.localizedDescription rangeOfString: what].length > 0;
}

static void checkMissing(void)
{
  NSString *missing =
    [[VEMediaFeatures missingServices] componentsJoinedByString: @" "];
  PASS([missing length] == 0, "this system has all there is to have (%s)",
       missing.UTF8String);
  PASS([VEMediaFeatures canUseEffect: @"sharpen"]
       && [VEMediaFeatures canUseAudioEffect: VEAudioEffectTypeReverb]
       && [VEMediaFeatures canUseTransition: VETransitionFlyIn]
       && [VEMediaFeatures canStabilize] && [VEMediaFeatures canChangeSpeed]
       && [VEMediaFeatures canShowSubtitles], "and says so for each feature");
  PASS(![VEMediaFeatures canUseEffect: @"no.such.effect"],
       "but not for an effect that nobody knows");

  /* A plugin for a filter that is not installed stands for a system that
   * lacks one. */
  NSString *folder =
    [VETestFixtureDir() stringByAppendingPathComponent: @"effects"];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [@{ @"id": @"test.missing", @"label": @"Missing", @"category": @"Color",
      @"service": @"no.such.filter", @"parameters": @[] }
    writeToFile: [folder stringByAppendingPathComponent: @"m.veeffect"]
     atomically: YES];
  [VEEffectCatalog addPluginsFromDirectory: folder];
  PASS(![VEMediaFeatures canUseEffect: @"test.missing"],
       "nor for one whose filter is not installed");
  PASS_EQUAL([VEMediaFeatures missingServices], @[ @"no.such.filter" ],
             "which is named");

  VEProject *project = film();
  VEClip *clip = clipOf(project, VETestToneMP4());
  [project.timeline appendClipsToMain: @[ clip ]];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  PASS([engine synchronizeWithProject: project error: NULL]
       && engine.graphError == nil, "a film without it is shown");

  [clip.effects addObject:
    [VEEffectCatalog freshEffectWithID: @"test.missing"]];
  [engine projectDidChange];
  PASS([engine renderFrameAtTime: 0.5] == nil
       && names(engine.graphError, @"no.such.filter"),
       "with it there is no picture, and the engine says why (%s)",
       engine.graphError.localizedDescription.UTF8String);
  PASS([engine renderPiPFrameAtTime: 0.5] == nil
       && [engine audioFrequencyBandsAtTime: 0.5] == nil
       && [engine mltXMLString] == nil, "nor anything else");
  PASS(![engine startAudioPlaybackAtTime: 0.0]
       && names(engine.soundError, @"no.such.filter"), "nor sound");
  NSError *error = nil;
  PASS(![engine synchronizeWithProject: project error: &error]
       && names(error, @"no.such.filter"), "synchronizing says the same");
  error = nil;
  PASS([VEMLTEngine exportXMLStringForProject: project width: 320 height: 180
                                          fps: 25.0 error: &error] == nil
       && names(error, @"no.such.filter"), "and so does an export");

  [clip.effects removeAllObjects];
  [engine projectDidChange];
  PASS([engine renderFrameAtTime: 0.5] != nil && engine.graphError == nil,
       "without the effect the picture is back");

  VEEffect *table = [VEEffectCatalog freshEffectWithID: @"lut"];
  table.filePath = @"/no/such/table.cube";
  [clip.effects addObject: table];
  [engine projectDidChange];
  PASS([engine renderFrameAtTime: 0.5] != nil
       && [[engine clipIDsWithoutMedia] isEqual: @[ clip.uniqueID ]],
       "a clip whose lookup table is gone is named");
}

/* Collects what the serialized graph sets on its filters and transitions. */
@interface GraphReader : NSObject <NSXMLParserDelegate>
{
@public
  NSMutableArray<NSMutableDictionary *> *found;
  NSMutableDictionary *current;
  NSMutableString *text;
  NSString *name;
}
@end

@implementation GraphReader
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element
  namespaceURI:(NSString *)uri qualifiedName:(NSString *)qualified
    attributes:(NSDictionary *)attributes
{
  if ([element isEqualToString: @"filter"]
      || [element isEqualToString: @"transition"])
    {
      current = [NSMutableDictionary dictionaryWithObject: element
                                                   forKey: @" kind"];
      [found addObject: current];
    }
  else if ([element isEqualToString: @"property"])
    {
      name = [attributes[@"name"] retain];
      text = [NSMutableString new];
    }
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)characters
{
  [text appendString: characters];
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element
  namespaceURI:(NSString *)uri qualifiedName:(NSString *)qualified
{
  if ([element isEqualToString: @"property"])
    current[name] = [[text copy] autorelease];
  else if ([element isEqualToString: @"filter"]
           || [element isEqualToString: @"transition"])
    current = nil;
}
@end

static NSSet<NSString *> *knownProperties(NSString *kind, NSString *service)
{
  mlt_properties about = mlt_repository_metadata(mlt_factory_repository(),
    [kind isEqualToString: @"filter"] ? mlt_service_filter_type
                                      : mlt_service_transition_type,
    service.UTF8String);
  if (about == NULL)
    return nil;
  NSMutableSet<NSString *> *known = [NSMutableSet set];
  mlt_properties parameters =
    mlt_properties_get_data(about, "parameters", NULL);
  for (int i = 0; parameters != NULL && i < mlt_properties_count(parameters);
       i++)
    {
      mlt_properties one = mlt_properties_get_data_at(parameters, i, NULL);
      const char *identifier = one != NULL
        ? mlt_properties_get(one, "identifier") : NULL;
      if (identifier != NULL)
        [known addObject: @(identifier)];
    }
  return known;
}

/* A film in which everything is set that can be set. */
static VEProject *everything(void)
{
  VEProject *project = film();
  VEClip *first = clipOf(project, VETestToneMP4());
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    if (!definition.needsFile
        && ![definition.effectID isEqualToString: @"test.missing"])
      [first.effects addObject:
        [VEEffectCatalog freshEffectWithID: definition.effectID]];
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    [first.audioEffects addObject:
      [VEAudioEffect audioEffectWithType: type params: @{}]];
  first.stabilizationEnabled = YES;
  first.flipHorizontal = YES;
  first.rotationDegrees = 90.0;
  first.audioGain = 0.5;
  first.fadeInSeconds = 0.5;
  NSMutableArray<VEClip *> *clips = [NSMutableArray arrayWithObject: first];
  for (NSString *transitionID in [VETransitionModel offeredTransitionIDs])
    {
      VETransitionModel *transition =
        [VETransitionModel transitionWithID: transitionID
                            durationSeconds: 0.4];
      [[clips lastObject] setTransitionOut: transition];
      [transition release];
      [clips addObject: clipOf(project, VETestToneMP4())];
    }
  [project.timeline appendClipsToMain: clips];
  [project.timeline packMainTrack];
  VETrack *track = [project.timeline trackForKind: VETrackKindOverlay];
  VEClip *over = clipOf(project, VETestToneMP4());
  over.blendMode = VEBlendModeScreen;
  [track addClip: over];
  track.gain = 0.5;
  track.pan = 0.5;
  project.subtitles =
    @[ [VESubtitle subtitleWithStart: 0.0 end: 1.0 text: @"Hello"] ];
  return project;
}

static void checkProperties(void)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: everything() error: NULL];
  PASS(engine.graphError == nil, "a film with everything is built (%s)",
       engine.graphError ? engine.graphError.localizedDescription.UTF8String
                         : "-");
  NSString *xml = [engine mltXMLString];
  GraphReader *reader = [[GraphReader new] autorelease];
  reader->found = [NSMutableArray array];
  NSXMLParser *parser = [[[NSXMLParser alloc] initWithData:
    [xml dataUsingEncoding: NSUTF8StringEncoding]] autorelease];
  parser.delegate = (id)reader;
  [parser parse];
  PASS([reader->found count] > 30, "and has many parts (%lu)",
       (unsigned long)[reader->found count]);

  /* What every service has. */
  NSSet<NSString *> *common = [NSSet setWithArray: @[ @" kind",
    @"mlt_service", @"mlt_type", @"a_track", @"b_track", @"in", @"out",
    @"always_active" ]];
  /* Not in MLT's descriptions, but in its code: these work, which
   * t_Engine_RenderCheck measures, */
  NSSet<NSString *> *undescribed = [NSSet setWithArray: @[
    @"volume.gain", @"panner.start", @"qtblend.distort",
    /* and these its services set on themselves. */
    @"dynamic_loudness.max_rate", @"frei0r.alphaspot.version",
    @"sox.compand.version", @"sox.compand.window", @"sox.reverb.version",
    @"sox.reverb.window" ]];
  NSMutableSet<NSString *> *unknown = [NSMutableSet set];
  for (NSDictionary *part in reader->found)
    {
      NSSet<NSString *> *known =
        knownProperties(part[@" kind"], part[@"mlt_service"]);
      for (NSString *property in part)
        if (![common containsObject: property] && ![known containsObject: property])
          [unknown addObject: [NSString stringWithFormat: @"%@.%@",
                               part[@"mlt_service"], property]];
    }
  [unknown minusSet: undescribed];
  NSString *list = [[[unknown allObjects]
    sortedArrayUsingSelector: @selector(compare:)]
    componentsJoinedByString: @" "];
  PASS([unknown count] == 0, "MLT knows every property that is set (%s)",
       list.UTF8String);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  checkMissing();
  checkProperties();
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
