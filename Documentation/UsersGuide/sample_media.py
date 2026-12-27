#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Draws the sample media of the guide: a day at the lake.

    python3 -I sample_media.py OUTPUT_DIRECTORY

Everything is drawn or synthesized here, so the pictures in the guide belong
to nobody else. Writes four shots and an interview with sound, two photos,
music and a narration. Needs Pillow, ffmpeg and espeak-ng.
"""

import concurrent.futures
import math
import os
import random
import struct
import subprocess
import sys
import wave

from PIL import Image, ImageDraw, ImageFilter

W, H, FPS = 1280, 720, 25
RATE = 48000


def mix(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


def sky(top, bottom, height=H):
    strip = Image.new("RGB", (1, height))
    for y in range(height):
        strip.putpixel((0, y), mix(top, bottom, y / height))
    return strip.resize((W, height))


def ridge(seed, base, rough, step=8):
    """The outline of a row of hills, wider than the picture so that it can pass by."""
    r = random.Random(seed)
    waves = [(r.uniform(.002, .012), r.uniform(0, 6.3), r.uniform(.3, 1)) for _ in range(6)]
    return [(x, base - rough * sum(a * math.sin(f * x + p) for f, p, a in waves) / 2)
            for x in range(-200, W + 400, step)]


def hills(draw, points, color, dx=0):
    draw.polygon([(x - dx, y) for x, y in points] + [(W + 400, H), (-200, H)], fill=color)


def water(draw, y0, t, light, dark, seed=3):
    draw.rectangle((0, y0, W, H), fill=dark)
    r = random.Random(seed)
    for _ in range(150):
        y = y0 + (H - y0) * r.random() ** 1.6
        near = (y - y0) / (H - y0)
        x = (r.random() * W + 30 * math.sin(t * .8 + r.random() * 6)) % W
        half = 8 + 60 * near
        draw.line((x - half, y, x + half, y), fill=mix(dark, light, r.random() * .7),
                  width=1 + int(3 * near))


def tree(draw, x, y, size, color):
    draw.rectangle((x - size * .05, y - size * .3, x + size * .05, y), fill=(70, 50, 40))
    for k in range(3):
        top, half = y - size * (.45 + .27 * k), size * (.32 - .08 * k)
        draw.polygon([(x, top - size * .28), (x - half, top + size * .15),
                      (x + half, top + size * .15)], fill=color)


def boat(draw, x, y, s, hull=(150, 50, 40)):
    draw.polygon([(x - 60 * s, y), (x + 60 * s, y), (x + 42 * s, y + 22 * s),
                  (x - 45 * s, y + 22 * s)], fill=hull)
    draw.line((x, y, x, y - 125 * s), fill=(80, 60, 50), width=max(2, int(4 * s)))
    draw.polygon([(x + 5 * s, y - 120 * s), (x + 5 * s, y - 12 * s), (x + 58 * s, y - 12 * s)],
                 fill=(250, 246, 236))
    draw.polygon([(x - 5 * s, y - 105 * s), (x - 5 * s, y - 12 * s), (x - 42 * s, y - 12 * s)],
                 fill=(238, 226, 205))


SKIES = {"day": sky((90, 160, 215), (225, 238, 245)), "dawn": sky((70, 80, 140), (250, 190, 140)),
         "dusk": sky((60, 40, 95), (250, 140, 80)), "room": sky((222, 214, 200), (196, 184, 166))}
FAR, NEAR, SHORE = ridge(1, 330, 60), ridge(5, 400, 45), ridge(9, 600, 14)


def lake_morning(t):
    im = SKIES["dawn"].copy()
    d = ImageDraw.Draw(im)
    y = 330 - 14 * t
    d.ellipse((840, y - 55, 950, y + 55), fill=(255, 236, 190))
    hills(d, FAR, (120, 110, 150), 6 * t)
    hills(d, NEAR, (75, 80, 115), 14 * t)
    water(d, 440, t, (255, 205, 160), (95, 95, 140))
    return im


def sailing(t):
    im = SKIES["day"].copy()
    d = ImageDraw.Draw(im)
    for k, (x, y) in enumerate(((180, 110), (620, 70), (1050, 150))):
        for j in range(4):
            cx = x + j * 45 + t * (6 + 2 * k)
            d.ellipse((cx, y - 18 * (j % 2), cx + 90, y + 44), fill=(250, 252, 254))
    hills(d, FAR, (125, 160, 175))
    hills(d, NEAR, (80, 130, 95))
    water(d, 440, t, (235, 246, 250), (55, 120, 165))
    boat(d, 180 + 85 * t, 520 + 5 * math.sin(2 * t), 1.5)
    boat(d, 950 - 18 * t, 462 + 2 * math.sin(2.4 * t), .55, (40, 70, 120))
    return im


def forest_path(t):
    im = SKIES["day"].copy()
    d = ImageDraw.Draw(im)
    hills(d, FAR, (150, 180, 170), 10 * t)
    r = random.Random(12)
    for depth in range(4):
        dx = (12 + 26 * depth) * t
        for _ in range(13 - 2 * depth):
            x = r.uniform(-60, W + 420) - dx
            tree(d, x, 470 + 62 * depth, 170 + 95 * depth + r.uniform(-25, 25),
                 mix((130, 170, 140), (25, 75, 45), depth / 3))
        d.rectangle((0, 465 + 62 * depth, W, H), fill=mix((160, 185, 130), (70, 105, 55), depth / 3))
    d.polygon([(560 - 30 * t, 655), (640 - 30 * t, 655), (900, H), (380, H)], fill=(196, 172, 132))
    return im


def campfire(t):
    im = SKIES["dusk"].copy()
    d = ImageDraw.Draw(im)
    r = random.Random(4)
    for _ in range(60):
        x, y = r.uniform(0, W), r.uniform(0, 240)
        d.point((x, y), fill=(255, 245, 230))
    hills(d, FAR, (70, 45, 85))
    hills(d, SHORE, (35, 28, 45))
    for x, s in ((120, 330), (260, 260), (1060, 300), (1190, 370)):
        tree(d, x, 610, s, (22, 24, 38))
    glow = Image.new("L", (W, H), 0)
    size = 210 + 14 * math.sin(9 * t) + 9 * math.sin(23 * t)
    ImageDraw.Draw(glow).ellipse((640 - size, 590 - size, 640 + size, 590 + size), fill=120)
    im.paste((255, 150, 60), (0, 0), glow.resize((W // 8, H // 8)).filter(
        ImageFilter.GaussianBlur(9)).resize((W, H)))
    d = ImageDraw.Draw(im)
    for k, color in enumerate(((225, 80, 30), (250, 150, 40), (255, 225, 120))):
        w, h = 58 - 16 * k, 150 - 42 * k
        lean = 13 * math.sin(7 * t + k)
        d.polygon([(640 - w, 625), (640 - w * .7, 625 - h * .5), (640 + lean, 625 - h),
                   (640 + w * .7, 625 - h * .5), (640 + w, 625)], fill=color)
    d.line((570, 640, 710, 618), fill=(85, 52, 35), width=20)
    d.line((570, 618, 710, 640), fill=(65, 40, 28), width=20)
    return im


def interview(t):
    """A person by a window; the mouth moves while the words are heard."""
    im = SKIES["room"].copy()
    d = ImageDraw.Draw(im)
    d.rectangle((90, 90, 430, 440), fill=(245, 243, 238))
    im.paste(SKIES["day"].crop((0, 0, 310, 320)), (105, 105))
    hills_at = [(105 + k * 31, 330 - 40 * math.sin(k * .7)) for k in range(11)]
    d.polygon(hills_at + [(415, 425), (105, 425)], fill=(95, 145, 110))
    d.rectangle((255, 90, 265, 440), fill=(245, 243, 238))
    sway = 4 * math.sin(t * 1.3)
    x, y = 800 + sway, 300 + 2 * math.sin(2.1 * t)
    d.rounded_rectangle((x - 210, y + 175, x + 210, H + 60), 90, fill=(60, 95, 120))
    d.rectangle((x - 45, y + 100, x + 45, y + 200), fill=(214, 164, 132))
    d.ellipse((x - 112, y - 145, x + 112, y + 145), fill=(228, 180, 148))
    d.pieslice((x - 122, y - 165, x + 122, y + 100), 180, 360, fill=(75, 50, 40))
    blink = 2 if (t % 3.1) < .12 else 11
    for side in (-42, 42):
        d.ellipse((x + side - 10, y - blink, x + side + 10, y + blink), fill=(45, 35, 35))
    mouth = 5 + 11 * abs(math.sin(11 * t)) * (0 if t % 2.9 > 2.4 else 1)
    d.ellipse((x - 32, y + 72 - mouth, x + 32, y + 72 + mouth), fill=(140, 60, 60))
    return im


SHOTS = {"Lake Morning": (lake_morning, 8), "Sailing": (sailing, 10),
         "Forest Path": (forest_path, 9), "Campfire": (campfire, 8), "Interview": (interview, None)}
SPOKEN = {
    "Interview": "We come here every summer. Um, the lake is quiet in the morning. "
                 "You can hear the birds, and nothing else. Then the boats go out.",
    "Narration": "One day at the lake. It begins before the sun is over the hills, "
                 "and it ends beside the fire.",
}


def run(*arguments, **options):
    subprocess.run(["ffmpeg", "-y", "-v", "error", *arguments], check=True, **options)


def length(path):
    with wave.open(path) as sound:
        return sound.getnframes() / sound.getframerate()


def speak(name, folder):
    path = os.path.join(folder, name + ".wav")
    raw = path + ".raw.wav"
    subprocess.run(["espeak-ng", "-v", "en-us", "-s", "140", "-w", raw, SPOKEN[name]], check=True)
    run("-i", raw, "-af", "volume=0.8,apad=pad_dur=0.6", "-ar", str(RATE), path)
    os.remove(raw)
    return path


def nature(path, seconds, seed):
    """Wind and water: noise that swells."""
    run("-f", "lavfi", "-i", f"anoisesrc=color=brown:r={RATE}:d={seconds}:seed={seed}:a=0.4",
        "-af", "highpass=f=120,tremolo=f=0.2:d=0.6,volume=0.6", path)


def film(name, folder):
    draw, seconds = SHOTS[name]
    sound = os.path.join(folder, name + ".sound.wav")
    if seconds is None:
        os.replace(speak(name, folder), sound)
        seconds = length(sound)
    else:
        nature(sound, seconds, len(name))
    encoder = subprocess.Popen(
        ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
         "-r", str(FPS), "-i", "-", "-i", sound, "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
         "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k", "-shortest",
         os.path.join(folder, name + ".mp4")], stdin=subprocess.PIPE)
    for n in range(int(seconds * FPS)):
        encoder.stdin.write(draw(n / FPS).tobytes())
    encoder.stdin.close()
    if encoder.wait() != 0:
        raise SystemExit(f"ffmpeg could not write {name}")
    os.remove(sound)


def music(folder, seconds=48):
    """Plucked chords, four to the bar."""
    chords = [(261.6, 329.6, 392.0), (220.0, 261.6, 329.6), (174.6, 220.0, 261.6), (196.0, 246.9, 293.7)]
    samples = [0.0] * (seconds * RATE)
    for beat in range(seconds * 2 - 4):
        chord = chords[beat // 8 % 4]
        for f, gain in ((chord[(beat * 2) % 3] * 2, .5), (chord[0] / 2, .6 if beat % 4 == 0 else 0)):
            start = beat * RATE // 2
            for n in range(int(RATE * 1.4)):
                t = n / RATE
                samples[start + n] += gain * math.exp(-3.2 * t) * (
                    math.sin(6.2832 * f * t) + .35 * math.sin(12.566 * f * t))
    peak = max(map(abs, samples))
    with wave.open(os.path.join(folder, "Lake Song.wav"), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(struct.pack("<h", int(24000 * s / peak)) for s in samples))


def photos(folder):
    sailing(4.2).save(os.path.join(folder, "Boats.jpg"), quality=92)
    campfire(1.0).save(os.path.join(folder, "Evening.jpg"), quality=92)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        jobs = [pool.submit(film, name, folder) for name in SHOTS]
        jobs += [pool.submit(music, folder), pool.submit(photos, folder),
                 pool.submit(speak, "Narration", folder)]
        for job in jobs:
            job.result()


if __name__ == "__main__":
    main()
