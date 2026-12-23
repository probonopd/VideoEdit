/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentConnectionTest.h"
#import "NSTask+VELaunch.h"
#import "VEAgentController.h"
#import "VEAgentServer.h"
#import "VEAgentSupport.h"
#import "VEBackgroundTask.h"
#import "VEToolLocator.h"
#import "VideoDocument.h"

/* The request for the film among those of the test. */
static const int kFilmRequest = 2;

@implementation VEAgentConnectionTest

+ (NSTimeInterval)patience
{
  return 20.0;
}

+ (NSString *)requests
{
  NSDictionary *meta = @{
    @"io.modelcontextprotocol/protocolVersion": @"2026-07-28",
    @"io.modelcontextprotocol/clientCapabilities": @{},
    @"io.modelcontextprotocol/clientInfo":
      @{ @"name": @"VideoEdit", @"version": @"1" } };
  NSMutableString *lines = [NSMutableString string];
  for (NSDictionary *request in @[
         @{ @"jsonrpc": @"2.0", @"id": @1, @"method": @"server/discover",
            @"params": @{ @"_meta": meta } },
         @{ @"jsonrpc": @"2.0", @"id": @(kFilmRequest),
            @"method": @"tools/call",
            @"params": @{ @"_meta": meta, @"name": @"describe_film",
                          @"arguments": @{} } } ])
    [lines appendFormat: @"%@\n", VEAgentJSONString (request)];
  return lines;
}

/* What the program writes, answers and complaints, or nil when it had to be
 * ended. On any thread. */
+ (NSString *)outputOfProgram:(NSString *)path
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe], *input = [NSPipe pipe];
  NSMutableDictionary *environment = [NSMutableDictionary
    dictionaryWithDictionary: [[NSProcessInfo processInfo] environment]];
  environment[@"VIDEOEDIT_AGENT_SOCKET"] = [VEAgentServer defaultSocketPath];
  [task setEnvironment: environment];
  [task setLaunchPath: path];
  [task setStandardInput: input];
  [task setStandardOutput: pipe];
  [task setStandardError: pipe];
  [task launchRegistered];
  @try
    {
      [[input fileHandleForWriting] writeData:
        [[self requests] dataUsingEncoding: NSUTF8StringEncoding]];
    }
  @catch (NSException *exception)
    {
      /* It has ended already; what it said tells why. */
    }
  [[input fileHandleForWriting] closeFile];
  VEBackgroundTask *reader = [[VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      running.result = [[pipe fileHandleForReading] readDataToEndOfFile];
    }] autorelease];
  [reader start];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: [self patience]];
  while ([task isRunning] && [limit timeIntervalSinceNow] > 0)
    [NSThread sleepForTimeInterval: 0.05];
  BOOL late = [task isRunning];
  if (late)
    [task terminate];
  [task waitUntilExit];
  while (reader.result == nil && [limit timeIntervalSinceNow] > -2.0)
    [NSThread sleepForTimeInterval: 0.02];
  return late || reader.result == nil ? nil
    : [[[NSString alloc] initWithData: reader.result
                             encoding: NSUTF8StringEncoding] autorelease];
}

+ (void)testProgram:(NSString *)path
            handler:(void (^)(BOOL works, NSString *sentence))handler
{
  NSString *problem = nil;
  if (![VEAgentController sharedController].serving)
    problem = [VEAgentController sharedController].problem
      ?: _(@"AI Agent Control is off. Turn on Allow AI Agent Control "
           @"in the Preferences and test again.");
  else if ([VEToolLocator pathOfExecutable: @"python3"] == nil)
    problem = _(@"Python 3 was not found. The connection needs it. "
                @"Install it and test again.");
  if (problem != nil)
    {
      handler (NO, problem);
      return;
    }
  VEBackgroundTask *task = [[VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      running.result = [self outputOfProgram: path];
    }] autorelease];
  task.completionHandler = ^(VEBackgroundTask *finished) {
    BOOL works = NO;
    NSString *sentence = [self sentenceForOutput: finished.result
                                           works: &works];
    handler (works, sentence);
  };
  [task start];
}

#pragma mark - What it means

+ (VideoDocument *)filmWithID:(NSString *)identifier
{
  for (NSDocument *document in
         [[NSDocumentController sharedDocumentController] documents])
    if ([document isKindOfClass: [VideoDocument class]]
        && [[(VideoDocument *) document identifier] isEqual: identifier])
      return (VideoDocument *) document;
  return nil;
}

+ (NSString *)sentenceForOutput:(NSString *)output works:(BOOL *)works
{
  if (output == nil)
    return _(@"There was no answer in time. Close dialogs and menus "
             @"that are open in VideoEdit and test again.");
  NSDictionary *answer = nil;
  NSString *complaint = @"";
  for (NSString *line in [output componentsSeparatedByString: @"\n"])
    {
      NSDictionary *object = VEAgentJSONObject (line, NULL);
      if (![object isKindOfClass: [NSDictionary class]])
        complaint = [line length] > 0 ? line : complaint;
      else if ([object[@"id"] isEqual: @(kFilmRequest)])
        answer = object;
    }
  NSDictionary *result = answer[@"result"];
  if (result == nil)
    return [NSString stringWithFormat:
      _(@"The program for the connection does not work: %@"),
      answer[@"error"][@"message"] ?: complaint];

  NSString *text = [result[@"content"] firstObject][@"text"];
  if ([result[@"isError"] boolValue])
    {
      *works = [[[NSDocumentController sharedDocumentController] documents]
                 count] == 0;
      return *works
        ? _(@"The connection works. No film is open that an "
              @"assistant could read.")
        : [NSString stringWithFormat:
            _(@"The connection works, but the film was not read: %@"), text];
    }
  VideoDocument *film =
    [self filmWithID: VEAgentJSONObject (text, NULL)[@"document"]];
  if (film == nil)
    return _(@"Another VideoEdit answered. Quit it and test again.");
  *works = YES;
  return [NSString stringWithFormat:
    _(@"The connection works: the film \"%@\" was read. If your "
        @"assistant does not find VideoEdit, check the entry there and "
        @"start the assistant again."), [film displayName]];
}

@end
