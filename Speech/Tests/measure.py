#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
"""How well and how fast speech is recognized: the numbers of ../README.md.

  measure.py folder-of-models "model ..." language sound.wav reference.json
             [threads] [seconds]

The reference is a list of {"word", "start", "end"}, or of {"text", "start",
"end"} for whole sentences; then the times of words are not judged. Prints
one line for each model: mistakes in percent of the words (words that are
wrong, missing or too many), processor time as a part of the length of the
sound, memory, and by how many seconds the beginnings and the ends of the
words are off: half of them by less, and nine of ten by less.

Processor time is measured, not the clock, so that other programs do not
disturb it much. It is that of the helper and of ffmpeg."""
import json
import os
import re
import subprocess
import sys
import unicodedata

HELPER = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                      "..", "SpeechEngine", "speech-helper")
SAME = {"mr": "mister", "mrs": "missus", "dr": "doctor",
        "zero": "0", "two": "2", "three": "3", "four": "4", "five": "5",
        "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
        "null": "0", "zwei": "2", "drei": "3", "vier": "4", "fünf": "5",
        "sechs": "6", "sieben": "7", "acht": "8", "neun": "9", "zehn": "10"}


def plain(text):
    """The words without what is only a matter of spelling."""
    text = unicodedata.normalize("NFC", text.lower())
    text = re.sub(r"[-–—/]", " ", text)
    text = re.sub(r"[^\w\s]", "", text)
    return [SAME.get(word, word).replace("ß", "ss") for word in text.split()]


def compare(right, heard):
    """The number of mistakes, and which words belong together."""
    rows = [list(range(len(heard) + 1))]
    for i, word in enumerate(right, 1):
        row = [i]
        for j, other in enumerate(heard, 1):
            row.append(min(rows[-1][j - 1] + (word != other),
                           rows[-1][j] + 1, row[-1] + 1))
        rows.append(row)
    i, j, pairs = len(right), len(heard), []
    while i and j:
        if rows[i][j] == rows[i - 1][j - 1] + (right[i - 1] != heard[j - 1]):
            i, j = i - 1, j - 1
            if right[i] == heard[j]:
                pairs.append((i, j))
        elif rows[i][j] == rows[i - 1][j] + 1:
            i -= 1
        else:
            j -= 1
    return rows[-1][-1], pairs


def recognize(model, language, sound, threads, seconds):
    job = [f"model\t{model}", f"file\t{sound}", f"language\t{language}",
           f"threads\t{threads}", "priority\tnormal"]
    if seconds:
        job.append(f"range\t0.000\t{seconds:.3f}")
    job.append("go\n")
    helper = subprocess.Popen([HELPER], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True,
                              encoding="utf-8")
    helper.stdin.write("\n".join(job))
    helper.stdin.flush()
    words, done, last = [], 0.0, ""
    for line in helper.stdout:
        fields = line.rstrip("\n").split("\t")
        last = fields[0]
        if fields[0] == "word":
            for word in plain(fields[4]):
                words.append((word, float(fields[1]), float(fields[2])))
        elif fields[0] == "progress":
            done = float(fields[1])
        elif fields[0] == "error":
            sys.exit(line)
    if last != "done":
        sys.exit("the helper has crashed")
    _, _, used = os.wait4(helper.pid, 0)
    return words, done, used.ru_utime + used.ru_stime, used.ru_maxrss / 1024


def spread(errors):
    errors = sorted(abs(error) for error in errors)
    return f"{errors[len(errors) // 2]:.2f} {errors[len(errors) * 9 // 10]:.2f}"


def main():
    folder, models, language, sound, reference = sys.argv[1:6]
    threads = int(sys.argv[6]) if len(sys.argv) > 6 else 1
    seconds = float(sys.argv[7]) if len(sys.argv) > 7 else 0.0
    right = []
    for entry in json.load(open(reference, encoding="utf-8")):
        if seconds and entry["end"] > seconds:
            break
        for word in plain(entry.get("word") or entry["text"]) or [""]:
            right.append((word, entry["start"], entry["end"]))
    if seconds:
        seconds = min(seconds, right[-1][2] + 0.3)
    with_times = "word" in json.load(open(reference, encoding="utf-8"))[0]
    for model in models.split():
        words, done, time, memory = recognize(
            os.path.join(folder, f"ggml-{model}.bin"), language, sound,
            threads, seconds)
        mistakes, pairs = compare([word[0] for word in right],
                                  [word[0] for word in words])
        line = (f"{model:16} {language} threads {threads} words {len(right)} "
                f"mistakes {100 * mistakes / len(right):5.1f} % "
                f"time {time / done:.3f} memory {memory:.0f} MB")
        if with_times:
            line += (" starts " + spread(words[j][1] - right[i][1]
                                         for i, j in pairs)
                     + " ends " + spread(words[j][2] - right[i][2]
                                         for i, j in pairs))
        print(line, flush=True)


if __name__ == "__main__":
    main()
