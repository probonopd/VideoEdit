/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Small shared pieces of the AI interface. Foundation only, any thread. */

extern NSString * const VEAgentErrorDomain;

/* The codes that a request can be answered with, see Agent/DESIGN.md. */
enum
{
  VEAgentErrorNoJSON = -32700,
  VEAgentErrorNoRequest = -32600,
  VEAgentErrorUnknownMethod = -32601,
  VEAgentErrorParameters = -32602,
  VEAgentErrorInternal = -32603,
  VEAgentErrorOperation = -32001,
  VEAgentErrorNoFilm = -32002,
  VEAgentErrorRefused = -32003,
  VEAgentErrorFilmChanged = -32004,
  VEAgentErrorBusy = -32005
};

/* The userInfo key for the number of the operation that failed, counted
 * from 0 (an NSNumber); the client gets it as error.data.operation. */
extern NSString * const VEAgentErrorOperationKey;

NSError *VEAgentError (NSInteger code, NSString *format, ...)
  NS_FORMAT_FUNCTION(2, 3);
NSError *VEAgentOperationError (NSInteger operation, NSString *format, ...)
  NS_FORMAT_FUNCTION(2, 3);

/* { "code", "message" } and, when an error made here has more to say,
 * "data". */
NSDictionary *VEAgentErrorObject (NSError *error);

/* JSON on one line, the same text for the same input: keys sorted, numbers
 * short ("0.8"), no locale. Strings, numbers, NSNull, arrays and
 * dictionaries with string keys; raises for anything else and for numbers
 * that JSON does not know. */
NSString *VEAgentJSONString (id object);
/* Any JSON value; nil and an error with VEAgentErrorNoJSON. */
id VEAgentJSONObject (NSString *text, NSError **error);
/* A double rounded to a number of decimals, for times in answers. */
NSNumber *VEAgentRounded (double value, NSInteger places);
/* The same for a sentence: "9.13", where %@ would write 9.130000000000001. */
NSString *VEAgentNumberText (double value, NSInteger places);
/* YES for JSON true and false, NO for numbers and everything else. */
BOOL VEAgentIsBoolean (id value);
