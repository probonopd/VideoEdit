# Production plan

Status: phase 0 done, phases 1 and 2 under way (2026-12-22). Goal: a person who has cut a few home films in another editor sits
down at VideoEdit, finds what they need without a manual, never loses work, and exports a film that looks and sounds
like what they previewed.

`SPEC.md` says what the application does, `PLAN.md` how it is built, `AGENTS.md` how to build and test it. This file
says how it gets good enough to give to strangers. It is written to be run in cloud sessions, one phase at a time;
section 9 has the text to start one.

The findings in section 2 come from reading the source. The application was not built or run for this survey, so
phase 0 confirms each of them in the running application first.

## 1. Who it is for

People who have a film to make, not a career in it: holidays, school, a club, a small business, a video channel. They
have used a consumer or semi-professional editor and expect the same things to be in the obvious places. They know
"clip", "trim", "transition" and "slow motion". They do not know "timewarp", "keyframe interpolation" or "bitrate".

The feel is a classic desktop application of 2005 to 2012: one window, a menu bar that lists everything the
application can do, a small toolbar, an inspector, sheets and real dialogs, solid-looking controls drawn by the theme.
No hamburger menus, no hidden gestures, no flat icon puzzles.

Rules for every feature, label and dialog:

1. **Four ways in.** Anything done to a clip is in the menu bar, in the clip's context menu and in the inspector, and
   has a visible sign on the clip when it is set. Frequent ones also get a key.
2. **The menu bar is the index.** A user who reads all menus once has seen every feature. What cannot apply now is
   disabled, not hidden, and its tooltip or a message says what to select first.
3. **Common values are one click, exact values are typed.** 2x is a menu item; 1.73x is a number field. A slider is
   never the only way to set a number.
4. **Direct manipulation first.** What can be dragged shows a cursor and a live value while it is dragged.
5. **Every edit is one undo step** with a plain name ("Undo Change Speed"), and marks the project edited.
6. **Proper term as the label, plain explanation in the tooltip.** Every control has a tooltip.
7. **Nothing fails silently.** A setting that has no effect in the export is a bug, also when a log line says so.
8. **Advanced things are one step away**, in a closed disclosure section, never in front of the simple ones.
9. No toolkit, platform or other product names in anything the user reads.

## 2. What the survey found

### 2.1 The example: playing a clip at 2x

The feature exists, but only in the inspector: a slider named Speed, then an unrelated row, then a popup labeled only
"Preset" that holds 2x. There is no Speed command in the menu bar or in the clip's context menu, and the inspector has
no speed control when several clips are selected. A search of the menus, which is what people do, finds nothing. Many
other clip settings are in the same position, so this is a pattern to fix, not one missing menu item.

### 2.2 Editing bugs seen on the way

| # | Finding | Where | Effect |
| --- | --- | --- | --- |
| B1 | The Volume, Opacity and Speed sliders write the value into the clip before running the command, and the command records the old value when it runs. | `InspectorController.m` `-sliderChanged:`, `VEClipScalarCommand` | Undo restores the new value: it does nothing. |
| B2 | The four fade sliders, Set In Point, Set Out Point and Match Duration of a multiple selection, and speed, volume and opacity keyframes write to the model without a command. | `InspectorController.m` | Not undoable; the project is not marked edited, so it can be closed without a save prompt; not in crash recovery. |
| B3 | Speed keyframes use the filter `avfilter.video.speed`, which is not among the filters of the FFmpeg installed here. The engine logs a warning and goes on. | `VEMLTEngine.m`, speed ramping | A visible feature that very likely does nothing, while also switching off the clip's constant speed. |
| B4 | The speed slider does not refresh the timeline as the preset popup does, and only sets a property on the existing producer. | `-sliderChanged:`, `-updateSpeed:onClipWithID:` | The timeline shows the old length and the preview may keep the old speed. |
| B5 | Nothing sets pitch compensation for changed speed. | `VEMLTEngine.m` | Voices at 2x sound high, in slow motion low, with no choice offered. |
| B6 | The sound fades (Fade In, Fade Out) are not part of the project file, of recovery or of a copied clip. | `VEClip.m` | Fades are gone after save and reopen, duplicate or split. |
| B7 | A volume or opacity of 0 is read back as 1. | `VEClip.m` | A silenced clip is loud again when the project is reopened. |
| B8 | Adding a video effect, a look or a sound effect, and changing a sound effect, bypasses the command stack. | `InspectorController.m` | As B2. |
| B9 | The inspector has no way to remove an effect. | `InspectorController.m` | An effect added by mistake stays; undo did not help (B8). |
| B10 | Match Durations ignores the speed of a clip. | `TimelineController.m` | Clips at 2x end up with the wrong length. |
| B11 | Almost every menu item is always enabled. | `AppDelegate.m` `-validateMenuItem:` | Choosing one that cannot apply silently does nothing. |

### 2.3 Structure

- There is no Clip menu and no Help menu. Clip, track, playhead, multicamera and zoom commands share one very long
  Timeline menu.
- The toolbar spends two places on Mute All and Solo All and has none for Split, Speed, Music or Export.
- `InspectorController.m` builds one long scrolling column in one method of over 700 lines. Common and rare settings
  have the same weight, and it has only two tooltips.
- Several engine filters are skipped with only a log warning when they are missing, so an unknown number of effects
  may be in the state of B3. `PLAN.md` marks all of them done.
- `README.md` is a feature list with keys rather than help, and `SPEC.mdx` is a diverging copy of `SPEC.md`.
- `AGENTS.md` records a crash on closing an edited document that is not yet reproduced.

## 3. Method: journeys, not features

A feature is done when a person finds it and it survives to the exported file. So everything is exercised through
journeys: a task in a user's words, done in the running application through the real interface.

Each journey records:

1. **Find it.** From the task's words alone, before reading source: which menu, click or control would someone try
   first, second, third? The place actually needed must be among the first two. If not, that is a finding, even when
   the feature works.
2. **Do it** with real mouse and key events. Count steps; note every moment the screen does not say what happened.
3. **See it** in the timeline, the inspector and the viewer.
4. **Undo and redo it.** The model is identical after each.
5. **Keep it.** Save, close, reopen; and once with a `kill -9` and recovery.
6. **Export it** and measure the file: duration, picture, sound.

A step that fails becomes a red test, then a fix. The results live in `JOURNEYS.md`, one row per journey with pass or
fail for each of the six, the finding, and the commit that fixed it.

### 3.1 The journeys

| Group | Journeys |
| --- | --- |
| Start | First launch with nothing; import a folder of phone videos (upright, mixed frame rates and sizes); import something broken or unsupported; continue yesterday's film |
| Rough cut | Use only the good part of a shot; put a shot between two others; remove the middle of a shot; reorder; swap a shot for a better take |
| Time | **Play a clip at 2x**; slow motion; exactly 1.5x; make this clip last 10 seconds; several clips at once; play backwards; hold a picture; speed up partway through |
| Picture | Straighten a sideways clip; crop black bars; brighten; match two shots; black and white; picture in picture; blur; steady a shaky shot |
| Sound | Add music and cut it to the film's length; lower the music under speech; silence the camera sound; keep the sound and show other pictures; fade out at the end; even out loud and quiet clips; record a voice-over |
| Titles and transitions | Opening title; name of a person; rolling credits; dissolve between two clips; the same transition everywhere; fade to black |
| Photos | Slide show with music; pan and zoom; change how long every photo stays |
| Finish | Export for the web; for a phone held upright; small enough to mail; sound only; one frame as a picture; subtitles; play the result; find it on disk |
| Trouble | Media moved or on an unplugged disk; disk full during export; cancel an export; close with unsaved work; undo thirty steps; crash and recover; move the project to another machine |

Journeys that need a feature we do not have are findings too. They go on a list for a decision, they are not built on
the way.

### 3.2 The control ledger

Next to the journeys, one mechanical pass: `CONTROLS.md` lists every menu item, context menu item, toolbar item,
inspector row, dialog control and key. For each: does it do something, is it undoable, does it reach the export, has it
a tooltip, is it translated. Controls that do nothing are repaired or removed. No third option.

## 4. Interface direction

Proposals to confirm on screenshots at the end of phase 2, before the larger rework of phase 3.

- **Clip menu** (new): Speed (Slow 0.25x and 0.5x, Normal, Fast 2x, 4x and 8x, Custom..., Play Backwards), Freeze Frame,
  Volume (Mute, Fade In, Fade Out, Normalize), Rotate and Flip, Crop..., Effects (by category), Transition In and Out,
  Replace Media..., Split, Trim to Playhead, Label Color, Show in Inspector. The Timeline menu keeps tracks, markers,
  snapping and zoom; moving the playhead goes to a Playback menu. The context menu of a clip is the short form of the
  same menu, built from the same table so the two cannot drift apart.
- **Speed, the reference example.** Clip > Speed and the context menu; a labeled Speed row near the top of the inspector
  with popup, number field and Keep Pitch; Custom... asks for a speed or a new duration, each updating the other; a
  badge on the clip ("2x") that opens the choices when clicked. It works on several clips as one undo step, and later
  clips move along. When this is right, the other clip settings follow the same model.
- **Inspector.** Sections Clip, Picture, Sound, Effects, Title, in the order people need them; the first open, the rarely
  used ones (keyframes, blend modes, gain) behind disclosure triangles that remember their state. Every number can be
  typed, every section has Reset. A multiple selection shows the same rows and applies to all.
- **Toolbar.** Import, Split, Title, Transition, Music, Speed, Export and Inspector, with labels. Mute All and Solo All
  leave the default set but stay available. Transport stays under the viewer.
- **Empty states.** An empty library, timeline and inspector each say what to do next in one sentence.
- **Feedback.** Live values while dragging, insertion marker when dropping, plain-language progress for import and export.
- **Help menu.** A short task-based guide ("Change the speed of a clip"), the list of keys, and search if the toolkit
  allows it.
- **Looks.** Theme-drawn controls only, metrics from `AppearanceMetrics.h`, correct at scale factors 1, 1.1 and 2, in
  English and German, on a 1280x800 screen.

## 5. Phases

Each phase ends with the application working, tests green, no warnings, and a short report appended to this file.
Phases are run in order; the gate decides whether the next one starts.

| Phase | Content | Gate |
| --- | --- | --- |
| 0. Ground | Build and run in the cloud container; drive it on a private display; fixture media; all existing tests run and their real results written down; B1 to B5 confirmed or struck; one local script for build and tests | Application starts, a click and a screenshot work, one clip goes through import to export |
| 1. Trust | B1 to B4 and every other edit that bypasses the command stack; an undo audit that walks all edits; every silent engine fallback turned into an error or removed; the crash on close; save and recovery | No known way to lose work; undo audit complete |
| 2. Findable | Write `JOURNEYS.md` and `CONTROLS.md` by running them; Clip, Playback and Help menus; context menu; Speed end to end as the reference, with B5; multiple selection | Every journey's place is among the first two tries; user has seen screenshots and agreed section 4 |
| 3. Pleasant | Inspector rework and split of its source file; toolbar; empty states; drag feedback; tooltips everywhere; wording pass and German | Control ledger has no open row |
| 4. Solid | Large projects, long films, odd media, slow machine, memory over hours, disk full, unplugged disks, export compared with preview | Limits in section 6 hold |
| 5. Release | In-application guide, README, packaging check, first-use trial with real people, fixes from it | Section 8 |

Phase 1 comes before the interface work on purpose: new menu items on top of an undo that does nothing would only make
the bug easier to reach.

If B3 is confirmed, the variable speed control is taken out of the interface in phase 1 and comes back only when a ramp
really renders, in preview and export, with sound in step.

## 6. What "solid" means

Targets to be measured first in phase 4 on the user's ordinary machine, and adjusted once if they turn out to be wrong:

- A one-hour project with 500 clips opens in under 5 seconds; scrolling, zooming and dragging stay fluid.
- Nothing blocks the interface for more than a quarter of a second; anything longer shows progress and can be canceled.
- Full HD H.264 plays in real time with one overlay and a title; otherwise preview quality drops before frames stall.
- Sound and picture in the export are within one frame of each other at the end of an hour.
- Two hours of scripted random editing with undo and redo: no crash, memory levels off, the project reloads identically.
- The media set covers upright phone video, variable frame rate, 10-bit and HEVC, mono, 5.1 and missing sound,
  44.1 kHz, very large photos, photos with rotation flags, zero-length and truncated files, and names with spaces,
  umlauts and quotes.

## 7. Tests that stay behind

- **Undo audit:** a table of all edits; each is executed, undone and redone, and the serialized project compared. A new
  edit without a row fails the test. Exceptions (selection, zoom, playhead) are listed in `UNDO.md` with the reason.
- **Menu audit:** every menu item has a target that answers it, a stable meaning that does not depend on its title, and
  no key used twice. Everything in the clip context menu is also in the Clip menu.
- **Render check:** every effect, title style, transition and clip setting changes the picture or sound of an exported
  file compared with the same film without it. This is the test that would have caught B3.
- **Text check:** wording rules, tooltips present, both languages complete (extends `t_Model_Translations`).
- **Journeys as scripts:** the ten most common ones extend `Tests/EndToEnd`, starting with the 2x journey: open the clip
  menu, choose 2x, check that the timeline length halves, undo, redo, export, measure the duration.
- **Soak:** random editing with a fixed seed, printed on failure.

## 8. Ready to give to strangers when

1. All journeys pass all six steps; anything not supported is absent from the interface.
2. Undo audit, menu audit and render check are green in `Tests/check.sh`.
3. No open crash and no known data loss.
4. Three to five people of the audience, who have not seen it before, finish a two-minute film with cuts, music, a title,
   one 2x clip and an export without help. Where someone gets stuck, that place is fixed and tried with someone else.
5. Someone uses it for a film of their own from beginning to end.

Items 4 and 5 need people; a cloud session prepares the task sheet and works through the notes afterwards.

## 9. Running this in a cloud session

- **One phase per session** (phases 2 and 3 may need several). A session begins by reading this file, `AGENTS.md`,
  `JOURNEYS.md` and `CONTROLS.md` when they exist, and the last report below.
- **Setup.** The stack is not built. `Library/Scripts/cloud-setup.sh` of `gershwin-developer` downloads the current
  development image and unpacks it to `/gershwin`; `gershwin <command>` then runs in it. The session needs
  `gershwin-desktop/gershwin-desktop` attached to download the release. Bind-mount the checkout to `/gershwin/work/main`
  and install the packages listed in `AGENTS.md`, "In a cloud session".
- **Skills named in `AGENTS.md`** (`driveui`, `gnustep-nsdocument-apps`) are not in this repository. Phase 0 writes the
  parts it needs into `AGENTS.md`.
- **What the cloud cannot judge:** real sound output, smoothness on real graphics, cameras, the user's own desktop and
  window manager. Such checks are collected in the report as a short list for the user.
- **Rules:** test first; each fix is its own commit; screenshots of every changed window at scale 1 and 1.1, English and
  German. Taste questions are collected and asked together at the phase's end, with screenshots, not one by one. Push
  only as the user says.
- **Parallel work:** at most a few agents, split by file ownership. `InspectorController.m`, `VETimelineView.m` and
  `AppDelegate.m` have one owner at a time.

Text to start a session:

```text
Read PRODUCTION-PLAN.md and AGENTS.md, then carry out phase N of the plan.
Work test-first, and check every change in the running application on a private
display, not only in unit tests. Keep to the phase: note other findings in
JOURNEYS.md or CONTROLS.md. Finish with the gate's result, what you could not
verify, screenshots, and a report of at most 20 lines appended to
PRODUCTION-PLAN.md.
```

## 10. Not in this plan

New large features (scopes, node-based grading, collaboration, a plug-in marketplace), another engine, and a new project
format. Everything in the non-goals of `SPEC.md` stays there. The aim is fewer, reachable, reliable features, not more.

## 11. Decisions for the user

1. Decided on 2026-12-22 with screenshots: the menu structure with Clip, Playback and Help stays as built.
2. Keep Pitch on by default when the speed changes? Proposed: yes.
3. Should rarely used features (picture-in-picture preview window, spectrum display, watermark, blend modes) stay
   visible, move behind disclosure, or go? Proposed: disclosure, unless the control ledger shows they do not work.

4. Decided on 2026-12-22: technical terms are not hidden or paraphrased. The interface uses the proper names of the
   industry and explains them in tooltips.

5. Decided on 2026-12-23: showing software on the screen, with or without a spoken commentary, is one of the main uses.
   Section 13 says what that needs.

## 12. Reports

### Phase 0, 2026-12-22

- The application builds without warnings of its own and runs on a private display; import, add, play and export pass
  end to end. `Tests/run-all.sh` builds and runs every test tool in about a minute and a half; all are green.
- Repaired on the way: the end-to-end test did not know the system's new file dialog; the proxy test was never part of
  the build and crashed on its own format string; one button had no translation.
- B1, B2 and B6 to B8 had red cases written from the source and are fixed. B3 is confirmed: MLT has no such filter.
- New finding: without the `frei0r` plugins the shape mask is skipped with only a log line. Same class as B3.

### Phase 1, 2026-12-23

- Every edit of the interface goes through undo. `t_Controllers_UndoAudit` tries over 800 of them, redo included, and
  fails when a new command or a new request of the timeline is not among them; `UNDO.md` lists what is left out and why.
- Saving to a full disk no longer destroys the project; archiving no longer crashes, shows its progress and can be
  canceled; a damaged project file is called that.
- The engine says what it cannot do. A missing file shows as such in the viewer and the timeline instead of turning the
  film black, and the export names it.
- Found on the way: music silenced the sound of the film; the renderer sometimes wrote an empty film and reported
  success; a split or duplicated clip was not the same after redo. All fixed, each with a test.

### Phase 2, 2026-12-23

- `JOURNEYS.md` holds 33 findings. The menus Clip, Playback and Help, the clip's context menu and Speed are in place;
  the first round is being repeated with the finished parts.
- Tooltips had been switched off in the application's own code. They work, and explain the terms of the industry.

## 13. Software demonstrations

Somebody records an application while using it, talks about it or not, cuts out the waiting and the mistakes, and
exports the film. This is a main use, so it is done as well as import and export, in all six steps of section 3.

Record:

- The entire screen, one window or an area drawn with the mouse; what is recorded is outlined, outside of the picture.
- VideoEdit gets out of the way: its windows hide after a countdown, and they are never in the recording. A shortcut
  that works in every application and a small control stop and pause it; how to stop is said before it starts.
- Microphones are listed by name, with a level meter before and during the recording. The sound of the computer can be
  recorded too. Each sound is a track of its own, so that the voice can be changed without the rest.
- The pointer can be left out, or shown larger. What was clicked and pressed is recorded beside the picture, not in it,
  so that it can be shown, changed or left out afterwards.
- Sound and picture stay together over an hour. A full disk, an unplugged microphone or a crash leaves a file that opens.

Keystroke captions:

- Shortcuts and named keys appear by themselves as captions while they are used, written as the menus of the desktop
  write them: the symbols of Control, Option, Shift and Command in this order, then the key, as in Shift-Command-S.
  Return, Tab, Escape, Delete, Space and the arrows have their symbols too; a modifier with a click counts as well.
- Plain typing is never recorded or shown, not even in the file beside the picture: a password must not get into a film.
- They are titles on a title track of their own, in a style made for them (keys on a rounded dark plate, lower middle),
  so each can be moved, reworded, restyled or deleted, and all of them restyled at once. The same key several times in
  a row is one caption with a count. They follow the picture when it is cut, moved or played faster.
- Clicks show as a short ring at the pointer, in a color that can be chosen, and follow trims and speed as well.

Edit and export:

- The recording lands in the film as one step to undo, voice and picture linked in time.
- Text stays readable: the project takes the frame size and rate of the first recording, and a preset for the export of
  screen recordings keeps small text sharp.
- Zoom to a part of the screen and back in a few clicks (Transform with keyframes underneath).
- Zooms can be suggested where clicks were, each to be accepted, changed or removed.
- Spotlight: everything but one part of the picture is darkened. Callouts: text with an arrow, and numbered steps.
- Waiting is found by itself (no input and no change in the picture) and offered to be cut or
  sped up; the voice can be recorded later over the finished picture (Voice-Over).
- Something private is covered with Blur or a mask on a part of the picture.

## 14. Enhance Voice

One switch that makes a spoken recording sound right: a checkbox "Enhance Voice" on the clip with the presets Light,
Medium and Strong. The stages behind it are named and explained in its tooltip and under Details, where each can be
switched off: High-Pass Filter, Noise Reduction, Expander, Leveler, Compressor, De-Esser, Loudness,
Limiter.

Built and measured on 2026-12-23 with 13 noisy recordings of three sentences at different distances (real and synthetic
voices; hiss, hum, fan, keyboard, echo, street) and 4 clean ones, FFmpeg 7.1:

| | Before | Light | Medium | Strong |
| --- | --- | --- | --- | --- |
| Difference between the loudest and the quietest sentence | 15.0 dB | 3.5 dB | 2.1 dB | 1.2 dB |
| Loudest pause | -41.7 dB | -50.0 dB | -54.4 dB | -59.2 dB |
| Likeness to the clean voice (PESQ, 1 to 4.6) | 1.89 | 2.34 | 2.37 | 2.36 |
| The same for a voice that was clean already | 4.64 | 4.40 | 4.37 | 4.28 |

The loudness is -16 LUFS as heard from two loudspeakers, the highest peak -1.5 dB, and nothing is moved or longer. Ten
minutes of mono take about 17 s of one 2.1 GHz server core, 19 s on the clock of a busy machine, which is 32 times real
time; 70 percent of it is the noise reduction. Real stereo, with different sound on both sides, takes twice that. The stages and their numbers are in `Voice/README.md` and `Voice/VoiceEnhanceChain.m`.
FFmpeg's `deesser` changed nothing that could be measured, so the De-Esser is a compressor for what lies above 5 kHz.

Decisions:

- Noise reduction is RNNoise through FFmpeg's `arnndn`. DeepFilterNet cleans better, above all keyboard noise, but
  needs about ten times the processor time in a published comparison and is another program to install.
- The sound is processed once, in the background, into a cache file that playback and export use; the original is never
  changed. MLT discards sound from FFmpeg filters that deliver blocks of their own length, so the denoiser cannot
  run inside of playback, and like this playback costs nothing, seeking is exact and slow computers can keep up.
- Until the file is ready the original is heard and the clip says so. Export waits for it, and a failure is an error, never
  a film with unprocessed sound.
- Fast: at least 20 times real time on the machine above for the usual mono recording.
- While recording (a plus, not a must): the same chain without the measured gain can run in the recording's FFmpeg. The
  untouched microphone sound is always kept as well.
- Reuse: everything that is not about VideoEdit lives in `Voice/`, a folder that another application can copy: settings,
  presets, the stages, the FFmpeg arguments, the passes, progress and cancelling, the model file with its licence, its
  own tests and a README. It uses Foundation and the `ffmpeg` program, and no class of VideoEdit and nothing of MLT. The
  clip setting, the cache, the inspector and the engine are connected to it from outside.

Still to be judged by ear: everything above is measured, and nobody has listened yet.

## 15. AI interface

An assistant that the user already has (through MCP) reads the open film and
changes it in steps that can be undone. No chat window, no AI inside. The
contract between the parts is in `Agent/DESIGN.md`.

1. Look: read the film, see frames, suggest. Changes nothing.
2. Edit: trim, split, move, speed, volume, titles, subtitles, transitions,
   markers.
3. Demonstrations: shorten waiting and pauses, zoom to clicks, keystroke
   captions, chapters, loudness.
4. The rest: effects, keyframes, Hide Area, Audio Ducking, Enhance Voice,
   frame size and rate, import, export.
5. Speech to text on the user's computer: decided, see section 16.

What can be recognized in the pictures and the sound without an AI model is
recognized by VideoEdit itself, on weak computers too: first the keyframes in
the file, then small pictures every half second where they differ, then the
frames at a cut. The assistant gets words instead of pictures of the user's
screen, and the interface can offer the same without an assistant.

## 16. Speech recognition and editing by text

What was said in a recording is shown as text beside the film, and the film
can be edited in that text. Everything happens on the user's computer.

- Never while recording. It starts when a recording has stopped, for its own
  microphone file, in the background at low priority, and waits during
  playback and export. Imported media only on request.
- In this order: transcript with jump to a word and search, subtitles from
  it, editing by text, words on the clips and marked retakes.
- The recognizer is part of VideoEdit, in `Speech/`, a folder that another
  application can copy like `Voice/`, with the source of whisper.cpp. No
  other application is needed. Models and vocabulary of the application
  Whisper are used where it is installed.
- `make speech=no` leaves the feature out; it is on by default. The upload
  to a video service is an option in the same way.

## 17. Other systems

VideoEdit is also to be built and used on systems with GNUstep that are not
Gershwin. After the features that are being built now:

1. `libSoundBackend` becomes optional: found when building, or left out with
   a build option. Without it a recording cannot take the computer's own
   sound through JACK, and the interface says so. Playback, microphone and
   everything else work the same.
2. The icons can be drawn with another SVG converter where `svgconvert` is
   not installed, with a check that they look the same.
3. No fixed paths of one system in the program, the makefiles and the tests.
4. The interface is tried without the theme of the desktop and without its
   menu bar: every dialog, the inspector, the timeline and the menus, in
   English and German, at scale 1.0 and 1.1. What only the theme provides
   gets a remedy in VideoEdit.
5. Built, tested and used on a plain system with only the packages of the
   distribution; the README lists them. If the packaged GNUstep is too old
   or built for another Objective-C runtime, the README says what is needed.

Done when all test tools and end-to-end scripts pass on such a system too.
