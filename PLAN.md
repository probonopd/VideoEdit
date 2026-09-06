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

## Phases and TODOs

### Phase 0 - Environment [done]
- [x] Verify GNUstep toolchain builds and links base+gui
- [x] Install libmlt-dev; confirm mlt-framework-7 pkg-config
- [x] Confirm ffmpeg/ffprobe/melt/sdl2 present

### Phase 1 - Skeleton
- [x] GNUmakefile compiling all sources recursively (wildcards) into
      VideoEdit.app; TEST_TOOL support for Tests/
- [x] main.m + minimal AppDelegate showing empty main window
- [x] Directory structure created; `make` warning-free; app launches

### Phase 2 - Model layer (MLT-free)
- [x] VETimeRange helpers (seconds-based)
- [x] VEMediaAsset: url, type, duration, dimensions, fps, audio props,
      thumbnail path, size, metadata dict
- [x] VEProject: settings (fps, resolution), asset list, timeline
- [x] VETimeline/VETrack/VEClip: tracks Overlay/Main/Music/Titles;
      primary storyline ops (insertAt, append, removeClosingGap)
- [x] VEClip: asset ref, in/out, speed, volume, opacity, effects list,
      title payload when applicable
- [x] VEEffect parameter model (id, params dict, defaults)
- [x] VETransitionModel attached to clip boundaries
- [x] VEKeyframes generic keyframe track
- [x] Versioned plist serialization round-trip (save/project load)
- [x] Tests: Tests/Model/t_Model_*.m green

### Phase 6 [next] - Main window shell
- [x] MainWindowController: toolbar area, browser/viewer split top,
      timeline bottom, inspector drawer/split
- [x] ViewerController: transport controls (play/pause/step/seek/
      begin/end), time display, volume slider, fullscreen toggle,
      in/out range controls for source mode
- [x] VEMediaBrowserView: grid of thumbnails, multi-select, search
      field, sort menu, rename/remove context menu, drop target
- [x] Drag source: drag assets to timeline

### Phase 7 - Timeline view
- [x] VETimelineLayout: time<->pixel mapping, zoom, snapping targets
- [x] VERulerView: adaptive tick marks/labels
- [x] VETimelineView: track rows, clip rects with thumbnails/waveforms,
      selection, playhead, visible-region-only drawing
- [x] Hit testing: body vs left/right trim edges vs boundary
- [x] Interactions: move (with insert semantics on main), trim edges,
      split at playhead, delete/duplicate/copy/paste, snapping
      (toggleable), drag-drop from browser, playhead scrubbing
- [x] Zoom controls + keyboard equivalents
- [x] Tests: layout math, snap logic, hit test zones (headless)

### Phase 8 - Inspector and creative features
- [x] InspectorController: shows relevant properties per selection
      (clip start/duration/volume/speed/opacity; video crop/position/
      scale; effect sliders; title fields)
- [x] Effect application wired to curated MLT filter set
- [x] Transitions: picker, apply to boundary by direct manipulation,
      duration editing (cut/dissolve/fade/wipes)
- [x] Titles: template gallery, text/font/color/background/fade
      editing, PNG rendering pipeline, title clips on timeline
- [x] Speed changes incl. presets; audio/video sync preserved
- [x] Photos: default duration pref, auto motion presets (zoom in/out/
      pan) generated as keyframed transforms

### Phase 9 - Document architecture and persistence
- [x] VideoDocument owns project + controllers; command stack drives
      document dirty state
- [x] Save/open versioned project plist; migration hook for versions
- [x] Autosave timer writing recovery copy; crash-recovery prompt on
      launch
- [x] Missing-media detection on open; relink dialog (locate file/dir,
      relink matching, ignore)

### Phase 10 - Export
- [x] ExportPanel: presets (Web/HD/FullHD/4K/custom), simple default UI
- [x] Background export with progress panel (progress, elapsed, ETA,
      cancel, reveal output)
- [x] App remains usable during export

### Phase 11 - Polish and verification
- [x] Keyboard shortcuts: space play, S split, delete, cmd Z/shift-Z,
      cmd C/V/X, A select all, +/- zoom, arrows step/playhead,
      home/end project
- [x] Error presentation: user-oriented messages + expandable details
- [x] Accessibility labels on controls
- [x] Full clean rebuild warning-free
- [x] All tests green (`for t in obj/t_*; ...`)
- [x] DriveUI smoke test of main window interactions
- [x] Success-criteria walkthrough per SPEC section 45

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
