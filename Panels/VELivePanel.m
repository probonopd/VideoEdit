/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#import "VELivePanel.h"
#import "VECaptureController.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEHelpPanel.h"
#import "VELiveSettings.h"
#import "VEUploadAccount.h"
#import "VEUploadCoordinator.h"
#import "VEUploadErrors.h"
#import "VEUploadStore.h"
#import "AppearanceMetrics.h"
#import "VEUploadEndpoints.h"

static const CGFloat kWidth = 640.0;
static NSString * const kKeptKey = @"live-key.plist";
static NSString * const kYouTubeServer =
  @"rtmps://a.rtmps.youtube.com:443/live2";

@implementation VELivePlan
@synthesize usesAccount = _usesAccount;
@synthesize title = _title;
@synthesize privacy = _privacy;
@synthesize madeForKids = _madeForKids;
@synthesize quality = _quality;
@synthesize target = _target;

- (void)dealloc
{
  [_title release];
  [_privacy release];
  [_quality release];
  [_target release];
  [super dealloc];
}
@end

@implementation VELivePanel
{
  NSWindow *_window;
  NSPopUpButton *_wayPopup;
  NSButton *_accountButton;
  NSTextField *_accountLabel;
  NSTextField *_titleField;
  NSPopUpButton *_visibilityPopup;
  NSButton *_kidsYes;
  NSButton *_kidsNo;
  NSTextField *_serverField;
  NSSecureTextField *_keyField;
  NSButton *_keepKey;
  NSPopUpButton *_qualityPopup;
  NSTextField *_qualityNote;
  NSTextField *_warning;
  NSButton *_goButton;
  NSArray *_accountControls;
  NSArray *_keyControls;
  int _rate;
  BOOL _confirming;
  void (^_completion)(VELivePlan *);
}

@synthesize window = _window;
@synthesize wayPopup = _wayPopup;
@synthesize accountButton = _accountButton;
@synthesize accountLabel = _accountLabel;
@synthesize titleField = _titleField;
@synthesize visibilityPopup = _visibilityPopup;
@synthesize kidsYes = _kidsYes;
@synthesize kidsNo = _kidsNo;
@synthesize serverField = _serverField;
@synthesize keyField = _keyField;
@synthesize keepKeyCheckbox = _keepKey;
@synthesize qualityPopup = _qualityPopup;
@synthesize qualityNote = _qualityNote;
@synthesize warning = _warning;
@synthesize goButton = _goButton;

+ (instancetype)sharedPanel
{
  static VELivePanel *shared = nil;
  if (shared == nil)
    shared = [[VELivePanel alloc] init];
  return shared;
}

+ (VEHelpTopic *)helpTopic
{
  NSArray *texts = @[
    UL(@"1. What it does: %@ and then Record and Stream records as "
       @"always and sends the same picture and sound live to YouTube. "
       @"The recording comes first: when the connection is slow or "
       @"breaks, parts of the stream are lost and the recording stays "
       @"complete."),
    UL(@"2. Before the first stream: YouTube has to enable live "
       @"streaming for your channel, once, in the browser (Create > Go "
       @"live); that can take 24 hours. This part of VideoEdit has been "
       @"tested against a stand-in for YouTube only, so make the first "
       @"try Private and look at it in YouTube Studio."),
    UL(@"3. Two ways: With My YouTube Channel VideoEdit creates the "
       @"stream, starts it and ends it; that needs the client ID of the "
       @"upload and one more permission. With a Stream Key you create "
       @"the stream in YouTube Studio and copy the key into VideoEdit; "
       @"that needs no sign-in. The key is like a password."),
    UL(@"4. Everything is seen at once: notifications, other windows, "
       @"passwords that are shown. Nothing can be cut out afterwards. "
       @"Close what nobody should see before you go live."),
    UL(@"5. Stopping: the same shortcuts as for a recording stop and "
       @"pause. While the whole screen is streamed VideoEdit shows "
       @"nothing on it. In a pause viewers see the last picture and "
       @"hear nothing. If VideoEdit ends unexpectedly, YouTube ends the "
       @"stream about a minute later."),
    UL(@"6. Quality: the Bitrate has to fit the upload speed of your "
       @"connection, with room to spare. VideoEdit starts low and tells "
       @"you after each stream whether it kept up. Shortcuts as "
       @"captions and rings around clicks are added to the recording "
       @"afterwards; the live stream does not show them."),
    UL(@"7. An AI assistant that is connected to VideoEdit cannot start "
       @"a stream and cannot read the Stream Key.") ];
  return [[[VEHelpTopic alloc]
    initWithQuestion: UL(@"How do I stream live to YouTube?")
                text: [texts componentsJoinedByString: @"\n\n"]
           menuPaths: @[ @[ _(@"File"), _(@"Record...") ] ]] autorelease];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      [self build];
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(accountChanged:)
               name: VEUploadAccountDidChangeNotification object: nil];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_window release];
  [_accountControls release];
  [_keyControls release];
  [_completion release];
  [super dealloc];
}

- (NSTextField *)noteWithWidth:(CGFloat)width lines:(NSInteger)lines
{
  NSTextField *note = [VEDialogLayout valueLabelWithString: @"" width: width];
  [[note cell] setWraps: YES];
  [[note cell] setLineBreakMode: NSLineBreakByWordWrapping];
  NSRect frame = [note frame];
  frame.size.height = ceil(frame.size.height * lines);
  [note setFrame: frame];
  return note;
}

- (void)build
{
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, kWidth, 200)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: NO];
  NSString *title = UL(@"Record and Stream to YouTube");
#ifdef VE_UPLOAD_TEST_HOOK
  if ([[VEUploadCoordinator sharedCoordinator].endpoints isStandIn])
    title = [title stringByAppendingString: @" - TEST BUILD"];
#endif
  [_window setTitle: title];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: self];

  NSArray *labels = @[ UL(@"Stream With:"), UL(@"Channel:"), UL(@"Title:"),
                       UL(@"Visibility:"), UL(@"Made for Children:"),
                       UL(@"Server:"), UL(@"Stream Key:"), UL(@"Quality:") ];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_window contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: [VEDialogLayout
                                            widthOfLabels: labels]];
  const CGFloat inner = kWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
  const CGFloat wide = kWidth - METRICS_CONTENT_SIDE_MARGIN - [layout controlX];

  _wayPopup = [VEDialogLayout popUpButtonWithItems:
    @[ UL(@"My YouTube Channel"), UL(@"A Stream Key") ] width: 240];
  [[_wayPopup itemAtIndex: 0] setTag: 0];
  [[_wayPopup itemAtIndex: 1] setTag: 1];
  [_wayPopup setAutoenablesItems: NO];
  [_wayPopup setTarget: self];
  [_wayPopup setAction: @selector(wayChanged:)];
  [_wayPopup setToolTip:
    UL(@"My YouTube Channel: VideoEdit creates the live stream on the "
       @"channel that is signed in, starts it and ends it. A Stream Key: "
       @"you create the stream in YouTube Studio under Go Live and copy "
       @"its Stream Key here; VideoEdit only sends, and needs no "
       @"sign-in.")];
  [layout addRowWithLabel: labels[0] controls: @[ _wayPopup ]];

  [layout beginGroup];
  _accountButton = [VEDialogLayout pushButtonWithTitle: UL(@"Cancel Sign-In")
                                                target: self
                                                action: @selector(signInOrOut:)];
  [_accountButton setToolTip:
    UL(@"Signs in on Google's page in the web browser, or signs out.")];
  _accountLabel = [VEDialogLayout valueLabelWithString: @""
    width: wide - METRICS_SPACE_12 - NSWidth([_accountButton frame])];
  [[_accountLabel cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [layout addRowWithLabel: labels[1]
                 controls: @[ _accountLabel, _accountButton ]];
  _titleField = [VEDialogLayout textFieldWithWidth: wide];
  [_titleField setToolTip:
    UL(@"The name of the live stream on YouTube. Up to 100 characters, "
       @"without < and >.")];
  [layout addRowWithLabel: labels[2] controls: @[ _titleField ]];
  _visibilityPopup = [VEDialogLayout popUpButtonWithItems:
    @[ UL(@"Private"), UL(@"Unlisted"), UL(@"Public") ] width: 160];
  for (NSInteger i = 0; i < 3; i++)
    [[_visibilityPopup itemAtIndex: i] setTag: i];
  [_visibilityPopup setToolTip:
    UL(@"Who can watch the live stream. Private: only you, which is "
       @"right for a first try. Unlisted: whoever has the link. Public: "
       @"everybody, and subscribers are told that you are live.")];
  [layout addRowWithLabel: labels[3] controls: @[ _visibilityPopup ]];
  NSString *kids =
    UL(@"The law asks everybody who streams to say whether a stream is "
       @"made for children. Yes: children are its main audience. YouTube "
       @"then turns off the live chat and personal advertising. No: "
       @"everything else. Only you can decide this, so nothing is chosen "
       @"for you.");
  _kidsYes = [VEDialogLayout radioButtonWithTitle: UL(@"Yes") target: self
                                           action: @selector(kidsChanged:)];
  _kidsNo = [VEDialogLayout radioButtonWithTitle: UL(@"No") target: self
                                          action: @selector(kidsChanged:)];
  [_kidsYes setToolTip: kids];
  [_kidsNo setToolTip: kids];
  [layout addToggleRowWithLabel: labels[4] controls: @[ _kidsYes, _kidsNo ]];

  [layout beginGroup];
  _serverField = [VEDialogLayout textFieldWithWidth: wide];
  [_serverField setToolTip:
    UL(@"The address the stream is sent to, which YouTube Studio shows "
       @"as \"Stream URL\". It has to begin with rtmps://: RTMPS is the "
       @"streaming protocol RTMP inside an encrypted connection, so "
       @"nobody on the way can read the Stream Key.")];
  [layout addRowWithLabel: labels[5] controls: @[ _serverField ]];
  _keyField = [[[NSSecureTextField alloc]
    initWithFrame: NSMakeRect(0, 0, 220, NSHeight([_serverField frame]))]
    autorelease];
  [_keyField setToolTip:
    UL(@"The Stream Key from YouTube Studio > Go Live > Stream. Whoever "
       @"has it can stream on your channel, so treat it like a password: "
       @"it is shown as dots, and VideoEdit writes it into no log and no "
       @"project.")];
  _keepKey = [VEDialogLayout checkboxWithTitle: UL(@"Keep on This Computer")
                                        target: nil action: NULL];
  [_keepKey setToolTip:
    UL(@"Keeps server and Stream Key for the next time, in a file in your "
       @"home folder that only you can read. Without it they are "
       @"forgotten when the stream ends.")];
  [layout addRowWithLabel: labels[6] controls: @[ _keyField, _keepKey ]];

  [layout beginGroup];
  NSMutableArray *names = [NSMutableArray array];
  for (VELiveQuality *quality in [VELiveQuality allQualities])
    [names addObject: [quality label]];
  _qualityPopup = [VEDialogLayout popUpButtonWithItems: names width: 260];
  for (NSUInteger i = 0; i < [names count]; i++)
    [[_qualityPopup itemAtIndex: (NSInteger)i] setRepresentedObject:
      [[VELiveQuality allQualities] objectAtIndex: i]];
  [_qualityPopup setTarget: self];
  [_qualityPopup setAction: @selector(qualityChanged:)];
  [_qualityPopup setToolTip:
    UL(@"Picture size, frame rate and Bitrate of the stream. The Bitrate "
       @"is how much is sent every second; it is constant (CBR), as "
       @"YouTube asks, and your connection must upload that much without "
       @"a break. A Keyframe is sent every two seconds. The recording on "
       @"the disk keeps its full quality whatever is chosen here.")];
  [layout addRowWithLabel: labels[7] controls: @[ _qualityPopup ]];
  _qualityNote = [self noteWithWidth: wide lines: 6];
  [layout addRowWithLabel: @"" controls: @[ _qualityNote ]];

  [layout beginGroup];
  _warning = [self noteWithWidth: inner lines: 6];
  [layout addFullWidthView: _warning];

  _goButton = [VEDialogLayout pushButtonWithTitle: UL(@"Go Live")
                                           target: self
                                           action: @selector(goLive:)];
  [_goButton setToolTip:
    UL(@"Connects to YouTube, then counts down and starts the recording "
       @"and the stream together. Nothing is sent before this click.")];
  NSButton *cancel = [VEDialogLayout pushButtonWithTitle: UL(@"Cancel")
                                                  target: self
                                                  action: @selector(cancel:)];
  [cancel setToolTip: UL(@"Closes the window; nothing is streamed or "
                         @"recorded.")];
  [cancel setKeyEquivalent: @"\e"];
  [layout finishInWindow: _window buttons: @[ _goButton, cancel ]];
  [layout release];

  _accountControls = [@[ _accountButton, _titleField, _visibilityPopup,
                         _kidsYes, _kidsNo ] retain];
  _keyControls = [@[ _serverField, _keyField, _keepKey ] retain];
}

#pragma mark - Showing

- (VEUploadCoordinator *)coordinator
{
  return [VEUploadCoordinator sharedCoordinator];
}

- (void)showForRate:(int)framesPerSecond
               name:(NSString *)name
         completion:(void (^)(VELivePlan *))completion
{
  [_completion release];
  _completion = [completion copy];
  _rate = framesPerSecond;
  VEUploadCoordinator *coordinator = [self coordinator];
  /* Never from the last time: private, and no answer about children. */
  [_visibilityPopup selectItemWithTag: 0];
  [_kidsYes setState: NSOffState];
  [_kidsNo setState: NSOffState];
  [_titleField setStringValue: [name stringByDeletingPathExtension] ?: @""];
  NSDictionary *kept = [coordinator.store plistNamed: kKeptKey];
  [_serverField setStringValue: [kept objectForKey: @"server"]
                                  ?: kYouTubeServer];
  [_keyField setStringValue: [kept objectForKey: @"key"] ?: @""];
  [_keepKey setState: kept != nil ? NSOnState : NSOffState];
  /* Without a client ID only the key can be used. */
  BOOL canSignIn = [coordinator reasonAgainstUploading] == nil;
  [[_wayPopup itemAtIndex: 0] setEnabled: canSignIn];
  [_wayPopup selectItemWithTag: canSignIn && kept == nil ? 0 : 1];
  VELiveQuality *suggested =
    [VELiveQuality suggestedQualityForRate: framesPerSecond];
  [_qualityPopup selectItemAtIndex: (NSInteger)
    [[VELiveQuality allQualities] indexOfObject: suggested]];
  [_warning setStringValue: [NSString stringWithFormat:
    UL(@"Everything on the screen is seen at once by whoever watches, "
       @"also notifications, other windows and passwords that are shown. "
       @"%1$@ stops the stream and the recording, %2$@ pauses: viewers "
       @"then see the last picture and hear nothing until you go on. "
       @"While the whole screen is streamed VideoEdit shows nothing on "
       @"it, so the shortcuts are the only way to stop."),
    [[VECaptureController stopShortcut] notation],
    [[VECaptureController pauseShortcut] notation]]];
  [self wayChanged: nil];
  [self qualityChanged: nil];
  [self accountChanged: nil];
  [_window center];
  [NSApp activateIgnoringOtherApps: YES];
  [_window makeKeyAndOrderFront: nil];
}

- (void)wayChanged:(id)sender
{
  (void)sender;
  BOOL account = [[_wayPopup selectedItem] tag] == 0;
  for (NSControl *control in _accountControls)
    [control setEnabled: account];
  for (NSControl *control in _keyControls)
    [control setEnabled: !account];
  [self accountChanged: nil];
}

- (void)qualityChanged:(id)sender
{
  VELiveQuality *quality = [[_qualityPopup selectedItem] representedObject];
  VELiveQuality *suggested = [VELiveQuality suggestedQualityForRate: _rate];
  if (sender == nil || quality == suggested)
    [_qualityNote setStringValue:
      [VELiveQuality reasonForSuggestionAtRate: _rate]];
  else
    [_qualityNote setStringValue: [NSString stringWithFormat:
      UL(@"Needs about %.0f Mbit/s of upload speed. If the connection or the "
         @"computer cannot keep up, parts of the stream are lost; the "
         @"recording is never affected."), ceil([quality neededUpload])]];
}

- (void)kidsChanged:(id)sender
{
  [_kidsYes setState: sender == _kidsYes ? NSOnState : NSOffState];
  [_kidsNo setState: sender == _kidsNo ? NSOnState : NSOffState];
}

- (void)accountChanged:(NSNotification *)notification
{
  (void)notification;
  VEUploadAccount *account = [self coordinator].account;
  BOOL way = [[_wayPopup selectedItem] tag] == 0;
  if ([account isSigningIn])
    {
      [_accountLabel setStringValue:
        UL(@"Waiting for the sign-in in the browser...")];
      [_accountButton setTitle: UL(@"Cancel Sign-In")];
    }
  else if ([account isSignedIn])
    {
      [_accountLabel setStringValue: [account channelTitle] ?: @""];
      [_accountButton setTitle: UL(@"Sign Out")];
    }
  else
    {
      [_accountLabel setStringValue:
        [[_wayPopup itemAtIndex: 0] isEnabled] ? UL(@"Not signed in")
          : UL(@"Not set up: see Preferences, YouTube")];
      [_accountButton setTitle: UL(@"Sign In...")];
    }
  [_accountButton setEnabled: way];
}

- (void)signInOrOut:(id)sender
{
  (void)sender;
  VEUploadCoordinator *coordinator = [self coordinator];
  VEUploadAccount *account = coordinator.account;
  if ([account isSigningIn])
    [account cancelSignIn];
  else if ([account isSignedIn])
    [account signOutWithCompletion: ^(NSError *warning) {
      (void)warning;
      [self accountChanged: nil];
    }];
  else
    /* Asked for here, where it is needed, and not with the upload. */
    [coordinator signInWithScopes: @[ VEUploadScopeCaptions ]
                       completion: ^(NSError *error) {
      [NSApp activateIgnoringOtherApps: YES];
      [_window makeKeyAndOrderFront: nil];
      [self accountChanged: nil];
      if (error != nil && [error code] != VEUploadErrorCancelled)
        [VEErrorPanel presentMessage: [error localizedDescription]
                         explanation: [error localizedRecoverySuggestion]
                              detail: nil];
    }];
  [self accountChanged: nil];
}

#pragma mark - Going live

- (VELivePlan *)plan
{
  VELivePlan *plan = [[[VELivePlan alloc] init] autorelease];
  plan.usesAccount = [[_wayPopup selectedItem] tag] == 0;
  plan.title = [[_titleField stringValue] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  plan.privacy = [@[ @"private", @"unlisted", @"public" ]
    objectAtIndex: (NSUInteger)[[_visibilityPopup selectedItem] tag]];
  plan.madeForKids = [_kidsYes state] == NSOnState;
  plan.quality = [[_qualityPopup selectedItem] representedObject];
  if (!plan.usesAccount)
    plan.target = [VELiveTarget targetWithServer: [_serverField stringValue]
                                             key: [_keyField stringValue]];
  return plan;
}

static NSError *Reason(NSString *what, NSString *todo)
{
  return [NSError errorWithDomain: VEUploadErrorDomain
                             code: VEUploadErrorMetadataRefused
                         userInfo: @{ NSLocalizedDescriptionKey: what,
    NSLocalizedRecoverySuggestionErrorKey: todo }];
}

- (NSError *)reasonAgainstStream
{
  VELivePlan *plan = [self plan];
  NSString *cannot = UL(@"The stream cannot start yet.");
  if (!plan.usesAccount)
    {
      NSString *problem =
        [VELiveTarget problemWithServer: plan.target.server]
          ?: [VELiveTarget problemWithKey: plan.target.key];
      return problem != nil ? Reason(cannot, problem) : nil;
    }
  if (![[self coordinator].account isSignedIn])
    return VEUploadMakeError(VEUploadErrorNotSignedIn, nil);
  if ([plan.title length] == 0 || [plan.title length] > 100
      || [plan.title rangeOfCharacterFromSet: [NSCharacterSet
           characterSetWithCharactersInString: @"<>"]].location != NSNotFound)
    return Reason(cannot, UL(@"The stream needs a title of up to 100 "
                             @"characters, without < and >."));
  if ([_kidsYes state] != NSOnState && [_kidsNo state] != NSOnState)
    return Reason(cannot, UL(@"Say whether the stream is made for "
                             @"children: Yes or No. Only you can decide "
                             @"this."));
  return nil;
}

- (void)finishWith:(VELivePlan *)plan
{
  VEUploadStore *store = [self coordinator].store;
  if (plan != nil && !plan.usesAccount)
    {
      if ([_keepKey state] == NSOnState)
        [store writePlist: @{ @"server": plan.target.server,
                              @"key": plan.target.key }
                    named: kKeptKey error: NULL];
      else
        [store removeFileNamed: kKeptKey];
    }
  [_keyField setStringValue: @""];
  [_window orderOut: nil];
  void (^completion)(VELivePlan *) = [[_completion retain] autorelease];
  [_completion release];
  _completion = nil;
  if (completion != nil)
    completion(plan);
}

- (void)goLive:(id)sender
{
  (void)sender;
  if (_confirming)
    return;
  [_window makeFirstResponder: nil];
  NSError *reason = [self reasonAgainstStream];
  if (reason != nil)
    {
      [VEErrorPanel presentMessage: [reason localizedDescription]
                       explanation: [reason localizedRecoverySuggestion]
                            detail: nil];
      return;
    }
  VELivePlan *plan = [self plan];
  VEUploadCoordinator *coordinator = [self coordinator];
  VEUploadAccount *account = coordinator.account;
  _confirming = YES;
  if (plan.usesAccount && [plan.privacy isEqualToString: @"public"])
    {
      NSAlert *alert = [[[NSAlert alloc] init] autorelease];
      alert.messageText = [NSString stringWithFormat:
        UL(@"Stream \"%@\" live and in public on the channel %@?"),
        plan.title, [account channelTitle] ?: @""];
      alert.informativeText =
        UL(@"Public means that everybody can watch from the first second, "
           @"and subscribers of the channel are told that you are live. "
           @"What was seen cannot be taken back. For a first try choose "
           @"Private.");
      /* Return must not put anybody on the air. */
      [alert addButtonWithTitle: UL(@"Cancel")];
      [alert addButtonWithTitle: UL(@"Go Live in Public")];
      if ([alert runModal] != NSAlertSecondButtonReturn)
        {
          _confirming = NO;
          return;
        }
    }
  if (plan.usesAccount && ![account hasScope: VEUploadScopeCaptions])
    {
      NSAlert *alert = [[[NSAlert alloc] init] autorelease];
      alert.messageText = UL(@"Live streaming needs one more permission.");
      alert.informativeText =
        UL(@"YouTube lets an application create a live stream only if it "
           @"may \"manage your YouTube account\", which is far more than "
           @"VideoEdit needs or does: it creates this stream, starts it "
           @"and ends it. Allow opens Google's page in the browser to ask "
           @"for it. Without it you can stream with a Stream Key from "
           @"YouTube Studio.");
      [alert addButtonWithTitle: UL(@"Allow in Browser...")];
      [alert addButtonWithTitle: UL(@"Cancel")];
      if ([alert runModal] != NSAlertFirstButtonReturn)
        {
          _confirming = NO;
          return;
        }
      [coordinator signInWithScopes: @[ VEUploadScopeCaptions ]
                         completion: ^(NSError *error) {
        _confirming = NO;
        [NSApp activateIgnoringOtherApps: YES];
        [_window makeKeyAndOrderFront: nil];
        [self accountChanged: nil];
        if (error == nil && [account hasScope: VEUploadScopeCaptions])
          [self finishWith: plan];
        else if (error != nil && [error code] != VEUploadErrorCancelled)
          [VEErrorPanel presentMessage: [error localizedDescription]
                           explanation: [error localizedRecoverySuggestion]
                                detail: nil];
      }];
      [self accountChanged: nil];
      return;
    }
  _confirming = NO;
  [self finishWith: plan];
}

- (void)cancel:(id)sender
{
  (void)sender;
  [[self coordinator].account cancelSignIn];
  [self finishWith: nil];
}

- (BOOL)windowShouldClose:(id)window
{
  (void)window;
  [self cancel: nil];
  return NO;
}

@end
