# VideoEdit

VideoEdit makes films out of what you have: videos from a phone or camera, photos, music, your voice and recordings of
the screen. It is meant for people who have a film to make and not a career in it: a holiday, a school project, a club,
a video channel, or a demonstration of software with or without a spoken explanation.

![The main window: the library, the viewer, the inspector and the timeline with a short film](Documentation/main-window.png)

- **Cut:** trim, split, reorder, ripple delete; everything can be undone, and your files are never changed.
- **Speed:** 2x and slow motion with one click, any other speed typed in, reverse, freeze frames.
- **Picture:** transitions, Transform, picture in picture, color, Crop, Stabilization, effects with Keyframes.
- **Sound:** any number of tracks, a mixer, fades, Normalize Loudness, Audio Ducking, and Enhance Voice, which takes noise out of a spoken recording, levels and limits it.
- **Words:** titles, lower thirds, credits that roll, subtitles.
- **Record:** the screen, a window or an area of it, with your voice, the computer's sound, rings around clicks and captions for shortcuts; a camera; a voice-over while the film plays.
- **Export:** choose what the film is for, or set container, codec and bitrate yourself.

It speaks English and German.

## Install

VideoEdit is built from its sources; see [Building](#building). Once it is installed it is in the Applications folder,
and a double click on a project opens it.

It needs the programs `ffmpeg`, `ffprobe`, `melt` and, to archive projects, `zip`.

## Your first film

1. **File > Import Media...** and open your videos, photos and music. They appear in the library at the left.
2. Click a video. Under the viewer, **Set In** and **Set Out** mark the good part, and **Add** puts it into the film.
3. In the timeline, drag the ends of a clip to trim it. **Clip > Split at Playhead** cuts it in two.
4. **Clip > Transition > Add Transition...** at a cut, **Timeline > Add Title** at the beginning.
5. Click the music in the library, then **Add**. **Clip > End with Film** makes it as long as the film.
6. **File > Save** keeps the project; **File > Export...** makes the video file that others can watch.

The same way in more detail, with everything explained, is in the application: **Help > How Do I...**

## Show software on the screen

1. **File > Record...**, choose the entire screen, a window or an area, and a microphone if you want to speak.
   **Enhance Voice** beside it makes the voice clear.
2. **Start Recording**, show it, and stop with the shortcut that the window names. The recording is then in the film,
   with every sound on a track of its own. Shortcuts become captions; other typing is not recorded as keys, but what a
   program shows of it on the screen is in the picture.
3. To speak afterwards, **File > Record Voice-Over...** plays the film meanwhile. For any other recording there is
   **Clip > Volume > Enhance Voice**.
4. **Clip > Zoom to Clicks...** and **Clip > Zoom to Area...** enlarge what is hard to see, **Clip > Shorten Waiting...**
   takes out the places where nothing happens, **Clip > Hide Area...** covers something private.
5. **File > Export...** proposes **Screen Recording** for such a film, which keeps small text sharp.

Recordings are kept in the folder VideoEdit Recordings in your Movies folder. Hiding an area changes the film, not the
recording there.

## Formats

**Import:** what the installed `ffmpeg` can read. That includes MP4, MOV, MKV, WebM and AVI for video, MP3, M4A, WAV,
FLAC and Ogg for sound, and JPEG, PNG and TIFF for pictures. Subtitles are read from and written to SRT files.

**Export:** MP4, MOV, MKV and WebM with H.264, H.265/HEVC, VP9 or AV1, as far as the installed encoders allow; the sound
alone as M4A; a single frame as PNG.

**Projects** are `.veproject` files. They know where your media is but do not contain it, so keep the files where they
are, or use **File > Archive Project...** to put the project and all its media into one file.

## Help

- **Help > How Do I...** has the first film, a software demonstration step by step and a short page for each common question.
- **Help > Glossary** explains the proper terms, from Bitrate to Wipe. Tooltips do the same for each control.
- **Help > Keyboard Shortcuts** lists all keys.

After a crash, start VideoEdit again: it offers to recover the unsaved changes. If files of a project have moved,
**Clip > Locate Missing Media...** finds them again.

---

# For developers

VideoEdit is written in Objective-C for GNUstep and uses MLT 7 to play and render.

## Building

You need the GNUstep development files with clang and gnustep-make, a C++17 compiler, `pkg-config`, the development
files of MLT 7, FFTW 3 and libcurl, and `svgconvert` and `libSoundBackend` from gershwin-components.

```sh
make
sudo make install GNUSTEP_INSTALLATION_DOMAIN=SYSTEM   # into /System/Applications
```

To try it without installing: `./VideoEdit.app/VideoEdit`

VideoEdit writes down what is said in a film, on the computer itself, so that the film can be searched and cut like a
text. `make speech=no` builds it without that. Pass the same option to every `make`; switching needs no `make clean`.
The recognition is built from included sources (`Speech/README.md`), which takes a few minutes the first time.

## Testing

```sh
Tests/check.sh     # a clean build, all test tools and the end-to-end scripts, on displays of their own
```

## Where things are

| File | What it holds |
| --- | --- |
| [AGENTS.md](AGENTS.md) | How to build, test and verify, conventions, and the traps that have cost time; read it first |
| [SPEC.md](SPEC.md) | What VideoEdit must do |
| [PLAN.md](PLAN.md) | Architecture and directory layout |
| [PRODUCTION-PLAN.md](PRODUCTION-PLAN.md) | The way to a release |
| [JOURNEYS.md](JOURNEYS.md) | What was tried as a user, and what came of it |
| [TASKSHEET.md](TASKSHEET.md) | The trial with people who have never seen it |

Effects and title styles can be added without programming, as property lists; see "Extending VideoEdit" in
[AGENTS.md](AGENTS.md).

## Licence

BSD 2-Clause, see [LICENSE](LICENSE).
