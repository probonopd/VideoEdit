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

The same way in more detail, with everything explained, is in the application: **Help > How Do I...** The
User's Guide in [Documentation/UsersGuide](Documentation/UsersGuide) explains the whole application from the first clip
to the finished film, with a glossary and all shortcuts.

## Show software on the screen

1. **File > Record...**, choose the entire screen, a window or an area, and a microphone if you want to speak.
   **Enhance Voice** beside it makes the voice clear.
2. **Start Recording**, show it, and stop with the shortcut that the window names. The recording is then in the film,
   with every sound on a track of its own. Shortcuts become captions; other typing is not recorded as keys, but what a
   program shows of it on the screen is in the picture.
3. To speak afterwards, **File > Record Voice-Over...** plays the film meanwhile. For any other recording there is
   **Clip > Volume > Enhance Voice**.
4. **Clip > Screen Recording > Zoom to Clicks...** and **Clip > Screen Recording > Zoom to Area...** enlarge what is hard to see, **Clip > Screen Recording > Shorten Waiting...**
   takes out the places where nothing happens, **Clip > Screen Recording > Hide Area...** covers something private.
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

## Upload to YouTube

**File > Upload to YouTube...** sends the finished film to your own channel, with title, description, chapters from
the named markers, a thumbnail and the subtitles as captions. Nothing is sent before you click **Upload**, a video is
private unless you choose otherwise, and an upload that was interrupted goes on where it stopped.

YouTube lets an application upload only if it is registered with Google, and Google's rules do not allow a free program
to carry one registration for all its users. So you make your own, once; it is free:

1. Open <https://console.cloud.google.com/>, sign in and create a project (any name).
2. **APIs & Services > Library**: search for "YouTube Data API v3" and click **Enable**.
3. **Google Auth Platform > Branding**: enter an app name of your own (it must not contain "YouTube") and your mail
   address. **Audience**: choose **External** and add your own Google account under **Test users**.
4. **Google Auth Platform > Clients > Create client**: application type **Desktop app**. Click **Download JSON**.
5. In VideoEdit: **Preferences... > YouTube > Read From File...** and choose that file. Or copy the client ID, which ends
   in `.apps.googleusercontent.com`, into the field. Whoever sets up several computers can instead put the file at
   `Library/VideoEdit/Upload/client.json` of a GNUstep domain, for example
   `/System/Library/VideoEdit/Upload/client.json` for all users.
6. **File > Upload to YouTube... > Sign In...** opens Google's page in your browser. Google warns that the app is not
   verified: it is your own project, so continue, and allow uploading.

While the project is in **Testing**, Google ends every sign-in after seven days and you sign in again. **Audience >
Publish app** ends that; an app for yourself and up to 100 users needs no verification by Google. One client ID can
upload 100 videos a day. Videos may be uploaded as private, unlisted or public; for other people's accounts beyond
those 100 users, Google asks for the verification of the app. The client ID and its secret belong to you: do not
publish them. **Sign Out** in the upload window takes the permission back, as does
<https://security.google.com/settings/security/permissions>.

By uploading you agree to the [YouTube Terms of Service](https://www.youtube.com/t/terms); what Google does with the
data is in the [Google Privacy Policy](http://www.google.com/policies/privacy). VideoEdit talks to Google only and keeps
the sign-in in a file that only you can read, `Library/ApplicationSupport/VideoEdit/Upload` in your home folder.

## Live streaming to YouTube

**File > Record... > Record and Stream...** records as always and sends the same picture and sound live to YouTube.
The recording comes first: a slow or broken connection costs parts of the stream, never a frame of the recording.

**This has been tested against a stand-in for YouTube only, never against YouTube itself. Make your first try
Private, and look at the result in YouTube Studio before you stream in public.**

1. Once, in the browser: on youtube.com choose **Create > Go live** and follow the steps. YouTube takes up to 24
   hours to enable live streaming for a channel.
2. The simple way, without signing in: in YouTube Studio choose **Go live > Stream**, set the visibility there to
   **Private**, and copy the **Stream key**. In VideoEdit choose **Stream With: A Stream Key** and paste it. The
   server address `rtmps://a.rtmps.youtube.com:443/live2` is filled in. The key is like a password: VideoEdit shows
   it as dots and keeps it only if you tick **Keep on This Computer**, in a file that only you can read.
3. Or with your channel: **Stream With: My YouTube Channel** needs the client ID of the upload (above) and asks
   once for the permission to manage your YouTube account, because YouTube offers no smaller one for live streams.
   VideoEdit then creates the stream with your title, as **Private** unless you choose otherwise, starts it and
   ends it.
4. **Go Live** connects first. A wrong key, a channel that is not enabled or a service that does not answer is
   said now, before the countdown and before anything is recorded.
5. Everything on the screen is seen at once, also notifications and passwords that are shown. While the whole
   screen is streamed VideoEdit shows nothing on it: stop with the shortcut that the window names (it also ends the
   recording), pause with the other one. In a pause viewers see the last picture and hear nothing.
6. Afterwards a window says how the stream went: how long, how often it was interrupted, whether YouTube keeps a
   video, and the link. If VideoEdit ends unexpectedly, YouTube ends the stream by itself about a minute later, and
   VideoEdit makes sure of it at the next start.

The stream is H.264 at a constant Bitrate with a Keyframe every two seconds and AAC sound, as YouTube asks. VideoEdit
does not measure your connection behind your back; it starts with the lowest Bitrate (4 Mbit/s at 720p), tells you
after each stream whether the connection kept up, and suggests a lower quality after one that lost parts. Shortcuts as captions and rings around clicks are added to the recording
afterwards; the live stream does not show them.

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

You need GNUstep (gnustep-make, base, gui and back) built with clang for the modern Objective-C runtime libobjc2,
a C++17 compiler, `pkg-config`, the development files of MLT 7, FFTW 3, zlib, libcurl, X11, Xi and Xrandr, and a
program that turns SVG into PNG: `svgconvert` from gershwin-components, or `rsvg-convert` from librsvg.

```sh
make
sudo make install GNUSTEP_INSTALLATION_DOMAIN=SYSTEM   # into the Applications folder of the system
```

To try it without installing: `./VideoEdit.app/VideoEdit`

VideoEdit writes down what is said in a film, on the computer itself, so that the film can be searched and cut like a
text. `make speech=no` builds it without that. Pass the same option to every `make`; switching needs no `make clean`.
The recognition is built from included sources (`Speech/README.md`), which takes a few minutes the first time.

`make youtube=no` builds VideoEdit without the upload and the live stream to YouTube: no menu item, no button, no
window and no texts. The default is `youtube=yes`. Both the speech and YouTube need the development files of libcurl;
without both it is not used. Switching needs no `make clean`.

A recording takes the computer's own sound from a JACK server, which VideoEdit finds with `libSoundBackend` from
gershwin-components. Where that library is not installed the build says so and goes on with `jack=no`: such a build
cannot record the computer's own sound, reads a microphone without JACK, and says so in the Record window.
Everything else is the same. `make jack=yes` insists on the library, `make jack=no` leaves it out.

The icons are drawn with `svgconvert` where it is installed and with `rsvg-convert` otherwise; `make svg=rsvg` and
`make svg=svgconvert` choose. `Tests/Icons/compare.sh` checks that both draw the same pictures.

### On Gershwin

Everything is there once the desktop is built from gershwin-developer; add the packages named in
[AGENTS.md](AGENTS.md) under "In a cloud session".

### On other systems with GNUstep

VideoEdit is written with blocks, literals, properties and generics, which need clang and libobjc2. GNUstep as most
distributions package it is built with GCC for GCC's Objective-C runtime (on Debian 13: `gnustep-make` 2.9.3 with
`-DGNU_RUNTIME=1`); VideoEdit cannot be compiled against that, and no option changes it. Build GNUstep itself from
its releases first. VideoEdit is built and tested against libobjc2 2.2.1, gnustep-make 2.9.3, gnustep-base 1.31.1,
gnustep-gui 0.32.0 and gnustep-back 0.32.0 on Debian 13; nothing newer is needed.

On Debian 13, with only packages of the distribution:

```sh
sudo apt-get install --no-install-recommends \
  clang lld cmake make patch pkg-config g++ robin-map-dev \
  libffi-dev libicu-dev libxml2-dev libxslt1-dev libgnutls28-dev zlib1g-dev \
  libcairo2-dev libxft-dev libxt-dev libxrandr-dev libxcursor-dev libxfixes-dev libxext-dev libxmu-dev \
  libxi-dev libx11-dev libfreetype-dev libfontconfig-dev libpng-dev libtiff-dev libjpeg-dev libgif-dev \
  libcups2-dev libao-dev libsndfile1-dev libaspell-dev fonts-dejavu-core \
  libmlt-dev libmlt++-dev melt libmlt-data frei0r-plugins ffmpeg libfftw3-dev libcurl4-openssl-dev \
  librsvg2-bin zip unzip curl ca-certificates
```

Then GNUstep, into `/usr/local`:

```sh
mkdir gnustep && cd gnustep
curl -LO https://github.com/gnustep/libobjc2/archive/refs/tags/v2.2.1.tar.gz
curl -LO https://github.com/gnustep/tools-make/releases/download/make-2_9_3/gnustep-make-2.9.3.tar.gz
curl -LO https://github.com/gnustep/libs-base/releases/download/base-1_31_1/gnustep-base-1.31.1.tar.gz
curl -LO https://github.com/gnustep/libs-gui/releases/download/gui-0_32_0/gnustep-gui-0.32.0.tar.gz
curl -LO https://github.com/gnustep/libs-back/releases/download/back-0_32_0/gnustep-back-0.32.0.tar.gz
for f in *.tar.gz; do tar xzf "$f"; done
export CC=clang CXX=clang++ LDFLAGS=-fuse-ld=lld

cmake -S libobjc2-2.2.1 -B libobjc2-build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local -DTESTS=OFF
make -C libobjc2-build && sudo make -C libobjc2-build install && sudo ldconfig

(cd gnustep-make-2.9.3 && ./configure --with-layout=fhs --prefix=/usr/local \
   --with-library-combo=ng-gnu-gnu --with-runtime-abi=gnustep-2.2 && sudo make install)
. /usr/local/share/GNUstep/Makefiles/GNUstep.sh
for part in gnustep-base-1.31.1 gnustep-gui-0.32.0 gnustep-back-0.32.0; do
  (cd $part && ./configure && make && sudo -E make install) && sudo ldconfig
done
```

After that, in every shell that builds or starts VideoEdit: `. /usr/local/share/GNUstep/Makefiles/GNUstep.sh`, then
`make` as above. The build says that it goes on with `jack=no`.

What is different there:

- The menu is GNUstep's own: a vertical menu beside the window, or a bar inside each window with
  `defaults write NSGlobalDomain NSMenuInterfaceStyle NSWindows95InterfaceStyle`. The menu bar at the top of the
  screen belongs to the desktop.
- With the theme that GNUstep has built in, push buttons have the ordinary bezel; any other theme is used as it is.
- The computer's own sound cannot be recorded (see `jack=no` above).
- At a fractional `GSScaleFactor` (1.1, for example) gnustep-gui 0.32.0 draws text over itself, so that it comes
  out bold after a while. `Library/Patches/libs-gui/view-redraw-scale-factor.patch` of gershwin-developer applies
  to 0.32.0 (`patch -p1` in `gnustep-gui-0.32.0` before building it) and cures that; at a scale of 1 nothing is
  missing without it. `Tests/EndToEnd/overdraw.sh` is the test of it and fails with the unpatched library.
- The tests need more: `xvfb xauth xdotool xterm imagemagick sudo jackd2 jack-example-tools python3 x11-utils
  locales gdb`, the locale `de_DE.UTF-8`, a user of their own for the application, and for those of the interface
  (`Tests/EndToEnd`) DriveUI from gershwin-developer (`DriveUI/` and `DriveUI/drive_ui`, with `libxtst-dev`), built
  and installed with the system's GNUstep. All test tools and `e2e.sh`, `speed.sh` and `record.sh` pass on such a
  system; `overdraw.sh` passes with the patch above.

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
| [Upload/DESIGN.md](Upload/DESIGN.md) | Uploading to YouTube: the rules of Google with their dates, and how they are met |
| [TASKSHEET.md](TASKSHEET.md) | The trial with people who have never seen it |

Effects and title styles can be added without programming, as property lists; see "Extending VideoEdit" in
[AGENTS.md](AGENTS.md).

## Licence

BSD 2-Clause, see [LICENSE](LICENSE).
