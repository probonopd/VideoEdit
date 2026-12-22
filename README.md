# VideoEdit - Quick Start Guide

VideoEdit is a non-linear video editor for GNUstep. This guide walks you through the basic workflow to edit a small movie.

---

## 1. Import Media

### Method A: Drag and Drop
- Drag video, audio, or image files from your file manager
- Drop them anywhere on the main window
- They appear in the **Media Library** (bottom-left panel)

### Method B: File Menu
- **File > Import Media** or press **Cmd+I**
- Select one or more media files
- Click Open

Supported formats: MP4, MOV, MKV, AVI, MP3, WAV, PNG, JPG, etc.

---

## 2. Preview Clips

Click any asset in the Media Library to preview it in the **Viewer** (top-right panel).

- The Viewer shows a single frame from the clip
- Use **transport controls** at the bottom to play/pause:
  - **Play/Pause** button or press **Space**
  - **Skip to start** (Home key)
  - **Skip to end** (End key)
  - **Step forward/backward** (arrow keys)

---

## 3. Set In/Out Points (Trimming)

Before adding a clip to the timeline, you can trim its start and end:

1. Click the clip in the Media Library to preview it
2. In the Viewer, find the **I** and **O** buttons (or use the In/Out bar)
3. Click **I** to set the **In point** (where the clip starts)
4. Click **O** to set the **Out point** (where the clip ends)
5. The blue selection range shows your trimmed portion

If you don't set in/out points, the entire clip is used.

---

## 4. Add Clips to the Timeline

### Method A: Double-Click
- Double-click an asset in the Media Library
- It is appended to the end of the main video track

### Method B: Drag to Timeline
- Drag an asset from the Media Library
- Drop it onto the **Timeline** (bottom panel)

### Method C: Add with In/Out Range
- Select one or more assets in the Media Library
- Double-click to add them to the timeline
- The trimmed in/out range is used if you set it

---

## 5. Timeline Editing

### Select Clips
- Click a clip to select it
- **Cmd+Click** to multi-select

### Split Clips
1. Position the **playhead** (red vertical line) where you want to split
2. Press **Cmd+B** (or **S** in the timeline) or use **Clip > Split at Playhead**

### Delete Clips
- Select a clip and press **Delete** key
- Or right-click and choose **Delete**

### Ripple Delete
- Press **Shift+Delete** to delete and close the gap
- **Clip > Ripple Delete**

### Change Speed
- Select one or more clips and choose **Clip > Speed**, or click **Speed**
  in the toolbar; **Custom...** asks for a speed or a new duration
- A clip with a changed speed shows it in a yellow badge; click the badge
  to change it again

Everything else that can be done to clips is in the **Clip** menu too, and
in short form behind a right click on a clip.

### Move Clips
- Drag clips left/right to reposition them
- Clips snap to the playhead and other clip edges

---

## 6. Playback

- Press **Space** to play/pause the timeline
- The Viewer shows the combined output of all tracks and plays its sound
  live, not only on export
- Use the zoom slider to adjust timeline zoom level

---

## 7. Save Your Project

- **File > Save** (Cmd+S)
- Project is saved as a `.veproject` file
- All media is referenced, not embedded

---

## 8. Export

- **File > Export**
- Choose format (H.264 MP4, WebM, etc.)
- Choose quality/preset
- Select destination file
- Click Export

The export runs in the background. You can continue editing while it renders.

---

## Keyboard Shortcuts

| Action | Shortcut |
|--------|----------|
| Play/Pause | Space, or Cmd+L anywhere |
| Go to start | Home |
| Go to end | End |
| Step forward | Right Arrow, or Cmd+Right anywhere |
| Step backward | Left Arrow, or Cmd+Left anywhere |
| Previous / next edit | Cmd+Up / Cmd+Down |
| Split at playhead | Cmd+B, or S in the timeline |
| Toggle snapping | Cmd+P, or N in the timeline |
| Delete selected | Forward Delete |
| Ripple delete | Shift+Forward Delete |
| Select all | Cmd+A |
| Copy | Cmd+C |
| Paste | Cmd+V |
| Undo | Cmd+Z |
| Redo | Cmd+Shift+Z |
| Zoom in | + |
| Zoom out | - |
| Find clip | Cmd+F |
| Full screen | Cmd+Shift+F |
| Trim start / end to playhead | [ / ] in the timeline |
| Nudge a clip on a track one frame | , / . in the timeline |
| Select the next or previous clip | Alt+Right / Alt+Left in the timeline |
| Add title | Cmd+Y |
| Add transition | Cmd+T |
| Speed of the selected clips | Cmd+J |
| Replace a clip's media | Cmd+R |
| Help: how do I... | Cmd+? |
| Show or hide the inspector | Cmd+Shift+I |
| Go to the media browser | Cmd+Shift+B |
| Go to the timeline | Cmd+Shift+T |
| Choose media in the browser | Arrows, Home, End; Shift extends |
| Add chosen media to the film | Return in the browser |
| Remove chosen media from the project | Delete in the browser |
| Rename chosen media | F2 in the browser |
| Cut to the camera on track V1 ... V9 | 1 ... 9 in the timeline |

Recording: File > Record... (Cmd+Shift+R) records the screen, a camera,
or sound alone with no picture, with sound from PulseAudio, ALSA, sndio
or OSS or without, into the Movies folder ("VideoEdit Recordings") and
puts the recording into the project's library when it is stopped. Audio
Only needs a sound system chosen, since a soundless audio recording is
nothing at all.

Multicam: put each camera's clip on its own video track (V1 is the
storyline, then V2, V3, ...), select them and choose Timeline >
Synchronize Clips by Audio; then play and press 1, 2, 3 ... in the
timeline to cut between the cameras. Mute the tracks whose sound you do
not want.

Larger text and high-contrast clips for the timeline are in
Preferences (Cmd+,) under Timeline.

---

## Troubleshooting

**App crashes on import**: Make sure you have FFmpeg installed (`ffprobe` command must be available).

**No audio playback**: Ensure your system has audio output configured in GNUstep preferences.

**Export fails**: Check disk space and that you have write permission to the destination folder.
