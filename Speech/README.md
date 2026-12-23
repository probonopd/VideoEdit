# Speech

Writes down what is said in a sound or video file, with the time of every word. All of it happens on the computer
itself; the network is only used to fetch a model, and only on request. This folder is complete in itself, so that it
can be copied into any application. It uses Foundation, libcurl and the `ffmpeg` and `ffprobe` programs, and nothing
else. Objective-C with manual retain/release, and a helper program in C++17.

## How it works

1. `SRRecognizer` starts the helper program `speech-helper` and gives it a job. The two write lines to each other,
   see [PROTOCOL.md](PROTOCOL.md).
2. The helper has ffmpeg read the sound, piece by piece, so that a film of several hours needs no more memory than a
   short one.
3. A small network (Silero) says for every 32 ms whether somebody speaks. Only that is recognized. It is divided at
   pauses into pieces of at most 29 seconds.
4. whisper.cpp recognizes each piece. The time of a word comes from where the network listens while it writes the word
   (dynamic time warping of its attention).

The helper has the lowest priority unless `inBackground` is NO. Its memory goes back at the end, a crash of it is an
error like any other, and it ends when the application does, however that happens. It is not started with `NSTask`:
pausing and stopping has to reach ffmpeg as well, and the base library can lose the end of a task that is over quickly.

## Using it

```objc
SRModel *model = [SRModel modelWithIdentifier: @"base-q8_0"];       // or +recommendedModel
if (!model.isInstalled)
  download = [[model downloadWithDelegate: self] retain];           // only when the user asks for it

SRRecognizer *recognizer = [[SRRecognizer alloc] initWithModel: model];
recognizer.delegate = self;                                        // sentences, progress, the end
[recognizer startWithFile: path error: &error];
```

`SpeechRecognition.h` explains the rest. A run that was interrupted goes on when `ranges` is what was still missing; the
progress is only told at places where no word is cut.

## Copying it

Copy the folder. Compile `SR*.m` with the application and link libcurl. Run `make -C Speech/Engine`, which needs a C++17
compiler, make and nothing else, and put the folder `SpeechEngine` that it makes into the resources of the application,
with the licenses in it. All sentences the user can get to see are in `SpeechTexts.strings`.

## Models

They have the names and the files of the [whisper.cpp collection](https://huggingface.co/ggerganov/whisper.cpp), in one
certain state of it, with their checksums in `SRModel.m`. They are looked for

- in `Whisper/Models` in the user's Application Support folder, where the Whisper application of Gershwin keeps them,
- in the application's own `Speech Models` folder, also in Application Support,
- in the same Whisper folder of the other domains, in `SpeechModels` among the resources of the application, and below
  `/usr/share`, `/usr/local/share` and `/usr/pkg/share` in `whisper.cpp`, `whisper-cpp`, their `models`, and
  `whisper.cpp-model-<name>`.

A download goes to Whisper's folder if there is one, so that the file is there once for both, and else to the own one.
Only files that were downloaded here are ever removed; `isSharedWithWhisper` tells when to warn before that. The words
that the user has given Whisper to expect are used here, too. Nothing else of Whisper is read or changed.

### Which one

`+recommendedModel` is `small-q8_0` with four processors and 3 GB of memory or more, `base-q8_0` with two and 1 GB, else
`tiny-q8_0`. Mistakes in a hundred words (wrong, missing or too many), processor time as a part of the length of the
sound with one thread and the `avx512` library, and the memory of the helper:

| Model | File | English, read | English | German | Time | Memory |
| --- | --- | --- | --- | --- | --- | --- |
| `tiny-q5_1` | 32 MB | 9.8 | 21.0 | 27.7 | 0.12 to 0.19 | 240 MB |
| `tiny-q8_0` | 44 MB | 8.3 | 19.0 | 28.7 | 0.09 to 0.11 | 250 MB |
| `tiny` | 78 MB | 7.8 | 18.8 | 27.7 | 0.11 to 0.15 | 280 MB |
| `base-q5_1` | 60 MB | 6.4 | 12.5 | 14.9 | 0.33 to 0.46 | 280 MB |
| `base-q8_0` | 82 MB | 6.6 | 12.7 | 15.1 | 0.20 to 0.24 | 310 MB |
| `base` | 148 MB | 6.8 | 13.1 | 14.4 | 0.21 to 0.23 | 370 MB |
| `small-q5_1` | 190 MB | 4.6 | 7.9 | 6.7 | 1.1 to 1.7 | 540 MB |
| `small-q8_0` | 264 MB | 3.7 | 7.9 | 6.2 | 0.54 to 0.80 | 610 MB |
| `small` | 488 MB | 3.7 | 7.9 | 6.2 | 0.60 to 0.80 | 820 MB |

"English, read" is 150 s of LibriSpeech (dev-clean, 409 words), the others are 280 s of FLEURS (dev, 457 and 390 words),
which has many names and numbers. A number written in digits instead of letters counts as a mistake in part, so the
true numbers are a little lower; a difference of one or two says nothing with so few words. Models with 5 bits are
smaller but slower than those with 8, which are as good as the full ones. The larger models were not measured.

Threads: processor time for the first minute, where one thread took 0.15, 0.29 and 1.02 (tiny, base, small with 8 bits),
was 0.17, 0.34 and 1.18 with two and 0.45, 0.83 and 2.29 with four. The computer had four processors and was busy with
other work, which makes all times uncertain by about a third and four threads look worse than they are on an idle one.
How much sooner more threads are done could not be measured there. Half of the processors are used, at most four.

Times of words, from the same recording (its alignment was made by others with the Montreal Forced Aligner): half of the
beginnings are off by less than 0.04 s and nine of ten by less than 0.14 s with base and small, 0.08 and 0.18 s with tiny.
The times whisper.cpp gives without the time warping were off by 0.12 and 0.44 s with tiny.

What is no speech: silence, pink, brown and white noise and a synthetic tune, 45 s each (`t_SpeechReal`), and three
minutes of street noise, dogs, horns, playing children and air conditioners (UrbanSound8K) give no text at all. Without
the detector of speech, tiny made "Hello, welcome to my channel. Today I will show you how to make a simple recipe." out
of a minute of pink noise.

## whisper.cpp

`ThirdParty/whisper.cpp` is version 1.9.6 (commit 96ec4d9823e9d0211944172da35f9f29134af990, with ggml 1.0.0), MIT
license, unchanged, only the files that are needed for the processor. `ThirdParty/silero-vad` is the model of Silero VAD
6.2.0, MIT license, in the form whisper.cpp reads. Neither is in Debian 13, so depending on a package would leave most
systems without the feature.

What ggml calls a variant is one library for each kind of processor, all in `SpeechEngine`; the helper takes the best one
that works. This is the same sound with the model tiny-q8_0 and one thread, processor time as a part of the length of the
sound:

| Library | Processors | Time | Size |
| --- | --- | --- | --- |
| `x64` | all with 64 bits | 0.45 | 0.9 MB |
| `sse42` | Intel since 2008, AMD since 2011 | 0.27 | 1.0 MB |
| `avx` | since 2011 | 0.18 | 1.3 MB |
| `avx2` | since 2013, AMD since 2015 | 0.10 | 1.4 MB |
| `avx512` | with VNNI and VBMI: Intel since 2019, AMD since 2022 | 0.08 | 1.6 MB |

So one library for all would be five times as slow, and one made for the computer that builds it would not run on others.
On ARM there are `armv8`, `dotprod` and `i8mm`; every other processor gets one library in plain C. The whole folder is
8 MB. Building it takes four minutes of processor time, nearly all for these libraries.

`Engine/GNUmakefile` replaces the CMake files of whisper.cpp, which would be one more thing to install. `Patience.h`
changes one thing while compiling: threads that wait for each other let other programs go first. Without that, two
threads on a busy computer took ten times as long as one.

To update it: replace the files in `ThirdParty/whisper.cpp` by those of the new version, compare the file lists and the
flags in `Engine/GNUmakefile` with `src/CMakeLists.txt`, `ggml/src/CMakeLists.txt` and
`ggml/src/ggml-cpu/CMakeLists.txt`, change the versions at its top, and run the tests and `Tests/measure.py`.
`t_SpeechRecognizer` loads each library completely: one with a missing function would only be passed over, and the work
be slow.

## Tests

`cd Tests && make`, then the tools `t_*` in `Tests/obj`. They need ffmpeg and python3, not the network. `t_SpeechReal`
really recognizes something when a model is installed or `SPEECH_MODELS` names a folder with one, and says so when not.
`speech-write` is a command to try it. `measure.py` makes the numbers above.
