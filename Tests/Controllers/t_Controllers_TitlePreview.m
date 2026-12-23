/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Title Editor's preview has to show a title as the video will: the
 * text as large relative to the frame, in the same place, with the same
 * background. Both are compared against the frame the engine renders for
 * the clip the editor produces. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TitlePanel.h"
#import "VEClip.h"
#import "VEProject.h"
#import "VEMLTEngine.h"
#import "VEViewerFrameView.h"

/* Internal entry points exercised by this test. */
@interface TitlePanel (Testing)
- (NSImage *)renderTitlePreview;
- (VEClip *)createOrUpdateClip;
- (void)showFontPanel:(id)sender;
@end

@interface VEMLTEngine (Testing)
- (NSString *)renderTitlePNG:(NSDictionary *)payload error:(NSError **)error;
@end

static NSBitmapImageRep *BitmapOf(NSImage *image)
{
  return [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
}

/* Top and bottom of the bright (text) pixels as fractions of the height,
 * sampled in the middle column band where the text is. */
static NSRange TextRows(NSBitmapImageRep *rep)
{
  NSInteger first = -1, last = -1;
  NSInteger w = [rep pixelsWide];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    {
      for (NSInteger x = w / 4; x < 3 * w / 4; x++)
        {
          NSColor *c = [rep colorAtX: x y: y];
          if ([c alphaComponent] > 0.5 && [c redComponent] > 0.5
              && [c greenComponent] > 0.5 && [c blueComponent] > 0.5)
            {
              if (first < 0)
                first = y;
              last = y;
              break;
            }
        }
    }
  return first < 0 ? NSMakeRange(NSNotFound, 0)
                   : NSMakeRange(first, last - first + 1);
}

/* Columns with text pixels anywhere, i.e. how wide the text is. */
static NSUInteger BrightColumns(NSImage *image)
{
  NSBitmapImageRep *rep = BitmapOf(image);
  NSUInteger count = 0;
  for (NSInteger x = 0; x < [rep pixelsWide]; x++)
    {
      for (NSInteger y = 0; y < [rep pixelsHigh]; y += 2)
        {
          NSColor *c = [rep colorAtX: x y: y];
          if ([c alphaComponent] > 0.5 && [c redComponent] > 0.5
              && [c greenComponent] > 0.5 && [c blueComponent] > 0.5)
            {
              count++;
              break;
            }
        }
    }
  return count;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  project.settings.width = 1920;
  project.settings.height = 1080;
  VEMLTEngine *engine = [[VEMLTEngine alloc] init];
  PASS([engine synchronizeWithProject: project error: NULL],
       "the engine takes the project's frame size");

  VEClip *title = [VEClip titleClipWithText: @"SIZE" durationSeconds: 3.0];
  NSMutableDictionary *payload = [[title.titlePayload mutableCopy] autorelease];
  payload[VETitleFontNameKey] = @"Helvetica";
  payload[VETitleFontSizeKey] = @96;
  payload[VETitleColorHexKey] = @"#FFFFFF";
  payload[VETitleBackgroundColorHexKey] = @"#000000";
  payload[VETitleBackgroundAlphaKey] = @1.0;
  title.titlePayload = payload;

  TitlePanel *panel = [TitlePanel sharedPanel];
  panel.frameSize = NSMakeSize(1920, 1080);
  [panel showTitlePanelForClip: title];

  NSBitmapImageRep *preview = BitmapOf([panel renderTitlePreview]);
  PASS([preview pixelsWide] * 1080 == [preview pixelsHigh] * 1920,
       "the preview has the shape of the video frame");

  NSString *png = [engine renderTitlePNG: [panel createOrUpdateClip].titlePayload
                                   error: NULL];
  NSBitmapImageRep *video = (NSBitmapImageRep *)
    [NSBitmapImageRep imageRepWithContentsOfFile: png];
  PASS(video != nil && [video pixelsWide] == 1920,
       "the engine renders the title at the frame size");

  NSRange previewRows = TextRows(preview);
  NSRange videoRows = TextRows(video);
  PASS(previewRows.location != NSNotFound && videoRows.location != NSNotFound,
       "both show the text");
  double previewHeight = (double)previewRows.length / [preview pixelsHigh];
  double videoHeight = (double)videoRows.length / [video pixelsHigh];
  PASS(fabs(previewHeight - videoHeight) < 0.01,
       "the text is as large relative to the frame in the preview as in "
       "the video (preview %.3f, video %.3f)", previewHeight, videoHeight);
  /* Capitals of a 96 px font are about 70 px tall. */
  PASS(videoRows.length > 50 && videoRows.length < 100,
       "the chosen font size reaches the video (%lu px tall text)",
       (unsigned long)videoRows.length);
  double previewTop = (double)previewRows.location / [preview pixelsHigh];
  double videoTop = (double)videoRows.location / [video pixelsHigh];
  PASS(fabs(previewTop - videoTop) < 0.01,
       "the text sits at the same height (preview %.3f, video %.3f)",
       previewTop, videoTop);

  /* Background: switched off in the editor means none in the video. */
  payload[VETitleBackgroundAlphaKey] = @0.5;
  title.titlePayload = payload;
  [panel showTitlePanelForClip: title];
  NSDictionary *halfAlpha = [panel createOrUpdateClip].titlePayload;
  video = (NSBitmapImageRep *)[NSBitmapImageRep imageRepWithContentsOfFile:
    [engine renderTitlePNG: halfAlpha error: NULL]];
  double cornerAlpha = [[video colorAtX: 5 y: 5] alphaComponent];
  PASS(cornerAlpha > 0.4 && cornerAlpha < 0.6,
       "the video honours the background opacity (%.2f)", cornerAlpha);

  NSMutableDictionary *noBackground = [[payload mutableCopy] autorelease];
  [noBackground removeObjectForKey: VETitleBackgroundColorHexKey];
  title.titlePayload = noBackground;
  [panel showTitlePanelForClip: title];
  NSDictionary *saved = [panel createOrUpdateClip].titlePayload;
  PASS(saved[VETitleBackgroundColorHexKey] == nil,
       "a title without background keeps having none after editing");
  video = (NSBitmapImageRep *)[NSBitmapImageRep imageRepWithContentsOfFile:
    [engine renderTitlePNG: saved error: NULL]];
  PASS([[video colorAtX: 5 y: 5] alphaComponent] < 0.01,
       "the video shows no background when it is switched off");

  /* A new title starts from a style sized for the frame. */
  panel.frameSize = NSMakeSize(1920, 1080);
  [panel showTitlePanel];
  NSDictionary *fresh = [panel createOrUpdateClip].titlePayload;
  PASS([fresh[VETitleFontSizeKey] doubleValue] == 120,
       "a new title on a 1080-line frame is 120 px (got %g)",
       [fresh[VETitleFontSizeKey] doubleValue]);
  PASS_EQUAL([[panel valueForKey: @"stylePopup"] titleOfSelectedItem],
             @"Centered Title", "the style it starts from is shown");
  PASS(fresh[VETitleBackgroundColorHexKey] == nil,
       "a new title lies over the film instead of hiding it");

  /* What was set for one title must not stay for the next. */
  {
    NSMutableDictionary *corner =
      [[title.titlePayload mutableCopy] autorelease];
    corner[VETitlePositionXKey] = @0.1;
    corner[VETitlePositionYKey] = @0.9;
    corner[VETitleFadeInSecondsKey] = @2.0;
    title.titlePayload = corner;
    [panel showTitlePanelForClip: title];
    PASS_EQUAL([[panel valueForKey: @"fadeInLabel"] stringValue], @"2.0 s",
               "the times beside the sliders are those of the title");
    [panel showTitlePanel];
    fresh = [panel createOrUpdateClip].titlePayload;
    PASS([fresh[VETitlePositionXKey] doubleValue] == 0.5
         && [fresh[VETitlePositionYKey] doubleValue] == 0.5,
         "a new title starts in the middle whatever was edited before");

    NSTextView *words = [panel valueForKey: @"textView"];
    [words setString: @"  "];
    [panel textDidChange: nil];
    PASS(![[panel valueForKey: @"doneButton"] isEnabled],
         "a title without words cannot be added");
    [words setString: @"Holidays"];
    [panel textDidChange: nil];
    PASS([[panel valueForKey: @"doneButton"] isEnabled],
         "one with words can");
  }
  panel.frameSize = NSMakeSize(1280, 720);
  [panel showTitlePanel];
  fresh = [panel createOrUpdateClip].titlePayload;
  PASS([fresh[VETitleFontSizeKey] doubleValue] == 80,
       "style sizes follow the frame height (got %g)",
       [fresh[VETitleFontSizeKey] doubleValue]);

  /* Choosing a size in the font window updates the editor and preview. */
  NSImage *before = [(VEViewerFrameView *)[panel valueForKey: @"previewView"] frameImage];
  NSRange rowsBefore = TextRows(BitmapOf(before));
  [panel showFontPanel: nil];
  NSFontPanel *fontPanel = [NSFontPanel sharedFontPanel];
  NSFont *current = [[NSFontManager sharedFontManager] selectedFont];
  [fontPanel setPanelFont: [NSFont fontWithDescriptor: [current fontDescriptor]
                                                 size: 160]
               isMultiple: NO];
  /* The font window sends the font manager's action along the responder
   * chain; the text field's editor must not be able to take it. Delivery
   * itself needs a main window, which a test without a window manager
   * never has, so the action is sent to the editor directly. */
  NSFontManager *fm = [NSFontManager sharedFontManager];
  PASS([panel respondsToSelector: [fm action]]
       && ![NSTextView instancesRespondToSelector: [fm action]],
       "the font window's action reaches the editor, not the text field");
  /* What the font window does on a change, minus the delivery. */
  [fm modifyFontViaPanel: fontPanel];
  [NSApp sendAction: [fm action] to: panel from: fm];
  NSDictionary *resized = [panel createOrUpdateClip].titlePayload;
  PASS([resized[VETitleFontSizeKey] doubleValue] == 160,
       "the size chosen in the font window is used (got %g)",
       [resized[VETitleFontSizeKey] doubleValue]);
  NSImage *after = [(VEViewerFrameView *)[panel valueForKey: @"previewView"] frameImage];
  NSRange rowsAfter = TextRows(BitmapOf(after));
  PASS(rowsAfter.length > rowsBefore.length * 1.5,
       "the preview shows the larger text (%lu -> %lu rows)",
       (unsigned long)rowsBefore.length, (unsigned long)rowsAfter.length);

  /* Typing updates the preview too. */
  NSTextView *textView = [panel valueForKey: @"textView"];
  NSUInteger wide = BrightColumns([(VEViewerFrameView *)[panel valueForKey: @"previewView"] frameImage]);
  [textView selectAll: nil];
  [textView insertText: @"I"];
  NSUInteger narrow =
    BrightColumns([(VEViewerFrameView *)[panel valueForKey: @"previewView"] frameImage]);
  PASS(narrow > 0 && narrow * 4 < wide,
       "the preview shows the typed text (%lu -> %lu bright columns)",
       (unsigned long)wide, (unsigned long)narrow);

  /* Credits need more than one line. */
  rowsBefore = TextRows(BitmapOf([(VEViewerFrameView *)
    [panel valueForKey: @"previewView"] frameImage]));
  [[panel valueForKey: @"panel"] makeFirstResponder: textView];
  NSEvent *returnKey = [NSEvent keyEventWithType: NSKeyDown
                                      location: NSZeroPoint
                                 modifierFlags: 0
                                     timestamp: 0
                                  windowNumber: [[textView window] windowNumber]
                                       context: nil
                                    characters: @"\r"
                   charactersIgnoringModifiers: @"\r"
                                     isARepeat: NO
                                       keyCode: 36];
  /* As the application passes it on: first to whatever has it as its key. */
  if (![[textView window] performKeyEquivalent: returnKey])
    [textView keyDown: returnKey];
  [textView insertText: @"I"];
  PASS_EQUAL([panel createOrUpdateClip].titlePayload[VETitleTextKey], @"I\nI",
             "Return begins a new line of the title");
  PASS([[panel valueForKey: @"panel"] isVisible], "and does not close it");
  rowsAfter = TextRows(BitmapOf([(VEViewerFrameView *)
    [panel valueForKey: @"previewView"] frameImage]));
  PASS(rowsAfter.length > rowsBefore.length * 1.8,
       "the preview shows both lines (%lu -> %lu rows)",
       (unsigned long)rowsBefore.length, (unsigned long)rowsAfter.length);

  /* A style knows its place. */
  {
    NSString *words = [[[textView string] copy] autorelease];
    [textView setString: @"Ada Lovelace"];
    NSPopUpButton *styles = [panel valueForKey: @"stylePopup"];
    for (NSString *style in @[ @"Lower Third", @"Subtitle" ])
      {
        [styles selectItemWithTitle: style];
        [styles sendAction: [styles action] to: [styles target]];
        NSBitmapImageRep *drawn = BitmapOf([panel renderTitlePreview]);
        NSRange rows = TextRows(drawn);
        PASS(rows.location != NSNotFound
             && rows.location > [drawn pixelsHigh] * 0.7,
             "%s is at the lower edge (row %lu of %ld)", [style UTF8String],
             (unsigned long)rows.location, (long)[drawn pixelsHigh]);
        PASS([style isEqual: @"Subtitle"]
             || [[panel createOrUpdateClip].titlePayload[VETitlePositionXKey]
                  doubleValue] < 0.3, "a Lower Third is at the left");
        NSUInteger covered = 0, dark = 0;
        for (NSInteger x = 0; x < [drawn pixelsWide]; x += 8)
          {
            NSColor *c = [drawn colorAtX: x
              y: rows.location + rows.length / 2];
            if ([c alphaComponent] > 0.3)
              covered++;
            if ([c alphaComponent] > 0.3 && [c brightnessComponent] < 0.4)
              dark++;
          }
        PASS(dark > 0 && covered * 8 < (NSUInteger)[drawn pixelsWide] * 0.6,
             "on a plate that is no wider than the words need (%lu of %ld)",
             (unsigned long)covered * 8, (long)[drawn pixelsWide]);
        PASS([[drawn colorAtX: 5 y: 5] alphaComponent] < 0.01,
             "and does not darken the picture");
      }
    NSPopUpButton *background = [panel valueForKey: @"backgroundPopup"];
    PASS_EQUAL([background titleOfSelectedItem], @"Behind the Text",
               "the background says where it is");
    [background selectItemWithTitle: @"Full Frame"];
    [background sendAction: [background action] to: [background target]];
    NSDictionary *chosen = [panel createOrUpdateClip].titlePayload;
    PASS(![chosen[VETitlePlateKey] boolValue]
         && chosen[VETitleBackgroundColorHexKey] != nil
         && [[BitmapOf([panel renderTitlePreview]) colorAtX: 5 y: 5]
              alphaComponent] > 0.3, "and can fill the frame");
    [background selectItemWithTitle: @"No Background"];
    [background sendAction: [background action] to: [background target]];
    PASS([panel createOrUpdateClip].titlePayload[VETitleBackgroundColorHexKey]
         == nil, "or be left away");
    [styles selectItemWithTitle: @"Centered Title"];
    [styles sendAction: [styles action] to: [styles target]];
    PASS([[panel createOrUpdateClip].titlePayload[VETitlePositionYKey]
           doubleValue] == 0.5, "another style takes it back to the middle");
    [textView setString: words];
    [panel textDidChange: nil];
  }

  /* What a title does by itself is said where its motion is chosen. */
  {
    NSPopUpButton *motion = [panel valueForKey: @"motionPopup"];
    NSString *words = [[[textView string] copy] autorelease];
    PASS_EQUAL([motion titleOfSelectedItem], @"None",
               "a title that stands still has no motion");
    [panel setValue: @5.0 forKey: @"selectedAnimationDuration"];
    [panel textDidChange: nil];
    PASS_EQUAL([motion titleOfSelectedItem], @"Roll",
               "several lines that move are a roll");
    [textView setString: @"Somebody"];
    [panel textDidChange: nil];
    PASS_EQUAL([motion titleOfSelectedItem], @"Slide In",
               "a single line slides in");
    [motion selectItemWithTag: VEAutoMotionPresetSlowZoomIn];
    [motion sendAction: [motion action] to: [motion target]];
    [textView setString: @"Somebody\nSomebody"];
    [panel textDidChange: nil];
    PASS([motion indexOfSelectedItem] == VEAutoMotionPresetSlowZoomIn
         && [[motion itemAtIndex: 0] tag] == VEAutoMotionPresetNone
         && [[motion itemTitleAtIndex: 0] isEqual: @"Roll"],
         "a zoom that was chosen stays chosen");

    /* Both can be had at once: halfway through the text is larger. */
    VEClip *roll = [panel createOrUpdateClip];
    NSUInteger widths[2];
    for (int zoomed = 0; zoomed < 2; zoomed++)
      {
        roll.autoMotionPreset = zoomed ? VEAutoMotionPresetSlowZoomIn
                                       : VEAutoMotionPresetNone;
        VEProject *film = [[VEProject alloc] init];
        [[film.timeline trackForKind: VETrackKindTitles] addClip: roll];
        [engine synchronizeWithProject: film error: NULL];
        widths[zoomed] = BrightColumns([engine
          renderFrameAtTime: [roll timelineDuration] * 0.5]);
        [[film.timeline trackForKind: VETrackKindTitles] removeClip: roll];
        [film release];
      }
    PASS(widths[0] > 0 && widths[1] > widths[0],
         "a roll can be zoomed as well (%lu -> %lu bright columns)",
         (unsigned long)widths[0], (unsigned long)widths[1]);
    [engine synchronizeWithProject: project error: NULL];
    [motion selectItemWithTag: VEAutoMotionPresetNone];
    [motion sendAction: [motion action] to: [motion target]];
    [panel setValue: @0.0 forKey: @"selectedAnimationDuration"];
    [textView setString: words];
    [panel textDidChange: nil];
  }

  /* Credits take the time that it takes to read them. */
  {
    NSString *before = [[[textView string] copy] autorelease];
    PASS([[panel createOrUpdateClip] timelineDuration] == 5.0,
         "a title is five seconds long");
    [panel setValue: @5.0 forKey: @"selectedAnimationDuration"];
    [panel setValue: [NSFont boldSystemFontOfSize: 96] forKey: @"selectedFont"];
    double two = [[panel createOrUpdateClip] timelineDuration];
    NSMutableArray *names = [NSMutableArray array];
    for (int i = 0; i < 30; i++)
      [names addObject: @"Somebody"];
    [textView setString: [names componentsJoinedByString: @"\n"]];
    double thirty = [[panel createOrUpdateClip] timelineDuration];
    PASS(two >= 8.0 && two <= 12.0 && thirty > two * 2.0 && thirty < 60.0,
         "credits are longer the more there are (%g s, %g s)", two, thirty);
    [textView setString: @"Somebody"];
    PASS([[panel createOrUpdateClip] timelineDuration] == 5.0,
         "a single line does not roll");
    [panel setValue: @0.0 forKey: @"selectedAnimationDuration"];
    [textView setString: before];
  }

  /* The motion popup shows the chosen motion's name, not a check mark in
   * front of it. */
  {
    NSPopUpButton *motion = [panel valueForKey: @"motionPopup"];
    BOOL anyCheckImage = NO;
    for (NSMenuItem *item in [motion itemArray])
      if ([item onStateImage] != nil)
        anyCheckImage = YES;
    PASS([motion numberOfItems] > 1 && !anyCheckImage,
         "the motion popup's items carry no check mark image");
  }

  /* Across and down each show their own value next to their slider. */
  {
    NSSlider *across = [panel valueForKey: @"positionXSlider"];
    NSSlider *down = [panel valueForKey: @"positionYSlider"];
    [across setDoubleValue: 0.25];
    [NSApp sendAction: [across action] to: [across target] from: across];
    [down setDoubleValue: 0.8];
    [NSApp sendAction: [down action] to: [down target] from: down];
    PASS_EQUAL([[panel valueForKey: @"positionXLabel"] stringValue], @"25%",
               "across shows its own value");
    PASS_EQUAL([[panel valueForKey: @"positionYLabel"] stringValue], @"80%",
               "and so does down");
  }

  [engine release];
  [project release];
  [arp release];
  return 0;
}
