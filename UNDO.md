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

## Not undone on purpose

| What | Why |
|---|---|
| Selection, playhead, playing | They say where somebody is looking, not what the film is. Undo would first walk through all of that before it reached an edit. |
| Zoom, scrolling, height of the tracks, snapping | How the timeline is shown or handled, not what is in it. |
| Open and closed sections of the inspector | Kept for the person, for all projects. |
| Copy | Changes the pasteboard only. Cut and Paste are undone. |
| Clearing the thumbnail and waveform caches | Nothing is lost: they are made again when they are needed. |
| Opening a dialog, a menu or a file chooser | Only what is chosen there is an edit. |
| Finding missing media again | A repair of where the files are. Undoing it would only lose them again. |

## Known to be inexact

The test runs these as hopes, so it will say when they are right:

- Cutting to another camera angle: undo is exact, but redo gives the new clip
  another identifier, so a later step that changes this clip does not find it
  when it is repeated.
- Removing media that is in use: undo brings it back at the end of the media
  list rather than at its old place.
