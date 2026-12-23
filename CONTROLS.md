# Controls

Every control of every window, panel and menu, and whether it is as it should be. The list is made by the running
application: `Tests/Controllers/t_Controllers_ControlAudit.m` opens everything there is and fails when a control leads
nowhere, has no tooltip, has a text without a German translation or cannot be reached with Tab. With
`VE_LEDGER=/tmp/controls.txt` it writes every single control and the menu items that are on into that file. The menu bar
itself and the toolbar are checked by `t_Controllers_MenuAudit`, every edit by `t_Controllers_UndoAudit`.

Columns: does what it says, tooltip, undo, German, keyboard, right when nothing is selected or the film is empty.
Marks: `ok`, `n.a.` (does not apply), `-` (not tried), a number (open or explained below). A row stands for all controls
named in it.

## Main window

| Controls | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| Toolbar | ok | ok | ok | ok | n.a. | ok |
| Library: search, sorting, Import Media | ok | ok | n.a. | ok | ok | ok |
| Viewer: start, back, Play, forward, end, Full Screen | ok | ok | n.a. | ok | ok | ok |
| Viewer: position slider | ok | ok | n.a. | ok | ok | ok |
| Viewer: volume, shown when there is room | ok | ok | n.a. | ok | ok | ok |
| Viewer, library media: Set In, Set Out, Add | ok | ok | ok | ok | ok | n.a. |
| Timeline: zoom out, slider, zoom in | ok | ok | n.a. | ok | ok | ok |
| Timeline: M and S of the tracks | ok | ok | ok | ok | 1 | ok |

## Inspector

| Controls | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| Headings of the sections, Reset | ok | ok | ok | ok | ok | ok |
| Project, Notes, Cache | ok | ok | ok | ok | ok | ok |
| Title | ok | ok | ok | ok | ok | n.a. |
| Clip, Speed | ok | ok | ok | ok | ok | n.a. |
| Video, Transform, Keyframes | ok | ok | ok | ok | ok | n.a. |
| Audio, Enhance Voice and its details, Gain and Keyframes, Audio Ducking | ok | ok | ok | ok | ok | n.a. |
| Effects: on and off, up, down, Remove, every number | ok | ok | ok | ok | ok | n.a. |

## Menus

| Menu | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| VideoEdit, File, Edit, Clip, Playback, View, Window, Help | ok | n.a. | ok | ok | ok | ok |
| Timeline | ok | n.a. | ok | ok | ok | 2 |
| Of a clip, a cut, the ruler, a track, the empty timeline | ok | n.a. | ok | ok | n.a. | ok |
| Of the library | ok | n.a. | ok | ok | n.a. | ok |

## Panels and dialogs

Keys means Tab to every control, Return for the default button and Escape to leave.

| Window | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| Export, More Settings with all its tabs | ok | ok | n.a. | ok | ok | ok |
| Title Editor | ok | 3 | ok | ok | ok | n.a. |
| Transition | ok | ok | ok | ok | ok | n.a. |
| Mixer | ok | ok | ok | ok | ok | ok |
| Subtitles | ok | ok | ok | ok | 4 | - |
| Record, Record Voice-Over | ok | ok | ok | ok | ok | n.a. |
| Small control during a recording: Pause, Stop | ok | ok | n.a. | ok | n.a. | n.a. |
| Zoom to Clicks, Shorten Waiting | ok | ok | ok | ok | ok | n.a. |
| Rectangle on the picture (Zoom to Area, Hide Area) | ok | n.a. | ok | ok | 5 | n.a. |
| Preferences | ok | ok | n.a. | ok | 4 | n.a. |
| New Project | ok | 3 | n.a. | ok | ok | n.a. |
| Speed, Duration | ok | ok | ok | ok | ok | n.a. |
| Marker, Rename Media | ok | 3 | ok | ok | ok | n.a. |
| Locate Missing Media | ok | 3 | ok | ok | 4 | n.a. |
| Error message | ok | 3 | n.a. | ok | ok | n.a. |
| Archive Project | - | - | n.a. | - | - | n.a. |
| Help, Keyboard Shortcuts, Glossary | ok | 3 | n.a. | ok | - | n.a. |

## Open

1. M and S are drawn by the timeline, so Tab does not reach them. The Mixer has the same two, and there it does.
2. Cut to Angle > Angle 1 and Angle 2 can be chosen in an empty film and then only beep.
3. No tooltip: the text of the Title Editor, Create, the name field of the marker and rename dialogs, the list and Done
   of Locate Missing Media, Details of the error message, the list of topics in the Help window.
4. Escape does not close Subtitles and Preferences while a field is being typed in, and Locate Missing Media has no
   key for leaving. The Mixer, which has no field, closes.
5. The rectangle of Zoom to Area and Hide Area can only be drawn with the mouse; the numbers that it sets can be typed in
   the inspector. Escape leaves it. It is there only while it is drawn, so the audit does not see it.

"Does" rests on the audits and on the tests of each panel; the viewer, the effects and the opening, Tab and Escape of
Speed, Mixer, Subtitles, Preferences, Title Editor, Export, Transition and New Project were also tried with the mouse and
keys. Duration, Marker, Rename Media, Locate Missing Media and the error message were opened by the audit only. Recording
was tried with mouse and keys against a private sound server. Not tried here: archiving, which has a test of its own (`t_Controllers_ArchivePanel`).
