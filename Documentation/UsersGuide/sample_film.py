#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Makes the film that the pictures of the guide show, out of the media of sample_media.py.

Runs on the display of session.sh while VideoEdit is open there with Allow AI Agent
Control switched on; everything goes through videoeditctl, so the film is the same
each time and nobody has to click it together.

    sample_film.py MEDIA_FOLDER PROJECT.veproject
"""

import json
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOL = os.path.join(ROOT, "VideoEdit.app", "Resources", "videoeditctl")


def call(method, **values):
    arguments = [k + "=" + (v if isinstance(v, str) else json.dumps(v)) for k, v in values.items()]
    run = subprocess.run([TOOL, method] + arguments, capture_output=True, text=True)
    if run.returncode != 0:
        raise SystemExit("%s: %s" % (method, run.stderr.strip() or run.stdout.strip()))
    return json.loads(run.stdout)


def finished(job):
    while job["state"] in ("queued", "running"):
        time.sleep(0.2)
        job = call("job", job=job["job"])
    if job["state"] != "done":
        raise SystemExit("job ended as %s: %s" % (job["state"], job))
    return job


def main():
    media, project = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    film = call("documents")["documents"][0]["document"]
    names = ["Lake Morning.mp4", "Interview.mp4", "Sailing.mp4", "Forest Path.mp4",
             "Campfire.mp4", "Boats.jpg", "Evening.jpg", "Lake Song.wav", "Narration.wav"]
    # The first time VideoEdit asks in its window whether the folder may be used.
    finished(call("importMedia", document=film, paths=[os.path.join(media, n) for n in names]))
    m = {os.path.splitext(entry["filmText"])[0]: entry["id"]
         for entry in call("listMedia", document=film)["media"]}

    def apply(label, ops):
        revision = call("documents")["documents"][0]["revision"]
        return call("apply", document=film, revision=revision, label=label, ops=ops)

    apply("Put the Film Together", [
        {"op": "addClips", "media": [m["Lake Morning"]], "to": 6, "as": "lake"},
        {"op": "addClips", "media": [m["Interview"]], "to": 8, "as": "talk"},
        {"op": "addClips", "media": [m["Sailing"]], "to": 6, "as": "sail"},
        {"op": "addClips", "media": [m["Forest Path"]], "to": 5, "as": "path"},
        {"op": "addClips", "media": [m["Boats"]], "seconds": 4, "as": "boats"},
        {"op": "addClips", "media": [m["Campfire"]], "to": 6, "as": "fire"},
        {"op": "addTransition", "clips": ["$lake"], "kind": "dissolve", "seconds": 1},
        {"op": "addTransition", "clips": ["$fire"], "edge": "start", "kind": "fadeToBlack",
         "seconds": 1},
        {"op": "setFades", "clips": ["$fire"], "pictureOut": 1},
        {"op": "setMotion", "clips": ["$boats"], "motion": "panAndZoom"},
    ])
    apply("Titles, Music and Markers", [
        {"op": "addTitle", "at": 1, "seconds": 4, "text": "A Weekend at the Lake"},
        {"op": "addTitle", "at": 7, "seconds": 4, "text": "Anna Lind\nboat builder",
         "style": "lower-third"},
        {"op": "addClips", "media": [m["Evening"]], "seconds": 4, "track": "V2", "at": 15.5,
         "as": "evening"},
        {"op": "setTransform", "clips": ["$evening"], "scale": 0.35, "positionX": 560,
         "positionY": -300},
        {"op": "addClips", "media": [m["Lake Song"]], "to": 33, "track": "A1", "at": 0,
         "as": "song"},
        {"op": "setFades", "clips": ["$song"], "soundIn": 1, "soundOut": 3},
        {"op": "addMarker", "at": 13, "name": "On the Water"},
        {"op": "addMarker", "at": 28, "name": "Evening"},
    ])
    call("saveDocument", document=film, path=project)


if __name__ == "__main__":
    main()
