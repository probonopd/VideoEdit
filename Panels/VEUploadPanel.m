/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#import "VEUploadPanel.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEUploadAccount.h"
#import "VEUploadCoordinator.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadMetadata.h"

static const CGFloat kWidth = 600.0;
static const CGFloat kDescriptionHeight = 96.0;

/* The addresses that the policies of YouTube ask every client to show. */
static NSString * const kTermsURL = @"https://www.youtube.com/t/terms";
static NSString * const kPrivacyURL = @"http://www.google.com/policies/privacy";
static NSString * const kAccessURL =
  @"https://security.google.com/settings/security/permissions";

@implementation VEUploadPanel
{
  VEProject *_project;
  id<VEMediaEngine> _engine;
  double _playhead;
  NSString *_file;
  NSTextField *_filmLabel;
  NSTextField *_titleCount;
  NSTextField *_chaptersNote;
  NSTextField *_visibilityNote;
  NSArray *_languages;
  BOOL _confirming;
}

+ (instancetype)sharedPanel
{
  static VEUploadPanel *shared = nil;
  if (shared == nil)
    shared = [[VEUploadPanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      [self build];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(accountChanged:)
               name: VEUploadAccountDidChangeNotification
             object: nil];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_window setDelegate: nil];
  [_window release];
  [_project release];
  [_file release];
  [_languages release];
  [super dealloc];
}

#pragma mark - Building

+ (NSArray *)categoryNames
{
  /* In the order of +[VEUploadMetadata categories]. */
  return @[ UL(@"Film & Animation"), UL(@"Autos & Vehicles"), UL(@"Music"),
            UL(@"Pets & Animals"), UL(@"Sports"), UL(@"Travel & Events"),
            UL(@"Gaming"), UL(@"People & Blogs"), UL(@"Comedy"),
            UL(@"Entertainment"), UL(@"News & Politics"),
            UL(@"Howto & Style"), UL(@"Education"),
            UL(@"Science & Technology"), UL(@"Nonprofits & Activism") ];
}

+ (NSArray *)languages
{
  return @[ @[ @"en", UL(@"English") ], @[ @"de", UL(@"German") ],
            @[ @"fr", UL(@"French") ], @[ @"es", UL(@"Spanish") ],
            @[ @"it", UL(@"Italian") ], @[ @"pt", UL(@"Portuguese") ],
            @[ @"nl", UL(@"Dutch") ], @[ @"pl", UL(@"Polish") ],
            @[ @"tr", UL(@"Turkish") ], @[ @"ru", UL(@"Russian") ],
            @[ @"ja", UL(@"Japanese") ], @[ @"zh", UL(@"Chinese") ] ];
}

- (NSTextField *)noteWithWidth:(CGFloat)width lines:(NSInteger)lines
{
  NSTextField *note = [VEDialogLayout valueLabelWithString: @"" width: width];
  [note setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[note cell] setWraps: YES];
  [[note cell] setLineBreakMode: NSLineBreakByWordWrapping];
  [note setFrameSize: NSMakeSize(width, ceil(lines * 14.0))];
  return note;
}

- (NSButton *)linkWithTitle:(NSString *)title
                     action:(SEL)action
                    toolTip:(NSString *)toolTip
{
  NSButton *button = [VEDialogLayout pushButtonWithTitle: title
                                                  target: self
                                                  action: action];
  [button setToolTip: toolTip];
  return button;
}

- (NSScrollView *)buildDescriptionWithWidth:(CGFloat)width
{
  NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:
    NSMakeRect(0, 0, width, kDescriptionHeight)] autorelease];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  _descriptionView = [[[NSTextView alloc] initWithFrame:
    [[scroll contentView] bounds]] autorelease];
  [_descriptionView setRichText: NO];
  [_descriptionView setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [_descriptionView setAutoresizingMask: NSViewWidthSizable];
  [_descriptionView setVerticallyResizable: YES];
  [[_descriptionView textContainer] setWidthTracksTextView: YES];
  [_descriptionView setToolTip:
    UL(@"The text below the video on YouTube: what it shows, links, "
       @"credits. Up to 5000 characters, without < and >. Lines that "
       @"begin with a time become chapters.")];
  [scroll setDocumentView: _descriptionView];
  return scroll;
}

- (void)build
{
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, kWidth, 200)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: NO];
  NSString *title = UL(@"Upload to YouTube");
#ifdef VE_UPLOAD_TEST_HOOK
  if ([[VEUploadCoordinator sharedCoordinator].endpoints isStandIn])
    title = [title stringByAppendingString: @" - TEST BUILD"];
#endif
  [_window setTitle: title];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: self];

  NSArray *labels = @[ UL(@"Film:"), UL(@"Channel:"), UL(@"Title:"),
                       UL(@"Description:"), UL(@"Chapters:"), UL(@"Tags:"),
                       UL(@"Category:"), UL(@"Visibility:"),
                       UL(@"Made for Children:"), UL(@"Thumbnail:"),
                       UL(@"Captions:") ];
  CGFloat labelWidth = [VEDialogLayout widthOfLabels: labels];
  NSView *content = [_window contentView];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: labelWidth];
  const CGFloat inner = kWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
  const CGFloat wide = kWidth - METRICS_CONTENT_SIDE_MARGIN - [layout controlX];

  _filmLabel = [VEDialogLayout valueLabelWithString: @"" width: wide];
  [[_filmLabel cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [layout addRowWithLabel: labels[0] controls: @[ _filmLabel ]];

  _accountButton = [self linkWithTitle: UL(@"Cancel Sign-In")
                                action: @selector(signInOrOut:)
                               toolTip: @""];
  _accountLabel = [VEDialogLayout valueLabelWithString: @""
    width: wide - METRICS_SPACE_12 - NSWidth([_accountButton frame])];
  [[_accountLabel cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [layout addRowWithLabel: labels[1]
                 controls: @[ _accountLabel, _accountButton ]];

  [layout beginGroup];
  _titleCount = [VEDialogLayout valueLabelWithString: @"100/100" width: 60];
  [_titleCount sizeToFit];
  [_titleCount setAlignment: NSRightTextAlignment];
  _titleField = [VEDialogLayout textFieldWithWidth:
    wide - METRICS_SPACE_12 - NSWidth([_titleCount frame])];
  [_titleField setDelegate: (id)self];
  [_titleField setToolTip:
    UL(@"The name of the video on YouTube. Up to 100 characters, "
       @"without < and >.")];
  [layout addRowWithLabel: labels[2] controls: @[ _titleField, _titleCount ]];

  [layout addRowWithLabel: labels[3]
                 controls: @[ [self buildDescriptionWithWidth: wide] ]];

  _chaptersButton = [self linkWithTitle: UL(@"Insert Chapters")
                                 action: @selector(insertChapters:)
                                toolTip:
    UL(@"Chapters let viewers jump to the parts of a video. YouTube "
       @"reads them from the description: lines with a time and a name, "
       @"the first at 0:00. This writes such lines from the named "
       @"markers of the film into the description, where you can change "
       @"them.")];
  _chaptersNote = [self noteWithWidth:
    wide - METRICS_SPACE_12 - NSWidth([_chaptersButton frame]) lines: 4];
  [layout addRowWithLabel: labels[4]
                 controls: @[ _chaptersButton, _chaptersNote ]];

  _tagsField = [VEDialogLayout textFieldWithWidth: wide];
  [_tagsField setToolTip:
    UL(@"Tags are words that help to find the video, separated by "
       @"commas. Up to 500 characters in all. They matter little; a "
       @"good title and description matter more.")];
  [layout addRowWithLabel: labels[5] controls: @[ _tagsField ]];

  _categoryPopup = [VEDialogLayout popUpButtonWithItems:
    [VEUploadPanel categoryNames] width: 240];
  NSArray *categories = [VEUploadMetadata categories];
  for (NSUInteger i = 0; i < [categories count]; i++)
    [[_categoryPopup itemAtIndex: (NSInteger)i]
      setRepresentedObject: [[categories objectAtIndex: i] objectAtIndex: 0]];
  [_categoryPopup setToolTip:
    UL(@"The section of YouTube that the video belongs to")];
  [layout addRowWithLabel: labels[6] controls: @[ _categoryPopup ]];

  [layout beginGroup];
  _visibilityPopup = [VEDialogLayout popUpButtonWithItems:
    @[ UL(@"Private"), UL(@"Unlisted"), UL(@"Public") ] width: 160];
  for (NSInteger i = 0; i < 3; i++)
    [[_visibilityPopup itemAtIndex: i] setTag: i];
  [_visibilityPopup setTarget: self];
  [_visibilityPopup setAction: @selector(visibilityChanged:)];
  [_visibilityPopup setToolTip:
    UL(@"Who can watch the video. Private: only you. Unlisted: whoever "
       @"has the link; it is not found by searching. Public: everybody. "
       @"It can be changed later in YouTube Studio.")];
  _visibilityNote = [self noteWithWidth: wide - METRICS_SPACE_12 - 160
                                  lines: 2];
  [layout addRowWithLabel: labels[7]
                 controls: @[ _visibilityPopup, _visibilityNote ]];

  NSString *kids =
    UL(@"The law asks everybody who uploads to say whether a video is "
       @"made for children. Yes: children are its main audience, or it "
       @"is about toys, games or stories for them. YouTube then turns "
       @"off comments and personal advertising. No: everything else, "
       @"also what the whole family can watch. Only you can decide this, "
       @"so nothing is chosen for you.");
  _kidsYes = [VEDialogLayout radioButtonWithTitle: UL(@"Yes")
                                           target: self
                                           action: @selector(kidsChanged:)];
  _kidsNo = [VEDialogLayout radioButtonWithTitle: UL(@"No")
                                          target: self
                                          action: @selector(kidsChanged:)];
  [_kidsYes setToolTip: kids];
  [_kidsNo setToolTip: kids];
  [layout addToggleRowWithLabel: labels[8] controls: @[ _kidsYes, _kidsNo ]];

  [layout beginGroup];
  _thumbnailCheckbox =
    [VEDialogLayout checkboxWithTitle: UL(@"Use the Picture at the Playhead")
                               target: nil
                               action: NULL];
  [_thumbnailCheckbox setToolTip:
    UL(@"The thumbnail is the picture that stands for the video in "
       @"lists. Move the playhead to a good picture before you open this "
       @"window. YouTube accepts it only from channels that are "
       @"verified by phone; otherwise it chooses a picture itself.")];
  [layout addToggleRowWithLabel: labels[9] controls: @[ _thumbnailCheckbox ]];

  _captionsCheckbox =
    [VEDialogLayout checkboxWithTitle: UL(@"Upload the Subtitles in")
                               target: self
                               action: @selector(captionsChanged:)];
  [_captionsCheckbox setToolTip:
    UL(@"Captions are subtitles that viewers can switch on and off on "
       @"YouTube. This sends the subtitles of the film along. YouTube "
       @"allows that only with one more permission, which Google's page "
       @"asks for the first time.")];
  _languages = [[VEUploadPanel languages] retain];
  NSMutableArray *names = [NSMutableArray array];
  for (NSArray *language in _languages)
    [names addObject: [language objectAtIndex: 1]];
  _languagePopup = [VEDialogLayout popUpButtonWithItems: names width: 150];
  [_languagePopup setToolTip: UL(@"The language of the subtitles")];
  [layout addToggleRowWithLabel: labels[10]
                       controls: @[ _captionsCheckbox, _languagePopup ]];

  [layout beginGroup];
  NSTextField *terms = [self noteWithWidth: inner lines: 3];
  [terms setStringValue:
    UL(@"The video goes to YouTube, a service of Google, when you click "
       @"Upload. By uploading you agree to the YouTube Terms of Service. "
       @"VideoEdit keeps the sign-in on this computer only; Sign Out or "
       @"the page Manage Access takes the permission back.")];
  [layout addCaption: terms];
  NSButton *termsButton = [self linkWithTitle: UL(@"YouTube Terms of Service")
                                       action: @selector(openTerms:)
                                      toolTip: kTermsURL];
  NSButton *privacyButton = [self linkWithTitle: UL(@"Google Privacy Policy")
                                         action: @selector(openPrivacy:)
                                        toolTip: kPrivacyURL];
  NSButton *accessButton = [self linkWithTitle: UL(@"Manage Access")
                                        action: @selector(openAccess:)
                                       toolTip:
    UL(@"Opens the page of your Google account that lists the "
       @"applications with access, where VideoEdit can be removed")];
  /* From the left edge, and on a second line what does not fit: in German
   * the three are wider than the window. */
  NSArray *linkButtons = @[ termsButton, privacyButton, accessButton ];
  const CGFloat linkHeight = NSHeight([termsButton frame]);
  NSMutableArray *origins = [NSMutableArray array];
  CGFloat x = 0;
  NSInteger line = 0;
  for (NSButton *button in linkButtons)
    {
      if (x > 0 && x + NSWidth([button frame]) > inner)
        {
          x = 0;
          line++;
        }
      [origins addObject: [NSValue valueWithPoint: NSMakePoint(x, line)]];
      x += NSWidth([button frame]) + METRICS_SPACE_12;
    }
  NSView *links = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, inner,
    (line + 1) * linkHeight + line * METRICS_SPACE_8)] autorelease];
  for (NSUInteger i = 0; i < [linkButtons count]; i++)
    {
      NSPoint place = [[origins objectAtIndex: i] pointValue];
      /* The first line is the upper one. */
      place.y = (line - place.y) * (linkHeight + METRICS_SPACE_8);
      [[linkButtons objectAtIndex: i] setFrameOrigin: place];
      [links addSubview: [linkButtons objectAtIndex: i]];
    }
  [layout addFullWidthView: links];

  _uploadButton = [self linkWithTitle: UL(@"Upload")
                               action: @selector(upload:)
                              toolTip:
    UL(@"Send the video to YouTube with what this window says")];
  [_uploadButton setKeyEquivalent: @"\r"];
  NSButton *cancel = [self linkWithTitle: UL(@"Cancel")
                                  action: @selector(cancel:)
                                 toolTip: UL(@"Close without uploading")];
  [layout finishInWindow: _window buttons: @[ _uploadButton, cancel ]];
  [layout release];
}

#pragma mark - Showing

- (void)showForProject:(VEProject *)project
                engine:(id<VEMediaEngine>)engine
                  name:(NSString *)name
              playhead:(double)playhead
                  file:(NSString *)file
{
  [_project autorelease];
  _project = [project retain];
  _engine = engine;
  _playhead = playhead;
  [_file autorelease];
  _file = [file copy];

  [_filmLabel setStringValue: file != nil
    ? [file lastPathComponent]
    : [NSString stringWithFormat:
        UL(@"%@, exported for the web before the upload"), name ?: @""]];
  [_filmLabel setToolTip: file != nil ? file
    : UL(@"The film is written to a file in the quality that YouTube "
         @"recommends, uploaded, and the file removed. To upload a file "
         @"that you have exported yourself, use the export window.")];

  /* A new film begins with its name and nothing else; nothing is taken
   * over from the film before. */
  [_titleField setStringValue: name ?: @""];
  [_descriptionView setString: @""];
  [_tagsField setStringValue: @""];
  [_categoryPopup selectItemAtIndex: 7];
  [_visibilityPopup selectItemAtIndex: VEUploadVisibilityPrivate];
  [_kidsYes setState: NSOffState];
  [_kidsNo setState: NSOffState];
  [_thumbnailCheckbox setState: NSOffState];
  [_thumbnailCheckbox setEnabled: engine != nil];
  BOOL hasSubtitles = [project.subtitles count] > 0;
  [_captionsCheckbox setState: NSOffState];
  [_captionsCheckbox setEnabled: hasSubtitles];
  [_languagePopup setEnabled: NO];
  NSString *own = [[[NSUserDefaults standardUserDefaults]
    stringArrayForKey: @"NSLanguages"] firstObject];
  [_languagePopup selectItemAtIndex:
    [own hasPrefix: @"German"] || [own hasPrefix: @"de"] ? 1 : 0];

  NSString *reason = nil;
  BOOL chapters = [self chapterLines: &reason] != nil;
  [_chaptersButton setEnabled: chapters];
  [_chaptersNote setStringValue: chapters
    ? UL(@"The named markers of the film, as lines in the description")
    : (reason ?: @"")];

  [self updateTitleCount];
  [self visibilityChanged: nil];
  [self accountChanged: nil];
  [self refreshChannel];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
  [_window makeFirstResponder: _titleField];
}

- (NSString *)chapterLines:(NSString **)reason
{
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *times = [NSMutableArray array];
  for (VETimelineMarker *marker in _project.timeline.markers)
    {
      [names addObject: marker.label ?: @""];
      [times addObject: [NSNumber numberWithDouble: marker.time]];
    }
  return [VEUploadChapters linesForNames: names
                                   times: times
                                duration: [_project.timeline totalDuration]
                                  reason: reason];
}

- (void)insertChapters:(id)sender
{
  (void)sender;
  NSString *lines = [self chapterLines: NULL];
  if (lines == nil)
    return;
  NSString *text = [_descriptionView string];
  if ([text rangeOfString: lines].location != NSNotFound)
    return;
  NSString *joined = [text length] == 0 ? lines
    : [NSString stringWithFormat: @"%@%@%@", text,
        [text hasSuffix: @"\n"] ? @"\n" : @"\n\n", lines];
  [_descriptionView setString: joined];
}

- (void)updateTitleCount
{
  NSUInteger length = [[_titleField stringValue] length];
  [_titleCount setStringValue:
    [NSString stringWithFormat: @"%lu/100", (unsigned long)length]];
  [_titleCount setTextColor: length > 100 ? [NSColor redColor]
                                          : [NSColor controlTextColor]];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  if ([notification object] == _titleField)
    [self updateTitleCount];
}

- (void)visibilityChanged:(id)sender
{
  (void)sender;
  switch ([[_visibilityPopup selectedItem] tag])
    {
      case VEUploadVisibilityPublic:
        [_visibilityNote setStringValue:
          UL(@"Everybody can find and watch it.")];
        break;
      case VEUploadVisibilityUnlisted:
        [_visibilityNote setStringValue:
          UL(@"Whoever has the link can watch it.")];
        break;
      default:
        [_visibilityNote setStringValue:
          UL(@"Only you can see it. Publish it later in YouTube Studio.")];
        break;
    }
}

- (void)kidsChanged:(id)sender
{
  [_kidsYes setState: sender == _kidsYes ? NSOnState : NSOffState];
  [_kidsNo setState: sender == _kidsNo ? NSOnState : NSOffState];
}

- (void)captionsChanged:(id)sender
{
  (void)sender;
  [_languagePopup setEnabled: [_captionsCheckbox state] == NSOnState];
}

#pragma mark - The channel

- (void)accountChanged:(NSNotification *)notification
{
  (void)notification;
  VEUploadAccount *account = [VEUploadCoordinator sharedCoordinator].account;
  if ([account isSigningIn])
    {
      [_accountLabel setStringValue: UL(@"Waiting for the browser...")];
      [_accountButton setTitle: UL(@"Cancel Sign-In")];
      [_accountButton setToolTip:
        UL(@"Stop waiting for Google's page in the browser")];
    }
  else if ([account isSignedIn])
    {
      [_accountLabel setStringValue: [account channelTitle] ?: @""];
      [_accountButton setTitle: UL(@"Sign Out")];
      [_accountButton setToolTip:
        UL(@"Take back the permission to upload to this channel: Google "
           @"is told to revoke it and VideoEdit forgets the sign-in")];
    }
  else
    {
      [_accountLabel setStringValue: UL(@"Not signed in")];
      [_accountButton setTitle: UL(@"Sign In...")];
      [_accountButton setToolTip:
        UL(@"Opens Google's page in your web browser, where you choose "
           @"the account and allow VideoEdit to upload videos. VideoEdit "
           @"never sees your password.")];
    }
}

/* The name of the channel is read again each time: it may have changed,
 * and the permission may be gone. */
- (void)refreshChannel
{
  VEUploadAccount *account = [VEUploadCoordinator sharedCoordinator].account;
  if (![account isSignedIn])
    return;
  [NSThread detachNewThreadSelector: @selector(refreshChannelThread:)
                           toTarget: self
                         withObject: account];
}

- (void)refreshChannelThread:(VEUploadAccount *)account
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  /* Signed out by the account itself when the permission is gone; the
   * label follows through the notification. */
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: account.endpoints] autorelease];
  [account refreshChannelWith: http error: NULL];
  [pool release];
}

- (void)signInOrOut:(id)sender
{
  (void)sender;
  VEUploadCoordinator *coordinator = [VEUploadCoordinator sharedCoordinator];
  VEUploadAccount *account = coordinator.account;
  if ([account isSigningIn])
    {
      [account cancelSignIn];
      return;
    }
  if ([account isSignedIn])
    {
      [account signOutWithCompletion: ^(NSError *warning) {
        if (warning != nil)
          [VEErrorPanel presentMessage: [warning localizedDescription]
                           explanation: [warning localizedRecoverySuggestion]
                                detail: nil];
      }];
      return;
    }
  [coordinator signInWithScopes: nil completion: ^(NSError *error) {
    [self accountChanged: nil];
    /* Back from the browser. */
    [NSApp activateIgnoringOtherApps: YES];
    [_window makeKeyAndOrderFront: nil];
    if (error != nil && [error code] != VEUploadErrorCancelled)
      [VEErrorPanel presentMessage: [error localizedDescription]
                       explanation: [error localizedRecoverySuggestion]
                            detail: [[error userInfo]
                                      objectForKey: VEUploadErrorReasonKey]];
  }];
  [self accountChanged: nil];
}

#pragma mark - Upload

- (VEUploadMetadata *)metadata
{
  VEUploadMetadata *metadata = [[[VEUploadMetadata alloc] init] autorelease];
  metadata.title = [_titleField stringValue];
  metadata.videoDescription =
    [[[_descriptionView string] copy] autorelease];
  metadata.tags = [VEUploadMetadata tagsFromText: [_tagsField stringValue]];
  metadata.categoryID = [[_categoryPopup selectedItem] representedObject];
  metadata.visibility =
    (VEUploadVisibility)[[_visibilityPopup selectedItem] tag];
  if ([_kidsYes state] == NSOnState)
    metadata.madeForKids = @YES;
  else if ([_kidsNo state] == NSOnState)
    metadata.madeForKids = @NO;
  return metadata;
}

- (NSError *)reasonAgainstUpload
{
  VEUploadAccount *account = [VEUploadCoordinator sharedCoordinator].account;
  NSArray *problems = [[self metadata] problems];
  if ([problems count] > 0)
    return [NSError errorWithDomain: VEUploadErrorDomain
                               code: VEUploadErrorMetadataRefused
                           userInfo: @{ NSLocalizedDescriptionKey:
      UL(@"The video cannot be uploaded yet."),
      NSLocalizedRecoverySuggestionErrorKey:
        [problems componentsJoinedByString: @"\n\n"] }];
  if (![account isSignedIn])
    return VEUploadMakeError(VEUploadErrorNotSignedIn, nil);
  if (_file != nil
      && ![[NSFileManager defaultManager] fileExistsAtPath: _file])
    return VEUploadMakeError(VEUploadErrorFileMissing, nil);
  return nil;
}

- (void)upload:(id)sender
{
  (void)sender;
  /* The questions below run their own event loops. */
  if (_confirming)
    return;
  /* Typed text counts without leaving its field first. */
  [_window makeFirstResponder: nil];
  NSError *reason = [self reasonAgainstUpload];
  if (reason != nil)
    {
      [VEErrorPanel presentMessage: [reason localizedDescription]
                       explanation: [reason localizedRecoverySuggestion]
                            detail: nil];
      return;
    }
  VEUploadCoordinator *coordinator = [VEUploadCoordinator sharedCoordinator];
  VEUploadAccount *account = coordinator.account;
  VEUploadMetadata *metadata = [self metadata];
  BOOL captions = [_captionsCheckbox state] == NSOnState;

  _confirming = YES;
  if (metadata.visibility == VEUploadVisibilityPublic)
    {
      NSAlert *alert = [[[NSAlert alloc] init] autorelease];
      alert.messageText = [NSString stringWithFormat:
        UL(@"Publish \"%@\" on the channel %@?"), metadata.title,
        [account channelTitle] ?: @""];
      alert.informativeText =
        UL(@"Public means that everybody can find and watch the video "
           @"as soon as it is uploaded, and subscribers of the channel "
           @"are told about it. To look at it on YouTube first, upload "
           @"it as Private and publish it there.");
      /* Return must not publish a film. */
      [alert addButtonWithTitle: UL(@"Cancel")];
      [alert addButtonWithTitle: UL(@"Publish")];
      if ([alert runModal] != NSAlertSecondButtonReturn)
        {
          _confirming = NO;
          return;
        }
    }
  if (captions && ![account hasScope: VEUploadScopeCaptions])
    {
      NSAlert *alert = [[[NSAlert alloc] init] autorelease];
      alert.messageText = UL(@"Captions need one more permission.");
      alert.informativeText =
        UL(@"YouTube lets an application add captions only if it may "
           @"\"manage your YouTube account\", which is far more than "
           @"VideoEdit needs or does: it adds the captions to this video "
           @"and nothing else. Allow opens Google's page in the browser "
           @"to ask for it. Or upload without captions and add the "
           @"subtitle file on youtube.com yourself.");
      [alert addButtonWithTitle: UL(@"Allow in Browser...")];
      [alert addButtonWithTitle: UL(@"Upload Without Captions")];
      [alert addButtonWithTitle: UL(@"Cancel")];
      NSInteger answer = [alert runModal];
      if (answer == NSAlertThirdButtonReturn)
        {
          _confirming = NO;
          return;
        }
      if (answer == NSAlertFirstButtonReturn)
        {
          [coordinator signInWithScopes: @[ VEUploadScopeCaptions ]
                             completion: ^(NSError *error) {
            _confirming = NO;
            [NSApp activateIgnoringOtherApps: YES];
            [_window makeKeyAndOrderFront: nil];
            [self accountChanged: nil];
            if (error == nil && [account hasScope: VEUploadScopeCaptions])
              [self sendWithMetadata: metadata captions: YES];
            else if (error != nil && [error code] != VEUploadErrorCancelled)
              [VEErrorPanel presentMessage: [error localizedDescription]
                               explanation: [error localizedRecoverySuggestion]
                                    detail: nil];
          }];
          [self accountChanged: nil];
          return;
        }
      captions = NO;
    }
  _confirming = NO;
  [self sendWithMetadata: metadata captions: captions];
}

- (void)sendWithMetadata:(VEUploadMetadata *)metadata captions:(BOOL)captions
{
  VEUploadOrder *order = [[[VEUploadOrder alloc] init] autorelease];
  order.metadata = metadata;
  order.file = _file;
  order.project = _project;
  order.engine = _engine;
  order.playhead = _playhead;
  order.wantsThumbnail = [_thumbnailCheckbox state] == NSOnState;
  order.wantsCaptions = captions;
  order.captionsLanguage = [[_languages objectAtIndex:
    (NSUInteger)[_languagePopup indexOfSelectedItem]] objectAtIndex: 0];
  [_window orderOut: nil];
  [[VEUploadCoordinator sharedCoordinator] carryOut: order];
}

- (void)cancel:(id)sender
{
  (void)sender;
  [[VEUploadCoordinator sharedCoordinator].account cancelSignIn];
  [_window orderOut: nil];
}

- (BOOL)windowShouldClose:(id)window
{
  (void)window;
  [self cancel: nil];
  return NO;
}

- (void)open:(NSString *)address
{
  if (![[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: address]])
    [VEErrorPanel presentMessage: UL(@"No web browser could be opened.")
                     explanation: [NSString stringWithFormat:
      UL(@"The address of the page is %@"), address]
                          detail: nil];
}

- (void)openTerms:(id)sender
{
  (void)sender;
  [self open: kTermsURL];
}

- (void)openPrivacy:(id)sender
{
  (void)sender;
  [self open: kPrivacyURL];
}

- (void)openAccess:(id)sender
{
  (void)sender;
  [self open: kAccessURL];
}

@end
