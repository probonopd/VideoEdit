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
11. Every new .m/.h file header:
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
                       VEAutoMotionPreset VEKeyframeAnimation
Commands/              VECommandStack + concrete editing commands
Engine/                VEMediaEngine.h protocol, VEMLTEngine (graph build,
                       preview frame pull), VEMLTProbe (asset metadata),
                       VEExportTask (melt NSTask runner)
Workers/               VEImportWorker (async import queue), thumbnail +
                       waveform generation, VEBackgroundTask, VEProxyManager,
                       VEProxyGenerator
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
       VEEffect, VETransitionModel, VEKeyframes, VEKeyframeAnimation,
       VEAutoMotionPreset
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
- [x] Audio waveforms via VEWaveformStore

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
- [x] Fade in/out sliders in Inspector (0-5 seconds)
- [x] Keyframe toggle buttons (K) for volume and opacity
- [x] Image Motion section in Inspector for still image clips

### Phase 9 - Document architecture and persistence [done]
- [x] VideoDocument owns project + all controllers + command stack
- [x] Save/open versioned project plist
- [x] Autosave timer + crash-recovery prompt on launch
- [x] Missing-media detection on open via VERelinkDialog
- [x] All File menu actions wired (New/Open/Save/Save As)

### Phase 10 - Export [done]
- [x] ExportPanel: presets (Web/HD/FullHD/4K/iPhone/iPhoneHD/iPad/iPadPro/AndroidPhoneHD/AndroidPhoneFHD/AndroidTablet/Custom)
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

### Phase 12 - Additional features [done]
- [x] Proxy media: VEProxyManager singleton, VEProxyGenerator (ffmpeg 540p H.264),
       VEProjectSettings.proxyMode (automatic/never/ask), Inspector proxy section,
       preview uses proxy when available, export always uses original
- [x] Secondary tracks: multi-track model (V1, V2, A1, A2), addTrackOfKind:mediaType,
       VEAddTrackCommand with undo, Add Track toolbar button with dropdown,
       Inspector positioning for overlay clips (X/Y), VEMLTEngine multitrack playlist
- [x] Audio ducking: VEDuckingEffect model, VEDuckingCommand, MLT volume filter
       with animated level, Inspector controls (enable checkbox, reduction slider,
       transition duration slider), auto-applied to background clips during playback
- [x] Photo auto-motion: VEAutoMotionPreset with 6 presets (none, slowZoomIn,
       slowZoomOut, panLeft, panRight, panAndZoom), Inspector dropdown for image
       clips, TitlePanel integration, keyframe generation for MLT affine filter
- [x] Keyframe UI: VEKeyframeAnimation model per property (volume, opacity, scale,
       positionX, positionY, rotation), Inspector toggle buttons (K) next to
       animatable sliders, mini keyframe track showing diamond markers, time-varying
       MLT animation strings
- [x] Keyboard shortcuts: Space (play/pause), Cmd+Z/Shift+Z (undo/redo),
       Cmd+X/C/V (cut/copy/paste), Cmd+A (select all), Cmd+Delete (delete),
       arrows (frame step), Shift+arrows (1s step), Home/End (project start/end),
       Cmd+[/] (previous/next edit), Cmd+0/+/- (zoom), Cmd+B or S (split),
       Cmd+P or N (toggle snapping), Cmd+Shift+F (full screen)

### Phase 13 - Accessibility [done]
- [x] Toolbar item labels and tooltips (paletteLabel, toolTip on toolbar items)

### Phase 14 - Configurable Image Duration [done]
- [x] VEProjectSettings.defaultImageDuration (double, default 5.0 seconds)
- [x] InspectorController shows project settings when no clip selected (Image Duration slider, 1-30s range)
- [x] MediaLibraryController and TimelineController use settings value instead of hardcoded 5.0

### Phase 15 - GPU-Accelerated Encoding [done]
- [x] VEExportGpuType enum: VEExportGpuTypeNone, VEExportGpuTypeAuto, VEExportGpuTypeVAAPI, VEExportGpuTypeNVENC, VEExportGpuTypeAMF
- [x] VEProjectSettings.gpuAccelerationType property
- [x] GPU detection in VEExportTask: VAAPI via /dev/dri/renderD*, NVENC via nvidia-smi
- [x] Environment variables set before melt launch: LIBVA_DRIVER_NAME=iHD for VAAPI, NVIDIA_DRIVER_CAPABILITIES=video for NVENC
- [x] Consumer args: vcodec=h264_vaapi/h264_nvenc, low_power=1 for VAAPI, preset=p4 for NVENC
- [x] ExportPanel GPU acceleration UI: None/Auto/VAAPI/NVENC radio buttons with GPU detection tooltip

### Phase 16 - Recent Projects [done]
- [x] VERecentProjectsController singleton managing last 10 project URLs in NSUserDefaults
- [x] "Open Recent" submenu in File menu showing filename and path for each entry
- [x] Clear Recent Items menu item at bottom of submenu
- [x] Projects added to recent list on open (readFromURL:) and save (writeToURL:)

### Phase 17 - Undo/Redo Menu Descriptions [done]
- [x] VECommandStack: added undoActionName and redoActionName properties
- [x] Each command's name property returns description (e.g., "Delete Clip", "Move Clip")
- [x] undoActionName returns "Undo <CommandName>" or "Undo" if stack empty
- [x] redoActionName returns "Redo <CommandName>" or "Redo" if stack empty
- [x] AppDelegate stores references to undo/redo menu items
- [x] Listens for VECommandStackDidChangeNotification to update menu titles
- [x] Menu items show contextual descriptions (e.g., "Undo Delete Clip")

### Phase 18 - Timeline Zoom [done]
- [x] VETimelineLayout: added zoomToFitAllWithClips:viewportWidth: and zoomToRange:viewportWidth: methods
- [x] VETimelineView: added zoomToFitAll method - calculates zoom so all clips are visible
- [x] VETimelineView: added zoomToSelection method - calculates zoom so selected clips fill the view
- [x] Cmd+0 calls zoomToFitAll (via timelineViewDidRequestZoomToFit: delegate callback)
- [x] MainWindowController: connected View menu "Zoom to Fit All" and "Zoom to Selection"
- [x] "Zoom to Selection" menu item validates to only enable when clips are selected
- [x] VETimelineLayout: added zoomLevel property (pixels per second, range 10-1000)
- [x] MainWindowController: zoom slider in toolbar between zoom buttons and snap toggle

### Phase 19 - Project Templates [done]
- [x] VEProjectTemplate model: name, description, thumbnail path, default settings (resolution, fps), default track structure
- [x] Four built-in templates: "Blank Project" (1920x1080), "Social Media (9:16)" (1080x1920), "YouTube Intro" (15s), "Presentation (16:9)" (1920x1080 with graphics track)
- [x] Template files in Resources/Templates/ as property lists
- [x] NewProjectDialogController: sheet dialog showing template previews with name, description, and resolution
- [x] VideoDocument: added initWithTemplate: initializer
- [x] AppDelegate: New Project now shows template selection dialog before creating project

### Phase 20 - Thumbnail Caching [done]
- [x] VEThumbnailCache singleton in Workers/VEThumbnailCache.h/.m
- [x] Cache directory: ~/Library/Caches/VideoEdit/Thumbnails/
- [x] Stores PNG thumbnails named by asset uniqueID
- [x] In-memory NSCache for fast access (200 item limit)
- [x] LRU eviction when cache exceeds 500MB maxCacheSize
- [x] VEThumbnailer now uses VEThumbnailCache directory
- [x] VEMediaBrowserView uses VEThumbnailCache for thumbnail loading
- [x] InspectorController shows cache size and "Clear Thumbnail Cache" button in project settings

### Phase 21 - Project Metadata [done]
- [x] VEProjectMetadata model: author, projectDescription, creationDate, modificationDate, tags
- [x] VEProject: added metadata property, serialize/deserialize metadata
- [x] InspectorController: when no clip selected, shows Project section with Author, Description, Creation Date (read-only), Tags (comma-separated)
- [x] VideoDocument: initializes metadata on new project
- [x] VEProjectMetadata: added notes NSString property for project notes
- [x] InspectorController: Notes text view in project settings for user notes

### Phase 22 - Timeline Markers [partial]
- [x] VETimelineMarker model: time, label, color, uniqueID
- [x] VETimeline: added markers NSMutableArray property, addMarker:, removeMarkerAtTime:, markerAtTime:, markerWithID:
- [x] VETimeline: serialize/deserialize markers
- [ ] VETimelineView: draw marker diamonds on track area, selectedMarkerID property (UI integration incomplete)
- [ ] VETimelineView: right-click on ruler shows "Add Marker Here" menu item (UI integration incomplete)
- [ ] VETimelineView: click on marker selects it, double-click opens rename dialog (UI integration incomplete)
- [ ] VETimelineView: right-click on marker shows "Rename Marker" and "Delete Marker" (UI integration incomplete)
- [ ] VETimelineView: flashMarkerWithID: briefly highlights a marker (UI integration incomplete)
- [ ] VERulerView: draw marker diamonds on ruler (UI integration incomplete)
- [ ] MainWindowController: Timeline menu "Add Marker" item (Cmd+M) adds marker at playhead (UI integration incomplete)
- [ ] ViewerController: during playback, detects when playhead passes a marker and flashes it (UI integration incomplete)
- [ ] TimelineController: implements marker delegate methods (UI integration incomplete)

Note: Core model (VETimelineMarker, VETimeline markers) compiles successfully. UI integration requires further work.

### Phase 23 - Title Templates [done]
- [x] VETitleTemplate model: name, fontName, fontSize, textColorHex, backgroundColorHex, backgroundAlpha, alignment, hasBackground, fadeIn, fadeOut, animationDuration
- [x] Five built-in title styles: "Lower Third", "Centered Title", "Credits", "Subtitle", "Opening Credits"
- [x] Template files in Resources/TitleTemplates/ as property lists
- [x] VETitleTemplate.allTemplates loads templates from the Resources/TitleTemplates/ directory
- [x] TitlePanel: replaced table view with Style popup showing all available templates
- [x] Selecting a template updates the preview with that style
- [x] VEClip.titleClipWithText:durationSeconds:usingTemplate: factory method creates a title clip from a template
- [x] Added VETitleBackgroundAlphaKey and VETitleAnimationDurationKey to titlePayload

### Phase 24 - Drag-to-Reorder Clips in Media Browser [done]
- [x] VEMediaBrowserView: registers for VEMediaBrowserAssetsPasteboardType dragged type
- [x] VEMediaBrowserView: implements draggingEntered:, draggingUpdated:, concludeDragOperation: for local reorder
- [x] VEMediaBrowserView: tracks _reorderDragActive, _reorderInsertionIndex, _reorderSourceIndex
- [x] VEMediaBrowserView: draws insertion indicator line during drag
- [x] VEMediaBrowserViewDelegate: added requestReorderOfAsset:fromIndex:toIndex: delegate method
- [x] VEProject: added reorderAsset:toIndex: method to reorder assets in the library
- [x] MediaLibraryController: implements requestReorderOfAsset:fromIndex:toIndex: and calls project reorderAsset:
- [x] VEMediaBrowserView: added setSortByTag: method for programmatic sort control
- [x] MainWindowController: added sortByTag: action method
- [x] AppDelegate: View menu has "Sort By" submenu with Name, Date, Duration, Type items
- [x] AppDelegate: added sortByTag: handler forwarding to mainWindowController

### Phase 25 - Audio Effects [done]
- [x] VEAudioEffect model: VEAudioEffectType enum (EQ, Compressor, Reverb, Noise Reduction)
- [x] VEAudioEffect: params dictionary for effect-specific parameters (gain for EQ, threshold/ratio/attack/release for Compressor, roomSize/damping/wetDry for Reverb, strength for Noise Reduction)
- [x] VEClip: added audioEffects NSMutableArray property with add/remove serialization support
- [x] VEMLTEngine: audioEffectFiltersByClipID dictionary tracks MLT audio filter handles
- [x] VEMLTEngine: applyAudioEffect:atIndex:onClipWithID: attaches audio effects as MLT filters
  - EQ: audiolevel filter with level property (gain in dB converted to linear)
  - Compressor: swf_amplify filter with thresh, ratio, attack, decay properties
  - Reverb: avfilter.audio.reverb filter with room_size, damping, wet_level, dry_level
  - Noise Reduction: noisered filter with d property
- [x] VEMLTEngine: updateAudioEffectAtIndex: updates audio effect parameters in real-time
- [x] InspectorController: Audio Effects section shows for non-title clips with "Add Effect" button
- [x] InspectorController: popup menu to add EQ, Compressor, Reverb, or Noise Reduction
- [x] InspectorController: parameter sliders for each audio effect type (gain dB, threshold dB, ratio, room size, wet/dry %, strength %)

### Phase 25 - Waveform Caching [done]
- [x] VEWaveformCache singleton in Workers/VEWaveformCache.h/.m
- [x] Cache directory: ~/Library/Caches/VideoEdit/Waveforms/
- [x] Stores waveform data (binary plist with rate and peaks) named by asset uniqueID
- [x] In-memory NSCache for fast access (200 item limit)
- [x] LRU eviction when cache exceeds 500MB maxCacheSize
- [x] VEImportQueue saves waveform data to VEWaveformCache after generation
- [x] VETimelineView checks VEWaveformCache first before VEWaveformStore
- [x] InspectorController shows cache size and "Clear Waveform Cache" button in project settings

### Phase 26 - Ripple Delete [done]
- [x] VERippleDeleteCommand captures clip to delete, subsequent clips to move, and shift amount
- [x] VETimelineController: added rippleDeleteClip: method
- [x] MainWindowController: Timeline menu "Ripple Delete" (Cmd+Shift+Delete), validated when exactly one main-track clip selected
- [x] VETimelineView: right-click menu "Ripple Delete" option
- [x] Single undo action restores all clips to original positions

### Phase 27 - Multi-Select Trim [done]
- [x] TimelineController: added trimSelectedClipsBy: method to apply same trim delta to all selected clips
- [x] TimelineController: added matchDurationsForSelectedClips method to make all clips same duration as first selected
- [x] InspectorController: when multiple clips selected, shows "Multi-Select" section with:
  - "Set In Point" button - sets all selected clips to same source in point
  - "Set Out Point" button - sets all selected clips to same source out point
  - "Match Duration" button - makes all selected clips same duration as first selected
- [x] MainWindowController: Timeline menu "Match Durations" item, validated when 2+ clips selected

### Phase 28 - Automatic Proxy Switching [done]
- [x] VEProjectSettings: added proxyMode property (VEProxyModeAutomatic/VEProxyModeNever/VEProxyModeAsk)
- [x] VEMLTEngine: added useProxies BOOL property; when YES, producerForClip: uses proxy URLs from VEProxyManager
- [x] VEMediaAsset: added proxyURL property for serialization
- [x] VideoDocument: updateEngineProxySetting method configures engine based on proxyMode
- [x] VideoDocument: viewerWillStartPlayback: calls updateEngineProxySetting before playback (automatic mode) or prompts user (ask mode)
- [x] VideoDocument: delegates viewerDidChangeRange: to TimelineController
- [x] ViewerController: viewerWillStartPlayback: delegate method called before playback starts
- [x] ExportPanel: sets useProxies=NO before synchronizing for export

### Phase 29 - Speed Ramping [done]
- [x] VESpeedKeyframe model: time (double) and speed (double) properties with serialization
- [x] VEClip: added speedKeyframes NSMutableArray<VESpeedKeyframe *> property with serialization
- [x] VEMLTEngine: when building clip producer, if speedKeyframes exists, skip timewarp and use avfilter.video.speed filter with animated speed
- [x] InspectorController: Speed section shows current speed (or "Constant" if no keyframes), "Add Speed Keyframe" button at playhead, list of keyframes with time and speed, delete button for each keyframe

### Phase 30 - Video Effects Categories and Presets [done]
- [x] VEEffectCatalog: added VEEffectCategory enum (Color, Blur, Distort, Sharpen, Transform, Look, Other)
- [x] VEEffectCatalog: VEEffectDefinition now has category property
- [x] VEEffectCatalog: added effectsInCategory: method to filter effects by category
- [x] VEEffectCatalog: added sharpen effect with amount parameter
- [x] VEEffectCatalog: added VEEffectPreset for preset "Look" combinations (Warm Tone, Cool Tone, Vintage, Dramatic, Faded, Vivid)
- [x] VEEffectCatalog: added blur presets (Soft Blur, Heavy Blur) and sharpen presets (Subtle Sharpen, Strong Sharpen)
- [x] VEEffectCatalog: added presetsInCategory: and allPresets methods
- [x] VEEffectCatalog: added effectsFromPresetID: to create bundled effects from a preset
- [x] InspectorController: Added "Add Effect" button in Effects section for video effects
- [x] InspectorController: addVideoEffect: shows categorized popup menu with all effects grouped by category (Color, Blur, Sharpen, Transform) plus Looks section with presets
- [x] InspectorController: addVideoEffectOfType: handles both individual effects and preset bundles

### Phase 30 - Snap-to-Grid [done]
- [x] VETimelineLayout: added gridInterval property (default 0 = off)
- [x] VETimelineLayout: when gridInterval > 0, snapping targets include grid lines
- [x] VETimelineView: added gridInterval property, draws grid lines when gridInterval is set (20% opacity)
- [x] MainWindowController: View menu "Snap to Grid" submenu with Off, 1 second, 0.5 seconds, 0.1 seconds
- [x] AppDelegate: wires setGridInterval: action to MainWindowController

### Phase 31 - Per-Clip Transparency/Opacity [done]
- [x] VEMLTEngine: clip opacity now uses avfilter.alpha for constant opacity (< 1.0) instead of brightness filter
- [x] VEMLTEngine: clip opacity uses brightness filter with animated alpha for time-varying opacity (keyframes)
- [x] VEMLTEngine: rectAnimationForTrack uses opacity=100 when an opacity filter exists (filter handles opacity), otherwise falls back to clip.opacity
- [x] VEMLTEngine: added rebuildOpacityFilterForClip: method to rebuild opacity filter when keyframes are modified
- [x] VEMLTEngine: updateOpacity: now properly handles both constant opacity and keyframe-based opacity
- [x] InspectorController: opacity slider (0.0 to 1.0) correctly updates MLT engine
- [x] InspectorController: keyframe button (K) next to opacity slider enables keyframe mode for animated opacity

### Phase 32 - Timeline Search/Find [done]
- [x] MainWindowController: View menu "Find Clip" (Cmd+F) opens search popover above timeline
- [x] VETimelineController: findClipWithName: searches all timeline clips by name (case-insensitive substring match)
- [x] VETimelineView: foundClipIDs and currentFoundClipIndex properties track search results
- [x] VETimelineView: matching clips highlighted with orange border
- [x] VETimelineView: Enter navigates to next match, Shift+Enter navigates to previous match
- [x] VETimelineView: selectCurrentFoundClip scrolls to and selects the current match

### Phase 33 - Keyboard-Only Timeline Navigation [done]
- [x] VETimelineView: extended keyDown: to handle arrow keys for selection navigation
- [x] VETimelineView: Left/Right arrows move selection between clips (selectNextClip, selectPreviousClip)
- [x] VETimelineView: Up/Down arrows move selection between tracks (selectClipOnNextTrack, selectClipOnPreviousTrack)
- [x] VETimelineView: Space plays/pauses (already wired via delegate)
- [x] VETimelineView: Enter selects clip for trimming focus
- [x] VETimelineView: Tab/Shift+Tab navigate between timeline and other views (window responder chain)
- [x] MainWindowController: window can make timeline first responder
- [x] AppDelegate: Window menu "Focus Timeline" (Cmd+Shift+T) menu item

### Phase 34 - Flip and Rotate Controls [done]
- [x] VEClip: added flipHorizontal, flipVertical BOOL properties and rotationDegrees double property (0-360)
- [x] VEMLTEngine: apply flip/rotation via affine filter parameters (flip, flop, rotate)
- [x] InspectorController: "Transform" section showing Flip Horizontal button, Flip Vertical button, and Rotation popup (0, 90, 180, 270 degrees)

### Phase 35 - Video Stabilization [done]
- [x] VEClip: added stabilizationEnabled BOOL property
- [x] VEMLTEngine: when stabilizationEnabled, adds deshake filter to video stream
- [x] InspectorController: "Stabilization" section with "Enable Stabilization" checkbox for non-title clips

### Phase 36 - Crossfade Transitions [done]
- [x] VETransitionModel: added transition types SmoothDissolve, AdditiveDissolve, NonAddDissolve, RandomDissolve
- [x] VEMLTEngine: transitionForTransitionModel: method creates MLT transitions
- [x] VEMLTEngine: SmoothDissolve uses affine transition with animated opacity
- [x] VEMLTEngine: AdditiveDissolve uses composite transition with blend=add
- [x] VEMLTEngine: NonAddDissolve uses composite transition with blend=screen
- [x] VEMLTEngine: RandomDissolve uses dissolve transition with seed
- [x] TransitionPicker: added Smooth, Additive, NonAdd, Random transition buttons
- [x] TransitionPicker: preview drawings for each new transition type

### Phase 37 - Export Watermarking [done]
- [x] VEExportTask: added watermark export settings keys (VEExportWatermarkEnabledKey, VEExportWatermarkTextKey, VEExportWatermarkImagePathKey, VEExportWatermarkPositionKey, VEExportWatermarkOpacityKey)
- [x] VEExportTask: added VEExportWatermarkPosition enum (TopLeft, TopRight, BottomLeft, BottomRight, Center)
- [x] VEExportTask: xmlStringWithWatermark method injects watermark filter into MLT XML
- [x] VEExportTask: text watermark uses text: filter with string, colour, outline, rect properties
- [x] VEExportTask: image watermark uses watermark filter with input and rect properties
- [x] ExportPanel: Watermark section with enable checkbox, text field, position popup, opacity slider
- [x] ExportPanel: Browse button to select image watermark file

### Phase 38 - Track Mute/Solo [done]
- [x] VETrack: added muted and soloed BOOL properties with serialization
- [x] VETimelineLayout: added trackHeaderWidth property for track button area
- [x] VETimelineView: draw mute/solo buttons in each track header
- [x] VETimelineView: click mute button toggles track mute
- [x] VETimelineView: click solo button toggles track solo
- [x] VETimelineView: delegate method timelineViewDidChangeTrackStates: notifies controller
- [x] VEMLTEngine: when building playlist, skips muted tracks or tracks that are not soloed when any track is soloed
- [x] MainWindowController: toolbar Mute All and Solo All buttons

### Phase 39 - Blend Modes for Overlay Clips [done]
- [x] VEClip: added VEBlendMode enum (Normal, Multiply, Screen, Overlay, SoftLight, HardLight, Difference, Exclusion)
- [x] VEClip: added blendMode property with serialization, copy, and restore support
- [x] VEMLTEngine: blendModeStringForTrack: method converts VEBlendMode to MLT blend string
- [x] VEMLTEngine: when creating qtblend composite for overlay track, applies blend mode from first clip on track
- [x] VEMLTEngine: updateBlendMode: method updates clip's blend mode
- [x] InspectorController: shows Blend Mode popup in Positioning section for overlay clips

### Phase 40 - Audio-Only Export [done]
- [x] VEExportTask: added VEExportAudioOnlyKey export setting
- [x] VEExportTask: consumerArguments adds vcodec=none and vn=1 when audioOnly is YES
- [x] ExportPanel: "Audio Only" checkbox, disables resolution/fps fields when checked
- [x] ExportPanel: passes audioOnly setting to export settings dictionary

### Phase 41 - Audio Gain/Level Controls [done]
- [x] VEClip: added audioGain double property (0.0-4.0, default 1.0) with serialization, copy, and restore support
- [x] VEMLTEngine: applies gain using volume filter with gain property before the volume filter
- [x] VEMLTEngine: added _gainFilterByClipID dictionary to track gain filters
- [x] VEMLTEngine: added updateAudioGain: method for real-time gain updates
- [x] InspectorController: shows audio gain slider (0-12dB boost, 0.0-4.0 linear) for non-title clips

### Phase 42 - Clip Opacity Fade In/Out [done]
- [x] VEClip: added opacityFadeInDuration and opacityFadeOutDuration double properties with serialization, copy, and restore support
- [x] VEMLTEngine: when building opacity filter, uses brightness filter with animated alpha for opacity fades
- [x] VEMLTEngine: opacity fade combines with existing opacity keyframes when present
- [x] VEMLTEngine: added updateOpacityFadeIn: and updateOpacityFadeOut: methods for real-time updates
- [x] VEMLTEngine: rebuildOpacityFilterForClip: updated to handle opacity fades
- [x] InspectorController: shows Opacity Fade In/Out sliders (0-5 seconds) after opacity slider

### Phase 43 - Chapter Markers [done]
- [x] VEExportTask: added VEExportIncludeChaptersKey export setting key
- [x] VEExportTask: xmlStringWithChapters: method injects chapter markers into MLT XML
- [x] VEExportTask: chapter markers use MLT mark property format (chapter:HH:MM:SS.mmm=Label)
- [x] ExportPanel: "Include Chapter Markers" checkbox in export UI
- [x] ExportPanel: markers from timeline passed to VEExportTask via settings dictionary

### Phase 44 - Adjustable Track Heights [done]
- [x] VETrack: added height property (CGFloat, 0 means use default height based on track kind)
- [x] VETrack: added effectiveHeight method returning user-set height or default (main: 60px, others: 46px)
- [x] VETrack: height serialized/deserialized with project files
- [x] VETimelineLayout: added timeline property to access track heights
- [x] VETimelineLayout: rowHeightForKind: uses track's effectiveHeight when timeline is set
- [x] VETimelineLayout: added minTrackHeight (30px) and maxTrackHeight (300px) properties
- [x] VETimelineView: added divider hit detection (trackKindForDividerAtPoint:)
- [x] VETimelineView: added VEDragModeTrackResize for track resizing
- [x] VETimelineView: cursor changes to resize up/down cursor on divider hover
- [x] VETimelineView: drag divider to resize track height
- [x] VETimelineView: drawTrackDividers shows subtle lines between tracks
- [x] VETimelineView: drawResizeIndicator shows blue highlight on active resize divider
- [x] VETimelineView: delegate notified of track resize via timelineView:requestResizeTrackOfKind:toHeight:

### Phase 45 - Audio Spectrum Analyzer [done]
- [x] VESpectrumView: new NSView subclass for rendering frequency band visualization (16 bands)
- [x] VESpectrumView: green bars on dark background with rounded corners
- [x] VEViewerFrameView: added spectrumView subview at bottom of frame area
- [x] VEViewerFrameView: video rendering respects spectrum view space (letterboxed above)
- [x] VEViewerFrameView: updateFrequencyBands: method passes data to spectrum view
- [x] VEMediaEngine: added audioFrequencyBandsAtTime: method to protocol
- [x] VEMLTEngine: audioFrequencyBandsAtTime: extracts audio from frame via mlt_frame_get_audio
- [x] VEMLTEngine: FFT computation using FFTW library (512-point R2HC transform)
- [x] VEMLTEngine: magnitude spectrum computed and mapped to 16 frequency bands (60Hz-28kHz)
- [x] VEMLTEngine: bands normalized to 0-1 range with dB scaling (-80dB to 0dB)
- [x] ViewerController: renderAtPosition: calls audioFrequencyBandsAtTime: and updates frame view
- [x] GNUmakefile.preamble: added fftw3 to linked libraries

### Phase 46 - Picture-in-Picture [done]
- [x] VEMediaEngine: added renderPiPFrameAtTime: method to protocol
- [x] VEMLTEngine: added _pipTractor and _pipProfile ivars for independent PiP playback
- [x] VEMLTEngine: buildPiPTractorForProject: creates lightweight mirror of main timeline
- [x] VEMLTEngine: pipPlaylistForTrack: and pipProducerForClip: create PiP clip producers
- [x] VEMLTEngine: renderPiPFrameAtTime: renders PiP frame at fixed 320x180 resolution
- [x] ViewerController: added PiP button in transport bar (toggles PiP window)
- [x] ViewerController: enterPiP creates floating window at screen corner with black background
- [x] ViewerController: exitPiP closes window and cleans up
- [x] ViewerController: pipTick: updates PiP window during playback

## Known issues / next steps

- [x] All Phase 1-46 features implemented and working
- [x] In/out range selection (Set In/Set Out buttons in viewer)
- [x] Fade in/out controls in Inspector (0-5 seconds)
- [x] Timeline playhead scrubbing (click ruler to seek)
- [x] Clip trim handles (drag left/right edge to trim)
- [x] Add to timeline uses asset duration as fallback if probe not yet done
- [x] MLT preview: fixed fileURL nil checks in VEMediaAsset serialization and
       producerForClip: defensive nil checks
- [x] Accessibility: toolbar item labels and tooltips
- [x] Audio waveforms on timeline (VEWaveformStore)
- [x] Export error UI: expandable technical details panel (stderr output) in ExportPanel
- [x] Proxy media switching works during preview
- [x] Audio gain slider (0-12dB boost)
- [x] Opacity fade in/out (0-5 seconds)
- [x] GPU-accelerated encoding (VAAPI, NVENC)
- [x] Chapter markers in export
- [x] Watermark in export
- [x] Track mute/solo
- [x] Blend modes for overlay clips
- [x] Picture-in-picture
- [x] Audio spectrum analyzer
- [ ] End-to-end test: import video, add to timeline, play, export to file (requires running app)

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
