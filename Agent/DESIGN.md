# AI interface: who does what

An AI agent reads the open film and changes it, as in Composer. The code is
VideoEdit's own copy; nothing refers to Composer at build or at run time.

    AI program <-> videoedit-mcp or videoeditctl <-> socket <-> VEAgentServer
      <-> VEAgentController <-> VEAgentReader (reads) / VEAgentEditor (changes)

## Rules

- Off by default. Preferences > "Allow AI Agent Control" turns it on; the main
  window shows that it is on, and each change shows a short notice.
- Socket `~/.videoedit/agent.sock` or `$VIDEOEDIT_AGENT_SOCKET`; directory
  0700, socket 0600, the peer's user id is checked. No network port.
- One JSON-RPC 2.0 object per line; at most 1 MiB per request, 8 connections.
  Requests are answered on the main thread, in order. No GCD: threads, and
  -performSelectorOnMainThread. What takes long starts a job and answers at
  once; the interface never stands still.
- One `apply` is ONE undo step with the agent's label, through the document's
  VECommandStack. If one operation fails, nothing changes.
- `undo` takes back only the agent's own last step.
- An agent cannot start a recording, reach the microphone, quit the
  application, delete media files, or overwrite a file. Only the person can.
- Wrong names and values are refused with a sentence that says what would be
  right. Nothing is guessed, no value is silently clamped.
- Times are seconds of the film as numbers, or timecode text `HH:MM:SS:FF`.
  Answers carry both. Clips, tracks and assets have stable ids.
- Errors: -32700 no JSON, -32600 no request, -32601 unknown method, -32602
  wrong parameters, -32001 operation failed (names its number), -32002 no
  project open, -32003 refused.

## Interfaces between the parts (fixed; change them only by agreement)

```objc
extern NSString * const VEAgentErrorDomain;            /* VEAgentSupport.h */
NSError *VEAgentError(NSInteger code, NSString *format, ...);

@interface VEAgentReader : NSObject
+ (NSArray<NSDictionary *> *)methods;   /* name, description, inputSchema */
/* nil and an error, or an answer that can be written as JSON. */
+ (id)callMethod:(NSString *)method params:(NSDictionary *)params
        document:(VideoDocument *)document error:(NSError **)error;
@end

@interface VEAgentEditor : NSObject
+ (NSArray<NSDictionary *> *)operations; /* op, description, parameters */
+ (id)dryRun:(NSArray *)ops document:(VideoDocument *)document
       error:(NSError **)error;
+ (id)apply:(NSArray *)ops label:(NSString *)label
   document:(VideoDocument *)document error:(NSError **)error;
@end
```

`help` answers with these tables, and videoedit-mcp builds its tools from the
same text, so a method cannot exist in one place only; a test compares them.

## Parts

| Part | Files | Methods |
|---|---|---|
| Connection | `Agent/VEAgentServer`, `VEAgentController`, `VEAgentSupport`, `videoeditctl`, `videoedit-mcp`, preference, indicator, AppDelegate | `ping help documents selectDocument newDocument openDocument saveDocument transport undo export exportStatus cancelExport` |
| Reading | `Agent/VEAgentReader` | `describe getTimeline getClip listMedia listEffects listTransitions listTitleStyles listMarkers getSubtitles getFrame getContactSheet findSilence findWaiting measureLoudness jobStatus` |
| Changing | `Agent/VEAgentEditor` | `listOperations dryRun apply` |
