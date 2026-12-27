"""python -m gpu_pool submit <job-folder> [--cpu] | sweep | status | unblock <name> | bundle <job-folder>
(run from scripts/engine-eval)"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from .pool import Job, Pool


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="gpu_pool")
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("submit")
    s.add_argument("folder", type=Path)
    sub.add_parser("sweep")
    sub.add_parser("status")
    u = sub.add_parser("unblock")
    u.add_argument("name")
    b = sub.add_parser("bundle")
    b.add_argument("folder", type=Path)
    a = ap.parse_args(argv)
    if a.cmd == "bundle":
        from .bundle import bundle
        out = bundle(a.folder)
        print(f"wrote {out} ({out.stat().st_size // 1024} KB)")
        return 0
    pool = Pool()
    if a.cmd == "submit":
        Job.load(a.folder)  # validate before any network call
        st = pool.submit(a.folder)
        print(f"pushed {st['kernel']} version {st['versions'][-1]['v']}")
        out = pool.sweep()
    elif a.cmd == "unblock":
        pool.unblock(a.name)
        out = pool.sweep()
    elif a.cmd == "sweep":
        out = pool.sweep()
    else:
        out = json.loads((pool.root / "status.json").read_text())
    print(json.dumps(out, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
