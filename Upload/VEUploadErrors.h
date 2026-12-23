/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The texts of the upload are in a table of their own, Upload.strings, so
 * that a build without the upload carries none of them. */
#define UL(key) \
  [[NSBundle mainBundle] localizedStringForKey: (key) value: @"" table: @"Upload"]

extern NSString * const VEUploadErrorDomain;
/* userInfo: what the service said, for Details. Never a token. */
extern NSString * const VEUploadErrorReasonKey;

typedef NS_ENUM(NSInteger, VEUploadErrorCode)
{
  VEUploadErrorCancelled = 1,
  /* No route, no name, a connection that broke: worth another try. */
  VEUploadErrorNoNetwork,
  /* The certificate of the other side is not valid. Never retried. */
  VEUploadErrorCertificate,
  VEUploadErrorClockWrong,
  /* 500, 502, 503, 504: worth another try. */
  VEUploadErrorServiceBusy,
  VEUploadErrorNoClientID,
  VEUploadErrorNotSignedIn,
  /* The refresh token is refused: revoked, expired, too old. */
  VEUploadErrorPermissionWithdrawn,
  VEUploadErrorPermissionMissing,
  VEUploadErrorSignInRefused,
  VEUploadErrorSignInFailed,
  VEUploadErrorSignInTimedOut,
  VEUploadErrorChannelMissing,
  VEUploadErrorQuotaUsedUp,
  VEUploadErrorChannelLimit,
  VEUploadErrorNotAllowed,
  VEUploadErrorMetadataRefused,
  VEUploadErrorFileTooLarge,
  VEUploadErrorFileMissing,
  VEUploadErrorFileChanged,
  VEUploadErrorSessionExpired,
  VEUploadErrorUnexpectedAnswer,
  VEUploadErrorStorage,
  VEUploadErrorThumbnailRefused,
  VEUploadErrorCaptionsRefused
};

/* An error whose description says in plain words what happened and whose
 * recovery suggestion says what to do. */
NSError *VEUploadMakeError(VEUploadErrorCode code, NSString *reason);

/* The error for an answer of the API that is not a success: looks at the
 * status and at error.errors[0].reason of the JSON body. `date` is the
 * Date header, to notice a wrong clock. */
NSError *VEUploadErrorForAnswer(NSInteger status, NSData *body, NSString *date);

/* Whether waiting and trying again can help. */
BOOL VEUploadErrorIsTemporary(NSError *error);

/* Runs the block on the main thread, in the default and the modal mode. */
void VEUploadOnMain(void (^block)(void));
