# PLAN.md - VideoEdit.app Implementation Plan

Implementation of SPEC.md (GNUstep non-linear video editor backed by MLT).

## Environment (verified)

- GNUstep base/gui in /System, build with clang via gnustep-make
- MLT 7.30.0 + libmlt-dev (pkg-config mlt-framework-7)
- ffmpeg, ffprobe, melt CLI available
- Tests: GNUstep ObjectTesting framework (/Local/Users/admin/.claude/skills/gnustep-red-green-tdd/SKILL.md)

## Architecture decisions (binding for all agents)

1. Objective-C only. No GCD/dispatch - NSThread / NSTimer / NSTask only.
2. Model layer (Model/, Commands/) is MLT-free and GUI-free (Foundation only).
3. Engine layer wraps MLT behind `VEMediaEngine` protocol. UI never touches
   MLT objects.
4. Preview rendering = frame-pull pipeline (seek + get_frame on demand,
   blit into NSImage). No SDL window embedding.
5. Export = serialize model to MLT XML, run `melt` as NSTask, parse progress
   from its output. Keeps UI responsive and satisfies background rendering.
6. Titles = text rendered to transparent PNG assets via AppKit; overlay clips
   reference them. No dependency on kdenlivetitle/pango modules.
7. Project persistence = versioned XML plist ("project-version"), written by
   the model itself. Autosave writes a separate recovery file.
8. Thumbnails/waveforms/metadata probing run on worker threads, each creating
   its own MLT profile+producer (never share producers across threads).
9. Timeline = single custom NSView drawing from layout queries over the model
   (visibleObjectsInTimeRange). No per-clip GUI objects.
10. UI is built programmatically (no .gorm files).
11. Every new file header:
    ```
    /*
     * Copyright (c) 2026 Simon Peter
     *
     * SPDX-License-Identifier: BSD-2-Clause
     */
    ```
12. Comments explain WHY, not WHAT. Plain hyphens, no em dashes.
13. Build must stay warning-free. All behavior covered by tests where
    testable headlessly.

## Directory layout

```
GNUmakefile            app target + test tools (wildcard compiles)
main.m                 NSApplication main
Model/                 VEProject VEMediaAsset VEClip VETrack VETimeline
                       VEEffect VETitleClip VETransitionModel VEKeyframes
Commands/              VECommandStack + concrete editing commands
Engine/                VEMediaEngine.h protocol, VEMLTEngine (graph build,
                       preview frame pull), VEMLTProbe (asset metadata),
                       VEExportTask (melt NSTask runner)
Workers/               VEImportWorker (async import queue), thumbnail +
                       waveform generation, VEBackgroundTask base
Views/                 VETimelineView VERulerView VETimelineLayout
                       VEMediaBrowserView VEViewerFrameView
Controllers/           AppDelegate VideoDocument MainWindowController
                       ViewerController InspectorController
                       MediaLibraryController TimelineController
Panels/                ExportPanel TitlePanel TransitionPicker
Resources/             icons, Info-gnustep.plist entries, title templates
Tests/                 t_*.m ObjectTesting tools mirroring source dirs
```

## Implementation state (2026-09-06)

### Phase 1-2 - Skeleton + Model [done]
- [x] GNUmakefile compiling all sources recursively into VideoEdit.app
- [x] main.m + AppDelegate with menu bar and document creation
- [x] Full model layer: VEProject, VEMediaAsset, VEClip, VETrack, VETimeline,
       VEEffect, VETransitionModel, VEKeyframes
- [x] All tests green

### Phase 6 - Main window shell [done]
- [x] MainWindowController: toolbar with Import/Title/Transition/Zoom/Snap buttons
- [x] VEMediaBrowserView (left, 248px): search, sort, multi-select, thumbnails
- [x] VEViewerFrameView (center): transport bar (Play/Seek/In-Out/FullScreen)
- [x] VETimelineView (bottom): 200px with ruler, clips, waveforms, playhead
- [x] Inspector panel (right, 260px): clip properties, effects, transitions
- [x] NSSplitView layout hierarchy

### Phase 7 - Timeline view [done]
- [x] VETimelineLayout: time<->pixel mapping, zoom, snapping
- [x] VERulerView: adaptive tick marks
- [x] VETimelineView: track rows, clip rects with thumbnails/waveforms,
       selection, playhead, visible-region-only drawing
- [x] Drag-and-drop destination (NSDraggingDestination)
- [x] Interactions: move, trim edges, split at playhead, delete, duplicate,
       copy, paste, snapping toggle, drag from browser, playhead scrubbing

### Phase 8 - Inspector and creative features [done]
- [x] InspectorController: clip properties per selection (volume, speed, opacity,
       effects, crop/scale, title fields)
- [x] Effect sliders update MLT engine in real-time (volume, opacity, speed,
       brightness, contrast, saturation, etc.)
- [x] Transitions: TransitionPicker panel, VEAddTransitionCommand, apply to
       clip boundaries via VETransitionModel
- [x] Titles: TitlePanel with text/font/color/background/fade/duration fields,
       create title clips via VEClip.titleClipWithText:
- [x] Speed presets preserved in VEClip model

### Phase 9 - Document architecture and persistence [done]
- [x] VideoDocument owns project + all controllers + command stack
- [x] Save/open versioned project plist
- [x] Autosave timer + crash-recovery prompt on launch
- [x] Missing-media detection on open via VERelinkDialog
- [x] All File menu actions wired (New/Open/Save/Save As)

### Phase 10 - Export [done]
- [x] ExportPanel: presets (Web/HD/FullHD/4K/Custom)
- [x] Background export via VEExportTask (melt NSTask)
- [x] Progress panel with cancel, elapsed, ETA
- [x] Reveal output button

### Phase 11 - Polish and verification [done]
- [x] All menu actions wired (File, Edit, Timeline, View, Window)
- [x] Timeline playback: playTick fixed to work in timeline mode
- [x] Engine sync on undo/redo (handleUndo/handleRedo call syncEngineWithTimeline)
- [x] Error messages: user-oriented, not technical
- [x] All tests green (Model, Workers, Engine suites)
- [x] DriveUI smoke test: window, all panels visible
- [x] App launches without crash and stays running

## Known issues / next steps

- [x] In/out range selection (Set In/Set Out buttons in viewer)
- [x] Fade in/out controls in Inspector (0-5 seconds)
- [x] Timeline playhead scrubbing (click ruler to seek)
- [x] Clip trim handles (drag left/right edge to trim)
- [x] Add to timeline uses asset duration as fallback if probe not yet done
- [ ] Debug why "Media service loader could not open" appears when previewing imported video (MLT producer creation fails for file:// URLs)
- [ ] Test timeline playback end-to-end with real media after import probe completes
- [ ] Test export renders actual video file
- [ ] Audio ducking (SPEC section 20) not yet implemented
- [ ] Photo auto-motion presets (SPEC section 22) not yet implemented
- [ ] Keyframe UI (SPEC section 24) not yet exposed in Inspector

## Agent wave schedule

| Wave | Agents (parallel) |
|------|-------------------|
| 1    | Skeleton+build system; Model layer |
| 2    | Command stack; MLT engine; Import workers |
| 3    | Window shell+viewer+browser; Timeline view core |
| 4    | Timeline interactions; Inspector+titles/transitions/effects; Document+persistence |
| 5    | Export; Shortcuts+errors+a11y |
| 6    | Integration: full build, full tests, smoke test, checklist audit |

Each agent: read SPEC.md sections listed for its phase, follow binding
decisions above, red/green TDD, no edits outside its own directories
(except PLAN.md checkbox updates done by the coordinator).
