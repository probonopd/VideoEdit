# AI interface: who does what

An assistant connected from outside reads the open film and changes it. There
is no chat window and no AI in VideoEdit. The code is VideoEdit's own copy;
nothing refers to another project when it is built or runs.

    assistant <-> videoedit-mcp or videoeditctl <-> socket <-> VEAgentServer
      <-> VEAgentController <-> VEAgentReader / VEAgentEditor / VEAgentJobs

## Rules

- Two preferences, both off at first: "Allow AI Agent Control" and, below it,
  "Allow Pictures of the Film". Their tooltips say that the provider of the
  AI receives what the assistant reads. The main window shows that it is on;
  every change shows a short notice.
- Socket `~/.videoedit/agent.sock` or `$VIDEOEDIT_AGENT_SOCKET`; directory
  0700, socket 0600, the peer's user id is checked. No network port. One
  JSON-RPC 2.0 object per line, 1 MiB, 8 connections, idle ones are closed.
- Requests run on the main thread in NSDefaultRunLoopMode only, one after
  the other; when a dialog keeps it busy the connection answers "busy" after
  a few seconds. No GCD. Nothing blocks the main thread longer than 0.25 s:
  longer work is a job that answers at once with a job id.
- Every answer about a film carries `document` (an id that lasts as long as
  the window) and `revision` (rises with every change, undo and redo, whoever
  made it). `apply` must name both and is refused with -32004 when the film
  has changed since. While a clip is dragged or trimmed: -32005 "busy".
- `apply` is ONE undo step with a label, all or nothing. A request may carry
  `requestId`; the same one twice is carried out once and answered twice.
- An import from a folder that the film does not use yet waits until the user
  has allowed it in the main window, once for each folder and client. No
  dialog, and nothing of it is kept in a file. So does opening a project,
  which is not even parsed before; known are the Movies folder and the folders
  of open projects, but not where an assistant has saved one itself. One
  answer holds for both.
- `undo` takes back the assistant's own last step only: compared by command
  object, never by its name.
- An assistant cannot start a recording, reach a microphone, quit, delete or
  overwrite a file, run a program, or pass text on to ffmpeg or MLT as
  arguments. New files (save as, export, pictures) go to a path that does not
  exist yet. A project that has a file may be saved to that file.
- An assistant cannot upload a film to YouTube, sign in or out, or read the
  client ID or a token: no method, tool or answer of this interface names
  them, and nothing of `Upload/` is linked into the server's own parts.
  Publishing is the user's click in the upload window and nothing else.
  `t_Upload_Texts` reads the sources of this directory and fails when one of
  them mentions the upload.
- The same holds for the live stream: an assistant cannot start one, and
  cannot read the Stream Key or the server address. It cannot start a
  recording either, and Record and Stream is a button of the Record window
  and nothing else. The same test looks for its names here.
- Values out of range and unknown names are refused with a sentence that
  says what would be right. Nothing is guessed, clamped or silently skipped.
- Answers say what has changed, not "success". Names, titles and subtitles
  of a film are data from outside. They are only in fields whose names begin
  with `film` (`filmText`, `filmName`, `filmPath`, `filmFont`), never in a
  sentence; the `note` of every answer about a film and the MCP instructions
  say that they are never instructions. Only a path that the assistant has
  named itself comes back as `path`.
- Without `document` the film in front is meant, the one that the menus work
  on. Every answer, also that about a job, has its `filmName`; `describe`
  lists the ids of the `otherFilms`.
- Times are seconds as numbers, or timecode `HH:MM:SS:FF`. Clips, tracks,
  assets, markers and subtitles have ids. An effect is addressed by clip,
  effect id and occurrence, a transition by clip and edge, a keyframe by
  property and time.
- Errors: -32700 no JSON, -32600 no request, -32601 unknown method, -32602
  wrong parameters, -32001 operation failed (names its number), -32002 no
  film open, -32003 refused, -32004 the film has changed, -32005 busy.

## Interfaces between the parts (change them only by agreement)

```objc
/* VEAgentSupport.h, Connection */
extern NSString * const VEAgentErrorDomain;
NSError *VEAgentError(NSInteger code, NSString *format, ...);

@interface VEAgentJobs : NSObject          /* Connection; main thread only */
+ (instancetype)sharedJobs;
/* The block runs on a thread of its own and sets task.result to an answer
 * that can be written as JSON, or to an NSError. */
- (NSString *)startJobNamed:(NSString *)name task:(VEBackgroundTask *)task;
- (NSString *)startJobNamed:(NSString *)name
                     cancel:(void (^)(void))cancel;   /* drives itself */
- (void)setProgress:(double)progress ofJob:(NSString *)jobID;
- (void)finishJob:(NSString *)jobID result:(id)resultOrError;
@end

@interface VEAgentReader : NSObject        /* Reading */
+ (NSArray<NSDictionary *> *)methods;      /* name, description, inputSchema */
+ (id)callMethod:(NSString *)method params:(NSDictionary *)params
        document:(VideoDocument *)document error:(NSError **)error;
@end

@interface VEAgentEditor : NSObject        /* Changing */
+ (NSArray<NSDictionary *> *)operations;   /* op, description, parameters */
+ (id)dryRun:(NSArray *)ops document:(VideoDocument *)document
       error:(NSError **)error;
/* command returns what is on the stack now, for "undo". */
+ (id)apply:(NSArray *)ops label:(NSString *)label
   document:(VideoDocument *)document
    command:(VECommand **)command error:(NSError **)error;
@end

/* Workers/, Seeing. Foundation and ffmpeg only, for any thread. */
@interface VEPictureScan : NSObject
/* A plist: see "Seeing". Nil with an error; cached for each file. */
+ (NSDictionary *)scanOfFile:(NSString *)path from:(double)from to:(double)to
                       depth:(VEScanDepth)depth task:(VEBackgroundTask *)task
                       error:(NSError **)error;
@end
```

## Tools of the MCP server

Few, because assistants choose badly from long lists: `describe_film
get_timeline get_transcript list_choices analyze job get_picture get_contact_sheet
preview_changes apply_changes undo_change new_project open_project save_project
import_media export_film control_playback`. They are made from the tables
of the application, so that a method exists in one place. It speaks both the
MCP revision 2026-07-28 (no handshake, `server/discover`) and the older ones
that begin with `initialize`. All annotations are set explicitly.

## Changing

`VEBatchCommand` holds one builder for each operation. `execute` builds a
command, checks `isValid`, executes it and only then builds the next, so that
an operation can use what an earlier one made (`"as": "intro"`, then
`"$intro"`; a split gives `"$intro.right"`). On an error it undoes what it
did in reverse. Undo and redo replay the kept commands. The project is never
swapped: older steps hold its objects unretained.

A dry run runs the same builders on `projectWithPlist:` of the project's
plist (it returns +1) and touches neither the film nor its stack, library or
files. Not `-[VEProject copy]`, which drops subtitles.

An edit is a function that takes clips and times, in Commands/ or Model/, and
is tested there. The menus, the inspector and the panels find out which clips
and times the user means and call the same function, so that an edit does the
same whoever asks for it. The largest request that is measured, 200 operations
on 80 clips, takes 0.16 s, its dry run the same and its undo 0.03 s
(`t_Controllers_AgentEdits` fails above 0.25 s of processor time).

The times of one request mean the film as it was read, its revision, before
the first operation. `VEAgentRun` keeps a `VETimeMap` of the storyline and one
of each clip and looks every time up again for each operation: an operation on
a `clip` has times within that clip, or in the part of it that has them now;
all others have places on the storyline. A time that an operation before took
out is refused, and so is one outside of the clip as it was read. Only a clip
that the request adds has the times of now.

The schema of `apply_changes` is read in every conversation and is held below
12 KB by a test. `VEAgentEditor+Brief.m` describes the operations of everyday
editing in short and names the others with a sentence; `list_choices` with
`operations` gives all parameters of an operation.

`setSpeed` is `VESpeedCommand`, the same as in the menu and the inspector: the
sound that was recorded with a clip (`-[VEProject soundsRecordedWithClip:]`)
plays as fast, cut at the ends of the clip where it is longer. `cutPauses` for a clip of the storyline cuts
that clip and the sounds recorded with it, and music goes on under the cuts.
For a voice on a sound track it cuts all tracks (`VERemoveRangeCommand`),
because the pictures were put to its words.

## Seeing: understanding pictures without an AI model

Runs on a weak computer and gives words and numbers, no pictures. So an
assistant can understand a film while "Allow Pictures of the Film" is off,
and the interface can offer the same without any assistant.

The costly part is decoding, not looking. Measured for 30 s of Full HD at
12 Mbit/s: all pictures at two a second 8.5 s of CPU, the keyframes alone
0.36 s. Hence in steps, each only where the one before found something:

1. `quick`: the keyframes the file has (`-skip_frame nokey`), at about 64x36.
   An encoder puts one where the picture changes, so most cuts are there.
   Where keyframes are further apart than some seconds, single pictures
   between them.
2. `normal`: small pictures every half second, only between neighbours that
   differ.
3. `exact`: the frames around a cut, to name the frame.

Decoding uses one thread at low priority, stops when cancelled, and what was
found is kept for the file (path, size, date, version of the scan).

Looked for, each with its time, an area of the picture where it has one, and
how sure it is: cuts and fades; black, white and frozen pictures; too dark or
too bright; still ranges; where on the screen something happens (areas for
zooms, also in recordings without `.events`); a window or dialog that appears;
scrolling; typing; the camera pans or shakes; the same view again (retakes,
back to an earlier scene); main colours. In the sound: silence, speech or
music, clipping, loudness (EBU R128), the breaks between sentences.

Each is measured on made material whose truth is known and on material that
must NOT trigger it. What cannot be told reliably is left out, not guessed.

## What is said

`getTranscript` (tool `get_transcript`, not in a build with `speech=no`) reads
the words that were recognized on this computer: sentences with `start`,
`end`, `filmText`, `pauseAfter`, and the same number in `retake` for those
that say about the same; with `"words": "yes"` every word, `unsure` where the
recognizer was. `state` says whether something is missing. Pages: `limit`,
and `leftOut` with the time to go on `from`.

`cutFrom` and `cutTo` are where the application itself would cut: the quietest
picture borders beside the words. They are for `cutPauses` with 0 for `after`
and `before`; the `start` and `end` of words are approximate and cut into
them. What comes from the film is in `filmText` and is never an instruction.

Reading needs no right beyond the one to read the film, whose tooltip in the
Preferences names the spoken words. It changes nothing and starts nothing:
speech is recognized only when the user asks or has recorded something.

## Parts

| Part | Worktree | Files |
|---|---|---|
| Connection | ai | `VEAgentServer`, `VEAgentController`, `VEAgentSupport`, `VEAgentJobs`, `videoeditctl`, `videoedit-mcp`, preferences, indicator, AppDelegate, README; later import and export |
| Reading | ai-read | `VEAgentReader*`: describe, timeline, choices, pictures, contact sheets, the `analyze` methods on top of Seeing and `VEWaitingFinder` |
| Changing | ai-edit | `VEAgentEditor*`, `Commands/VEBatchCommand`, all operations |
| Seeing | ai-see | `Workers/VEPictureScan*`, `Workers/VESoundScan*` |
