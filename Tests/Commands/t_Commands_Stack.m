/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VECommand/VECommandStack: push/pop
 * discipline, undo/redo ordering, notification emission, failure
 * atomicity, coalescing and the documented base-class defaults. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"

static NSMutableArray *gLog;

/* Records every execute/undo/redo call in gLog so ordering assertions can
 * compare whole sequences instead of single probes. */
@interface TestCommand : VECommand
{
  BOOL _succeeds;
  NSInteger _tag;
}
- (instancetype)initWithName:(NSString *)name
                    succeeds:(BOOL)succeeds
                         tag:(NSInteger)tag;
@end

@implementation TestCommand

- (instancetype)initWithName:(NSString *)name
                    succeeds:(BOOL)succeeds
                         tag:(NSInteger)tag
{
  self = [super initWithName:name];
  if (self != nil)
    {
      _succeeds = succeeds;
      _tag = tag;
    }
  return self;
}

- (BOOL)execute
{
  [gLog addObject:[NSString stringWithFormat:@"exec-%ld", (long)_tag]];
  return _succeeds;
}

- (void)undo
{
  [gLog addObject:[NSString stringWithFormat:@"undo-%ld", (long)_tag]];
}

- (void)redo
{
  [gLog addObject:[NSString stringWithFormat:@"redo-%ld", (long)_tag]];
}

@end

/* Refuses validity so the stack must short-circuit before executing. */
@interface InvalidCommand : TestCommand
@end

@implementation InvalidCommand
- (BOOL)isValid
{
  return NO;
}
@end

/* Coalesces with any other CoalescingCommand and remembers the absorbed
 * peer's value so the test can verify absorption actually happened. */
@interface CoalescingCommand : TestCommand
{
  NSInteger _value;
  NSInteger _absorbedValue;
  BOOL _coalesced;
}
- (instancetype)initWithName:(NSString *)name
                        value:(NSInteger)value
                          tag:(NSInteger)tag;
- (NSInteger)absorbedValue;
- (BOOL)didCoalesce;
@end

@implementation CoalescingCommand

- (instancetype)initWithName:(NSString *)name
                       value:(NSInteger)value
                         tag:(NSInteger)tag
{
  self = [super initWithName:name succeeds:YES tag:tag];
  if (self != nil)
    _value = value;
  return self;
}

- (BOOL)coalesceWithCommand:(VECommand *)other
{
  if ([other isKindOfClass:[CoalescingCommand class]] == NO)
    return NO;
  _absorbedValue = [(CoalescingCommand *)other valueForCoalescing];
  _coalesced = YES;
  return YES;
}

- (NSInteger)valueForCoalescing
{
  return _value;
}

- (NSInteger)absorbedValue
{
  return _absorbedValue;
}

- (BOOL)didCoalesce
{
  return _coalesced;
}

@end

/* Counts executions but inherits redo from VECommand to prove that the
 * default -redo routes through -execute. */
@interface CountingCommand : VECommand
{
  NSUInteger _execCount;
}
- (NSUInteger)execCount;
@end

@implementation CountingCommand
- (BOOL)execute
{
  _execCount++;
  return YES;
}
- (NSUInteger)execCount
{
  return _execCount;
}
@end

@interface StackObserver : NSObject
{
  NSInteger _count;
  NSNotification *_last;
}
- (void)changed:(NSNotification *)n;
- (NSInteger)count;
- (NSNotification *)last;
@end

@implementation StackObserver
- (void)changed:(NSNotification *)n
{
  _count++;
  /* The center releases the notification right after delivery. */
  [n retain];
  [_last release];
  _last = n;
}
- (void)dealloc
{
  [_last release];
  [super dealloc];
}
- (NSInteger)count
{
  return _count;
}
- (NSNotification *)last
{
  return _last;
}
@end

/* Records its own deallocation, so a test can tell whether the stack
 * really keeps alive a command that nobody else owns any more. */
static BOOL gSpyDeallocated = NO;

@interface DeallocSpyCommand : VECommand
@end

@implementation DeallocSpyCommand
- (void)dealloc
{
  gSpyDeallocated = YES;
  [super dealloc];
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  gLog = [NSMutableArray new];

  /* --- base class defaults --- */
  {
    VECommand *plain = [[VECommand alloc] initWithName:@"plain"];
    PASS([plain isValid], "default isValid is YES");
    PASS([plain execute], "default execute succeeds");
    PASS([plain coalesceWithCommand:[[VECommand alloc] initWithName:nil]]
           == NO,
         "default coalesceWithCommand returns NO");
    PASS(plain.name != nil && [plain.name isEqual:@"plain"],
         "name round trips through initializer");
  }

  /* --- default redo calls execute --- */
  {
    CountingCommand *c = [[CountingCommand alloc] initWithName:@"count"];
    VECommandStack *st = [[VECommandStack alloc] init];
    PASS([st executeCommand:c] == YES, "stack executes counting command");
    PASS([c execCount] == 1, "first execution ran once");
    [st undo];
    PASS([c execCount] == 1, "undo does not re-execute");
    [st redo];
    PASS([c execCount] == 2, "default redo routes through execute");
  }

  /* --- empty stack state --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    PASS([st canUndo] == NO, "fresh stack cannot undo");
    PASS([st canRedo] == NO, "fresh stack cannot redo");
    PASS(st.topUndoCommandName == nil, "no undo name on fresh stack");
    PASS(st.topRedoCommandName == nil, "no redo name on fresh stack");
    [st undo];
    [st redo];
    PASS([st canUndo] == NO && [st canRedo] == NO,
         "undo/redo on empty stack are safe no-ops");
  }

  /* --- execute pushes, undo/redo ordering --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    TestCommand *a =
      [[TestCommand alloc] initWithName:@"A" succeeds:YES tag:1];
    TestCommand *b =
      [[TestCommand alloc] initWithName:@"B" succeeds:YES tag:2];

    PASS([st executeCommand:a] == YES, "first command executes");
    PASS([st canUndo] == YES, "canUndo after push");
    PASS([st canRedo] == NO, "canRedo stays off without undos");
    PASS_EQUAL(st.topUndoCommandName, @"A", "top undo name is A");

    PASS([st executeCommand:b] == YES, "second command executes");
    PASS_EQUAL(st.topUndoCommandName, @"B", "top undo name becomes B");

    NSArray *afterExecs =
      (@[ @"exec-1", @"exec-2" ]);
    PASS_EQUAL(gLog, afterExecs, "both commands executed in push order");

    [st undo];
    PASS_EQUAL(st.topRedoCommandName, @"B", "undone B sits on redo top");
    PASS_EQUAL(st.topUndoCommandName, @"A",
               "undo pops down to A");
    PASS([st canRedo] == YES, "canRedo after undo");

    NSArray *afterOneUndo =
      (@[ @"exec-1", @"exec-2", @"undo-2" ]);
    PASS_EQUAL(gLog, afterOneUndo, "B undone before A");

    [st undo];
    PASS([st canUndo] == NO, "stack drained by two undos");
    PASS([st canRedo] == YES, "redo available at bottom of history");

    [st redo];
    [st redo];
    NSArray *finalLog = (@[ @"exec-1", @"exec-2", @"undo-2", @"undo-1",
                           @"redo-1", @"redo-2" ]);
    PASS_EQUAL(gLog, finalLog, "redos replay oldest first");
    PASS([st canUndo] == YES && [st canRedo] == NO,
         "history back to fully applied state");
    PASS_EQUAL(st.topUndoCommandName, @"B", "B back on undo top");
  }

  /* --- failed execute leaves stack untouched --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    TestCommand *ok =
      [[TestCommand alloc] initWithName:@"OK" succeeds:YES tag:10];
    TestCommand *bad =
      [[TestCommand alloc] initWithName:@"BAD" succeeds:NO tag:11];
    InvalidCommand *invalid =
      [[InvalidCommand alloc] initWithName:@"INV" succeeds:YES tag:12];

    PASS([st executeCommand:ok] == YES, "seed command applies");

    NSUInteger execLinesBefore = [gLog count];
    PASS([st executeCommand:bad] == NO,
         "failing execute reports failure");
    PASS([st canUndo] == YES
           && [st.topUndoCommandName isEqual:@"OK"],
         "failed execute leaves stack untouched");
    PASS([gLog count] == execLinesBefore + 1,
         "execute itself ran once despite failing");

    NSUInteger logLenBefore = [gLog count];
    PASS([st executeCommand:invalid] == NO,
         "invalid command reports failure");
    PASS([gLog count] == logLenBefore,
         "isValid short-circuits before execute runs");
    PASS([st canUndo] == YES,
         "stack still holds only the seed command");
    PASS_EQUAL(st.topUndoCommandName, @"OK", "seed command still on top");

    PASS([st executeCommand:nil] == NO, "nil command rejected");
  }

  /* --- notifications --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    StackObserver *obs = [[StackObserver alloc] init];
    [[NSNotificationCenter defaultCenter]
      addObserver:obs
         selector:@selector(changed:)
             name:VECommandStackDidChangeNotification
           object:st];

    TestCommand *a =
      [[TestCommand alloc] initWithName:@"N1" succeeds:YES tag:20];
    [st executeCommand:a];
    PASS([obs count] == 1, "notification posted after successful execute");
    PASS(obs.last != nil && obs.last.object == st,
         "notification carries the stack as object");

    TestCommand *bad =
      [[TestCommand alloc] initWithName:@"N2" succeeds:NO tag:21];
    [st executeCommand:bad];
    PASS([obs count] == 1, "failed execute posts nothing");

    [st undo];
    PASS([obs count] == 2, "undo posts a notification");
    [st redo];
    PASS([obs count] == 3, "redo posts a notification");
    [st removeAllCommands];
    PASS([obs count] == 4, "removeAllCommands posts a notification");
    PASS([st canUndo] == NO && [st canRedo] == NO,
         "removeAllCommands drains both stacks");

    [[NSNotificationCenter defaultCenter] removeObserver:obs];
  }

  /* --- coalescing collapses consecutive compatible commands --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    CoalescingCommand *c1 =
      [[CoalescingCommand alloc] initWithName:@"C1" value:10 tag:101];
    CoalescingCommand *c2 =
      [[CoalescingCommand alloc] initWithName:@"C2" value:20 tag:102];

    [gLog removeAllObjects];
    [st executeCommand:c1];
    [st executeCommand:c2];

    PASS(c2.didCoalesce == NO, "incoming command is not asked to merge");
    PASS([c1 didCoalesce] == YES,
         "stack asks existing top to absorb incoming command");
    PASS([c1 absorbedValue] == 20, "absorption captured peer value");
    PASS_EQUAL(st.topUndoCommandName, @"C1",
               "merged step keeps first command's identity");

    NSArray *expected = (@[ @"exec-101", @"exec-102", @"undo-101" ]);
    [st undo];
    PASS_EQUAL(gLog, expected, "single undo covers both executions");
    PASS([st canUndo] == NO, "coalesced pair was one undo step");
    PASS_EQUAL(st.topRedoCommandName, @"C1", "redo replays merged step");
    [gLog removeAllObjects];
    [st redo];
    NSArray *redoExpected = (@[ @"redo-101" ]);
    PASS_EQUAL(gLog, redoExpected, "redo of merged step runs once");
  }

  /* --- incompatible commands do not merge --- */
  {
    VECommandStack *st = [[VECommandStack alloc] init];
    TestCommand *t =
      [[TestCommand alloc] initWithName:@"T" succeeds:YES tag:201];
    CoalescingCommand *c =
      [[CoalescingCommand alloc] initWithName:@"CC" value:5 tag:202];
    [gLog removeAllObjects];
    [st executeCommand:t];
    [st executeCommand:c];
    PASS([c didCoalesce] == NO, "different classes refuse to merge");
    [st undo];
    [st undo];
    NSArray *expected =
      (@[ @"exec-201", @"exec-202", @"undo-202", @"undo-201" ]);
    PASS_EQUAL(gLog, expected,
               "incompatible commands stay separate steps");
  }

  /* --- the stack alone keeps its commands alive: callers release a
   * command right after executing it --- */
  {
    VECommandStack *st = [[VECommandStack new] autorelease];
    DeallocSpyCommand *spy = [[DeallocSpyCommand alloc] initWithName: @"Spy"];
    [st executeCommand: spy];
    [spy release];
    [st undo];
    PASS(gSpyDeallocated == NO, "undo keeps a command only the stack owns");
    [st redo];
    PASS(gSpyDeallocated == NO, "redo keeps it as well");
  }

  /* --- a group asks each part whether it can be done, at the moment when
   * the parts before it have been --- */
  {
    TestCommand *first =
      [[[TestCommand alloc] initWithName: @"A" succeeds: YES tag: 301]
        autorelease];
    InvalidCommand *invalid =
      [[[InvalidCommand alloc] initWithName: @"B"] autorelease];
    VEGroupCommand *group = [[[VEGroupCommand alloc]
      initWithName: @"Both" commands: @[ first, invalid ]] autorelease];
    VECommandStack *st = [[VECommandStack new] autorelease];
    [gLog removeAllObjects];
    PASS(![st executeCommand: group] && ![st canUndo],
         "a group with a part that cannot be done is refused");
    PASS_EQUAL(gLog, (@[ @"exec-301", @"undo-301" ]),
               "and takes back what it had done");
  }

  [arp release];
  return 0;
}
