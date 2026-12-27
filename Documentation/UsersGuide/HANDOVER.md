# VideoEdit User's Guide: handover

The guide is written for people who have never edited a film. It covers the
whole application, from the first import to the upload.

## What is where

| Place | Holds |
|---|---|
| `src/*.txt`, `src/chapters.txt` | the chapters, and their order |
| `screenshots/` | pictures of the running application, made by `shots.py` |
| `illustrations/` | drawings, written by hand as SVG in black and gray |
| `build_guide.py` | builds the PDFs, the EPUB and the Publish document into `build/` |
| `session.sh` | an isolated desktop with VideoEdit for the screenshots |
| `sample_media.py` | generates the films, photos and sounds in the pictures |
| `sample_film.py` | puts them together into the project in the pictures |

`build/` is not checked in.

## Building

Build VideoEdit first: `make` draws the icon on the title page.

The pages are laid out by Publish, driven by the guide builder that comes
with it. That is not part of this repository: `RENAISSANCE_DIR` has to name a
checkout of Renaissance in which Publish is built. The build stops with a
message when it is not set, and when the font Inter, from which the symbols of
the keys are taken, is not found by fontconfig.

```sh
RENAISSANCE_DIR=/path/to/renaissance python3 -I build_guide.py
RENAISSANCE_DIR=/path/to/renaissance python3 -I build_guide.py --only 70-sound.txt
```

It checks the result itself (sideheads, empty pages, labels on top of each
other, contents, PDF, EPUB with `epubcheck`) and ends with an error when
something is wrong. Look at the pages all the same.

The markup is one paragraph per line, plain ASCII. The commands in use are
`@chapter`, `@unnumbered`, `@h1`, `@side`, `@step`, `@bullet`, `@tip`,
`@warning`, `@figure`, `@call`, `@table`, `@keyhead` and `@key`; `{cmd}`,
`{shift}`, `{opt}` and `{delete}` are keys, `{ref:Title}` points to a chapter
or a heading.

## New screenshots

```sh
python3 -I sample_media.py /home/USER/Movies
./session.sh 82 USER up
./session.sh 82 USER app
./sample_film.py /home/USER/Movies /home/USER/Movies/Lake.veproject
./session.sh 82 USER quit
./session.sh 82 USER app -GSFilePath /home/USER/Movies/Lake.veproject -VEAgentControlAllowed NO
./shots.py 82 USER /home/USER/Movies/Lake.veproject
```

Run them as root or with sudo, for a test user, on a display that nobody
uses. `sample_film.py` needs **Allow AI Agent Control** in the Preferences of
that user. Wait some seconds between `up` and `app`: the window manager has to
be ready first. The shot `transcript` needs the speech model
`ggml-base-q8_0.bin` in the user's folder `Speech Models`.

## Rules

- Say what the reader gains first, then the steps. Short sentences, US
  spelling, no em dash.
- Use the term of the trade, and explain it in plain words where it first
  appears. It also belongs into `a2-glossary.txt`, which has the same words as
  `Panels/VEGlossary.m`.
- Try every statement in the application before writing it down.
- When something is odd, change the application, not the text.
- Names on the screen are bold and exactly as they are on the screen. When a
  menu item changes, search `src/` for it.
