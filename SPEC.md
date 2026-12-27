# Specification: GNUstep Non-Linear Video Editor

## 1. Overview

Build a native GNUstep desktop video editor focused on **simplicity, direct manipulation, fast editing, and approachable media organization**, while providing a professional-quality media engine through MLT.

The application should feel like a traditional desktop media application rather than a complex professional NLE. Users should be able to import media, organize it, select portions of clips, arrange them into a project, add titles/transitions/effects, adjust audio, preview the result, and export a finished movie with minimal friction.

The implementation should use:

* **GNUstep / Objective-C** for the application and UI.
* **MLT** as the media timeline/playback/rendering engine.
* **FFmpeg**, through MLT, for media decoding and encoding.
* A native GNUstep project/document architecture.
* A custom timeline/editor view optimized for direct manipulation.

---

# 2. Design Goals

The application should prioritize:

1. **Ease of use**
2. **Direct manipulation**
3. **Fast preview and editing**
4. **Non-destructive editing**
5. **Reliable undo/redo**
6. **Simple project organization**
7. **Good performance with ordinary consumer hardware**
8. **A clean native desktop interface**
9. **Progressive disclosure of advanced functionality**
10. **Projects remaining understandable and recoverable**

It should avoid requiring users to understand concepts such as codecs, containers, filters, MLT producers, or complex track routing.

---

# 3. Core User Workflow

The primary workflow is:

```text
Create Project
     ↓
Import Media
     ↓
Browse / Preview Media
     ↓
Select Useful Portions
     ↓
Add to Timeline
     ↓
Arrange / Trim / Split
     ↓
Add Titles / Transitions / Effects
     ↓
Adjust Audio
     ↓
Preview
     ↓
Export Movie
```

The application should make this workflow possible without requiring the user to configure a timeline manually.

---

# 4. Application Layout

The main window should consist of four major areas.

```text
┌──────────────────────────────────────────────────────────────┐
│ Toolbar                                                       │
├───────────────────────┬──────────────────────────────────────┤
│                       │                                      │
│     Media Browser     │             Viewer                   │
│                       │                                      │
│  Clips / Photos /     │                                      │
│  Audio / Projects     │                                      │
│                       │                                      │
├───────────────────────┴──────────────────────────────────────┤
│                                                              │
│                         Timeline                             │
│                                                              │
│  Video ──[Clip]──[Clip]────[Clip]──────────────             │
│  Audio ──[Audio]────[Audio]────────[Audio]─────             │
│                                                              │
└──────────────────────────────────────────────────────────────┘
```

The exact arrangement may be configurable, but the default layout should remain simple.

---

# 5. Project Model

A project represents a complete editable movie.

```text
Project
 ├── Project Settings
 ├── Media Assets
 │    ├── Video
 │    ├── Audio
 │    └── Images
 │
 └── Timeline
      ├── Primary Video
      ├── Secondary Video
      ├── Audio
      ├── Titles
      └── Effects
```

The project model must be independent from MLT.

MLT should be treated as a rendering/playback backend rather than the application's authoritative data model.

---

# 6. Media Library

The media library is the user's collection of imported assets.

Each asset should provide:

* filename
* source URL/path
* duration
* dimensions
* frame rate
* audio properties
* thumbnail
* creation date when available
* media type
* file size
* metadata where available

Supported asset types:

* video
* audio
* still images

The library should display visual thumbnails for video and images.

Users should be able to:

* import files
* remove assets from the project
* rename logical project assets
* sort assets
* search assets
* preview assets
* select multiple assets
* add selected assets to the timeline

Removing an asset from the library should not silently destroy media that is already referenced by the timeline.

---

# 7. Import

Import should support:

* file chooser
* drag-and-drop
* multiple files
* directories where practical

Import should be asynchronous.

Large media files must not freeze the interface.

On import, the application should generate:

* thumbnail
* basic metadata
* waveform data for audio-containing media when appropriate

Background processing should be used for expensive analysis.

---

# 7a. Recording

Recording is made for showing software, with or without talking to it.

File > Record offers in one panel:

* an entire screen (each one when there are several), a window, an area, a
  camera or only sound
* a microphone, named as people know it, with a level meter before and
  during the recording, or none
* the computer's own sound, when a JACK server runs
* whether the pointer, clicks and keys are shown
* 30 or 60 pictures a second and a countdown

A window or an area is chosen on the screen. A window is followed when it is
moved. VideoEdit's own windows are hidden meanwhile and never in the picture;
an outline shows what is recorded, and a small control with time, level, Pause
and Stop stands where it is not in the way. Shortcuts that work in every
application pause and stop; they can be changed in the Preferences. Pauses
are cut out without a jump.

The recording lands in the media library and in the film as one undo step. An
empty film takes its size and frame rate. Voice and computer sound are files,
clips and tracks of their own, as long as the picture and in step with it.

**Keys.** Shortcuts and named keys appear as captions with the symbols of the
menus: titles on a track of their own that follow the picture when it is cut,
moved or changed in speed. Text that is typed is never written down anywhere,
not even in the file of events beside the recording, so that no password gets
into a film.

**Clicks** are shown by an effect on the clip, Click Highlights, whose color,
size and opacity can be changed and which can be removed.

**Nothing is lost.** When the disk is full, a device goes away, or FFmpeg or
VideoEdit ends, what was recorded until then is kept, the reason is said in
plain words, and unfinished recordings are offered at the next start.

File > Record Voice-Over plays the film from the playhead while the voice is
recorded, so that a commentary can be spoken afterwards. Enhance Voice, beside
the microphone in both panels, switches that on for the clip of the voice.

Clip > Zoom to Area lets a rectangle drawn in the viewer fill the frame for a
while, with ordinary Transform keyframes. Clip > Screen Recording > Hide Area puts the effect
Mosaic over a part of the picture, Hide Area from Playhead only from there
on. All of these are about the selected clips, also when the playhead is
elsewhere, so that a recording in several pieces is treated as one. After a
recording its clip is selected with the playhead at its beginning. The export
purpose Screen Recording keeps every pixel; it is proposed for a film that is
mostly made of screen recordings.

Two things VideoEdit finds by itself in a recording and offers in a list from
which single places can be left out: Clip > Zoom to Clicks enlarges the
picture where something was clicked, and Clip > Screen Recording > Shorten Waiting cuts or
speeds up the places where the picture stands still, nothing is pressed and
nobody speaks. Both are one undo step.

---

# 8. Media Preview

Selecting an asset should display it in the viewer.

The viewer must support:

* play
* pause
* frame stepping
* seek
* beginning/end
* current time display
* duration display
* volume control
* fullscreen viewing

Users should be able to establish an **in/out range** on a source clip.

For example:

```text
Source Clip
│────────────────────────────────────│
       [ IN────────────OUT ]
```

Adding the selection to the timeline should add only the selected portion.

The source media must remain untouched.

---

# 9. Timeline

The timeline is the central editing surface.

It must support:

* horizontal scrolling
* zoom
* time ruler
* clip thumbnails
* audio waveforms
* clip selection
* multiple clips
* clip movement
* trimming
* splitting
* deletion
* duplication
* snapping
* drag-and-drop
* playhead movement

The primary editing model should be deliberately simple.

---

# 10. Primary Storyline

The default timeline should have a **primary video sequence**.

Clips added normally should automatically follow one another.

For example:

```text
[ A ][ B ][ C ][ D ]
```

Dragging a clip between two clips should insert it rather than requiring the user to manually manage track gaps.

Deleting a clip should normally close the resulting gap.

This behavior should be implemented as explicit editor operations rather than relying on accidental MLT playlist behavior.

---

# 11. Additional Media

The application should support media placed above or below the primary storyline.

Examples:

```text
Video   ───────────────[ Overlay ]────────────
Main    [ Clip ][ Clip ][ Clip ][ Clip ][ Clip ]

Audio   ────[ Music ─────────────────────── ]
```

Secondary media should support:

* positioning
* trimming
* volume
* fades
* opacity
* basic compositing
* transitions where appropriate

---

# 12. Editing Operations

The following operations are mandatory.

### Selection

Users can select:

* one clip
* multiple clips
* ranges of clips

### Move

Dragging a clip moves it within the timeline.

### Trim

Dragging either edge of a clip changes its in/out point.

### Split

The playhead can split the selected clip.

```text
Before:

[────────────── A ──────────────]

After:

[────── A ─────][────── A ─────]
```

### Delete

Deleting a primary-storyline clip should close the gap.

### Duplicate

Duplicate selected clips.

### Copy/paste

Copy timeline selections and paste them at the playhead.

### Replace

Replace the media associated with a clip while preserving its editing parameters where possible.

---

# 12a. Multicamera Editing

Multiple cameras of the same moment, each on its own overlay video
track, should be synchronized automatically by matching their audio
waveforms, without the user lining up timecodes by hand.

Once synchronized, the user should be able to play the synced clips and
cut live between cameras with a single key per camera (1 for the
storyline's camera, 2 for the next track, and so on), the way a vision
mixer cuts a live broadcast, rather than trimming and splicing each
angle by hand afterward.

---

# 13. Magnetic / Automatic Timeline Behavior

The timeline should make common editing operations require minimal manual alignment.

When moving clips:

* clips should snap to nearby boundaries
* the playhead should be a snapping target
* clip edges should snap to other clip edges
* transitions should remain attached to appropriate clips
* linked audio/video should remain synchronized

Users should be able to disable snapping temporarily.

What belongs to the picture goes along with it whenever an edit makes the
storyline shorter or longer or gives it another order (trim, speed, delete,
insert, move, transitions, cutting pauses and waiting). Each thing keeps to the
moment of the picture that it began with, not to its number of seconds:

* a marker, which is a chapter of the exported film, moves with its moment;
  when that is cut out, it goes to the cut
* a subtitle lasts as long as what is left of the picture it was over, begins
  at the cut when its beginning is gone, and goes away when less than 0.1 s of
  it is left; a faster picture has shorter subtitles
* a title, an overlay or a sound keeps its length and begins at the cut when its
  first moment is gone; what lay one behind the other stays so, and the later
  one gives way
* sounds recorded together with a clip are cut where the clip is cut
* music that begins with the film and lies under several clips stays, and so
  does what lies under several clips when only the first of them is moved
* captions of shortcuts are taken out with their moment
* without any picture left, everything stays where it is

A range that is taken out of all tracks (Ripple Delete Range) also cuts what
lies there on the other tracks, and the rest moves up by the same time. Lift
Range takes the same out and moves nothing: the storyline gets a black gap
there, markers stay, and subtitles lose what they had in the range.

All of it is one step for undo. It happens in `VETimelineCommand` (markers and
subtitles, `-moveNotes:`) and `VEPictureTies` (clips); both ask `VETimeMap`.

---

# 14. Undo and Redo

Every meaningful editing operation must be undoable.

Examples:

* import
* delete
* move
* trim
* split
* volume change
* effect change
* title modification
* transition modification
* timeline ordering

Undo should operate on high-level editor commands.

Example:

```text
MoveClipCommand
TrimClipCommand
SplitClipCommand
DeleteClipCommand
SetEffectParameterCommand
```

The undo system must not depend on serializing and restoring the entire MLT graph for every operation.

---

# 15. Titles

The application should provide a collection of built-in title styles.

A title should support:

* text
* font
* size
* alignment
* position
* duration
* basic color
* basic background
* fade in/out

Titles should be editable directly through a simple inspector.

A title should appear as an editable timeline object.

---

# 16. Transitions

Provide common transitions initially:

* cut
* dissolve
* fade
* fade to/from black
* fade to/from white
* simple wipes

Transitions should be applied through direct manipulation.

Dragging a transition onto the boundary between two clips should create it.

Transition duration should be adjustable.

---

# 17. Video Effects

The application should expose a curated collection of MLT filters rather than exposing the entire MLT filter graph directly.

Initial effects should include:

* brightness
* contrast
* saturation
* color temperature
* exposure
* sharpness
* blur
* crop
* resize
* opacity
* speed

Each effect should expose human-readable controls.

Example:

```text
Brightness     ─────●────
Contrast       ──────●───
Saturation     ───●──────
```

Effects must be non-destructive.

Color grading beyond the basic adjustments above should also be
available as curated, human-readable controls, not a raw filter graph:

* three-way color correction (shadows, midtones, highlights)
* LUTs
* a small set of built-in look presets (for example vintage, vivid,
  cool-tone, warm-tone, dramatic)

Scopes (waveform, vectorscope, histogram) and node-based grading remain
out of scope for now; see Explicit Non-Goals.

---

# 18. Speed Changes

Clips should support:

* normal speed
* slow motion
* fast motion
* reverse where supported

Common speed presets should be available.

The application should preserve synchronization between linked audio and video where possible.

---

# 19. Audio

Audio should be treated as a first-class part of editing.

Each audio-bearing clip should support:

* volume
* mute
* fade in
* fade out
* basic normalization
* basic audio effects

The timeline should display audio waveforms.

Background music should be easy to add to the project.

Music should be independently movable and trim-able.

---

# 20. Audio Ducking

Provide an optional simple ducking feature.

When enabled, background audio should automatically reduce its volume while selected foreground audio is playing.

The user should only need to configure:

* amount of reduction
* optional transition duration

Advanced manual mixing should remain possible but should not dominate the interface.

---

# 21. Photos and Still Images

Still images should be usable as timeline clips.

They should support:

* duration
* crop
* scaling
* positioning
* transitions
* basic motion

A default duration should be configurable.

---

# 22. Basic Automatic Motion

Still images should optionally receive simple automatic movement.

Examples:

* slow zoom in
* slow zoom out
* pan
* pan and zoom

This should be implemented as keyframed transformations generated by the editor.

Users should be able to disable automatic motion.

---

# 23. Inspector

Selecting a timeline item should expose its properties in an inspector.

For a video clip:

```text
Clip

Start
Duration
Volume
Speed
Opacity

Video
  Crop
  Position
  Scale

Effects
  Brightness
  Contrast
  Saturation
```

The inspector should only show relevant properties.

---

# 24. Keyframes

The underlying editor should support keyframed parameters even if the initial UI exposes only a small subset.

At minimum, support keyframes for:

* volume
* opacity
* position
* scale
* rotation
* effect parameters where supported

The architecture should not assume that every parameter is constant throughout a clip.

---

# 25. Viewer

The viewer should reflect the current timeline state.

Controls:

```text
|<  <  Play  >  >|      ─────────●────────
                         00:01:32 / 00:03:47
```

The viewer should update quickly when:

* moving the playhead
* selecting clips
* changing effects
* changing transitions

Preview quality may be reduced automatically when necessary to maintain responsiveness.

---

# 26. Playback Architecture

MLT should provide:

* source playback
* timeline playback
* seeking
* frame generation
* compositing
* effects
* transitions
* audio playback
* rendering

The application should maintain a representation of the current edit and generate/update the corresponding MLT producer graph.

The UI must never block waiting for a full render.

---

# 27. Proxy Media

For demanding media, the application should optionally create proxy files.

A video needs a proxy when it plays or scrubs badly on this computer. That
is measured, not guessed from its size: a second of the video is decoded
and the processor time counted, and the distance of its keyframes is read.
A video that cannot be decoded at least twice as fast as it is shown, or
whose keyframes are more than a fifth of a second of decoding apart, gets a
proxy. Videos of 540 lines or less and videos with transparency never do.

Proxy generation happens in the background, one video at a time at low
priority. It stands still while anything is played, recorded or exported
and goes on afterwards. The media library shows which proxy is in work
and how far it is, with a Stop button. An edit never waits for a proxy:
the video is shown from its own file until its proxy is ready.

The user chooses per project (Inspector) and for new projects
(Preferences):

* Automatic: proxies are made and used
* Never: none are made or used
* Ask: once, when a video of the project plays badly, with what the
  proxies cost in time and disk space; the answer becomes the setting

A proxy shows the same picture at the same moment as its video: the
times of the pictures are kept one by one (variable frame rate), a video
that is turned by a note in its file is turned in the proxy, the shape of
the pixels and the reading of the colours stay, and the sound is that of
the original.

A proxy belongs to a file as it is (path, size, time of change). A file
that has changed has no proxy until a new one is made.

Export, still frames and what an assistant looks at always use the
original source media.

Proxies lie in the cache folder. The Inspector's Cache section tells
their size and removes them; those unused for 30 days are removed by
themselves, and the longest unused when all take more than 20 GB.

---

# 28. Rendering

Export should provide simple presets.

Examples:

* Web
* HD
* Full HD
* 4K
* device-oriented presets where useful
* custom

Advanced users may configure:

* resolution
* frame rate
* codec
* bitrate
* audio codec
* audio bitrate
* container

The default export dialog should not expose technical settings unnecessarily.

---

# 28a. Uploading to YouTube

A build option (`make youtube=no` leaves all of it out). The rules of Google
that it follows, with their dates, and the design are in `Upload/DESIGN.md`.

* File > Upload to YouTube... sends the film in front: it is exported for the
  web into a private temporary file, uploaded, and the file removed. The
  export window offers "Then Upload to YouTube..." beside the file and
  "Upload to YouTube..." after an export; these upload the file that was
  exported.
* VideoEdit carries no client ID. The user enters the one of their own Google
  Cloud project in Preferences or reads it from the file of the console;
  without it the menu item answers with a sentence that says what is missing
  and where the steps are (Help > How Do I...).
* Signing in happens in the user's browser. VideoEdit listens on 127.0.0.1 on
  a random port only while it waits, with PKCE and a checked state. The
  window shows the channel; Sign Out revokes the permission at Google. The
  refresh token is in a file that only the user can read, never in the
  defaults, a project, a log or the arguments of a program.
* The window asks for title, description (chapters from the named markers can
  be inserted and seen), tags, category, visibility, whether the video is
  made for children, a thumbnail from the picture at the playhead and the
  subtitles as captions. Private is the preset. Made for children has no
  preset and must be answered. Limits are checked before the upload, each
  with a sentence that says what to change.
* Nothing is sent before the click on Upload in that window. Public asks once
  more and names the channel; Return does not publish.
* The upload is resumable and reads the file in pieces. It shows progress
  and the time left, can be cancelled, goes on by itself after a lost
  connection, and is offered again after the application was quit. At the
  end: the link, Copy Link, Open in Browser, and what YouTube makes of the
  video.
* Errors are sentences: quota used up, no channel, permission withdrawn,
  clock wrong, no network, file too large.
* An AI assistant is offered neither the upload nor the sign-in
  (`Agent/DESIGN.md`).

# 28b. Live streaming to YouTube

Part of the same build option; `Upload/DESIGN.md` has the rules and the
design.

* The Record window has a second button, Record and Stream..., for
  everything with a picture. Start Recording alone starts nothing of the
  stream: the same FFmpeg arguments, files and windows as before.
* A window asks for the way (My YouTube Channel, or a Stream Key with its
  server address), the title, the visibility (Private is chosen; Public asks
  once more and names the channel), whether the stream is made for children
  (no preset) and the quality, which is suggested with its reason. It names
  the shortcuts that stop and pause and says that everything on the screen
  is seen at once.
* The Stream Key is a secret: typed hidden, kept only on request in a file
  for the user alone, never in a log, the defaults, a project or the
  arguments of a program. Only rtmps:// addresses are accepted, and the
  server's certificate is always checked.
* Go Live connects before the countdown: the broadcast is made on YouTube
  (always with its visibility, bound to a stream of its own, starting and
  stopping with the stream), the stream is sent, and with the channel
  YouTube has to report it as arriving. What fails is a sentence with its
  reason, nothing is recorded, and nothing is left on YouTube.
* The recording comes first. The stream is a second encoding in a process
  of its own behind a buffer that is never waited for: a slow, lost or
  refused connection loses parts of the stream and is made again, and
  the recording has every frame and ends as fast as always.
* While the whole screen is streamed nothing of VideoEdit is on it. Beside
  a window or an area the small control is as it is for a recording.
* Stop ends both. Pause sends the last picture with silence, so that the
  stream does not end.
* Afterwards a report: duration, quality, interruptions with their reason,
  pictures left out, whether YouTube keeps a video, the link. A broadcast
  that a crash left live is ended at the next start; YouTube ends it by
  itself about a minute after the stream stops.
* Captions of shortcuts and click rings are not in the live stream; they
  are added to the recording as before.
* Not offered to an AI assistant.

---

# 28b. Speech and Transcript

A build option (`make speech=no` leaves all of it out; a project keeps the
corrected words when such a build saves it). Speech is recognized on the
computer itself. Neither sound nor text is sent anywhere; the network is used
only for downloading a model, after a click on a button that names its size.

* A recording is recognized by itself once it has ended and is in the film,
  if it has a microphone; Preferences can turn that off. Other media only on
  request: Timeline > Speech > Recognize Speech, for the selected clips, the
  selected media or all of the film.
* It runs in the background at low priority, never during a recording, and
  pauses while a film plays or is exported. The words appear bit by bit and
  can be used at once. After quitting it goes on where it stopped. A file is
  recognized once for each model and language, however it is cut.
* The transcript takes turns with the media library in the left pane (View >
  Transcript), because the picture and the timeline have to be seen while one
  works with the words. It shows the words in the order of the film and the
  pauses between them. A click goes there, the word that is said is marked, a
  search finds words, a double click corrects one. Words that the recognizer
  was not sure of are gray. A word that is corrected to nothing stays there
  struck through and can be brought back. Typing goes on undisturbed while
  more words arrive.
* Delete takes the selected words out of the film: Ripple Delete on all
  tracks, as with a range from In to Out, one undo step. The times of words
  are approximate, so a cut goes to the quietest picture border within a
  quarter of a second, never beyond the middle of a word that stays. The
  sound fades out and in for 0.03 s; it does not overlap.
* Shorten Pauses takes the middle out of pauses, one or all, and says before
  how much shorter the film gets. Pauses of more than 5 seconds are listed
  without a check mark, because something is often shown there.
* Where a clip is heard whose speech was not recognized there is no pause.
  Nothing is offered for cutting there; the dialogs name these clips and can
  have them recognized.
* Recognize Again replaces the words of a file with the model and language
  that are chosen now. It asks first; the old words stay until the new ones
  are complete, and the corrections go to the words nearest in time.
* Sentences that are said again soon after are marked as retakes. Keep Only
  This Take cuts the others. Nothing is ever cut unasked.
* Subtitles from Speech: at most two lines of 42 characters, one to seven
  seconds, breaks at sentences, commas and pauses. Chapters from Pauses
  suggests markers.
* The words are written on the clips when the timeline is zoomed in far
  enough, and the search of the library finds media by them.
* An assistant reads the transcript (`get_transcript`), with the times at
  which it may cut. It cannot start a recognition.
* Not promised: finding "um" and the like, which the recognizer mostly leaves
  out; moving sentences by cutting and pasting text.

---

# 29. Background Rendering

Long exports must run asynchronously.

The UI should display:

* progress
* elapsed time
* estimated remaining time where available
* output location
* cancel button

The application should remain usable while rendering.

---

# 30. Project Saving

Projects must be saved independently from source media.

A project should contain:

* timeline structure
* media references
* editing parameters
* effects
* transitions
* titles
* project settings
* metadata

It should not normally embed the original media.

The project format should be versioned.

Example:

```text
project-version = 1
```

Future versions must be able to migrate older projects where practical.

---

# 31. Media Relinking

If source files move, the application should detect missing media.

The user should be offered:

* locate missing file
* locate directory
* ignore
* relink all matching files

The application should never silently substitute unrelated media.

---

# 32. Autosave

The application should automatically maintain recovery information.

After a crash, the user should be offered the recovered project.

Autosave should not overwrite the primary project in a way that destroys the last known-good version.

---

# 33. Performance Requirements

The UI must remain responsive during:

* media import
* thumbnail generation
* waveform generation
* proxy generation
* playback
* rendering

Background work must use worker threads/processes as appropriate.

The timeline should render only visible regions.

The timeline must not instantiate one heavyweight GUI object for every clip.

A custom drawing and hit-testing system should be preferred.

---

# 34. Timeline Rendering Architecture

The timeline should conceptually operate as:

```text
EditorModel
     ↓
TimelineLayout
     ↓
VisibleObjects
     ↓
TimelineView
```

The view should ask the model what exists in the visible time range.

For example:

```text
visibleObjectsInTimeRange:
    startTime
    endTime
```

The timeline should then draw those objects.

This makes very long projects practical.

---

# 35. Document Architecture

The application should use a document-oriented design.

Conceptually:

```text
VideoDocument
 ├── Project
 ├── WindowController
 ├── MediaLibraryController
 ├── TimelineController
 ├── ViewerController
 └── InspectorController
```

The document should own the project state.

Controllers should manipulate the model through commands.

Views should not directly modify MLT objects.

---

# 36. MLT Backend

Create an abstraction layer such as:

```text
MediaEngine
```

with operations conceptually equivalent to:

```text
loadAsset
createTimeline
createClip
removeClip
moveClip
trimClip
splitClip
addFilter
removeFilter
addTransition
seek
play
pause
render
```

MLT-specific implementation should remain behind this interface wherever practical.

This keeps the editor model independent from MLT.

---

# 37. Threading

The application should distinguish between:

### Main thread

* UI
* user interaction
* model changes
* view updates

### Worker operations

* metadata extraction
* thumbnails
* waveform generation
* proxy generation
* media analysis
* rendering

The media engine should have clearly defined ownership rules so that MLT objects are not accessed unsafely from arbitrary threads.

---

# 38. Error Handling

Errors should be presented in user-oriented language.

Instead of:

```text
avformat_open_input() failed
```

display:

```text
The video could not be opened.

The file may be damaged or in an unsupported format.
```

Technical details should be available through an expandable diagnostic section.

---

# 39. File Format Strategy

The project format should be designed to be:

* versioned
* inspectable
* recoverable
* extensible
* portable

A structured format such as XML, JSON, or a custom structured document format may be used.

The format should describe the editor's own model rather than serializing an arbitrary MLT graph.

---

# 40. Extensibility

The architecture should eventually permit plugins for:

* effects
* transitions
* title templates
* export presets
* media importers
* audio processing

However, plugins are **not required for the first release**.

The initial release should prioritize a coherent built-in experience.

---

# 41. Accessibility

The UI should support:

* keyboard navigation
* keyboard shortcuts
* accessible labels
* adjustable UI sizes
* high-contrast-friendly controls
* non-mouse editing for important operations

Every core editing operation should have a keyboard equivalent.

---

# 42. Keyboard Shortcuts

Provide conventional shortcuts for:

* play/pause
* split
* delete
* undo
* redo
* copy
* paste
* select all
* deselect
* zoom timeline
* move playhead
* previous/next edit
* beginning/end of project

Shortcuts should be configurable eventually.

---

# 43. First Release Scope

The first usable release should contain:

### Media

* video import
* audio import
* image import
* thumbnails
* media preview

### Editing

* primary timeline
* multiple clips
* trim
* split
* move
* delete
* undo/redo
* snapping
* source in/out selection

### Audio

* volume
* fades
* waveforms
* background music

### Effects

* basic color adjustment
* crop
* resize
* opacity
* speed

### Transitions

* cut
* dissolve
* fades

### Titles

* basic text titles
* several templates

### Output

* common export presets
* custom export
* background rendering

### Infrastructure

* autosave
* project files
* missing-media handling
* proxy media

---

# 44. Explicit Non-Goals for Version 1

Do not initially attempt:

* scope-based or node-based color grading (waveform, vectorscope,
  histogram, node graphs); curated three-way correction and LUTs are
  wanted, see Video Effects
* professional audio mixing (busses, sends, full automation, a
  dedicated mixing console)
* elaborate motion graphics
* node-based compositing
* advanced masking
* 3D effects
* complex plugin ecosystems (the curated, plist-based effect and title
  plugin mechanism is wanted; a marketplace or code-level plugin API is
  not)
* collaborative editing
* cloud projects
* sophisticated caption/subtitle authoring (import/export of existing
  subtitle files is wanted, see Titles)

These can be added later without compromising the basic editor.

---

# 45. Success Criteria

The project should be considered successful when a new user can:

1. Create a project.
2. Import several videos.
3. Preview them.
4. Select useful portions.
5. Arrange them into a coherent sequence.
6. Trim and split clips.
7. Add background music.
8. Add a title.
9. Add transitions.
10. Make basic visual adjustments.
11. Preview the entire movie.
12. Export a finished video.

All of this should be possible **without requiring knowledge of MLT, FFmpeg, codecs, tracks, filters, or video containers**.

The underlying architecture should nevertheless be powerful enough that advanced editing functionality can be added later without replacing the project model or timeline engine.
