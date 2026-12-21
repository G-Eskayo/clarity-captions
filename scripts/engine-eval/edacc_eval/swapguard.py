"""Swap guard for long runs on the 16 GB Mac mini (#318): pause when swap grows more than 1 GB in 10 minutes.

    python -m edacc_eval.swapguard --state FILE   # samples `sysctl vm.swapusage`; exit 3 = pause, 0 = go on
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

_USED = re.compile(r"used\s*=\s*([\d.]+)([MG])")


def parse_swapusage(text: str) -> float:
    """MB of swap in use from `sysctl vm.swapusage`."""
    m = _USED.search(text)
    if not m:
        raise ValueError(f"no 'used =' in {text!r}")
    return float(m.group(1)) * (1024 if m.group(2) == "G" else 1)


def should_pause(history: list, now: float, used: float, window: float = 600, limit_mb: float = 1024) -> bool:
    """history: (time, MB) samples. Pause if `used` is more than limit_mb above any sample in the last `window` s."""
    return any(used - mb > limit_mb for t, mb in history if now - t <= window)


def main(argv=None) -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--state", type=Path, required=True)
    a = p.parse_args(argv)
    used = parse_swapusage(subprocess.run(["/usr/sbin/sysctl", "vm.swapusage"], capture_output=True, text=True).stdout)
    now = time.time()
    hist = json.loads(a.state.read_text()) if a.state.exists() else []
    pause = should_pause(hist, now, used)
    hist = [h for h in hist if now - h[0] <= 3600] + [[now, used]]
    a.state.write_text(json.dumps(hist))
    print(f"swap used {used:.0f} MB" + (" (grew >1 GB in 10 min: pause)" if pause else ""))
    return 3 if pause else 0


if __name__ == "__main__":
    sys.exit(main())
