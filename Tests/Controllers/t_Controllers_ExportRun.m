/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Real exports through the export window, measured with ffprobe: what is
 * offered must come out. MKV and WebM always failed (a container name the
 * encoder library does not know, sound WebM does not take), canceling
 * left a broken file in place of the film that was there before, and the
 * problems a user can do something about were met with "exited with
 * status 1". Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "VEErrorPanel.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEExportSettings.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEClip.h"

#include <objc/runtime.h>
#include <unistd.h>

@interface ExportPanel (Testing)
- (void)startExport:(id)sender;
- (void)cancelProgress:(id)sender;
- (BOOL)isExporting;
- (NSString *)destinationPath;
- (NSError *)problemWithDestination:(NSString *)path;
- (void)exportDidFailWithError:(NSError *)error;
@end

static NSString *dir = nil;

static NSString *Shell(NSString *format, ...)
{
  va_list arguments;
  va_start(arguments, format);
  NSString *command = [[[NSString alloc] initWithFormat: format
                                              arguments: arguments] autorelease];
  va_end(arguments);
  FILE *pipe = popen([command UTF8String], "r");
  char buffer[4096];
  size_t got = fread(buffer, 1, sizeof(buffer) - 1, pipe);
  buffer[got] = 0;
  pclose(pipe);
  return [[NSString stringWithUTF8String: buffer]
    stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
}

static void Choose(ExportPanel *panel, NSString *key, NSString *title)
{
  NSPopUpButton *popup = [panel valueForKey: key];
  [popup selectItemWithTitle: title];
  [NSApp sendAction: [popup action] to: [popup target] from: popup];
}

static void RunLoop(double seconds)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSString *explained = nil;

static void NoteMessage(id self, SEL _cmd, NSString *message,
                        NSString *explanation, NSString *detail)
{
  [explained release];
  explained = [explanation copy];
}

/* What the error window says when the renderer gave this reason. */
static NSString *Explained(ExportPanel *panel, NSString *reason)
{
  Method method = class_getClassMethod([VEErrorPanel class],
    @selector(presentMessage:explanation:detail:));
  IMP real = method_setImplementation(method, (IMP)NoteMessage);
  [panel exportDidFailWithError:
    [NSError errorWithDomain: NSCocoaErrorDomain code: 1
                    userInfo: @{ NSLocalizedDescriptionKey: reason }]];
  method_setImplementation(method, real);
  return explained;
}

static NSWindow *broughtForward = nil;

static void NoteOrderFront(id self, SEL _cmd, id sender)
{
  broughtForward = self;
}

/* What the file manager was asked to show. */
static NSString *shownFile = nil;
static NSString *shownFolder = nil;

static BOOL NoteShown(id self, SEL _cmd, NSString *file, NSString *folder)
{
  [shownFile release];
  shownFile = [file copy];
  [shownFolder release];
  shownFolder = [folder copy];
  return YES;
}

static void NoteWhatIsShown(void)
{
  method_setImplementation(class_getInstanceMethod([NSWorkspace class],
    @selector(selectFile:inFileViewerRootedAtPath:)), (IMP)NoteShown);
}

/* Starts and waits; "" or what the window says at the end. */
static NSString *Export(ExportPanel *panel)
{
  [panel startExport: nil];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 240.0];
  while ([panel isExporting] && [limit timeIntervalSinceNow] > 0)
    RunLoop(0.05);
  return [[panel valueForKey: @"progressLabel"] stringValue];
}

/* "h264 640x360, aac, 5 s" */
static NSString *Describe(NSString *path)
{
  NSString *video = Shell(@"ffprobe -v error -select_streams v "
    @"-show_entries stream=codec_name,width,height -of csv=p=0:s=x '%@'", path);
  NSString *audio = Shell(@"ffprobe -v error -select_streams a "
    @"-show_entries stream=codec_name,sample_rate -of csv=p=0 '%@'", path);
  double seconds = [Shell(@"ffprobe -v error -show_entries format=duration "
    @"-of csv=p=0 '%@'", path) doubleValue];
  return [NSString stringWithFormat: @"%@ %@ %.0f s", video, audio, seconds];
}

/* Whether a player can start before it has the whole file: the index (moov)
 * stands before the pictures (mdat). */
static BOOL StartsAtOnce(NSString *path)
{
  return [Shell(@"ffprobe -v trace '%@' 2>&1 | grep -oE "
    @"\"type:'(moov|mdat)' parent:'root'\" | head -1", path)
    hasPrefix: @"type:'moov'"];
}

/* In the place of the Movies folder of the user who runs the test. */
static NSString *FolderOfNewUser(id self, SEL _cmd)
{
  return [dir stringByAppendingPathComponent: @"home/Movies"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  dir = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-export-%d", (int)getpid()]] retain];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *source = [dir stringByAppendingPathComponent: @"source.mp4"];
  /* Noise in the picture, so that the encoder needs what it is given. */
  Shell(@"ffmpeg -nostdin -v error -y -f lavfi -i "
        @"testsrc2=s=640x360:r=25,noise=alls=40:allf=t -f lavfi -i sine=f=440 "
        @"-t 5 -c:v libx264 -preset ultrafast -pix_fmt yuv420p '%@'", source);

  VEProject *project = [[VEProject alloc] init];
  project.settings.width = 640;
  project.settings.height = 360;
  project.settings.fps = 25;
  VEMediaAsset *asset = [[VEMediaAsset alloc] init];
  asset.uniqueID = @"asset";
  asset.fileURL = [NSURL fileURLWithPath: source];
  asset.mediaType = VEMediaTypeVideo;
  asset.durationSeconds = 5.0;
  asset.width = 640;
  asset.height = 360;
  asset.framesPerSecond = 25.0;
  asset.hasAudio = YES;
  [project addAsset: asset];

  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = project;
  panel.suggestedName = @"Film";
  [panel showExportPanel];
  NSTextField *path = [panel valueForKey: @"outputPathField"];
  NSString *out = [dir stringByAppendingPathComponent: @"out"];

  /* Known before the export starts. */
  [path setStringValue: [out stringByAppendingPathComponent: @"a.mp4"]];
  PASS_EQUAL([[panel problemWithDestination: [panel destinationPath]]
               localizedDescription], @"The film is still empty.",
             "an empty film is not exported");
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 5.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];
  PASS_EQUAL([[panel problemWithDestination: [panel destinationPath]]
               localizedDescription],
             ([NSString stringWithFormat: @"The folder %@ does not exist.",
                        out]), "a mistyped folder is reported");
  PASS(![fm fileExistsAtPath: out], "and not made");
  Method movies = class_getClassMethod([VEExportSettings class],
                                       @selector(moviesFolder));
  IMP real = method_setImplementation(movies, (IMP)FolderOfNewUser);
  PASS([panel problemWithDestination: [FolderOfNewUser(nil, NULL)
          stringByAppendingPathComponent: @"a.mp4"]] == nil
       && [fm fileExistsAtPath: FolderOfNewUser(nil, NULL)],
       "the folder for films is made for a new user");
  method_setImplementation(movies, real);
  [fm createDirectoryAtPath: out withIntermediateDirectories: NO
                 attributes: nil error: NULL];
  PASS([panel problemWithDestination: [panel destinationPath]] == nil,
       "a film with a clip is exported into a folder that is there");
  [path setStringValue: @"  "];
  PASS([panel problemWithDestination: [panel destinationPath]] != nil,
       "a film without a name is not");
  [path setStringValue: @"Urlaub"];
  PASS([[panel destinationPath] isAbsolutePath]
       && [[panel destinationPath] hasSuffix: @"/Urlaub.mp4"],
       "a bare name goes to the Movies folder and gets its extension");
  PASS([panel problemWithDestination: @"/proc/nowhere/a.mp4"] != nil,
       "a folder that is not there is a problem");
  PASS([panel problemWithDestination: out] != nil,
       "so is a name that is a folder");

  /* What each purpose gives. */
  NSArray *purposes = @[
    @[ @"Best Quality", @"mp4", @"h264x640x360 aac,48000 5 s" ],
    @[ @"Web", @"mp4", @"h264x640x360 aac,48000 5 s" ],
    @[ @"Screen Recording", @"mp4", @"h264x640x360 aac,48000 5 s" ],
    @[ @"Vertical Video 9:16", @"mp4", @"h264x1080x1920 aac,48000 5 s" ],
    @[ @"Small Enough to Mail", @"mp4", @"h264x640x360 aac,48000 5 s" ],
    @[ @"HD 720p", @"mp4", @"h264x1280x720 aac,48000 5 s" ],
    @[ @"Full HD 1080p", @"mp4", @"h264x1920x1080 aac,48000 5 s" ],
    @[ @"Audio Only", @"m4a", @" aac,48000 5 s" ],
    @[ @"Still Image", @"png", @"pngx640x360  0 s" ] ];
  for (NSArray *purpose in purposes)
    {
      Choose(panel, @"presetPopup", purpose[0]);
      NSString *file = [out stringByAppendingPathComponent:
        [purpose[0] stringByAppendingPathExtension: purpose[1]]];
      [path setStringValue: file];
      double estimate = [[panel valueForKey: @"estimatedBytes"] doubleValue];
      Export(panel);
      PASS_EQUAL(Describe(file), purpose[2], "%s",
                 [purpose[0] UTF8String]);
      unsigned long long size =
        [[fm attributesOfItemAtPath: file error: NULL] fileSize];
      /* The encoder keeps its average over a film, not over seconds. */
      PASS(size > 0 && size < estimate * 1.5,
           "and is no larger than announced (%llu of %.0f bytes)",
           size, estimate);
      PASS([purpose[1] isEqual: @"png"] || StartsAtOnce(file),
           "and plays from a web page before all of it is there");
    }

  /* The picture is upright in the middle of black, not pulled apart. */
  NSString *upright = [out stringByAppendingPathComponent: @"Vertical Video 9:16.mp4"];
  NSArray *lumas = [Shell(@"ffmpeg -nostdin -v error -ss 1 -i '%@' -frames:v 1 "
    @"-vf scale=1:16:flags=area,format=gray -f rawvideo - | od -An -v -w16 -tu1",
    upright) componentsSeparatedByCharactersInSet:
      [NSCharacterSet whitespaceCharacterSet]];
  NSMutableArray *rows = [NSMutableArray array];
  for (NSString *luma in lumas)
    if ([luma length] > 0)
      [rows addObject: luma];
  PASS([rows count] == 16 && [rows[1] intValue] < 24
       && [rows[7] intValue] > 60 && [rows[14] intValue] < 24,
       "a wide film on an upright phone has bars above and below (%s)",
       [[rows componentsJoinedByString: @" "] UTF8String]);

  /* Every format the settings offer. */
  Choose(panel, @"presetPopup", @"Custom");
  NSArray *formats = @[
    @[ @"WebM", @"VP9", @"webm", @"vp9x640x360 opus,48000 5 s" ],
    @[ @"QuickTime MOV", @"H.265/HEVC", @"mov", @"hevcx640x360 aac,48000 5 s" ],
    @[ @"Matroska MKV", @"H.264", @"mkv", @"h264x640x360 aac,48000 5 s" ] ];
  VETimelineMarker *marker = [VETimelineMarker markerWithTime: 1.0
                                                        label: @"Am Strand"
                                                        color: nil];
  [project.timeline addMarker: marker];
  [panel showExportPanel];
  NSButton *withChapters = [panel valueForKey: @"chaptersCheckbox"];
  PASS([withChapters state] == NSOnState,
       "a film with named markers gets chapters unless told otherwise");
  [withChapters setState: NSOffState];
  [panel showExportPanel];
  PASS([withChapters state] == NSOffState, "which is remembered");
  [withChapters setState: NSOnState];
  for (NSArray *format in formats)
    {
      Choose(panel, @"formatPopup", format[0]);
      Choose(panel, @"codecPopup", format[1]);
      [[panel valueForKey: @"widthField"] setStringValue: @"640"];
      [[panel valueForKey: @"heightField"] setStringValue: @"360"];
      NSString *file = [out stringByAppendingPathComponent:
        [@"custom" stringByAppendingPathExtension: format[2]]];
      [path setStringValue: file];
      Export(panel);
      PASS_EQUAL(Describe(file), format[3], "%s", [format[0] UTF8String]);
      PASS_EQUAL(Shell(@"ffprobe -v error -show_entries chapter_tags=title "
                       @"-of csv=p=0 '%@'", file), @"Beginning\nAm Strand",
                 "with the marker as a chapter");
      PASS(![format[2] isEqual: @"mov"] || StartsAtOnce(file),
           "chapters leave the index at the beginning");
    }

  /* Whoever works on another film meanwhile is told when it is done. */
  NSWindow *other = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 900, 700)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  NSString *last = [out stringByAppendingPathComponent: @"last.mkv"];
  [path setStringValue: last];
  [panel startExport: nil];
  [other makeKeyAndOrderFront: nil];
  /* The application of a test is never active, and its windows then stay
   * below the key window: what was asked for has to do. */
  Method orderFront =
    class_getInstanceMethod([NSWindow class], @selector(orderFront:));
  IMP realFront = method_setImplementation(orderFront, (IMP)NoteOrderFront);
  while ([panel isExporting])
    RunLoop(0.05);
  RunLoop(0.3);
  method_setImplementation(orderFront, realFront);
  NSWindow *progress = [panel valueForKey: @"progressWindow"];
  PASS(broughtForward == progress,
       "a finished export comes in front of the window worked in");
  PASS([NSApp keyWindow] != progress, "but does not take the keyboard");
  NoteWhatIsShown();
  [[panel valueForKey: @"revealButton"] performClick: nil];
  PASS_EQUAL(shownFile, last, "Show in Folder shows the film");
  /* With an empty path the file manager shows the disk instead. */
  PASS_EQUAL(shownFolder, out, "in its folder");
  [other close];

  /* Canceling leaves the film that was there, and nothing else. */
  Choose(panel, @"presetPopup", @"4K 2160p");
  NSString *kept = [dir stringByAppendingPathComponent: @"kept"];
  [fm createDirectoryAtPath: kept withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *film = [kept stringByAppendingPathComponent: @"film.mp4"];
  [@"earlier film" writeToFile: film atomically: YES
                      encoding: NSUTF8StringEncoding error: NULL];
  [path setStringValue: film];
  [panel setValue: film forKey: @"confirmedPath"];
  [panel startExport: nil];
  for (int i = 0; i < 100 && [Shell(@"ls -A '%@'", kept) length] < 12; i++)
    RunLoop(0.05);
  PASS([Shell(@"ls -A '%@'", kept) length] > 12, "the export is writing");
  PASS_EQUAL([NSString stringWithContentsOfFile: film
                                       encoding: NSUTF8StringEncoding error: NULL],
             @"earlier film", "but not over the film that is there");
  [panel cancelProgress: nil];
  for (int i = 0; i < 200 && [panel isExporting]; i++)
    RunLoop(0.05);
  PASS_EQUAL(Shell(@"ls -A '%@'", kept), @"film.mp4",
             "canceling leaves nothing beside it");
  PASS_EQUAL([NSString stringWithContentsOfFile: film
                                       encoding: NSUTF8StringEncoding error: NULL],
             @"earlier film", "and it is still the earlier film");
  PASS([[panel valueForKey: @"exportWindow"] isVisible]
       && ![[panel valueForKey: @"progressWindow"] isVisible],
       "the export window is back");

  /* --- a reason that ends in a file name is still a sentence --- */
  PASS_EQUAL(Explained(panel, @"The file is missing: /films/dogx.mp4"),
             @"The file is missing: /films/dogx.mp4. Nothing was written.",
             "the reason ends before the next sentence begins");
  PASS_EQUAL(Explained(panel, @"The exporter exited with status 1."),
             @"The exporter exited with status 1. Nothing was written.",
             "and has one full stop, not two");

  [fm removeItemAtPath: dir error: NULL];
  [asset release];
  [project release];
  [arp release];
  return 0;
}
