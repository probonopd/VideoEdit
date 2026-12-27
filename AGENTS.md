# AGENTS.md - working on VideoEdit

VideoEdit is a GNUstep non-linear video editor on top of MLT. Read
`SPEC.md` for what it must do and `PLAN.md` for the binding architecture
decisions and directory layout; this file holds what those two do not:
how to build, test and verify, and the traps that have cost time.

## Build

```sh
make                 # app in ./VideoEdit.app, must build without warnings
make clean && make   # before finishing work
sudo make install GNUSTEP_INSTALLATION_DOMAIN=SYSTEM   # /System/Applications
```

- `make speech=no` leaves out `Speech/`, `Transcript/` and all they show; the
  default is on. The choice is written to `VEBuildOptions.h`, so switching
  needs no `make clean`; the test tools follow what the application was built
  with. Everything about speech lies in `Transcript/`; the few places in the
  shared sources are in `#if VE_SPEECH` after `#import "VEBuildOptions.h"`
  (without the import the condition is silently false).
- `Speech/Engine` builds the helper program of the recognition from the
  sources in `Speech/ThirdParty` with plain make: about four minutes of
  processor time, once. `make clean` leaves it, `make distclean` does not.
- `VideoEditInfo.plist` (XML) is merged by gnustep-make into
  `VideoEdit.app/Resources/Info-gnustep.plist`; it declares the `.veproject`
  document type. Without `NSTypes` there, File > Open cannot open anything.
- The application and document icons are drawn in `Resources/VideoEdit.svg`
  and `VideoEditProject.svg`; make turns them into PNGs with `svgconvert`
  from gershwin-components, or with `rsvg-convert` where that is missing
  (`make svg=rsvg` asks for it). `Tests/Icons/compare.sh` checks that both
  draw the same.
- Never install to the LOCAL domain; check that nothing lands in `/Local`.
- `make youtube=no` leaves out the upload to YouTube (`Upload/`,
  `Panels/VEUpload*`, `Upload.strings`); the default is yes. libcurl goes
  only when speech is left out as well, whose models are fetched with it. The
  choice is written to `VEBuildOptions.h` only when it changes, so switching
  rebuilds what looks at it without `make clean`. The test tools read that
  file: build the application first, then the tests, with the same choice.
  A test tool does not notice that the choice has changed: after switching,
  remove `Tests/*/obj` (or `make clean` there) before building the tests.
  Shared sources ask `#if VE_UPLOAD`; texts of the upload use `UL()` and
  `Upload.strings`, never `_()`, or a build without it carries them.
  Check both builds after a change near it:
  `strings VideoEdit.app/VideoEdit | grep -c 'Upload to YouTube'` is 0
  with `youtube=no`.
- The live stream (Record and Stream) is part of the same option:
  `Upload/VELive*`, `Panels/VELive*`, `Workers/VELive*`. The recording
  knows of it only inside `#if VE_UPLOAD` (`VECaptureSession`,
  `VECaptureSetup.feed`), and does nothing unless a setup has a `feed`.
  `strings VideoEdit.app/VideoEdit | grep -ci 'VELive\|Stream Key\|rtmp'`
  is 0 with `youtube=no`.
  `t_Workers_CaptureFeed` holds the FFmpeg arguments of a plain recording as
  they were before the stream existed; a change of the recording has to
  change them there on purpose. `Upload/DESIGN.md`, "Live streaming", says
  why the pieces are as they are; read it before touching them.
- End a stream's feed before its sender (`-[VELiveFeed close]`, then
  `-[VELiveSender stop]`): an FFmpeg that waits for pictures does not
  answer `q`, the end of its input does end it, and only then does it close
  the stream as the server expects.

- `make jack=no` leaves out `libSoundBackend` of gershwin-components, the
  only thing `Workers/VEJackLink.m` needs it for being to find a JACK server.
  Without the library the build chooses that itself and says so. Such a build
  cannot record the computer's own sound; the Record window says it
  (`+[VEJackLink isBuiltIn]`, `-[VECapturePanel computerSoundNote]`). Never
  let it look as if the sound could be chosen. Sources ask `#if VE_JACK`.

## Other systems

VideoEdit also has to build, pass its tests and look right on a system with
GNUstep that is not Gershwin: the released GNUstep (libobjc2 2.2.1, make
2.9.3, base 1.31.1, gui and back 0.32.0) in `/usr/local`, GNUstep's own
theme, its own menus, no `libSoundBackend`, no `svgconvert`. README.md says
how such a system is made. What that means for a change:

- No folder of one system in a source, makefile or script. Ask gnustep-make
  (`gnustep-config --variable=GNUSTEP_SYSTEM_TOOLS`), `VEToolLocator` or
  `NSSearchPathForDirectoriesInDomains`. The end-to-end scripts get theirs
  from `Tests/EndToEnd/system.sh`.
- The released GNUstep is older than the desktop's. Its headers do not bring
  in `unistd.h` (include it for `getpid`, `usleep`, `unlink`), its
  `+dataWithContentsOfFile:` returns `id` (no `.length` on it), and it has
  neither `-localizedStandardCompare:` (use `-ve_compareAsName:`) nor
  `+[NSData dataWithContentsOfURL:options:error:]`. A method that is missing
  only warns when it is called, and not at all behind `@selector()`: build
  on such a system, or look the method up in the release, before using one
  that is new to the sources.
- What only the desktop's theme gives, VideoEdit sees to itself: a label
  says `setBezeled: NO` (only that theme leaves the frame away unasked), a
  push button takes its bezel from `+[VELook pushButtonBezelStyle]`, because
  GNUstep's own theme draws the rounded bezel as a thin capsule.
  `t_Controllers_ControlAuditPlain` is the audit of every control with that
  theme and runs on every system, Gershwin included.
- Menus are a bar at the top of the screen only on the desktop. Elsewhere
  they are a vertical menu, in which GNUstep takes the application's menu
  apart so that File is the first item, or a bar in the window
  (`-NSMenuInterfaceStyle NSWindows95InterfaceStyle`). Never count on the
  place of a menu; the scripts use `choose_item File "Export..."`.
- On a display without a window manager GNUstep draws no title bars and no
  window becomes the main one unless it is started with
  `-GSBackHandlesWindowDecorations NO`; `system.sh` passes that where the
  desktop's theme is not installed.
- The end-to-end scripts pass on both kinds of system and must go on doing
  so: `choose_item` opens a menu once with the mouse where menus are
  windows (an item there is validated only when its menu opens),
  `choose_file` types the name where the panel has a browser, and
  `record.sh` records the picture alone in a build without JACK.
- A modal session that a test stops from a timer: use
  `VETestWakeModalLoop()` of `Tests/VETestModal.h`. An event alone is not
  seen by the released GNUstep when that timer was the last.
- The released GNUstep does not count the objects the compiler makes
  (`GSDebugAllocationCount`); see `CountsObjects()` in `t_Model_Ownership`.
- At a fractional scale the released gnustep-gui draws text over itself
  (`overdraw.sh` fails); `view-redraw-scale-factor.patch` of
  gershwin-developer applies to 0.32.0 and cures it.
- Gershwin must look and behave as before: compare screenshots of the main
  window, the inspector and the dialogs before and after such a change.

## Tests

ObjectTesting tools, one directory per layer, each with its own
`GNUmakefile` and `GNUmakefile.preamble`:

| Directory | Links | Notes |
|---|---|---|
| `Tests/Model` | `Model/*.m` | Foundation only |
| `Tests/Commands` | Model + Commands | |
| `Tests/Engine` | + Engine | generates fixture media with ffmpeg (`VETestFixtures.m`) |
| `Tests/Views`, `Tests/Controllers` | whole app via `Tests/GNUmakefile.appsources` | need `DISPLAY` |
| `Tests/Workers` | | |
| `Tests/Transcript` | Model or the whole app | speech: transcript, queue, pane; `VETestSpeech` stands in for the recognizer, `VETestFilm` makes a film with a narrated recording; empty with `speech=no` |
| `Tests/Agent` | server and jobs alone; the rest the whole app | build the application first: its `videoeditctl` and `videoedit-mcp` are run |
| `Tests/AgentReading` | whole app | what an assistant reads, pictures and the shot list; needs `DISPLAY` |
| `Speech/Tests` | `Speech/*.m` | Foundation, libcurl and ffmpeg only, to be copied like `Voice/`; `SPEECH_MODELS=<folder with ggml-base-q8_0.bin>` lets `t_SpeechReal` really recognize something, otherwise it only says that there is no model. `measure.py` makes the numbers of `Speech/README.md` |
| `Tests/Upload` | `Upload/*.m` | Foundation and libcurl; `standin.py` plays Google and YouTube on 127.0.0.1. Never contact the real service in a test |
| `Voice/Tests` | `Voice/*.m` | Foundation and ffmpeg only; `Voice/` is copied into other applications and must not use anything of VideoEdit, see its README |

```sh
cd Tests/Controllers && (make -j8 || make)   # -j8 has a mkdir race; retry serially
DISPLAY=:77 timeout -s KILL 120 ./obj/t_Controllers_ProjectDocumentType
```

End-to-end test of the built application (import, add to the film, play,
export, ffprobe the result), as a test user on its own Xvfb display;
pick a display and a `uitestN` user no other test is using:

```sh
make && Tests/EndToEnd/e2e.sh 77 uitest87
```

It leaves a screenshot and the application log in `/tmp` when it fails.
It also checks that the viewer shows the picture, that playback leaves no
image cache windows, and it exports to the suggested path in the test
user's Movies (Videos) folder, deleting the file afterwards.
It passes `-NSDefaultOpenDirectory`: the open panel otherwise starts in
the directory of the last run and the click on the fixture misses.

`Tests/EndToEnd/speed.sh 77 uitest87` works the Clip menu with the mouse:
flips a clip and doubles its speed, checks the viewer and the film's length
after the edit, its undo and redo, and measures the exported file.

`Tests/EndToEnd/overdraw.sh 77 uitest87 [scale]` checks at GSScaleFactor
1.1 that redisplaying the window changes no pixel. Text and icons that come
out bold at a fractional scale are views drawn a second time without their
background; that is libs-gui's `view-redraw-scale-factor.patch`, so this
test fails with a libs-gui built without it. `E2E_PRELOAD=<libgnustep-gui
build>` runs either test against an uninstalled library (readable by the
test user; `LD_LIBRARY_PATH` loses against the application's RUNPATH).
Both tests share `Tests/EndToEnd/common.sh`.

- Write the test first (red), then the code (green).
- `VETestShell()` of `Tests/VETestShell.h` runs a command whose exit code
  matters. `system()` and `pclose()` lose it now and then: the run loops of
  the toolkit collect every program that ends.
- `make` writing `*.m.d` files next to the sources under `Tests/<layer>/`:
  a parallel build can truncate one, and every later build then dies with
  "missing separator". `find Tests -name '*.m.d' -delete` and build again.
- Wire every new test in both `GNUmakefile` (`TEST_TOOL_NAME`, `_OBJC_FILES`)
  and `GNUmakefile.preamble` (app sources and libs).
- Always run with `timeout -s KILL`: an uncaught exception opens GNUstep's
  modal "Critical error" panel and the tool hangs forever. Take a screenshot
  of the display to read the exception.
- Tests that create a `MainWindowController` need the toolbar icons:
  `<tool>_HAS_RESOURCE_BUNDLE = yes` and `<tool>_RESOURCE_FILES =
  ../../Resources/Icons`.
- Tests that go through `NSDocumentController` also list
  `../../VideoEdit.app/Resources/Info-gnustep.plist` there, so the tool's
  main bundle has the application's document types (build the app first).
- Close documents at the end of a test (`[document close]`); run new
  controller tests once with `NSZombieEnabled=YES` to catch over-releases.
- Documents that are edited in a test get their own `VERecoveryStore` in a
  temporary directory, or they leave recovery records in the user's
  Application Support directory.

`Tests/check.sh` runs everything a change has to pass on this machine: a
clean build without warnings, all test tools and the end-to-end scripts.
CI is not used for now; its workflow starts only by hand. Run this script
before every push instead.

`Tests/run-all.sh 77 [layer ...]` builds and runs all test tools on its own
display, four at a time, and prints one line per tool. Build the
application first.

`Tests/EndToEnd/ui.sh 81 uitest81 start` opens the application with a small
sample film to try things by hand: `menu Edit/Undo`, `click X Y`, `key`,
`drag`, `shot file.png`, `drive <drive_ui command>`, `stop`. Look at the
screenshots; the head of the script lists everything.

`Tests/EndToEnd/record.sh 77 uitest87` records a small demonstration on the
test display (a window that is typed into, clicks, shortcuts), stops it with
the global shortcut and measures the files, the captions and the export. It
types a word that stands for a password and searches every file for it.

`Tests/EndToEnd/speech.sh 77 uitest87 <model> <sound> <word> ...` plays a
voice into the microphone of a recording and waits for the words in the
transcript. It needs a speech model and is therefore not in `check.sh`; run
it after changes to the recording, the queue or the recognizer.

## Recording

- One ffmpeg writes picture, voice and computer sound into separate files
  whose times count from the same moment (`VECaptureSession`). Never start one
  per stream: their clocks drift apart by the time each takes to start.
- The picture's encoder must not hold frames back (`-tune zerolatency`):
  FFmpeg stops reading a sound that is ahead of the picture, and JACK's
  buffer of a sixth of a second overflows, which leaves regular gaps.
- Beside `Screen Recording <time>.mkv` lies `Screen Recording <time>.events`
  with the clicks and shortcuts (`VEInputEvents`). Text that is typed must
  never get there, nor into a log; `t_Model_InputEvents` and `record.sh` check.
- While recording, everything is in `<time>.recording`; a folder of that name
  that is left over is offered at the next start.
- End ffmpeg with `q`, not with a signal, or the last seconds are missing. The
  meter's ffmpeg is killed: on a silent microphone it takes 15 s to notice.
- Sound is ALSA on Linux, OSS on the BSDs (sndio on OpenBSD), and nothing
  else has to be installed. The Sound preferences lead ALSA's default device
  to JACK while JACK runs. A recording uses JACK itself when a server answers
  at that moment (`VEJackLink`, with `JackSupport` of gershwin-components);
  without one the computer's own sound cannot be recorded.
- For sound in tests start a `jackd -d dummy` of your own and set
  `JACK_DEFAULT_SERVER`, so that the user's server is left alone. `setenv`
  does not reach the programs an `NSTask` starts; see `t_Workers_Capture`.
- A popup on the test display opens with press, drag and release; a click
  only opens it.
- `+[VEEffectCatalog freshEffectWithID:]` returns an owned object.

## In a cloud session

`cloud-setup.sh` of gershwin-developer unpacks the development image to
`/gershwin`; `gershwin <command>` runs a command in it as root, in the
directory `$GERSHWIN_CWD`. Bind-mount the checkout below `/gershwin/work`
and install:

```sh
gershwin apt-get install -y --no-install-recommends libmlt-dev libmlt++-dev \
  melt libmlt-data ffmpeg libfftw3-dev libcurl4-openssl-dev frei0r-plugins \
  imagemagick gdb xvfb xauth zip unzip pkg-config sudo x11-utils \
  fonts-dejavu-core jackd2 jack-example-tools locales
gershwin localedef -i de_DE -f UTF-8 de_DE.UTF-8
gershwin useradd -m -s /bin/bash uitest81
```

## Verifying the UI

Only on an isolated Xvfb display (for example `:77`), never on the user's
desktop, and only touch your own processes. See the `driveui` skill; the
`gnustep-nsdocument-apps` skill covers document types, saving and crash
recovery.

```sh
DISPLAY=:77 ./VideoEdit.app/VideoEdit -NSUseRunningCopy NO -GSFilePath /path/to/film.veproject
```

- `-NSUseRunningCopy NO` is needed when another VideoEdit already runs for
  the same user, or the new one exits silently.
- `-GSFilePath` opens a project at launch. To get media into an empty
  project: File > Import Media, click the asset, then the viewer's **Add**
  button (dragging from the browser to the timeline with xdotool is not
  reliable).
- There is no window manager on the test display: the first click into a
  freshly shown panel or alert often only focuses it; click again.
- `drive_ui menu_select "File/Save"` has been seen to do nothing; use
  `drive_ui menu_invoke <top> <item>` with indices from `drive_ui menu`.
- A running instance can be inspected with gdb in C syntax, for example
  `print (void*)objc_msgSend($dc, (void*)sel_registerName("currentDocument"))`.
- Crash recovery can be tried for real: edit, wait 3 s, `kill -9`, relaunch.
- Recording (`VECaptureSession`) is only ever tried on the test display.
  Never record from the machine's cameras or sound inputs in a test.
- The test user's fontconfig does not find the theme font Inter unless it
  gets the desktop's `FONTCONFIG_PATH=/System/Library/Preferences
  FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf`; without them
  every menu title goes through font substitution, the start takes seconds
  and text looks different from the user's desktop.
- Look at the interface at the user's `GSScaleFactor` too
  (`defaults read NSGlobalDomain GSScaleFactor`, pass `-GSScaleFactor 1.1`)
  and in German: both found layout bugs that English at 1.0 hides.

## Traps that have cost time here

- `NSTableView` rows built with `tableView:viewForTableColumn:row:` do not
  show up: the tables here are cell based, so implement
  `tableView:objectValueForTableColumn:row:` and put the buttons that act
  on a row outside the table, working on `selectedRow`. The relink list
  and the template list both appeared empty for this reason.
- Helper programs (`ffmpeg`, `ffprobe`, `melt`, `zip`) are looked up with
  `+[VEToolLocator pathOfExecutable:]`. Never hard-code `/bin/ffmpeg`:
  the BSDs keep them elsewhere and `NSTask` raises on a launch path that
  does not exist.
- `drive_ui menu` prints the enabled flag from the last time a menu was
  validated, which for a menu that was never opened is "disabled". Open
  the menu (click its title) before believing a `0`.
- A modal panel must not be run while a document is still being read:
  the window it belongs to is not on screen yet. Defer it to
  `makeWindowControllers` (see the relink prompt in `VideoDocument`).
- `ffmpeg -f lavfi -i sine=...` makes a tone at one eighth of full scale;
  add `-af volume=8` when a fixture has to look loud.
- A modal panel must never be started from inside something else that is
  still running (a file dialog that is closing, an import finishing on
  the main thread): it nests inside that session and the process dies.
  `VEErrorPanel` defers itself with `performSelector:afterDelay:0` in
  both the default and the modal run loop modes; do the same, and guard
  the method with a flag: its timer is over only when the method returns,
  so it fires again inside the modal session the method starts, and
  cancelling the request does not prevent that.
- The theme pulses the window's default button on a timer and keeps a
  pointer to it. Rebuilding a window's content while such a button is in
  it crashes in `DefaultButtonAnimationController pulseTick`; send
  `setDefaultButtonCell: nil` before replacing the content view. Rebuild
  from the button's own action deferred, never inline.
- Pixels of a picture the title renderer drew are behind an
  `NSCachedImageRep`, which has no `bitmapData`: go through
  `[NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]]`, and
  read the bytes rather than calling `colorAtX:y:` per pixel, which is
  far too slow for a whole frame.

- melt exits with 0 and leaves an empty film once in about forty short
  exports on a busy machine: MLT 7.30 starts its encoder thread before it
  sets `running`. `VEExportTask` looks into the file and runs melt again.
  Never take an exit code of 0 for a film.
- Start helper programs with `-[NSTask launchRegistered]`, never `-launch`:
  GNUstep enters a process into its list only after it has started, and the
  run loop of another thread can collect one that ends at once before that.
  Its `waitUntilExit` then never returns (an export hung like this).
  `launchRegistered` also starts them from one thread that never ends: the
  toolkit raises, possibly on the main thread, when the starting thread is
  over before the end of the program is noticed. `Voice/VoiceLauncher` does
  the same for `Voice/`.
- Close a descriptor of an `NSPipe` or `NSFileHandle` with `-closeFile`,
  never with `close()`: the handle closes the same number again later, which
  by then can be another file.
- `-[NSApplication stopModal]` from a timer ends the modal loop only with
  the next event; post one in a test (`t_Controllers_ErrorPanel`).

- Programs started by the application get `LC_NUMERIC=C` from
  `launchRegistered`: with the number rules of a German locale melt lost
  tracks of the sound. `run-all.sh` repeats four Engine tools with that locale.
- A desktop whose menu bar runs takes over the menus of the application under
  test. `E2E_ENV=X=appmenu` does the same on a machine without one.
- Try window code at `-GSScaleFactor 1.1`: a window has whole sizes, so a
  height with a fraction is cut off each time it is set.

## Closing a project

- The main window must stay `releasedWhenClosed`: only then does the toolkit
  tell the document that its window is gone. Without it a project whose
  window the user closed stayed registered with its unsaved changes, the
  application asked about the discarded film again, and deferred updates
  went to freed objects (the crash after "Don't Save").
- `VideoDocument` clears the controllers' `document` and cancels their
  deferred calls in `-dealloc`. A controller that defers work with
  `performSelector:afterDelay:` outlives its document; everything it does
  must cope with `document` being nil.
- The desktop ends an application with its last window. That is its rule for
  all applications; do not override it here.
- `drive_ui`'s screen frame for a control deep inside a dialog can be wrong.
  When a click has no effect, take a screenshot and click real pixels
  (`ui.sh ... click X Y`).

## Code conventions that are easy to get wrong

- Manual retain/release. Several factories return **owned (+1)** objects
  although their names suggest otherwise: `+[VEClip clipWithAssetID:]`,
  `+[VEClip titleClipWithText:durationSeconds:]`,
  `+[VETransitionModel transitionWithID:durationSeconds:]`,
  `+[VEProject projectWithPlist:]`, `+[VEProject projectWithURL:error:]`.
  Check the implementation before assuming autorelease.
- Commands own everything they keep across execute, undo and redo.
- Every edit goes through `VECommandStack`. `VideoDocument` listens to its
  change notification to mark itself edited (Save, close prompt) and to
  write a recovery record 2 s later; changes that bypass the stack are
  neither saved-state tracked nor recovered.
- After a command, call `-[TimelineController refreshAfterModelChange:]`: it
  reloads the timeline, syncs the engine and, deferred, rebuilds the
  inspector (deferred because the rebuild removes the control whose action
  is running).
- Menu actions go to `-[AppDelegate currentVideoDocument]`, the project in
  front; several projects can be open. It looks past a Mixer, Subtitles or
  Preferences window that is main (the document controller's
  `currentDocument` is nil then) to the frontmost project window.
- `VEDocumentController` must be created before anything asks for the shared
  document controller (see `main.m`); it replaces the untouched Untitled
  project when a file is opened.
- The inspector's row controls belong to its content view; its ivars are
  only references to the current rows and are cleared in `rebuildContent`.
- Without a window manager (test display) nothing becomes key by itself:
  click into a window before keyboard shortcuts, and use real keys
  (`xdotool key alt+w`) rather than `drive_ui menu_invoke` for window
  actions such as File > Close.
- No GCD. No fallbacks: fail hard (raise) instead of guessing.
- Everything the user changes goes on the command stack, including what
  looks like a setting: track mute and solo, the colour label, the media
  library (import, rename, remove), the title of a title clip. A change
  that bypasses the stack is neither undoable nor saved-state tracked nor
  recovered after a crash.
- Media lands where it belongs: sound on the music track at the playhead,
  titles on the title track at the playhead, pictures on the storyline.

## Recognizing without a model

- `VEPictureScan` and `VESoundScan` read the sizes of the packets first, then
  small pictures of the keyframes, then only what is left open. Their headers
  document the answers. What was not looked at is `coarse`: never turn it
  into a statement about the film.
- Raise `kVersion` in the source when answers change, or kept ones go on.
- A new rule needs material where it must hold and material where it must
  not: long takes with much movement, a turning camera, noise, flicker, two
  encodings of the same film (`t_Workers_PictureScan`, `t_Workers_SoundScan`).
  Prefer to say nothing to a wrong answer.
- Measure processor time of the children as well (`getrusage`): ffmpeg does
  nearly all the work.

## Extending VideoEdit

- Effects can be added as `.veeffect` plists in `Library/VideoEdit/Effects`
  of any GNUstep domain: an id, a label, a category, the MLT filter
  (`service`) and its numbers, each with the filter `property` it is
  written to. See `Resources/PluginExamples/vignette.veeffect`. A broken
  file or one whose id is taken is skipped, so a plugin can never change
  what a saved project's effect means.
- Title styles work the same way: a plist like those in
  `Resources/TitleTemplates` put into `Library/VideoEdit/TitleTemplates`
  joins the built-in styles in the Title Editor.

## Translations

- VideoEdit is translated into German. Mark every text the user reads
  with `_(@"...")`; names the model hands to the interface (effect,
  transition, motion and title style names, effect parameter names) are
  translated where they are shown, `_(definition.label)`.
- Add every new text to `English.lproj/Localizable.strings` and
  `German.lproj/Localizable.strings` (UTF-8); `t_Model_Translations`
  fails on a missing text or a translation that changes the placeholders.
  English gives the effect parameter keys (`gain-b`) their words.
- Texts about speech use `TL(@"...")` and the table `Transcript.strings`, so
  that a build with `speech=no` carries none of them
  (`t_Transcript_Texts`).
- Never decide what a menu or popup item means by its title: give it a
  tag or represented object, the title changes with the language.
- Titles in `@{ @"title": ... }` tables and similar literals are easy to
  miss; they need `_()` too (the View submenus did not have it).
- German words are longer. A dialog built with `VEDialogLayout` must list
  every row label in its `widthOfLabels:` (`t_Model_Translations` checks
  it); the inspector widens its label column after building the rows
  (`-widenLabelColumn`), and wrapped text is measured with the text system,
  because `-boundingRectWithSize:options:attributes:` returns one line.
- Try it: `./VideoEdit.app/VideoEdit -NSLanguages '(German)'`.

## Wording

- Use the terms of the industry, in the interface, the help and the manual:
  Codec, Bitrate, GOP Size, Audio Ducking, Keyframes, Stabilization,
  Transform, Opacity, Gain, Compressor, Chroma Key, J-cut. Users are meant to
  learn the names that they will hear and find elsewhere. Do not replace
  them by a description ("Steady the Picture") and do not hide them.
- Explain them in a tooltip: one or two plain sentences on what it does and
  when to use it, not the term again in other words. Every control with
  such a term has one. In German use the term that German editors use, which
  is often the English one (Keyframe, Codec, Ducking).

## Look of dialogs and panels

- `VEDialogLayout` labels paint the window colour behind their text (the
  old answer to bold text, see `Tests/EndToEnd/overdraw.sh`); in a tab
  view pane set `labelsFillBackground = NO` and use
  `+transparentLabelWithString:`, or the labels sit on grey bands.
- A plain `NSTextField` made as a label must `setDrawsBackground: NO`, or
  it shows as a white box; the inspector's rows are checked for that.
- Menu items added straight to a popup's menu keep their on-state image,
  which the popup then draws in its title; clear it
  (`setOnStateImage: nil`) as `VEMenuChoices` does.
- What can be done to clips stands once, in the table in
  `Controllers/VEClipMenu.m`; the Clip menu, the clip's context menu and
  the speed choices of the badge and the toolbar are made from it. A new
  entry needs an action in `MainWindowController+Clips.m`, a rule in
  `-reasonAgainstAction:tag:` for when it cannot apply, and no more:
  `t_Controllers_MenuAudit` and `t_Controllers_ClipSettings` find it.
- A dialog that belongs to the project runs with `+[VEDialogLayout runModal:]`:
  a sheet on the project's window with the desktop's theme, centered on it
  elsewhere. Its default button says what it does ("Change Speed"), not OK.
- A track that is hidden (`VETrack.hidden`) shows no picture and keeps its
  sound. `VECopyPlan` knows of it; whatever else walks the tracks for their
  pictures has to ask as well.
- Inspector rows span `-rowWidth` (what is visible), never
  `kInspectorWidth`; sliders take `-sliderWidth`.

## Timeline and engine facts

- Enhance Voice: `Voice/` makes a file, `VEVoiceCache` keeps it, and
  `-[VEMLTEngine mediaOfClip:...]` plays it in place of the clip's own
  sound; a video clip becomes a tractor of its picture and that file. Test
  tools have no model in their bundle: set `[VEVoiceCache
  sharedCache].modelPath`, and the cache folder with
  `+[VEWaveformStore setCacheBaseDirectory:]`. Raise `kSoundVersion` in
  `VoiceEnhanceSettings.m` with every change that is heard.
- Proxies: `VEDecodeSpeed` measures, `VEProxyManager` decides, makes and
  keeps them (one at a time, held while `busyTest` says something plays,
  records or exports), `VEProxyPreparation` is what a project's setting does.
  A proxy belongs to a file by path, size and time; raise `kRecipe` in
  `VEProxyManager.m` when proxies are made differently. Only the viewer's
  engine has `useProxies`; every other engine (export, still frame, the
  assistant's pictures, the sound that is played) reads the originals. In
  tests say how a film plays with `-setSpeed:forAsset:` and put another
  picture at `-placeOfProxyForAsset:` to see which of the two is shown. MLT
  reads the colours of a film without a note on them by its size, so a
  proxy must carry the note (`setparams`), and asking the encoder for it
  converts instead (`t_Engine_Proxies`).
- Storyline transitions live on the left clip's `transitionOut`; the
  storyline is packed (`-[VETimeline packMainTrack]`) after every change of
  lengths or transitions. Dissolves and wipes overlap the clips
  (min(duration, half of either clip)); dips through black or white do not.
- MLT: 8-digit `#` colors are `#AARRGGBB` (`#ff000000` is opaque black).
  When a color clip is the first input of `luma`, the RGBA preview comes out
  transparent; swap `a_track`/`b_track` and set `reverse=1`.
- `mlt_playlist_mix` puts the mix at `index` or `index + 1`; check with
  `mlt_playlist_clip_is_mix`.
- Engine fixture videos are colored only between x = 0.15 and 0.85.
- Titles are drawn only by `VETitleRenderer`, at the project's frame size,
  for both the video and the Title Editor's preview; font sizes are pixels
  of the video frame. Change title looks there, never in one caller.
- The default title font "Helvetica" does not exist on most systems. The
  Eau theme swizzles `+[NSFont fontWithName:size:]` to substitute it; before
  its fix on branch `fix-substitute-font-size` the substitute was always
  13 pt, so titles ignored the chosen size.
  `t_Controllers_TitlePreview` checks the size and fails with such a theme.

## Export without encoding (smart copy)

- `VEFilmExport` asks `VECopyPlan` (Model, Foundation only) which frames of
  the film are the pictures of a file as they are; `VESmartCopy` copies those
  packets with ffmpeg, lets melt render only the others and joins all. The
  plan's header lists every reason against a copy; `t_Model_CopyPlan` holds
  them, `t_Controllers_SmartCopy` compares whole films with the slow export.
- Anything new that changes a picture (an effect, an overlay, a setting of
  the export) needs a rule in `VECopyPlan`, or it is missing in copied
  stretches. When in doubt the plan says no.
- The film is checked before it gets its name (frame count, strict decoding
  over every seam, the first picture of every copied stretch against its
  file). A film that fails is rendered whole, and the log says why.
- Frames of our encoder go between copied ones only when it writes the
  file's parameter sets byte for byte (`VECopyProbe` tries); otherwise only
  cuts at group borders are copied. `defaults write VideoEdit
  SmartCopyMixesEncoders YES` allows parameter sets that change on the way
  (`avc3`), which not every player reads; never for HEVC.
- A copy begins only at an IDR picture; the key flag of a container is not
  enough, later pictures may look behind such a picture. `VECopyProbe` lists
  the IDR pictures and all parameter sets in one pass without decoding. A
  file with an edit list that hides pictures, a turned one, one with a
  variable frame rate, open groups or a second set of parameters is never
  copied.
- Not every key picture of a Matroska file is in its index: a jump with
  `-noaccurate_seek` can land a group early. Check pictures with an exact
  jump.
- Compare pictures of two files by their order (`settb=1/30,setpts=N`), not
  by time: a Matroska file counts in milliseconds and every third pair is a
  neighbour.
- A transport stream of two or three small pictures cannot be read back
  unless its tables are repeated (`pat_period`), and `-ss` before a copy
  needs `-copypriorss 0`, or the copy begins a group early.

## Git

- Commit directly to `main` (this repo has no `dev` branch). Commit and
  push only when the user says so.
- Messages: paragraphs without a headline, each saying what was wrong, what
  the user gains and how; plain ASCII, no double spaces, no AI attribution.
