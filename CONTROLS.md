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
| Switch between Media and Transcript | ok | ok | n.a. | ok | ok | ok |
| Transcript: search, previous and next place, Speech, the button of the notice | ok | ok | ok | ok | ok | ok |
| Transcript: the words, a click goes there, a double click corrects, Delete cuts | ok | ok | ok | ok | ok | n.a. |
| Library: search, sorting, Import Media | ok | ok | n.a. | ok | ok | ok |
| Library: work under way (import, proxies) with Stop | ok | ok | n.a. | ok | n.a. | ok |
| Viewer: start, back, Play, forward, end, Full Screen | ok | ok | n.a. | ok | ok | ok |
| Viewer: position slider | ok | ok | n.a. | ok | ok | ok |
| Viewer: volume, shown when there is room | ok | ok | n.a. | ok | ok | ok |
| Viewer, library media: Set In, Set Out, Add | ok | ok | ok | ok | ok | n.a. |
| Timeline: zoom out, slider, zoom in | ok | ok | n.a. | ok | ok | ok |
| Timeline: M and S of the tracks | ok | ok | ok | ok | ok | ok |
| Timeline: row of the subtitles, a click selects, a double click opens | ok | ok | ok | ok | n.a. | n.a. |
| Timeline: badges for speed and Enhance Voice | ok | ok | n.a. | ok | n.a. | n.a. |
| Timeline and viewer: media and files dropped on them | ok | n.a. | ok | ok | n.a. | ok |

## Inspector

| Controls | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| Headings of the sections, Reset | ok | ok | ok | ok | ok | ok |
| Project with Frame Size and Frame Rate, Notes, Cache | ok | ok | ok | ok | ok | ok |
| Project: Proxies (Automatic, Never, Ask), Cache: Remove Proxies | ok | ok | ok | ok | n.a. | ok |
| Title | ok | ok | ok | ok | ok | n.a. |
| Clip, Speed | ok | ok | ok | ok | ok | n.a. |
| Video with Spatial Conform, Transform, Keyframes | ok | ok | ok | ok | ok | n.a. |
| Audio, Enhance Voice and its details, Gain and Keyframes, Audio Ducking | ok | ok | ok | ok | ok | n.a. |
| Effects: on and off, up, down, Remove, every number, the amount of a look | ok | ok | ok | ok | ok | n.a. |

## Menus

| Menu | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| VideoEdit, File, Edit, Clip, Playback, View, Window, Help | ok | n.a. | ok | ok | ok | ok |
| Timeline | ok | n.a. | ok | ok | ok | ok |
| Of a clip, a cut, a subtitle, the ruler (with the range from In to Out), a track, the empty timeline | ok | n.a. | ok | ok | n.a. | ok |
| Of the transcript, Timeline > Speech | ok | ok | ok | ok | ok | ok |
| Of the library | ok | n.a. | ok | ok | n.a. | ok |

## Panels and dialogs

Keys means Tab to every control, Return for the default button and Escape to leave.

| Window | Does | Tip | Undo | German | Keys | Nothing |
| --- | --- | --- | --- | --- | --- | --- |
| Export, More Settings with all its tabs | ok | ok | n.a. | ok | ok | ok |
| Title Editor | ok | ok | ok | ok | ok | n.a. |
| Transition | ok | ok | ok | ok | ok | n.a. |
| Mixer | ok | ok | ok | ok | ok | ok |
| Subtitles | ok | ok | ok | ok | ok | - |
| Record, Record Voice-Over | ok | ok | ok | ok | ok | n.a. |
| Small control during a recording: Pause, Stop | ok | ok | n.a. | ok | n.a. | n.a. |
| Zoom to Clicks, Shorten Waiting | ok | ok | ok | ok | ok | n.a. |
| Rectangle on the picture (Zoom to Area, Hide Area, White Balance) | ok | n.a. | ok | ok | 1 | n.a. |
| Preferences | ok | ok | n.a. | ok | ok | n.a. |
| Speech Recognition: model, its button, language | ok | ok | n.a. | ok | ok | ok |
| Shorten Pauses, Chapters from Pauses | ok | ok | ok | ok | ok | n.a. |
| Upload to YouTube, its progress window | ok | ok | n.a. | ok | - | n.a. |
| Record and Stream: its window, the report | ok | ok | n.a. | ok | - | n.a. |
| New Project | ok | ok | n.a. | ok | ok | n.a. |
| Speed, Duration, Custom Size | ok | ok | ok | ok | ok | n.a. |
| Marker, Rename Media | ok | ok | ok | ok | ok | n.a. |
| Locate Missing Media | ok | ok | ok | ok | ok | n.a. |
| Error message | ok | ok | n.a. | ok | ok | n.a. |
| Archive Project | - | - | n.a. | - | - | n.a. |
| Help, Keyboard Shortcuts, Glossary | ok | ok | n.a. | ok | - | n.a. |

## Open

1. The rectangle of Zoom to Area, Hide Area and White Balance can only be drawn with the mouse; the numbers that it sets
   can be typed in the inspector. Escape leaves it. It is there only while it is drawn, so the audit does not see it.

In the timeline Tab goes through the M and S buttons of the tracks, and Space or Return presses them.

"Does" rests on the audits and on the tests of each panel; the viewer, the effects and the opening, Tab and Escape of
Speed, Mixer, Subtitles, Preferences, Title Editor, Export, Transition and New Project were also tried with the mouse and
keys; so were Duration, Marker, Rename Media, Locate Missing Media, Custom Size, the error message, the volume slider and
the rows of the effects at 1280 x 800, in German and at a scale of 1.1. Recording
was tried with mouse and keys against a private sound server. Not tried here: archiving, which has a test of its own (`t_Controllers_ArchivePanel`).
