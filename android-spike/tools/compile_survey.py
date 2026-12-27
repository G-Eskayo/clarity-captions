#!/usr/bin/env python3
"""Which CaptionCore files compile for Android as they are (spike #362).

Builds every file of Packages/CaptionCore/Sources/CaptionCore as one module with the Swift SDK for Android. Each
round, files with errors are taken out, and the rest is built again, until what is left builds. Round 0 takes out files
that import a module the SDK doesn't have (AVFoundation, Core ML, ...); round 1's errors are the next real blockers (an
API missing from Android's Foundation); later rounds' are knock-on (a type that lived in a file taken out). Writes a Markdown table to stdout and the raw logs next to the scratch package.

Usage: python3 -I tools/compile_survey.py <scratch-dir> <swift-sdks-path> <triple>
"""
import os
import re
import shutil
import subprocess
import sys
import time

here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.dirname(os.path.dirname(here))
src = os.path.join(repo, "Packages", "CaptionCore", "Sources", "CaptionCore")
scratch, sdks, triple = sys.argv[1], sys.argv[2], sys.argv[3]

pkg = os.path.join(scratch, "survey-pkg")
files = sorted(f for f in os.listdir(src) if f.endswith(".swift"))
imports = {}
for f in files:
    with open(os.path.join(src, f), encoding="utf-8") as fh:
        imports[f] = re.findall(r"^(?:@preconcurrency )?import (\w+)", fh.read(), re.M)

def module_available(name):
    """Does `import <name>` build for this triple? (One tiny package per module, built once.)"""
    probe = os.path.join(scratch, "probe", name)
    os.makedirs(os.path.join(probe, "Sources", "P"), exist_ok=True)
    with open(os.path.join(probe, "Package.swift"), "w") as fh:
        fh.write('// swift-tools-version: 6.2\nimport PackageDescription\n'
                 'let package = Package(name: "P", targets: [.target(name: "P")])\n')
    with open(os.path.join(probe, "Sources", "P", "p.swift"), "w") as fh:
        fh.write(f"import {name}\n")
    p = subprocess.run(["swift", "build", "--package-path", probe, "--scratch-path", os.path.join(probe, ".build"),
                        "--swift-sdks-path", sdks, "--swift-sdk", triple], capture_output=True, text=True)
    return p.returncode == 0


# Round 0: a file importing a module the Android SDK doesn't have can't build; the compiler stops at the first such
# import, so take them all out up front instead of one per round.
modules = sorted({m for ms in imports.values() for m in ms})
missing = {m for m in modules if not module_available(m)}
sys.stderr.write(f"modules: {modules}; missing on Android: {sorted(missing)}\n")
remaining = []
removed = {}   # file -> (round, first error)
for f in files:
    gone = [m for m in imports[f] if m in missing]
    if gone:
        removed[f] = (0, "no such module " + ", ".join(gone))
    else:
        remaining.append(f)
round_no = 0
while True:
    round_no += 1
    shutil.rmtree(pkg, ignore_errors=True)
    tdir = os.path.join(pkg, "Sources", "CaptionCore")
    os.makedirs(tdir)
    with open(os.path.join(pkg, "Package.swift"), "w") as fh:
        fh.write('// swift-tools-version: 6.2\nimport PackageDescription\n'
                 'let package = Package(name: "Survey", targets: [.target(name: "CaptionCore", '
                 'swiftSettings: [.swiftLanguageMode(.v5)])])\n')
    for f in remaining:
        os.symlink(os.path.join(src, f), os.path.join(tdir, f))
    t0 = time.time()
    p = subprocess.run(["swift", "build", "--package-path", pkg, "--scratch-path", os.path.join(scratch, "survey-build"),
                        "--swift-sdks-path", sdks, "--swift-sdk", triple, "-c", "release"],
                       capture_output=True, text=True)
    log = p.stdout + p.stderr
    with open(os.path.join(scratch, f"survey-round{round_no}.log"), "w") as fh:
        fh.write(log)
    sys.stderr.write(f"round {round_no}: {len(remaining)} files, exit {p.returncode}, {time.time() - t0:.0f}s\n")
    if p.returncode == 0:
        break
    bad = {}
    for m in re.finditer(r"/Sources/CaptionCore/([\w+]+\.swift):\d+:\d+: error: (.*)", log):
        bad.setdefault(m.group(1), m.group(2))
    if not bad:
        sys.stderr.write(log[-3000:])
        sys.exit("build failed with no file-level errors")
    for f, err in bad.items():
        if f in remaining:
            remaining.remove(f)
            removed[f] = (round_no, err)

apple = {"AVFoundation", "Accelerate", "CoreML", "CryptoKit", "Speech", "NaturalLanguage", "SoundAnalysis", "CoreAudio",
         "AudioToolbox", "CoreMedia", "Darwin", "os"}
print("| File | Compiles for Android | Apple imports | First error (round) |")
print("|---|---|---|---|")
for f in files:
    ap = ", ".join(i for i in imports[f] if i in apple) or ""
    if f in removed:
        r, err = removed[f]
        knock_on = r > 1 or re.match(r"cannot find (type )?'[A-Z]\w*' in scope", err) and not err.startswith("cannot find type 'Dispatch")
        kind = "no: module missing" if r == 0 else ("no: needs a file taken out" if knock_on else "no: API missing")
        print(f"| {f} | {kind} | {ap} | {err.replace('|', '/')} ({r}) |")
    else:
        print(f"| {f} | **yes** | {ap} | |")
print()
print(f"{len(remaining)} of {len(files)} files compile as they are; rounds: {round_no}")
