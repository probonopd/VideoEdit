# What the helper and the application write to each other

`speech-helper` recognizes the speech of one file and ends. It reads its job from standard input and writes what it
hears to standard output, one line at a time. Standard error is for messages to people.

A line consists of fields separated by tabs and ends with a line feed. It is UTF-8. A tab, line feed, carriage return
or backslash inside a field is written `\t`, `\n`, `\r`, `\\`. Times are seconds in the file with three decimals and
always a point, whatever the language of the user is.

## To the helper

| Line | Meaning |
| --- | --- |
| `model` path | needed |
| `file` path | needed; anything ffmpeg reads |
| `language` code | without it, it is found out from the sound |
| `vocabulary` text | names to expect, separated by commas |
| `threads` number | preset 1 |
| `priority` `background` or `normal` | preset `background`: the lowest one |
| `range` start length | only this part; may come several times, in the order they are wanted. Without any, all |
| `go` | begins |

The helper ends when its standard input ends, whatever it is doing. The application therefore keeps it open as long as
it wants the answer, and need not care for the helper when it ends itself, or crashes.

## From the helper

| Line | Meaning |
| --- | --- |
| `hello` protocol version features | the first line: `1`, the version of whisper.cpp, what is used of the processor |
| `language` code confidence | which language was found; again when it changes, which it does only as long as the confidence was below 0.6 |
| `segment` start end language text | a sentence; its words follow |
| `word` start end confidence text | begins with a space where one belongs |
| `end` | the segment is complete |
| `progress` done of | seconds, summed up over the ranges. All segments before this place have been sent, and no word is cut there |
| `done` | the last line, when all went well |
| `error` kind message | the last line otherwise |

Kinds of errors: `notavailable` (no library for this processor, or no ffmpeg), `nomodel` (the file of the model cannot be read),
`unreadable` (the file has no sound or ffmpeg cannot read it), `failed`. An output that ends without `done` or `error`
means that the helper has crashed or was killed.

`speech-helper --check` only says `hello`, or `error notavailable`. `speech-helper --libraries` is for the tests: it names
the libraries that cannot be loaded, one `broken` line for each.
