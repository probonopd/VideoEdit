/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadErrors.h"
#include <math.h>

NSString * const VEUploadErrorDomain = @"VEUploadErrorDomain";
NSString * const VEUploadErrorReasonKey = @"VEUploadErrorReason";

static void Texts(VEUploadErrorCode code, NSString **what, NSString **todo)
{
  switch (code)
    {
      case VEUploadErrorCancelled:
        *what = UL(@"The upload was stopped.");
        *todo = @"";
        break;
      case VEUploadErrorNoNetwork:
        *what = UL(@"YouTube cannot be reached.");
        *todo = UL(@"Check the connection to the Internet. Nothing is "
                   @"lost: the upload goes on from where it stopped.");
        break;
      case VEUploadErrorCertificate:
        *what = UL(@"The connection to YouTube is not secure.");
        *todo = [NSString stringWithFormat:
          UL(@"The other side could not prove that it is Google, so "
             @"nothing was sent. This happens in networks that open "
             @"encrypted connections, and when the date of this computer "
             @"is wrong. It shows %@."),
          [NSDateFormatter localizedStringFromDate: [NSDate date]
                                         dateStyle: NSDateFormatterMediumStyle
                                         timeStyle: NSDateFormatterShortStyle]];
        break;
      case VEUploadErrorClockWrong:
        *what = UL(@"The clock of this computer is wrong.");
        *todo = [NSString stringWithFormat:
          UL(@"It shows %@, which is far from the time of YouTube. Set "
             @"date and time, then try again."),
          [NSDateFormatter localizedStringFromDate: [NSDate date]
                                         dateStyle: NSDateFormatterMediumStyle
                                         timeStyle: NSDateFormatterShortStyle]];
        break;
      case VEUploadErrorServiceBusy:
        *what = UL(@"YouTube does not answer at the moment.");
        *todo = UL(@"This is a problem at YouTube and usually short. "
                   @"Nothing is lost: try again in a few minutes.");
        break;
      case VEUploadErrorNoClientID:
        *what = UL(@"Uploading to YouTube is not set up yet.");
        *todo = UL(@"YouTube lets an application upload only with a "
                   @"client ID from Google, and this copy of VideoEdit "
                   @"has none. Getting one is free and takes about ten "
                   @"minutes: Help > VideoEdit Help shows the steps "
                   @"under \"How do I set up uploading to YouTube?\". "
                   @"Then enter it in Preferences, under YouTube.");
        break;
      case VEUploadErrorNotSignedIn:
        *what = UL(@"No YouTube channel is signed in.");
        *todo = UL(@"Click Sign In and allow VideoEdit to upload videos "
                   @"in the browser.");
        break;
      case VEUploadErrorPermissionWithdrawn:
        *what = UL(@"VideoEdit is no longer allowed to upload to this "
                   @"channel.");
        *todo = UL(@"The permission was withdrawn in the Google account "
                   @"or has expired. Sign in again. With a client ID "
                   @"whose consent screen is still in \"Testing\", Google "
                   @"ends every sign-in after seven days.");
        break;
      case VEUploadErrorPermissionMissing:
        *what = UL(@"A permission is missing.");
        *todo = UL(@"At sign-in not everything was allowed that this "
                   @"needs. Sign out, sign in again and leave all boxes "
                   @"ticked on Google's page.");
        break;
      case VEUploadErrorSignInRefused:
        *what = UL(@"The sign-in was not allowed.");
        *todo = UL(@"On Google's page the access was refused or the page "
                   @"was closed. Nothing was changed. Click Sign In to "
                   @"try again.");
        break;
      case VEUploadErrorSignInFailed:
        *what = UL(@"The sign-in did not work.");
        *todo = UL(@"The answer that came back did not belong to this "
                   @"sign-in, so it was not used. Click Sign In to try "
                   @"again, and finish it in the browser window that "
                   @"opens.");
        break;
      case VEUploadErrorSignInTimedOut:
        *what = UL(@"The sign-in was not finished.");
        *todo = UL(@"VideoEdit waited five minutes for the browser. "
                   @"Click Sign In to try again.");
        break;
      case VEUploadErrorChannelMissing:
        *what = UL(@"This Google account has no YouTube channel.");
        *todo = UL(@"Videos need a channel. Open youtube.com in the "
                   @"browser, sign in, create a channel there, and then "
                   @"upload again.");
        break;
      case VEUploadErrorQuotaUsedUp:
        *what = UL(@"Today's uploads through this client ID are used up.");
        *todo = UL(@"Google allows a client ID a fixed number of uploads "
                   @"a day, counted for all its users together. It is "
                   @"available again after midnight Pacific Time. The "
                   @"film is not lost: upload it then, or on youtube.com "
                   @"in the browser.");
        break;
      case VEUploadErrorChannelLimit:
        *what = UL(@"This channel cannot take more videos today.");
        *todo = UL(@"YouTube limits how many videos a channel can upload "
                   @"in a day. Try again tomorrow.");
        break;
      case VEUploadErrorNotAllowed:
        *what = UL(@"YouTube does not allow this channel to upload.");
        *todo = UL(@"The channel may be suspended or closed, or uploads "
                   @"are paused for its safety. Open youtube.com in the "
                   @"browser to see what YouTube says about it.");
        break;
      case VEUploadErrorMetadataRefused:
        *what = UL(@"YouTube did not accept the details of the video.");
        *todo = UL(@"Change them and upload again.");
        break;
      case VEUploadErrorFileTooLarge:
        *what = UL(@"The film is too large for YouTube.");
        *todo = UL(@"YouTube takes files of up to 256 GB. Export the "
                   @"film with a lower bitrate or as a smaller picture.");
        break;
      case VEUploadErrorFileMissing:
        *what = UL(@"The file of the film is not there any more.");
        *todo = UL(@"It was moved or deleted. Export the film again and "
                   @"upload that.");
        break;
      case VEUploadErrorFileChanged:
        *what = UL(@"The file of the film has changed since the upload "
                   @"began.");
        *todo = UL(@"An upload can only go on with the same file. Start "
                   @"the upload again.");
        break;
      case VEUploadErrorSessionExpired:
        *what = UL(@"YouTube has forgotten the unfinished upload.");
        *todo = UL(@"It waited too long. Start the upload again.");
        break;
      case VEUploadErrorUnexpectedAnswer:
        *what = UL(@"YouTube gave an answer that VideoEdit does not "
                   @"understand.");
        *todo = UL(@"Try again. If it stays, this version of VideoEdit "
                   @"may be too old for YouTube.");
        break;
      case VEUploadErrorStorage:
        *what = UL(@"The sign-in could not be kept on this computer.");
        *todo = UL(@"VideoEdit could not write into its folder in your "
                   @"home directory. Check that the disk is not full.");
        break;
      case VEUploadErrorThumbnailRefused:
        *what = UL(@"The thumbnail was not accepted.");
        *todo = UL(@"YouTube lets a channel set its own thumbnails only "
                   @"after it was verified by phone. The video itself is "
                   @"uploaded; the thumbnail can be set on youtube.com.");
        break;
      case VEUploadErrorCaptionsRefused:
        *what = UL(@"The captions were not accepted.");
        *todo = UL(@"The video itself is uploaded. Export the subtitles "
                   @"with File > Export Subtitles and add them on "
                   @"youtube.com.");
        break;
    }
}

NSError *VEUploadMakeError(VEUploadErrorCode code, NSString *reason)
{
  NSString *what = nil;
  NSString *todo = nil;
  Texts(code, &what, &todo);
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  [info setObject: what forKey: NSLocalizedDescriptionKey];
  if ([todo length] > 0)
    [info setObject: todo forKey: NSLocalizedRecoverySuggestionErrorKey];
  if ([reason length] > 0)
    [info setObject: reason forKey: VEUploadErrorReasonKey];
  return [NSError errorWithDomain: VEUploadErrorDomain
                             code: code
                         userInfo: info];
}

/* How far the clock of the answer is from ours, in seconds; 0 when the
 * header cannot be read. */
static NSTimeInterval ClockDifference(NSString *date)
{
  if ([date length] == 0)
    return 0.0;
  NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
  [formatter setLocale:
    [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US_POSIX"] autorelease]];
  [formatter setTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]];
  [formatter setDateFormat: @"EEE, dd MMM yyyy HH:mm:ss 'GMT'"];
  NSDate *theirs = [formatter dateFromString: date];
  if (theirs == nil)
    return 0.0;
  return fabs([theirs timeIntervalSinceNow]);
}

static NSString *FieldSentence(NSString *reason)
{
  if ([reason isEqualToString: @"invalidTitle"])
    return UL(@"YouTube did not accept the title. It must not be empty, "
              @"has at most 100 characters and contains neither < nor >.");
  if ([reason isEqualToString: @"invalidDescription"])
    return UL(@"YouTube did not accept the description. It has at most "
              @"5000 characters (letters with accents can count double) "
              @"and contains neither < nor >. Shorten it.");
  if ([reason isEqualToString: @"invalidTags"])
    return UL(@"YouTube did not accept the tags. Use fewer or shorter "
              @"ones, without < and >.");
  if ([reason isEqualToString: @"invalidCategoryId"])
    return UL(@"YouTube does not offer this category in your country. "
              @"Choose another one.");
  return nil;
}

NSError *VEUploadErrorForAnswer(NSInteger status, NSData *body, NSString *date)
{
  NSString *reason = nil;
  NSString *message = nil;
  id json = [body length] > 0
    ? [NSJSONSerialization JSONObjectWithData: body options: 0 error: NULL]
    : nil;
  if ([json isKindOfClass: [NSDictionary class]])
    {
      id error = [json objectForKey: @"error"];
      if ([error isKindOfClass: [NSDictionary class]])
        {
          id list = [error objectForKey: @"errors"];
          if ([list isKindOfClass: [NSArray class]] && [list count] > 0
              && [[list objectAtIndex: 0] isKindOfClass: [NSDictionary class]])
            reason = [[list objectAtIndex: 0] objectForKey: @"reason"];
          message = [error objectForKey: @"message"];
        }
      else if ([error isKindOfClass: [NSString class]])
        {
          /* The token endpoint: { "error": "invalid_grant" }. */
          reason = error;
          message = [json objectForKey: @"error_description"];
        }
    }
  if (![reason isKindOfClass: [NSString class]])
    reason = @"";
  if (![message isKindOfClass: [NSString class]])
    message = @"";
  NSString *detail = [NSString stringWithFormat: @"HTTP %ld %@ %@",
                               (long)status, reason, message];

  VEUploadErrorCode code = VEUploadErrorUnexpectedAnswer;
  if ([reason isEqualToString: @"quotaExceeded"]
      || [reason isEqualToString: @"dailyLimitExceeded"]
      || [reason isEqualToString: @"rateLimitExceeded"]
      || [reason isEqualToString: @"userRateLimitExceeded"]
      || status == 429)
    code = VEUploadErrorQuotaUsedUp;
  else if ([reason isEqualToString: @"uploadLimitExceeded"])
    code = VEUploadErrorChannelLimit;
  else if ([reason isEqualToString: @"youtubeSignupRequired"])
    code = VEUploadErrorChannelMissing;
  else if ([reason isEqualToString: @"insufficientPermissions"]
           || [reason isEqualToString: @"ACCESS_TOKEN_SCOPE_INSUFFICIENT"])
    code = VEUploadErrorPermissionMissing;
  else if ([reason isEqualToString: @"invalid_grant"]
           || status == 401)
    /* With a clock that is off, tokens look expired or not yet valid. */
    code = ClockDifference(date) > 600.0 ? VEUploadErrorClockWrong
                                         : VEUploadErrorPermissionWithdrawn;
  else if ([reason hasPrefix: @"invalid"] && status == 400)
    code = VEUploadErrorMetadataRefused;
  else if (status == 413 || [reason isEqualToString: @"uploadTooLarge"])
    code = VEUploadErrorFileTooLarge;
  else if (status == 403)
    code = VEUploadErrorNotAllowed;
  else if (status == 500 || status == 502 || status == 503 || status == 504)
    code = VEUploadErrorServiceBusy;

  NSError *error = VEUploadMakeError(code, detail);
  NSString *field = code == VEUploadErrorMetadataRefused
    ? FieldSentence(reason) : nil;
  if (field != nil)
    {
      NSMutableDictionary *info =
        [NSMutableDictionary dictionaryWithDictionary: [error userInfo]];
      [info setObject: field forKey: NSLocalizedRecoverySuggestionErrorKey];
      error = [NSError errorWithDomain: VEUploadErrorDomain
                                  code: code
                              userInfo: info];
    }
  return error;
}

BOOL VEUploadErrorIsTemporary(NSError *error)
{
  if (![[error domain] isEqualToString: VEUploadErrorDomain])
    return NO;
  return [error code] == VEUploadErrorNoNetwork
    || [error code] == VEUploadErrorServiceBusy;
}

@interface VEUploadMainCall : NSObject
{
  void (^_block)(void);
}
@end

@implementation VEUploadMainCall

- (instancetype)initWithBlock:(void (^)(void))block
{
  self = [super init];
  if (self != nil)
    _block = [block copy];
  return self;
}

- (void)dealloc
{
  [_block release];
  [super dealloc];
}

- (void)run
{
  _block();
}

@end

void VEUploadOnMain(void (^block)(void))
{
  VEUploadMainCall *call =
    [[[VEUploadMainCall alloc] initWithBlock: block] autorelease];
  [call performSelectorOnMainThread: @selector(run)
                         withObject: nil
                      waitUntilDone: NO
                              modes: @[ NSDefaultRunLoopMode,
                                        @"NSModalPanelRunLoopMode" ]];
}
