#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Takes the screenshots of the guide again, from the running application.

    session.sh N USER up, and some seconds later
    session.sh N USER app -GSFilePath PROJECT.veproject -VEAgentControlAllowed NO
    shots.py N USER PROJECT.veproject [SHOT ...]

Works the display N of session.sh as USER with the sample film that sample_film.py made, and
writes screenshots/. With names of shots only those are taken. Needs drive_ui, xdotool,
xwininfo and ImageMagick. Every shot starts from the main window with nothing else open.
"""

import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
NUMBER, USER, PROJECT = sys.argv[1:4]
WANTED = sys.argv[4:]
SCREEN = os.path.join(tempfile.mkdtemp(prefix="ve-shots."), "screen.png")
SHOTS = []


def run(*command, check=True):
    done = subprocess.run(command, capture_output=True, text=True)
    if check and done.returncode != 0:
        raise SystemExit("%s: %s" % (" ".join(command), done.stderr.strip()))
    return done.stdout


def session(*command, check=True):
    return run(os.path.join(HERE, "session.sh"), NUMBER, USER, *command, check=check)


def display(*command, check=True):
    return run("env", "DISPLAY=:" + NUMBER, *command, check=check)


def drive(*command):
    tool = os.path.join(run("gnustep-config", "--variable=GNUSTEP_SYSTEM_TOOLS").strip(),
                        "drive_ui")
    with open("/tmp/ve-guide-%s/pid" % NUMBER) as f:
        return session("do", tool, "--pid", f.read().strip(), *command, check=False)


def menu(words):
    """Chooses a menu item by its titles, "Clip/Transition/Add Transition..."."""
    titles, places = [], []
    listing = drive("menu")
    for attempt in range(20):
        if listing:
            break
        time.sleep(1)               # just started, it does not answer yet
        listing = drive("menu")
    for line in listing.splitlines():
        cells = line.split("\t")
        if len(cells) < 3 or not cells[0].isdigit():
            continue
        depth = int(cells[0])
        titles, places = titles[:depth] + [cells[2]], places[:depth] + [cells[1]]
        if "/".join(titles) == words:
            # A command that opens a modal window does not answer before it is closed.
            tool = [os.path.join(HERE, "session.sh"), NUMBER, USER, "do",
                    os.path.join(run("gnustep-config",
                                     "--variable=GNUSTEP_SYSTEM_TOOLS").strip(), "drive_ui"),
                    "--pid", open("/tmp/ve-guide-%s/pid" % NUMBER).read().strip(),
                    "menu_invoke"] + places
            subprocess.Popen(tool, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(1.5)
            return
    raise SystemExit("there is no menu item " + words)


def frame_of(title):
    """The frame of a window with its title bar, on the screen."""
    window = display("xdotool", "search", "--onlyvisible", "--name", "^%s$" % title).split()
    if not window:
        raise SystemExit("no window is called " + title)
    window = window[-1]
    while True:
        root = parent = None
        for line in display("xwininfo", "-tree", "-id", window).splitlines():
            words = line.split()
            if line.strip().startswith("Root window id"):
                root = words[3]
            if line.strip().startswith("Parent window id"):
                parent = words[3]
        if parent == root:
            break
        window = parent
    found = {}
    for line in display("xwininfo", "-id", window).splitlines():
        if ":" in line:
            key, value = line.split(":", 1)
            found[key.strip()] = value.strip()
    return [int(found[k]) for k in ("Absolute upper-left X", "Absolute upper-left Y",
                                    "Width", "Height")]


def click(x, y):
    # Held for a moment, as by a hand: a shorter click is lost on a busy machine.
    display("xdotool", "mousemove", str(x), str(y), "sleep", "0.1", "mousedown", "1",
            "sleep", "0.12", "mouseup", "1", "sleep", "0.4")


def wheel(x, y, steps):
    display("xdotool", "mousemove", str(x), str(y), "click", "--repeat", str(abs(steps)),
            "--delay", "30", "5" if steps > 0 else "4")
    time.sleep(0.6)


def key(name):
    display("xdotool", "key", name)
    time.sleep(0.5)


def save(name, area):
    # The pointer goes where it covers nothing and shows no tooltip.
    display("xdotool", "mousemove", "1435", "895")
    time.sleep(0.6)
    display("import", "-window", "root", SCREEN)
    x, y, w, h = area
    run("convert", SCREEN, "-crop", "%dx%d+%d+%d" % (w, h, x, y), "+repage", "-strip",
        os.path.join(HERE, "screenshots", name + ".png"))
    print(name, w, h, flush=True)


def shot(function):
    SHOTS.append(function)
    return function


def dialog(name, item, title):
    """A window that a menu item opens and Escape closes."""
    menu(item)
    save(name, frame_of(title))
    key("Escape")


def main_frame():
    x, y, w, h = frame_of(os.path.basename(PROJECT) + ".*")
    return x, y, w, h


# Places in the main window at the size that it opens with on a display of 1440 x 900.
INTERVIEW = (880, 780)
SONG = (400, 834)
TITLE = (380, 665)
INSPECTOR = (1003, 138, 317, 443)
TIMELINE = (120, 612, 1200, 238)
EMPTY = (900, 715)


@shot
def main_window():
    save("main-window", main_frame())


@shot
def new_project():
    dialog("new-project", "File/New Project...", "New Project")


@shot
def library():
    save("library", (120, 138, 250, 443))


@shot
def viewer():
    click(178, 520)
    click(178, 520)
    save("viewer-media", (376, 138, 627, 443))
    click(*EMPTY)


@shot
def timeline():
    click(*INTERVIEW)
    save("timeline", TIMELINE)


@shot
def inspector():
    click(*INTERVIEW)
    click(*INTERVIEW)
    save("inspector-clip", INSPECTOR)
    wheel(1010, 400, 12)
    save("inspector-video", INSPECTOR)
    wheel(1010, 400, 24)
    save("inspector-audio", INSPECTOR)
    wheel(1010, 400, -40)


@shot
def title_editor():
    menu("Timeline/Add Title")
    save("title-editor", frame_of("Title Editor"))
    key("Escape")


@shot
def transition():
    dialog("transition", "Clip/Transition/Add Transition...", "Transition")


@shot
def speed():
    click(*INTERVIEW)
    click(*INTERVIEW)
    dialog("speed", "Clip/Speed/Custom...", "Speed")


@shot
def mixer():
    dialog("mixer", "Window/Mixer", "Mixer")


@shot
def subtitles():
    menu("Window/Subtitles")
    save("subtitles", frame_of("Subtitles"))
    key("Escape")


@shot
def record():
    dialog("record", "File/Record...", "Record")


@shot
def export():
    menu("File/Export...")
    x, y, w, h = frame_of("Export Movie")
    save("export", (x, y, w, h))
    click(x + 94, y + h - 30)
    time.sleep(0.5)
    save("export-more", frame_of("Export Movie"))
    x, y, w, h = frame_of("Export Movie")
    click(x + 94, y + h - 30)
    key("Escape")


@shot
def preferences():
    menu("VideoEdit/Preferences...")
    x, y, w, h = frame_of("Preferences")
    for name, at in (("general", 150), ("recording", 219), ("agents", 294), ("youtube", 366)):
        click(x + at, y + 50)
        click(x + at, y + 50)
        save("preferences-" + name, (x, y, w, h))
    key("Escape")


@shot
def transcript():
    """Needs the model ggml-base-q8_0.bin in the user's Speech Models folder."""
    menu("View/Transcript")
    menu("Timeline/Speech/Recognize Speech")
    time.sleep(40)
    save("transcript", (120, 138, 250, 443))
    menu("View/Transcript")


@shot
def help_window():
    dialog("help", "Help/How Do I...", "How Do I...")


def main():
    for function in SHOTS:
        if not WANTED or function.__name__ in WANTED:
            function()


if __name__ == "__main__":
    main()
