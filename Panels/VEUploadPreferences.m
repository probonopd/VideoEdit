/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadPreferences.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEHelpPanel.h"
#import "VEUploadAccount.h"
#import "VEUploadCoordinator.h"
#import "VEUploadErrors.h"
#import "VEUploadStore.h"

@implementation VEUploadPreferences

+ (instancetype)sharedPreferences
{
  static VEUploadPreferences *shared = nil;
  if (shared == nil)
    shared = [[VEUploadPreferences alloc] init];
  return shared;
}

- (void)addRowsToLayout:(VEDialogLayout *)layout width:(CGFloat)width
{
  [layout addFullWidthView: [VEDialogLayout noteWithString:
    UL(@"Before the first upload, Google wants to know who is uploading. You register once, free of charge, and get a client ID. It takes about ten minutes, and VideoEdit shows you each step.")
    width: width]];
  _helpButton = [VEDialogLayout pushButtonWithTitle: UL(@"Show Me How")
                                             target: self
                                             action: @selector(showHelp:)];
  [_helpButton setToolTip:
    UL(@"Shows the steps that lead to a client ID, in the guide")];
  [layout addRowWithLabel: UL(@"New Here:") controls: @[ _helpButton ]];
  [layout beginGroup];
  _clientField = [VEDialogLayout textFieldWithWidth: 290];
  [_clientField setTarget: self];
  [_clientField setAction: @selector(apply:)];
  [[_clientField cell] setSendsActionOnEndEditing: YES];
  [[_clientField cell] setScrollable: YES];
  [_clientField setToolTip:
    UL(@"YouTube lets an application upload only with a client ID from "
       @"Google, which names the application to Google. VideoEdit has "
       @"none of its own: you create one for yourself, free of charge, "
       @"in the Google Cloud console. It ends in "
       @".apps.googleusercontent.com. It is not a password; your "
       @"password is never typed into VideoEdit.")];
  [layout addRowWithLabel: UL(@"Client ID:") controls: @[ _clientField ]];
  _fileButton = [VEDialogLayout pushButtonWithTitle: UL(@"Read From File...")
                                             target: self
                                             action: @selector(chooseFile:)];
  [_fileButton setToolTip:
    UL(@"Takes the client ID from the file that the Google Cloud "
       @"console offers with Download JSON, instead of typing it")];
  [layout addRowWithLabel: @"" controls: @[ _fileButton ]];
}

- (void)load
{
  VEUploadClient *client = [VEUploadClient currentClientInStore:
    [VEUploadCoordinator sharedCoordinator].store];
  [_clientField setStringValue: client.clientID ?: @""];
}

/* A sign-in belongs to the client ID it was made with. */
- (BOOL)keep:(NSString *)clientID secret:(NSString *)secret
{
  VEUploadCoordinator *coordinator = [VEUploadCoordinator sharedCoordinator];
  VEUploadClient *before =
    [VEUploadClient currentClientInStore: coordinator.store];
  BOOL same = [before.clientID isEqualToString: clientID]
    || ([before.clientID length] == 0 && [clientID length] == 0);
  if (same && secret == nil)
    return YES;
  if (!same && [coordinator.account isSignedIn])
    [coordinator.account signOutWithCompletion: ^(NSError *warning) {
      (void)warning;
    }];
  NSError *error = nil;
  if (![VEUploadClient saveClientID: clientID
                             secret: secret
                            inStore: coordinator.store
                              error: &error])
    {
      [VEErrorPanel presentError: error];
      return NO;
    }
  return YES;
}

- (void)apply:(id)sender
{
  (void)sender;
  NSString *typed = [[_clientField stringValue]
    stringByTrimmingCharactersInSet:
      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *problem = [typed length] == 0 ? nil
    : [VEUploadClient problemWithClientID: typed];
  if (problem != nil)
    {
      /* What was typed stays, to be corrected. */
      [VEErrorPanel presentMessage: UL(@"The client ID was not taken over.")
                       explanation: problem
                            detail: nil];
      return;
    }
  [self keep: typed secret: nil];
  [self load];
}

- (BOOL)takeClientFromFile:(NSString *)path error:(NSError **)error
{
  VEUploadClient *client = [VEUploadClient clientFromJSONFile: path
                                                        error: error];
  if (client == nil)
    return NO;
  BOOL kept = [self keep: client.clientID secret: client.clientSecret ?: @""];
  [self load];
  return kept;
}

- (void)chooseFile:(id)sender
{
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: UL(@"Client File from the Google Cloud Console")];
  [panel setPrompt: UL(@"Read")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: @[ @"json" ]];
  if ([panel runModal] != NSOKButton || [panel URL] == nil)
    return;
  NSError *error = nil;
  if (![self takeClientFromFile: [[panel URL] path] error: &error]
      && error != nil)
    [VEErrorPanel presentMessage: [error localizedDescription]
                     explanation: [error localizedRecoverySuggestion]
                          detail: nil];
}

- (void)showHelp:(id)sender
{
  (void)sender;
  [[VEHelpPanel sharedPanel] showGuideAt:
    [VEUploadPreferences helpTopic].question];
}

+ (VEHelpTopic *)helpTopic
{
  NSArray *steps = @[
    @[ UL(@"1. What it does: %@ sends the film to your own YouTube "
          @"channel, with title, description, chapters from the named "
          @"markers, a thumbnail and the subtitles as captions. Nothing "
          @"is sent before you click Upload in its window, and a video "
          @"is private unless you choose otherwise."),
       @[ @[ _(@"File"), UL(@"Upload to YouTube...") ] ] ],
    @[ UL(@"2. Why a client ID: YouTube lets an application upload only "
          @"if it is registered with Google. Google's rules do not allow "
          @"a free program to carry one registration for all its users, "
          @"so you make your own, once. It costs nothing and takes "
          @"about ten minutes. You need a Google account."),
       @[] ],
    @[ UL(@"3. Create it: Open console.cloud.google.com in the browser. "
          @"Create a project (any name). Under \"APIs & Services\", "
          @"enable the \"YouTube Data API v3\". Under \"Google Auth "
          @"Platform\", fill in the name of the app and your mail "
          @"address, choose the audience \"External\", and add your own "
          @"Google account as a test user. Under \"Clients\", create a "
          @"client of the type \"Desktop app\" and click Download JSON."),
       @[] ],
    @[ UL(@"4. Enter it: Choose %@, click %@ and choose the file that "
          @"you have downloaded. Or copy the client ID, which ends in "
          @".apps.googleusercontent.com, into the field."),
       @[ @[ @"VideoEdit", _(@"Preferences...") ],
          @[ UL(@"Read From File...") ] ] ],
    /* The button is Sign In or Sign Out, never both: named in the text. */
    @[ UL(@"5. Sign in: In the upload window, click Sign In. Your browser "
          @"shows Google's page. While your project is in \"Testing\", "
          @"Google warns that the app is not verified: that is your own "
          @"project, so continue. Allow uploading. VideoEdit never sees "
          @"your password, and Sign Out takes the permission back."),
       @[] ],
    @[ UL(@"6. Limits: In \"Testing\" Google ends every sign-in after "
          @"seven days and you sign in again; \"Publish app\" on the "
          @"audience page ends that. A client ID can upload 100 videos "
          @"a day. If the connection is lost or VideoEdit is quit, the "
          @"upload goes on from where it stopped."),
       @[] ],
    @[ UL(@"7. Your data: VideoEdit talks to Google only, keeps the "
          @"sign-in in a file on this computer that only you can read, "
          @"and sends it to nobody else. The Google Privacy Policy is at "
          @"policies.google.com/privacy. Access can also be removed at "
          @"security.google.com/settings/security/permissions. An AI "
          @"assistant that is connected to VideoEdit cannot upload and "
          @"cannot reach the sign-in."),
       @[] ]
  ];
  NSMutableArray *texts = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  for (NSArray *step in steps)
    {
      [texts addObject: [step objectAtIndex: 0]];
      [paths addObjectsFromArray: [step objectAtIndex: 1]];
    }
  return [[[VEHelpTopic alloc]
    initWithQuestion: UL(@"Set up uploading to YouTube")
                text: [texts componentsJoinedByString: @"\n"]
           menuPaths: paths] autorelease];
}

@end
