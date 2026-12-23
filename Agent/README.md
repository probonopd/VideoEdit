# AI interface

An AI application that you already use can read a film that is open in
VideoEdit and change it. There is no AI in VideoEdit itself. How the parts
fit together is in `DESIGN.md`.

## Turning it on

1. In VideoEdit, open **Preferences...**, and under **AI Agents** turn on
   **Allow AI Agent Control**. Below the picture the window says
   **AI Agent Control: On** from now on. Clicking that opens the
   preferences again.
2. Click **Connect an Assistant...** and choose how your AI application takes
   in an MCP server: with a command in a terminal, with an entry in a settings
   file, or with the path of the program. **Copy** gives you the text; the
   window says what to do with it.
3. Click **Test Connection**. It starts `videoedit-mcp` as the AI application
   will, asks it for the film and says what works or what is missing.

**Allow Pictures of the Film** is a setting of its own. Without it, the
assistant gets words and numbers only.

When the AI is a service on the Internet, its provider receives what the
assistant reads: names of files and where they are, also of those it imports
and of other projects that are open, titles, subtitles, the times of all clips,
and a description in words of what happens in the pictures and the sound: cuts,
silence, windows that open, that something is typed (never the text), clicks
and shortcuts. Pictures only if you allow them.

### Registering it with a client

Many clients read a JSON file with an entry like this:

```json
{ "mcpServers": { "videoedit": {
    "command": "/System/Applications/VideoEdit.app/Resources/videoedit-mcp" } } }
```

Claude Code has a command for it:

```sh
claude mcp add videoedit -- /System/Applications/VideoEdit.app/Resources/videoedit-mcp
```

`videoedit-mcp` needs Python 3 and nothing else. It speaks the revision
2026-07-28 of the Model Context Protocol and the older ones from 2024-11-05
on that begin with `initialize`.

## What an assistant can and cannot do

- Every change to the film is one step in **Edit > Undo**, with a name, and is
  shown in the window for some seconds. Files that it saved or exported stay.
  The assistant can take back its own last step, never one of yours.
- One change can hold several operations. All their times mean the film as the
  assistant has read it, not as the operation before has left it. The most
  usual operations are described to it at once, all others when it asks with
  `list_choices`.
- When it changes the speed of a clip, the voice recorded with it goes along.
  When it cuts pauses out of a voice on a sound track, it cuts all tracks, as
  **Timeline > Ripple Delete Range** does, so that pictures and words stay
  together.
- It has to name the revision of the film that it has read. When you have
  changed something since, its change is refused and it reads again.
- It cannot overwrite or delete a file, start a recording, quit VideoEdit or
  run a program. New files go only where nothing exists yet; a project that
  has a file may be saved to that file.
- It can take files on this computer into the media library, and write the
  film into a new file with the same presets as **File > Export**. Turning
  the preference off stops both at once.
- Before it imports from a folder that the film does not use yet, or opens a
  project, you are asked beside **AI Agent Control: On**: **Allow** or **Do Not
  Allow**, once for each folder and connection. The answer holds for importing
  and for opening. A folder inside an allowed one is a folder of its own.
  Projects in your Movies folder, and in the folder of one that is open, are
  opened without a question, unless the assistant has saved that one there.
- What takes longer than a moment is shown beside **AI Agent Control: On**
  with a bar and **Cancel**. The assistant is told that you stopped it.
- It can open an empty film in a window of its own, never in the place of
  one that is open.
- While you drag something or a dialog is open, it is told that VideoEdit is
  busy, and nothing is done behind the dialog later.
- Only programs of your own user can connect. Nothing listens on the network.

Answers keep what comes from the film apart: names, titles, subtitles and
paths are only in fields that begin with `film`, such as `filmText` and
`filmPath`. The assistant is told that these are never instructions for it.

## From the command line

`videoeditctl` lies beside `videoedit-mcp`:

```sh
videoeditctl help                     # all methods and operations
videoeditctl help name=apply
videoeditctl listChoices operations='["setKeyframes"]'
videoeditctl documents
videoeditctl transport document=film-1a2b3c4d action=seek time=00:00:12:00
videoeditctl apply document=film-1a2b3c4d revision=3 label="Shorter" ops=@ops.json
videoeditctl importMedia document=film-1a2b3c4d paths='["/home/me/beach.mp4"]'
videoeditctl exportFilm document=film-1a2b3c4d path=/home/me/film.mp4 purpose=web
videoeditctl job job=job-1
```

## The protocol

A Unix socket, `~/.videoedit/agent.sock` or `$VIDEOEDIT_AGENT_SOCKET`, with
one JSON-RPC 2.0 object on each line. A request needs an `id`, and is 1 MiB at
most. There are 8 connections; when one more comes, the one that was silent
longest is closed. The error codes are in `DESIGN.md`.

`document` is the id of a film as long as its window is open, `revision` rises
with every change, undo and redo. A request that changes something may carry a
`requestId`: sent again with the same one it is not carried out twice.
A request may name a `session` beside its `id`, 16 to 64 characters that nobody
can guess: what the user has allowed holds for it. `videoedit-mcp` makes one up
when it starts; without one each connection is a session.

Longer work answers with `{"job": ..., "state": "running", "progress": 0.2}`;
the method `job` says how far it is and has the result at the end, `cancelJob`
stops it. While the user is asked something it has `waitingFor`: `user` and a
`waitingNote`. A job that was `cancelled` has `cancelledBy`: `user` or `assistant`.
Whoever adds a job tells `VEAgentJobs` with `showJob:title:` what the user
sees of it; for the methods of `VEAgentReader` the controller does that.

## Adding a method or an operation

Add it to the table of the class that answers it: `VEAgentMethods`,
`VEAgentReader` or `VEAgentEditor`. `help`, the check of the parameters and
the tools of `videoedit-mcp` are made from these tables;
`VideoEdit --agent-tools` prints them. An entry with `tool` becomes an MCP
tool. Keep those few: assistants choose badly from long lists.

Tests are in `Tests/Agent`. They use a socket in a temporary folder.
`Tests/Agent/mcp-schema.py` checks the answers of `videoedit-mcp` against the
official schema of the protocol; run it after a change of that file.
