# Voice

Makes a spoken recording sound right with one switch: takes the noise out, evens out the level and brings it to the
usual loudness. This folder is complete in itself, so that it can be copied into any application. It uses Foundation
and the `ffmpeg` program (version 5.1 or later, built with `arnndn`, which is always there unless it was left out on
purpose), and nothing else. Objective-C with manual retain/release.

## What it does

| Stage | FFmpeg filter | Purpose |
| --- | --- | --- |
| High-Pass Filter | `highpass` | rumble below 80 Hz |
| Noise Reduction | `lowpass`, `afftdn`, `arnndn` | nothing above 12 kHz; steady hiss by spectral subtraction; then RNNoise, a small neural network that knows speech from noise |
| Expander | `sidechaingate` | lowers the pauses; hears each word 30 ms ahead, so none loses its beginning |
| Leveler | `dynaudnorm` | slow changes of level, over several seconds |
| Compressor | `acompressor` | loud and quiet words |
| De-Esser | `acrossover`, `acompressor`, `amix` | what lies above 5 kHz, compressed by itself |
| Loudness | `ebur128`, `volume` | measured, then one fixed gain to -16 LUFS (heard from two loudspeakers: a mono file alone reads -19), at most 20 dB, none for silence |
| Limiter | `alimiter` | peaks at -1.5 dB |

The noise goes first, because every later stage would raise it. The presets Light, Medium and Strong differ in the
numbers in `kNumbers` in `VoiceEnhanceChain.m`, and each stage can be left out. FFmpeg's own `deesser` is not used: in
version 7.1 it changes nothing that can be measured.

The result is a WAV file of 16 bits and 48 kHz, exactly as long as the original, with nothing moved in time. A recording
that begins later than its file, or has a gap, gets silence there. It is mono when both sides have the same sound,
unless `alwaysStereo` is set.

Meant for speech. Noise reduction takes music for noise.

## Copying it

Copy `Voice*.h`, `Voice*.m` and `VoiceModel/` and, if you like, `Tests/`. Compile the `.m` files with the application
and put `VoiceModel` into its resources, including `COPYING.rnnoise`: the licence wants to be passed on. Copy the lines
of `VoiceEnhanceTexts.strings` into the strings file of the application and translate them there; all texts come out of
this folder in English and are the keys for that.

## Using it

```objc
VoiceEnhancer *enhancer = [[[VoiceEnhancer alloc]
  initWithFFmpegPath: @"/usr/bin/ffmpeg"
           modelPath: [[NSBundle mainBundle] pathForResource: @"std" ofType: @"rnnn"
                                                 inDirectory: @"VoiceModel"]
           inputPath: recording
          outputPath: processed
            settings: [VoiceEnhanceSettings defaultSettings]] autorelease];
enhancer.progressHandler = ^(double progress) { ... };
enhancer.completionHandler = ^(NSError *error) { ... };   // nil: the file is there
[enhancer start];                                         // -cancel to stop
```

Both handlers come on the main thread. `-run:` does the same and waits for it. Keep the result under a name with
`-[VoiceEnhanceSettings identifier]` in it: that changes with the settings and with every version of this code that
sounds different. Raise `kSoundVersion` when you change a number.

While recording: `+[VoiceEnhanceChain liveFilterForSettings:modelPath:]` gives the value for `-af` of the ffmpeg that
records. A fixed gain stands in for the measured one, so the loudness is only near to -16 LUFS. Keep the untouched sound
as well, for example as a second output of the same ffmpeg: nothing brings back what was taken out.

## Tests

```sh
cd Tests && make && for t in Settings Chain r; do ./obj/t_VoiceEnhance$t; done
obj/voice-enhance /usr/bin/ffmpeg ../VoiceModel/std.rnnn in.wav out.wav medium
```

They speak with the `flite` filter of FFmpeg and measure: how far quiet and loud sentences lie apart, the pauses, the
loudness, the peak, the beginning of the first word, the length and the shift.

## The model

`VoiceModel/std.rnnn` is the network that Xiph.Org published with RNNoise (https://github.com/xiph/rnnoise), written
in the text format of `arnndn`. All 87503 weights are the numbers of `src/rnn_data.c` in commit cdf196b of 2017-09-19 by
Jean-Marc Valin, compared one by one; the other 18 numbers of the file are the sizes and the activation functions of its
layers. That source is under the BSD licence in `COPYING.rnnoise`, which is the `COPYING` of the same commit. The
file itself comes from https://github.com/richardpl/arnndn-models. The paper on RNNoise (arXiv 1709.08243) names what it
was trained with: the McGill TSP and the NTT Multi-Lingual speech databases, and noises of its own.
