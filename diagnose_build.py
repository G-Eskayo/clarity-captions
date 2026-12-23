#!/usr/bin/env python3
"""Diagnose why site_build_ok regressed."""
import subprocess
import sys
import os

os.chdir('/Users/gileskayo/.agents-pipeline-worktrees/pipeline-g-eskayo-clarity-captions-343')

# Run evidence checker
print("=" * 70)
print("Running: node scripts/check-evidence.mjs")
print("=" * 70)
result = subprocess.run(['node', 'scripts/check-evidence.mjs'], capture_output=True, text=True)
print(result.stdout)
if result.stderr:
    print("STDERR:", result.stderr)
print("Exit code:", result.returncode)
print()

# Run site build check
print("=" * 70)
print("Running: node scripts/build-site.mjs --check")
print("=" * 70)
result = subprocess.run(['node', 'scripts/build-site.mjs', '--check'], capture_output=True, text=True)
print(result.stdout)
if result.stderr:
    print("STDERR:", result.stderr)
print("Exit code:", result.returncode)
