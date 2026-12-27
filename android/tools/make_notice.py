#!/usr/bin/env python3
"""#440: writes the Android app's licence page (app/src/main/assets/NOTICE.md).

The iPhone bundles the repo's NOTICE.md. Android ships different code (no Apple Speech, FluidAudio or Sortformer yet;
sherpa-onnx, ONNX Runtime, Parakeet v3, the Swift runtime, AndroidX and Kotlin instead), so its page is the
Android-only sections in android/notice-android.md plus the sections both apps share, copied from NOTICE.md word for
word: the fonts and the Apache License 2.0 text. NoticeTest checks the copy still matches. Run after editing either.
"""
import pathlib, re, sys

here = pathlib.Path(__file__).resolve().parent
repo = here.parent.parent
shared = ["OpenDyslexic (font)", "Atkinson Hyperlegible (font)"]


def sections(text):
    """'## Title' -> its text up to the next '## ' heading (the heading line included)."""
    out, title, buf = {}, None, []
    for line in text.splitlines(keepends=True):
        if line.startswith("## "):
            if title: out[title] = "".join(buf)
            title, buf = line[3:].strip(), [line]
        elif title:
            buf.append(line)
    if title: out[title] = "".join(buf)
    return out


notice = (repo / "NOTICE.md").read_text()
ios = sections(notice)
apache = re.search(r"### Apache License 2\.0 Text\n\n```\n.*?\n```\n", notice, re.S).group(0)
android = (here.parent / "notice-android.md").read_text()
page = android.rstrip("\n") + "\n\n" + "".join(ios[t].rstrip("\n") + "\n\n" for t in shared) + "## Apache License 2.0\n\n" + apache
out = here.parent / "app/src/main/assets/NOTICE.md"
out.write_text(page)
print(f"wrote {out} ({len(page)} bytes)")
