/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEHelpTopic;
@class VELiveQuality;
@class VELiveTarget;

/* What the user decided before a live stream. */
@interface VELivePlan : NSObject
/* With the YouTube account (the broadcast is made for the user), or with a
 * stream key that the user copied from YouTube Studio. */
@property (nonatomic, assign) BOOL usesAccount;
@property (nonatomic, copy) NSString *title;
/* "private", "unlisted" or "public". */
@property (nonatomic, copy) NSString *privacy;
@property (nonatomic, assign) BOOL madeForKids;
@property (nonatomic, retain) VELiveQuality *quality;
/* With a stream key only. */
@property (nonatomic, retain) VELiveTarget *target;
@end

/* The window before a recording that is also streamed to YouTube. Nothing
 * reaches YouTube before Go Live is clicked here; a stream is private
 * unless the user chooses otherwise, Public asks once more, and whether it
 * is made for children has no preset. */
@interface VELivePanel : NSObject <NSWindowDelegate>

+ (instancetype)sharedPanel;

/* The page of the help that explains live streaming. */
+ (VEHelpTopic *)helpTopic;

/* The completion gets the plan, or nil when the user cancelled. */
- (void)showForRate:(int)framesPerSecond
               name:(NSString *)name
         completion:(void (^)(VELivePlan *plan))completion;

@property (nonatomic, readonly) NSWindow *window;
/* Tag 0: the account, 1: a stream key. */
@property (nonatomic, readonly) NSPopUpButton *wayPopup;
@property (nonatomic, readonly) NSButton *accountButton;
@property (nonatomic, readonly) NSTextField *accountLabel;
@property (nonatomic, readonly) NSTextField *titleField;
@property (nonatomic, readonly) NSPopUpButton *visibilityPopup;
@property (nonatomic, readonly) NSButton *kidsYes;
@property (nonatomic, readonly) NSButton *kidsNo;
@property (nonatomic, readonly) NSTextField *serverField;
@property (nonatomic, readonly) NSSecureTextField *keyField;
@property (nonatomic, readonly) NSButton *keepKeyCheckbox;
@property (nonatomic, readonly) NSPopUpButton *qualityPopup;
@property (nonatomic, readonly) NSTextField *qualityNote;
@property (nonatomic, readonly) NSTextField *warning;
@property (nonatomic, readonly) NSButton *goButton;

- (void)wayChanged:(id)sender;
- (void)signInOrOut:(id)sender;
- (void)goLive:(id)sender;
- (void)cancel:(id)sender;
/* What stands between the fields and a stream, without the questions that
 * only the user can answer; nil when nothing does. */
- (NSError *)reasonAgainstStream;
- (VELivePlan *)plan;

@end
