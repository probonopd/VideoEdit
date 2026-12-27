#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Builds the VideoEdit User's Guide from src/, screenshots/ and illustrations/.

The page layout is made by Publish, driven by the guide builder that comes with it. That
builder is not part of this repository: say where it is with RENAISSANCE_DIR (a checkout of
Renaissance, with Publish built in it). What is particular to this guide is here: its title,
its front matter, its folder and the repository whose revision it names.

    RENAISSANCE_DIR=/path/to/renaissance ./build_guide.py [--out DIR] [--only FILE]
                                                         [--one-sided] [--no-pictures]
"""

import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TITLE = "VideoEdit User's Guide"
SUBJECT = "How to make a film with VideoEdit"
KEYWORDS = "VideoEdit, video editing, film, timeline, export, GNUstep"
SUMMARY = "Video editing from the first clip to the finished film."


def load_engine():
    where = os.environ.get("RENAISSANCE_DIR")
    if not where:
        raise SystemExit("RENAISSANCE_DIR is not set: it names the checkout of Renaissance "
                         "whose Publish lays out this guide (see HANDOVER.md)")
    folder = os.path.join(where, "Publish", "Docs", "UsersGuide")
    if not os.path.isfile(os.path.join(folder, "build_guide.py")):
        raise SystemExit("RENAISSANCE_DIR=%s has no Publish/Docs/UsersGuide/build_guide.py" % where)
    # This file has the same name, so the builder's folder goes first and this one is
    # not on the path at all.
    sys.path[:] = [folder] + [p for p in sys.path if os.path.abspath(p or ".") != HERE]
    sys.modules.pop("build_guide", None)
    import build_guide as engine
    if not os.access(engine.BINARY, os.X_OK):
        raise SystemExit("%s is missing: build Publish first" % engine.BINARY)
    return engine


def check_key_symbols():
    """Publish sets the symbols of the keys from Inter; without it they come out as boxes."""
    found = subprocess.run(["fc-list", ":family=Inter:charset=2318 21e7 2325", "family"],
                           capture_output=True, text=True, check=True).stdout
    if not found.strip():
        raise SystemExit("the font Inter is not installed (or fontconfig does not look into its "
                         "folder): the symbols of the keys would be missing")


def front_matter(engine):
    """The title page and the notices page of this guide."""
    def front(s, pictures):
        def block(page, x, y, w, text, size, style, family):
            return s.add_text_block(page=page, x=x, y=y, width=w, text=text, font_family=family,
                                    font_size=size, font_style=style, alignment="left")["created"]
        width = engine.PAGE_W - 2 * engine.MARGIN
        rule = s.add_rectangle(page=0, x=engine.MARGIN, y=150, width=width, height=3)["created"]
        s.set_fill(object=rule, color="Black")
        for y, text, size in ((168, "VideoEdit", 64), (245, "User's Guide", 36)):
            title = block(0, engine.MARGIN, y, width, text, size, "plain", engine.HEAD)
            s.set_text_style(object=title, tracking=engine.track(size))
        block(0, engine.MARGIN, 300, 330, SUMMARY, 12, "italic", engine.BODY)
        if pictures:
            s.place_file(path=os.path.join(ROOT, "Resources", "VideoEdit.png"), page=0,
                         x=engine.MARGIN, y=410, width=96, height=96)
        s.set_master_items_visible(page=0, visible=False)
        notice = (
            "Copyright \u00a9 2026 Simon Peter. This guide is part of VideoEdit and comes under "
            "the same BSD 2-Clause license.\n\n"
            "This guide describes VideoEdit as it was when it was written. The application and "
            "this guide may change without notice.\n\n"
            "This guide was made with Publish. Its text is set in EB Garamond, its headings in "
            "Instrument Serif, its notes and labels in Nimbus Sans and its code in Source Code "
            "Pro. Its pictures are screenshots of the application and drawings made for it. The "
            "films, photos and sounds in the screenshots were generated for this guide.\n\n"
            "This edition describes the VideoEdit sources at revision %s."
            % engine.source_revision())
        paragraphs = [{"text": t, "style": "Guide Notice"} for t in notice.split("\n\n")]
        s.set_master_items_visible(page=1, visible=False)
        frame = block(1, engine.COL_X, engine.NOTICE_Y, engine.COL_W, notice, engine.NOTICE_SIZE,
                      "plain", engine.BODY)
        s.set_story_paragraphs(object=frame, paragraphs=paragraphs)
    return front


def fill_check_with_appendices(engine):
    """The builder's check for pages left half empty knows an opener by the line "Chapter 5"
    over its title. The page before "Appendix B" may end early for the same reason."""
    check = engine.check_fill

    def check_fill(pdf, paragraphs):
        openers = set(page + 1 for page, x, y, text in engine.pdftext.lines(pdf)
                      if re.match(r"^Appendix\s*[A-Z]$", text.strip()))
        problems = []
        for problem in check(pdf, paragraphs):
            page = int(re.match(r"page (\d+) ", problem).group(1))
            if page + 1 not in openers:
                problems.append(problem)
        return problems
    return check_fill


def connect_with_info(connect):
    """The builder names its own guide in the document's properties; this puts in ours."""
    def connected(home):
        s = connect(home)
        set_info = s.set_document_info
        s.set_document_info = lambda **info: set_info(**dict(info, subject=SUBJECT,
                                                            keywords=KEYWORDS))
        return s
    return connected


def main():
    engine = load_engine()
    check_key_symbols()
    engine.HERE = HERE
    engine.TITLE = TITLE
    engine.front = front_matter(engine)
    engine.check_fill = fill_check_with_appendices(engine)
    engine.connect = connect_with_info(engine.connect)
    revision = engine.source_revision
    builder_root = engine.ROOT

    def own_revision():
        engine.ROOT = ROOT
        try:
            return revision()
        finally:
            engine.ROOT = builder_root
    engine.source_revision = own_revision
    result = engine.main()
    print("all checks passed" if result == 0 else "CHECKS FAILED, see above")
    return result


if __name__ == "__main__":
    sys.exit(main())
