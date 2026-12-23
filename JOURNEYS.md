# Journeys

VideoEdit used as the people it is for would use it: a task in their words, done in the running application with real
mouse and key events, then saved, exported and measured. The method and the list of journeys are in
`PRODUCTION-PLAN.md`, section 3.

Tried on an isolated test display with short films, photos, music and speech that carry known tones and picture
patterns, so that an exported file can be measured. The first round began on f88d439. The table shows the second round
of 2026-12-23, in which every journey that had failed or was being reworked was done again on the branch of the menus.

Marks: `pass`, `FAIL`, `part` (works with a catch), `n.a.` (does not apply), `-` (not tried). The columns are the six
steps: Find, Do, See, Undo, Keep (save and reopen, or recovery), Export (measured file). J numbers refer to the findings
below.

## Start

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| First launch with nothing | pass | pass | pass | n.a. | n.a. | n.a. | The empty library says what to do |
| Import a folder of phone videos | part | part | pass | pass | pass | pass | J17: the file dialog hands over the parent of the chosen folder. Progress is shown and can be stopped, undo clears the library |
| Import something broken | pass | pass | pass | n.a. | n.a. | n.a. | Clear message, the good files are kept |
| Put a shot into the film | pass | pass | pass | pass | pass | pass | Dragged to the timeline or the viewer, from the library or another application; Add, Return or a double click |
| Continue yesterday's film | pass | pass | pass | n.a. | pass | pass | |
| Several films open at once | pass | pass | pass | pass | pass | pass | A copied clip brings its media along, so does media dragged to the other film; the windows open side by side down to the right |

## Rough cut

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Use only the good part of a shot | pass | pass | pass | pass | pass | pass | Marks are on frames |
| Trim on the timeline | pass | pass | pass | pass | pass | pass | The viewer shows the picture at the edge, the pointer the length and the change |
| Put a shot between two others | pass | pass | pass | pass | pass | pass | |
| Remove the middle of a shot | pass | pass | pass | pass | pass | pass | Failed on f88d439, fixed |
| Delete a shot | pass | pass | pass | pass | pass | pass | Titles, overlays and music follow |
| Reorder | pass | pass | pass | pass | pass | pass | An insertion mark shows the place |
| Move several clips at once | pass | pass | pass | pass | pass | pass | |
| Swap a shot for a better take | pass | pass | pass | pass | pass | pass | A shorter take makes the clip shorter |

## Time

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2x, slow motion, exactly 1.5x, last 10 seconds, several clips | pass | pass | pass | pass | pass | pass | At 1.5x the end of a clip can fall between two frames, which shows nowhere |
| Play backwards | pass | pass | pass | pass | pass | pass | Clip > Speed > Reverse |
| Split a clip that plays backwards | pass | pass | pass | pass | pass | pass | Wrong halves on 3588a2a, fixed on d40892f |
| Hold a picture, speed up partway | pass | pass | pass | pass | pass | pass | Add Freeze Frame; speed up partway by splitting |

## Picture

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Straighten a sideways clip | n.a. | pass | pass | n.a. | pass | pass | A phone video with a rotation mark is upright by itself |
| Keep the sound and show other pictures | pass | pass | pass | pass | pass | - | Drag the picture to V2, the storyline closes up |
| Crop | pass | pass | pass | pass | pass | pass | Clip > Effects > Transform; leaves a black border |
| Brighten, match the look of two shots | pass | pass | pass | pass | pass | pass | Clip > Effects > Match Color to Previous Clip and White Balance |
| Black and white | pass | pass | pass | pass | pass | pass | Clip > Effects > Looks > Black and White, with an amount |
| Picture in picture | part | pass | pass | pass | pass | pass | Drag to V2, then Scale and Position, which are typed as numbers |
| Blur | pass | pass | pass | pass | pass | pass | |
| Steady a shaky shot | pass | pass | - | - | pass | - | Stabilization is stored; the test shots do not shake, so the result was not judged |

## Sound

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Add music | pass | pass | pass | pass | pass | pass | Goes under the film |
| Cut the music to the film's length | pass | pass | pass | pass | pass | pass | Clip > End with Film, with a fade of 2 s |
| Lower the music under speech | part | pass | pass | pass | pass | pass | Audio Ducking is set on the voice, its tooltip says so; music and film are 6 dB lower meanwhile |
| Silence the camera sound | pass | pass | pass | pass | pass | pass | Mute |
| Volume, fade out at the end | pass | pass | pass | pass | pass | pass | No effect on f88d439, fixed by the engine rework |
| Voice and music at the same time | pass | pass | pass | pass | pass | pass | The second sound gets a track of its own |
| Record a voice-over | pass | - | - | - | - | - | File > Record Voice-Over; nothing was recorded for this test |

## Software demonstrations

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Show an application without talking | pass | pass | pass | pass | pass | pass | Entire screen, window and area; typed text is in no file (`Tests/EndToEnd/record.sh`) |
| Show an application and talk | pass | pass | pass | pass | pass | pass | Voice and computer sound have tracks of their own; J39 |
| Record silently, speak the commentary afterwards | pass | pass | pass | pass | pass | - | The film plays while one speaks |
| Cut a slip of the tongue out of the commentary | pass | pass | pass | pass | pass | - | View > Transcript: select the words, Delete; picture and all sounds go along |
| Shorten all pauses, keep the best of several attempts | pass | pass | pass | pass | pass | - | Speech menu; the dialog says how much shorter the film gets. Attempts are only marked, never cut unasked |
| Find the place where something is said | pass | pass | pass | n.a. | n.a. | n.a. | Search field of the transcript; in the library media is found by its words |
| Subtitles for a spoken film | pass | pass | pass | pass | pass | - | Subtitles from Speech; the words are a machine's and need reading |
| Cut the waiting, zoom to a button, cover something private | pass | pass | pass | pass | pass | pass | Clip > Shorten Waiting, Zoom to Area, Zoom to Clicks, Hide Area; by hand I, O and Timeline > Ripple Delete Range |

## Titles and transitions

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Opening title | pass | pass | pass | pass | pass | pass | A second title at the same time gets a track of its own |
| Name of a person | pass | pass | pass | pass | pass | pass | Lower Third puts the name at the lower left on a band |
| Rolling credits | pass | pass | pass | pass | pass | pass | |
| Dissolve or wipe between two clips | pass | pass | pass | pass | pass | pass | J16 when a title is selected; lengths are right |
| The same transition everywhere | pass | pass | pass | pass | pass | pass | "At all cuts of the film" in the transition picker |
| Fade to black | pass | pass | pass | pass | pass | pass | |

## Photos

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Slide show with music | pass | pass | pass | pass | pass | pass | Shift click and Return adds all photos in order |
| Pan and zoom | pass | pass | pass | pass | pass | pass | For several photos at once; the picture covers the frame, measured in the film |
| Change how long every photo stays | pass | pass | pass | pass | pass | pass | Clip > Duration for all selected photos |

## Finish

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| For the web, 720p | pass | pass | pass | n.a. | n.a. | pass | Size, rate and length are right |
| For a phone held upright | pass | pass | pass | pass | pass | pass | Frame Size in the project's inspector page; Clip > Spatial Conform |
| Sound only | pass | pass | pass | n.a. | n.a. | pass | Written as .m4a |
| Chapters | part | pass | pass | pass | pass | pass | One marker at 4 s gives "Beginning" and its own chapter; behind More Settings |
| Watermark | part | pass | - | n.a. | n.a. | pass | Behind More Settings; the viewer does not show it |
| One frame as a picture | pass | pass | pass | n.a. | n.a. | pass | Export for Still Image, the frame at the playhead |
| Subtitles | pass | pass | pass | pass | pass | pass | A slim row above the ruler shows them; click, Delete and double click work there |
| Play the result, find it on disk | pass | - | - | n.a. | n.a. | n.a. | Buttons offered when the export ends, not pressed here |
| Upload to YouTube | pass | part | pass | n.a. | n.a. | pass | Only against the stand-in server of the tests: sign-in, upload, link, a cut connection. Never tried with Google itself, which needs the user's own client ID |
| Record and stream live to YouTube | pass | part | pass | n.a. | n.a. | pass | Only against the stand-ins of the tests (API and RTMP server on this computer): key and channel, refusal before the countdown, a server that stalls, cuts and comes back, the report. Never tried with YouTube itself |

## Trouble

| Journey | Find | Do | See | Undo | Keep | Export | Finding |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Media moved | pass | pass | pass | n.a. | pass | pass | Locate Folder found all four files and left out a cache with the same names |
| One file missing | pass | pass | pass | n.a. | pass | pass | The clip is marked, the viewer names the file, the export refuses and names it |
| Disk full during export | n.a. | pass | pass | n.a. | n.a. | pass | Said before it begins, nothing is written |
| Disk full while saving | n.a. | pass | pass | n.a. | pass | n.a. | Clear message, the old file is untouched, saving works once there is room |
| Cancel an export | pass | pass | pass | n.a. | n.a. | pass | Nothing is left behind |
| Close with unsaved work | pass | pass | pass | n.a. | pass | n.a. | |
| Undo thirty steps and redo them | pass | pass | pass | pass | pass | - | 30 edits of 22 kinds with the mouse, and thousands at random (`t_Soak_Editing`); the saved project is the same before and after. J41 |
| Crash and recover | pass | pass | pass | n.a. | pass | n.a. | kill -9 with one and with two projects |
| Move the project to another machine | pass | pass | pass | n.a. | pass | pass | The archive opened from another folder with the originals gone |

# Findings

The most severe first. "Owner" is the area that would fix it.

## Loses work

**J1. Saving on a full disk crashes and takes the project file away.** Owner: model/document.
Steps: open a project on a disk without free space, change it, press Save. The application ends with a segmentation
fault. `film.veproject` is gone, only `film~.veproject` with the old state is left. The recovery record brings the work
back at the next start, if the home folder had room for it. Seen twice, second time in the debugger:
`-[NSDocument saveToURL:ofType:forSaveOperation:...]` calls `presentError:` with an error that was never set, after it
had renamed the old file. Cause on our side: `Controllers/VideoDocument.m` `-writeToURL:ofType:error:` and
`Model/VEProject.m:289` return NO without making sure that `*error` is set.
Fix: always set `*error` when writing fails, and override the safe write so that the file is written under another name
and renamed over the old one only when complete; put the old file back otherwise. Test with a small memory disk.
Status 2026-12-23: fixed, tried on a full disk.

**J2. Archive Project always crashes, and its archive would not open elsewhere.** Owner: panels/import.
Steps: open a saved project, File > Archive Project, Save. Segmentation fault and no archive; of unsaved work in
any open project only the recovery record is left. Seen twice. Cause:
`Workers/VEArchiveWriter.m:36-38` keeps project, project URL and archive URL
without retaining them; the worker thread uses the freed URL at line 192. From reading, three more: standard output of
the zip program is never read, so many files block it for ever (`waitUntilExit` before reading); files that cannot be
copied are skipped without a word because nobody sets the progress handler; the project file inside still names the old
absolute paths. The last one was tried with a folder laid out like the archive: every file is reported missing although
it lies beside the project.
Fix: retain (and release) the three, pass a quiet flag to zip, report what is missing, and when a file is not at its
place look for its name beside the project file before asking.
Status 2026-12-23: fixed, tried.

**J3. Relinking can choose a cache file instead of the film.** Owner: panels/import.
Steps: move the media folder, open the project, Locate Folder, go to the home folder, select the folder, Open. The file
dialog hands over the parent folder (see J17), and the search takes the first entry of the right name anywhere below:
`beach.mp4` was linked to `Library/ApplicationSupport/VideoEdit/WaveformCache/beach.mp4`. The viewer goes black, saving
keeps the wrong path, and since that path exists the project never asks again. Cause:
`Panels/VERelinkDialog.m:155-187` (`matchesForAssets:inFolder:`) takes any entry, folders included.
Fix: leave out folders, hidden files, `Library` and our own caches; compare kind and length of the media with the asset;
prefer the shallowest match. Add a command to relink later.
Status 2026-12-23: fixed, tried with a folder that holds a cache with the same names.

**J4. An export overwrites a finished film without asking, and cancel or a full disk leaves a broken one.** Owner:
panels/import. Steps: export twice from one project; or export and press Cancel; or export to a disk with 600 kB. The
earlier film is gone in each case. After Cancel a 16 s piece of the 20 s film stays under its name, and the message says
"Nothing was written". On the full disk the message is "The exporter exited with status 1" and the partial file fills
the disk. Cause: `Engine/VEExportTask.m` lets the encoder write to the final name; `Panels/ExportPanel.m` never checks
whether the file exists. Fixed on wip-panels according to its commit cda125b; not tried here.
Status 2026-12-23: fixed; cancel and a full disk were tried.

## Wrong film

**J5. Exported titles show the word INVALID, and subtitles are missing.** Owner: engine.
Steps: add a title, export. Instead of the title the picture shows INVALID in large letters. Import subtitles, export:
no subtitles. The preview is right, so nobody notices before the film is shown. Cause:
`Engine/VEMLTEngine.m` `+exportXMLStringForProject:...` releases its engine after writing the graph, and `-dealloc`
deletes the folder with the title pictures, the subtitle file and the maps of the random dissolve before the encoder
starts.
Fix: the files must belong to the export and go away when it ends. A fix of that kind is on wip-engine (read, not run);
an end-to-end test should export a title and look for it in the picture.
Status 2026-12-23: fixed, both are in the exported picture.

**J6. Only one track is heard: music silences the film.** Owner: engine.
Steps: a film with sound on V1, music on A1, export. Measured: music (220 Hz) at -6 dB, the film's 440 Hz tone at -100
dB, for the whole length of the music. The same with speech on V2 and music on A1. Everything built on two sounds
(music under speech, ducking, voice-over) fails with it. Cause: `Engine/VEMLTEngine.m`, end of
`-buildGraph` (tracks are connected at about line 1465, pictures at 1260): only a picture transition is planted for each
track, never one for the sound, and without one the media library passes on the topmost sound only. The preview uses the
same graph.
Fix, tried with the command line renderer, both tones then come out at -6 dB: for each slot plant a `mix` transition
with `a_track` 0, `b_track` slot, `always_active` 1 and `sum` 1. Test: two tones on two tracks.
Status 2026-12-23: fixed, measured.

**J7. One missing or unreadable file makes the whole film black.** Owner: engine.
Steps: rename one of three videos, open the project, Ignore All. The viewer is black everywhere, the length is 0, Play
does nothing, export fails with a long path cut off in the message. Neither the library nor the timeline marks the clip.
Cause: the engine gives up on the graph at the first file it cannot open; `-[TimelineController syncEngineWithTimeline]`
(line 82) only logs the error.
Fix: put a coloured picture with the file name in the clip's place for the preview, mark the clip, name the file and
offer to find it; let only the export refuse.
Status 2026-12-23: fixed, tried.

**J8. Pasting a clip into another project breaks that project's film.** Owner: model/document.
Steps: copy a clip, bring another project to the front, Paste. A clip named "?" appears, the viewer goes black for the
whole film ("references unknown asset" in the log). It is saved and recovered like that. Cause:
`Commands/VETimelinePasteboard.m` copies the clip but not its media; the paste does not look whether the project has it.
Fix: put the assets on the pasteboard and add those that are missing, in the same undo step.
Status 2026-12-23: fixed, tried.

**J9. Scrolling the inspector changes the clip.** Owner: inspector.
Steps: select a clip, turn the wheel over the inspector. When a slider comes under the pointer it moves: opacity went
from 1.0 to 0.6 and stayed there unnoticed. Being fixed on wip-inspector (`VEInspectorRow.m`), not tried here.
Status 2026-12-23: fixed, tried.

**J10. A double click or Return on music puts it on the storyline after the last shot.** Owner: panels/import.
The film gets 40 s of black with music at its end instead of music under it. Titles, photos and sound have the rule
"where it belongs", and the viewer's Add button follows it. Cause:
`Controllers/MainWindowController.m:479` `mediaBrowserDidRequestAddToTimeline:` does not look at the kind of media. It
also gives the in and out points of the first file to every selected one, so a 5 s video after a 6 s one became 6 s
long. Fix: use the same code as the Add button, one asset at a time.
Status 2026-12-23: fixed, tried.

**J11. Deleting or moving a shot leaves music, titles and overlays where they were.** Owner: model/document.
Steps: shots of 3 and 6 s, a picture on V2 over the second one, delete the first. The picture stays at 4 s and is now
over something else. Trim, speed and Ripple Delete take the other tracks along, Delete, reorder, insert and paste do
not. Cause: `Commands/VEEditingCommands.m`, `VERemoveClipsCommand` (line 373) does not call `RippleOtherTracks` (line
37). Fix: let Delete on the storyline behave as Ripple Delete, and tie overlays to the shot below them on a move.
Status 2026-12-23: fixed, tried.

**J12. A clip can be made longer than its media.** Owner: model/document.
Steps: drag the end of a 5 s video to the right: it becomes 6.27 s long, and the last picture stands still without
sound. The same with Match Durations and with Replace Media when the new take is shorter (a 4 s video in a 5 s place).
Cause: `Commands/VEEditingCommands.m:512` `VETrimClipCommand` does not know the length of the asset; also
`Controllers/TimelineController.m:1342`. Fix: hand the length of the media to the commands and stop there; photos and
titles have no limit.
Status 2026-12-23: fixed, tried.

**J13. What was cut from the start of a clip cannot be pulled out again.** Owner: model/document.
Steps: use 1 s to 5 s of a shot, drag its left edge to the left. Nothing happens; only undo helps. The right edge works.
Cause: `VETrimClipCommand` (line 512 and after) refuses or ignores a start before the present one, although
`source-in` is above zero; on the storyline the first clip has no room to the left on screen either. Fix: allow it down
to `source-in` 0 and move what follows.
Status 2026-12-23: fixed, tried.

**J14. Two sounds at the same time on one track: one swallows the other.** Owner: engine, menus/timeline.
Steps: music on A1 from 0, add speech with the playhead at 0. Both are drawn on top of each other, only the later one is
heard; the music comes back when the speech ends. Cause: the same as J6 for the layers made by
`Engine/VEMLTEngine.m:1198`; besides, adding should choose or make a free sound track instead of covering a clip.
Status 2026-12-23: fixed for adding, dropping, pasting and recording.

**J15. Chapters and watermark do not work.** Owner: panels/import, engine.
Chapters: no chapter in the exported file; `Engine/VEExportTask.m` `xmlStringWithChapters:` writes properties that
nothing reads. Watermark "My Club", bottom right: the word "text" appears small at the top left; line 365 sets
`string` and `rect`, but the filter reads `argument` and `geometry` (`x/y:wxh:opacity`), and the image watermark sets
`input` where `resource` is read. wip-panels says that it fixes chapters; the text watermark should be checked there.
Status 2026-12-23: the watermark is fixed; chapters are written at the wrong time, see J35.

**J16. A transition lands on the selected title instead of the cut.** Owner: menus/timeline.
Steps: put the playhead near a cut while a title is still selected (it is, after editing it), Transition, OK. The title
fades in, the cut stays hard. With nothing selected the dissolve goes to the cut nearest to the playhead, as expected.
Cause: `Controllers/TimelineController.m` `boundaryForNewTransitionClip` looks at the selection first. Fix: only a
selected storyline clip counts, and the picker names the two clips it will join.
Status 2026-12-23: not tried again.

## Cannot find or cannot do

**J17. The file dialog hands over the wrong folder and cannot take several files from its list.** Owner: panels/import.
Select folder `Sub`, Open: the parent folder is imported, once the whole home folder with its icons and caches. In the
list view neither shift nor control click selects a second file; the column view can. The fault is in the desktop's own
file dialog, our settings are right. Fix there; until then ask "Import 312 files from Trip?" and leave out `Library` and
hidden folders.
Status 2026-12-23: open; it is the file dialog of the desktop.

**J18. An import shows no sign of life and drops what comes meanwhile.** Owner: panels/import.
30 to 60 s without a word for a full folder; a second import during that time is thrown away
(`Workers/VEImportQueue.m:97`, reading only). Fixed on wip-panels according to its commits; not tried here.
Status 2026-12-23: fixed, tried.

**J19. Dragging media from the library to the timeline does nothing.** Owner: panels/import.
It is the first thing everyone tries. `Views/VEMediaBrowserView.m` `-mouseDragged` fills the pasteboard, but the drag
itself is switched off with the note that it crashes the display server backend. The timeline can receive drops. Fix the
crash, or track the mouse in the window and drop by hand.
Status 2026-12-23: fixed. Media goes from the library, and files from another application, onto the timeline, the empty
timeline and the picture in the viewer; a file that is new gets into the library in the same step.

**J20. The same transition on all cuts is not possible.** Owner: menus/timeline.
Select All, Transition, OK: only one cut gets it, without a word. Fix: with several clips selected, apply it to every
cut between them in one undo step.
Status 2026-12-23: fixed, tried.

**J21. A new shot always goes to the end of the film.** Owner: menus/timeline.
Even with the playhead between two shots. It then has to be dragged back over everything. Fix: Add inserts at the cut
nearest to the playhead, or offer Insert and Append.
Status 2026-12-23: fixed, tried.

**J22. Dragging several selected clips moves only the one under the pointer.** Owner: menus/timeline.
`Views/VETimelineView.m:1223` `finishMoveDrag` sends one clip.
Status 2026-12-23: fixed, tried.

**J23. Nothing cuts the music to the film.** Owner: menus/timeline.
Long music makes the film longer with a black end, and nothing says so. Fix: a command "End with Film", with a fade, or
a question at export.
Status 2026-12-23: fixed, tried.

**J24. Ducking is at the bottom of the inspector and has to be set on the speech.** Owner: inspector.
People set it on the music, which lowers the speech. Fix: one row on the music clip, "Lower under speech".
Status 2026-12-23: explained by the tooltip, still set on the voice.

**J25. A voice-over is behind Record, which starts with Entire Screen and No Sound.** Owner: panels/import.
Fix: a menu item Record Voice-Over that starts at the playhead with the microphone chosen.
Status 2026-12-23: there is File > Record Voice-Over; not recorded in a test.

**J26. Credits do not roll.** Owner: panels/import, engine.
The style Opening Credits speaks of scrolling, but the text is a single line, the motions are zoom and pan only, and
`animationDuration` is read by the panel and by nothing in the engine.
Status 2026-12-23: fixed, tried.

**J27. The length of all photos is hard to change.** Owner: inspector, menus/timeline.
The project's Img Duration counts only for photos added later and does not say so. Set one photo, select all, Match
Durations does work, but it must be found, and it would also change the videos. Fix: a duration field that works for
several selected clips.
Status 2026-12-23: fixed, tried.

**J28. The shape of the film cannot be seen or changed.** Owner: inspector, model/document.
An upright film is only possible by choosing the template when the project is made; the viewer shows no frame around an
empty one, and there is no setting later. Fix: frame size and rate in the project's inspector page.
Status 2026-12-23: fixed. Frame Size and Frame Rate in the project's inspector page; Clip > Spatial Conform fills the
frame with a clip of another shape.

## Awkward

**J29. After Add the viewer still shows the library clip** with Set In and Set Out, while Play plays the film; the right
part of the seek bar is a black block (`Controllers/ViewerController.m` `relayoutStage` does not redraw its root view),
and the seek knob stays at 0 when the playhead is set in the ruler. Owner: menus/timeline.
Status 2026-12-23: fixed, tried.

**J30. A new title is not there at first.** It starts at the playhead and fades in, so the viewer shows no title after
Done, and its 80 percent black covers the film. Changed on wip-panels. Owner: panels/import.
Status 2026-12-23: fixed, tried.

**J31. Trimming and moving show too little.** While an edge is dragged the clip disappears; there is no time, no picture
of the cut and no pointer shape; a move shows no insertion mark. Cuts do not fall on frames (2.02 s, 4.016 s). Owner:
menus/timeline.
Status 2026-12-23: fixed, the picture at the edge in the viewer included.

**J32. Undo of an import leaves the files in the library view** until something else redraws it
(`Controllers/TimelineController.m` `refreshAfterModelChange:` does not tell the library). Owner: model/document.
Status 2026-12-23: fixed, tried.

**J34. The title style Lower Third is no lower third.** Owner: panels/import. Status 2026-12-23: fixed, tried.
Steps: Title, style Lower Third, type a name, Done, export. The name stands small in the middle of the picture and its
background darkens the whole frame. The Title Editor shows its preview on black, so nobody sees it before. Fix: the name
at the lower left on a band, and the picture under the title in the preview.

**J35. Chapters begin too early.** Owner: panels/import. Status 2026-12-23: fixed, a chapter "Beginning" goes first and
the option is on for markers with names (`t_Workers_ExportFinisher`, `t_Controllers_ExportRun`).
Steps: 10 s of film, one marker "The Dog" at 4 s, export with Include Chapter Markers. The file has one chapter from 0 to
6 s. The file format lets chapters begin only at 0, so everything moves forward by the time of the first marker. Fix: a
chapter at 0 when the first marker is later (`Workers/VEExportFinisher.m` `+chapterMetadataForMarkers:duration:`). The
option is off, and behind More Settings, even when the film has markers with names.

**J36. Pan and Zoom shows a black edge** for a photo of 4:3 in a film of 16:9. Owner: engine.
Status 2026-12-23: fixed.

**J37. Looks have no Black and White.** Owner: inspector.
Status 2026-12-23: fixed. Eight looks, each with an amount; a new one takes the place of the old.

**J38. Found and fixed in the second round.** Owner: menus/timeline.

- After an undo that made the film shorter the playhead stayed behind its end.
- A click on one of several selected clips left all selected, and Delete took them all.
- A title over another title lay on the same track, where the first could not be reached.
- The settings of an effect from the Clip menu were out of sight in the inspector.
- Ignore All in the list of missing media seemed to do nothing.
- With many tracks the ruler was out of sight, and playback jumped back to the topmost track.

**J33. Smaller things.** Owner: menus/timeline unless said otherwise.

- The track names and their M and S buttons vanish when the timeline is scrolled sideways, until the next redraw.
- Zoom to Fit All leaves the end of the film outside (`Views/VETimelineView.m:407` counts the header as room).
- One new marker takes two undo steps, the first only takes its name away (`TimelineController.m:752-818`).
- A deleted clip stays in the inspector (inspector). Fixed.
- With several clips selected the inspector draws two pages over each other (inspector).
- Save pressed twice on a new project opens a second Save sheet (model/document).
- Escape does not close our error panel (panels/import).
- The error panel cuts off a long first line, as in J7 (panels/import).
- The preview plays about 10 pictures a second (`ViewerController.m` `playTick:`) (engine).
- The GOP Size slider counts seconds and means nothing to its audience (panels/import).

**J39. A microphone that a test can use is a private sound server's.** The journeys with a voice were done with tones
and flashes, never with a person at a real microphone; the choice of names and the level of real devices has to be
looked at once by the owner. Owner: recording.

**J40. Cutting a piece out of all tracks by hand takes many steps.** Owner: menus/timeline. Status 2026-12-23: fixed,
tried (`t_Commands_Range`, `t_Controllers_Range`, `t_Controllers_UndoAudit`, `t_Soak_Editing`). It took Select All, Split
at both ends, selecting the pieces in between and Delete. Now I and O mark a range in the timeline, and Timeline > Ripple
Delete Range takes it out of all tracks with its subtitles and markers; Lift Range leaves the gap, black on the
storyline. Either is one step for Undo.

**J41. A title moves back when edits are redone.** Owner: timeline. Status 2026-12-23: fixed, tried
(`t_Commands_MultiTrack`, `t_Soak_Editing`).
Steps: add a title, delete a clip before it with Ripple Delete, undo both, redo both. The title stood where it was added
and not where the deletion had moved it.

**J42. Show in Folder shows the top of the disk.** Owner: panels/import. Status 2026-12-23: fixed, tried
(`t_Controllers_ExportRun`, `t_Controllers_ArchivePanel`). The folder of the film opens and the film is selected.

**J43. A finished export hides behind the film one works on.** Owner: panels/import. Status 2026-12-23: fixed, tried
(`t_Controllers_ExportRun`). Its window comes to the front and leaves the keyboard where it is.
