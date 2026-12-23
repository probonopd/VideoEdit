/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * What the classes of SpeechRecognition.h share, and what the tests use.
 */

#import "SpeechRecognition.h"

#include <sys/types.h>

NSError *SRMakeError(SRErrorCode code, NSString *text, NSString *detail);

/* The modes in which delegates are told something. */
NSArray *SRRunLoopModes(void);

/* The lines of PROTOCOL.md, without their ends. */
NSString *SRLineFromFields(NSArray<NSString *> *fields);
NSArray<NSString *> *SRFieldsFromLine(NSString *line);
/* "12.345", whatever the user's language is; NO for what is no number */
NSString *SRTextFromSeconds(double seconds);
BOOL SRSecondsFromText(NSString *text, double *seconds);

/* 64 small hexadecimal digits; nil when the file cannot be read or
 * shouldStop has become YES. */
NSString *SRChecksumOfFile(NSString *path, volatile BOOL *shouldStop);

/* Starts a program in a process group of its own. Its input and output are
 * pipes, whose other ends no other program inherits. -1 with errno. */
pid_t SRStartProgram(NSString *path, NSArray<NSString *> *arguments,
                     int *input, int *output);

struct SRModelEntry
{
  const char *identifier, *name;
  unsigned long long size;
  const char *checksum;
};

@interface SRModel ()
@property (nonatomic, readonly) NSString *fileName;
@property (nonatomic, readonly) NSString *checksum;
@property (nonatomic, readonly) NSURL *address;
/* Where a download puts it. */
@property (nonatomic, readonly) NSString *destination;
- (instancetype)initWithEntry:(const struct SRModelEntry *)entry;
/* Remembers that the file at the path was made here. */
+ (void)noteDownloadedFile:(NSString *)path;
/* For tests: another server, another folder of the Whisper application. */
+ (void)setBaseAddress:(NSString *)address;
+ (void)setWhisperFolder:(NSString *)path;
+ (NSString *)whisperFolder;
@end

@interface SRDownload ()
- (instancetype)initWithModel:(SRModel *)model
                     delegate:(id<SRDownloadDelegate>)delegate;
@end
