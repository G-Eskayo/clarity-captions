"""Kernel-side half of the pool: inlined at the top of every pushed job script, so it must stay stdlib-only and
self-contained. Kaggle keeps /kaggle/working even when a run is cut by its time limit (status CANCEL_ACKNOWLEDGED),
and a kernel can mount its own previous version's output, so a resumed run finds its last checkpoint under
/kaggle/input/. The job calls `resume_dir()` once, `save(step, ...)` after each checkpoint and `out_of_time()` in its
loop, and stops cleanly before the session limit."""
import glob as _glob
import json as _json
import os as _os
import shutil as _shutil
import time as _time

SEAL_WORK = _os.environ.get("SEAL_WORK", "/kaggle/working")
SEAL_INPUT = _os.environ.get("SEAL_INPUT", "/kaggle/input")
SEAL_START = _time.time()
try:
    SEAL_MAX_RUN_S  # set by the pool's header when pushed
except NameError:
    SEAL_MAX_RUN_S = 11 * 3600


def seal_device() -> str:
    try:
        import torch
        return "cuda" if torch.cuda.is_available() else "cpu"
    except ImportError:
        return "cpu"


def _ckpt_source(folder):
    """The checkpoint next to a progress.json: a ckpt/ folder, or ckpt.tar / ckpt.zip from a dataset upload."""
    for name in ("ckpt", "ckpt.tar", "ckpt.zip"):
        p = _os.path.join(folder, name)
        if _os.path.exists(p):
            return p
    return None


def resume_dir():
    """The checkpoint folder of the furthest earlier run (own previous output or a checkpoint dataset), copied into
    this run's output so it survives even if this run is cut before its first save. None on a fresh start."""
    best, best_step = None, -1
    for p in _glob.glob(_os.path.join(SEAL_INPUT, "**", "progress.json"), recursive=True):
        try:
            step = int(_json.load(open(p))["step"])
        except (OSError, ValueError, KeyError, TypeError):
            continue
        if step > best_step and _ckpt_source(_os.path.dirname(p)):
            best, best_step = _os.path.dirname(p), step
    print("SEAL-RESUME " + _json.dumps({"from": best, "step": best_step}), flush=True)
    if best is None:
        return None
    dst = _os.path.join(SEAL_WORK, "ckpt")
    if not _os.path.exists(dst):
        src = _ckpt_source(best)
        if _os.path.isdir(src):
            _shutil.copytree(src, dst)
        else:  # a dataset upload may keep the folder as an archive instead of extracting it
            _shutil.unpack_archive(src, SEAL_WORK)
        _shutil.copy(_os.path.join(best, "progress.json"), _os.path.join(SEAL_WORK, "progress.json"))
    return dst


def ckpt_dir() -> str:
    d = _os.path.join(SEAL_WORK, "ckpt")
    _os.makedirs(d, exist_ok=True)
    return d


def save(step: int, done: bool = False, **metrics) -> None:
    """Write progress.json after the checkpoint files are complete (write-then-rename, so a cut never leaves a
    half-written record pointing at a half-written checkpoint)."""
    rec = {"step": int(step), "done": bool(done), "device": seal_device(), "saved_at": _time.time(), **metrics}
    tmp = _os.path.join(SEAL_WORK, "progress.json.tmp")
    with open(tmp, "w") as f:
        _json.dump(rec, f)
    _os.replace(tmp, _os.path.join(SEAL_WORK, "progress.json"))
    print("SEAL-CKPT " + _json.dumps(rec), flush=True)


def out_of_time(margin_s: float = 900) -> bool:
    return _time.time() - SEAL_START > SEAL_MAX_RUN_S - margin_s
