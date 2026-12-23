# AI interface

An AI application that you already use can read a film that is open in
VideoEdit and change it. There is no AI in VideoEdit itself. How the parts
fit together is in `DESIGN.md`.

## Turning it on

1. In VideoEdit, open **Preferences...**, and under **AI Agents** turn on
   **Allow AI Agent Control**. Below the picture the window says
   **AI Agent Control: On** from now on. Clicking that opens the
   preferences again.
2. Click **Copy Connection Command**. It copies the path of `videoedit-mcp`
   in the installed application.
3. Enter that command in your AI application where it asks for an MCP server
   that runs on this computer (transport: stdio). It has no arguments.

**Allow Pictures of the Film** is a setting of its own. Without it, the
assistant gets words and numbers only.

The provider of the AI receives what the assistant reads: names of files,
titles, subtitles, the times of all clips, and pictures if you allow them.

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

- Every change is one step in **Edit > Undo**, with a name, and is shown in
  the window for some seconds. The assistant can take back its own last step,
  never one of yours.
- It has to name the revision of the film that it has read. When you have
  changed something since, its change is refused and it reads again.
- It cannot overwrite or delete a file, start a recording, quit VideoEdit or
  run a program. New files go only where nothing exists yet; a project that
  has a file may be saved to that file.
- It can take files on this computer into the media library, and write the
  film into a new file with the same presets as **File > Export**. Turning
  the preference off stops both at once.
- What takes longer than a moment is shown beside **AI Agent Control: On**
  with a bar and **Cancel**. The assistant is told that you stopped it.
- It can open an empty film in a window of its own, never in the place of
  one that is open.
- While you drag something or a dialog is open, it is told that VideoEdit is
  busy, and nothing is done behind the dialog later.
- Only programs of your own user can connect. Nothing listens on the network.

## From the command line

`videoeditctl` lies beside `videoedit-mcp`:

```sh
videoeditctl help                     # all methods and operations
videoeditctl help name=apply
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

Longer work answers with `{"job": ..., "state": "running", "progress": 0.2}`;
the method `job` says how far it is and has the result at the end, `cancelJob`
stops it. A job that was `cancelled` has `cancelledBy`: `user` or `assistant`.
Whoever adds a job tells `VEAgentJobs` with `showJob:title:` what the user
sees of it; for the methods of `VEAgentReader` the controller does that.

## Adding a method or an operation

Add it to the table of the class that answers it: `VEAgentMethods`,
`VEAgentReader` or `VEAgentEditor`. `help`, the check of the parameters and
the tools of `videoedit-mcp` are made from these tables;
`VideoEdit --agent-tools` prints them. An entry with `tool` becomes an MCP
tool. Keep those few: assistants choose badly from long lists.

Tests are in `Tests/Agent`. They use a socket in a temporary folder.
