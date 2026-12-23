# What can be undone, and what cannot

Everything that changes the film goes through `VECommandStack` and is one
undo step: each control of the inspector, each choice in the Clip menu, each
drag in the timeline. `Tests/Controllers/t_Controllers_UndoAudit.m` makes
every one of these edits, takes it back, repeats it and takes it back again,
and compares the whole project each time. It fails when

- the inspector shows a control whose change is not undone exactly,
- the timeline view can ask for something (`VETimelineViewDelegate`) that is
  neither tried nor named there as no edit,
- there is a command class that is never tried.

So a new control in the inspector is tried without further work; a new
request of the timeline view or a new command needs a line in the test.

A slider that is dragged is one step, however many values it sends, and also
when it changes several clips. The next drag is another step: whoever sends
such values calls `-[VECommandStack endCoalescing]` when the mouse is let go.

Several edits that only make sense together, such as those an assistant asks
for in one request, go into a `VEBatchCommand`: each is made when those before
it are done, all of them are one undo step, and when one of them fails the
film is as it was. `t_Controllers_AgentEdits` does with every operation of an
assistant what the audit does with the controls.

What is done with the transcript goes the same way: cutting words, shortening
pauses, keeping one attempt, subtitles and chapters are one step each, and so
is the correction of a word. `Tests/Transcript/t_Transcript_Edits.m` compares
the project after each of them.

## Not undone on purpose

| What | Why |
|---|---|
| Selection, playhead, playing | They say where somebody is looking, not what the film is. Undo would first walk through all of that before it reached an edit. |
| Zoom, scrolling, height of the tracks, snapping | How the timeline is shown or handled, not what is in it. |
| Open and closed sections of the inspector | Kept for the person, for all projects. |
| Recognizing speech | It finds out what is in a file and changes nothing in the film. The words are kept for the file, not in the project. |
| Copy | Changes the pasteboard only. Cut and Paste are undone. |
| Clearing the thumbnail and waveform caches | Nothing is lost: they are made again when they are needed. |
| Removing the proxies | Nothing is lost: the videos are shown from their own files, and proxies are made again when a project that needs them is opened. |
| Opening a dialog, a menu or a file chooser | Only what is chosen there is an edit. |
