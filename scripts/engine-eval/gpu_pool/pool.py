"""Jobs, the sweep and the Health status file.

State lives on the cold drive (`ROOT`), never in the repo:
  ROOT/jobs/<name>/state.json      what was pushed, each version's outcome, last checkpoint seen
  ROOT/jobs/<name>/v<N>/           that version's pulled output (checkpoint + progress.json + log)
  ROOT/status.json                 what MARVIN Health shows: one row per job plus quota per source

A sweep is cheap and idempotent: it is run by launchd on a fixed interval (see com.marvin.seal-gpu-pool.plist) and
right after a submit. Kaggle has no completion webhook, so the schedule is the trigger; nothing loops or sleeps."""
from __future__ import annotations

import json
import os
import shutil
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from .kaggle import Kaggle, KaggleError

ROOT = Path(os.environ.get("SEAL_GPU_POOL_ROOT", "/Volumes/MARVIN-Cold/cache/seal-engines/gpu-pool"))
HERE = Path(__file__).resolve().parent
RUNNING = {"RUNNING", "QUEUED", "NEW", "PENDING"}
CUT = {"ERROR", "CANCEL_REQUESTED", "CANCEL_ACKNOWLEDGED", "CANCELLED"}
SESSION_MAX_H = 12.0


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _iso(t: datetime) -> str:
    return t.isoformat(timespec="seconds")


@dataclass
class Job:
    name: str
    script: str
    accelerator: str | None = "NvidiaTeslaT4"
    needs_gpu: bool = True
    checkpoint_interval_min: float = 20
    max_run_hours: float = 11
    slice_gpu_hours: float = 11
    max_resumes: int = 10
    datasets: list[str] = field(default_factory=list)
    internet: bool = False
    kill_after_s: int | None = None  # test only: Kaggle cuts the run after this many seconds, as a crash would

    @classmethod
    def load(cls, folder: Path) -> "Job":
        d = json.loads((folder / "job.json").read_text())
        job = cls(**d)
        if not 0 < job.max_run_hours < SESSION_MAX_H:
            raise ValueError(f"max_run_hours must be under Kaggle's {SESSION_MAX_H} h session limit")
        return job


def build_kernel(job: Job, folder: Path, dest: Path, slug: str, *, resume: bool) -> Path:
    """Write the folder Kaggle pushes: metadata + one script = header + checkpoint helper + the job's script.
    No secrets go in: the kernel gets only the job's own datasets and, on a resume, its own previous output."""
    dest.mkdir(parents=True, exist_ok=True)
    header = f"SEAL_MAX_RUN_S = {int(job.max_run_hours * 3600)}\n"
    body = header + (HERE / "checkpoint.py").read_text() + "\n# ---- job ----\n" + (folder / job.script).read_text()
    (dest / "job.py").write_text(body)
    meta = {
        "id": slug, "title": slug.split("/", 1)[1], "code_file": "job.py", "language": "python",
        "kernel_type": "script", "is_private": True, "enable_gpu": job.needs_gpu,
        "enable_internet": job.internet, "dataset_sources": list(job.datasets),
        "kernel_sources": [slug] if resume else [], "competition_sources": [],
    }
    if job.accelerator and job.needs_gpu:
        meta["machine_shape"] = job.accelerator
    (dest / "kernel-metadata.json").write_text(json.dumps(meta, indent=1))
    return dest


class Pool:
    def __init__(self, kaggle: Kaggle | None = None, root: Path = ROOT, now=_now):
        self.k = kaggle or Kaggle()
        self.root = root
        self.now = now

    # ── state ──
    def _state_path(self, name: str) -> Path:
        return self.root / "jobs" / name / "state.json"

    def load_state(self, name: str) -> dict:
        return json.loads(self._state_path(name).read_text())

    def save_state(self, st: dict) -> None:
        p = self._state_path(st["name"])
        p.parent.mkdir(parents=True, exist_ok=True)
        tmp = p.with_suffix(".tmp")
        tmp.write_text(json.dumps(st, indent=1))
        tmp.replace(p)

    def states(self) -> list[dict]:
        return [json.loads(p.read_text()) for p in sorted((self.root / "jobs").glob("*/state.json"))]

    # ── actions ──
    def submit(self, folder: Path) -> dict:
        job = Job.load(folder)
        slug = f"{self.k.username()}/seal-{job.name}"
        st = {"name": job.name, "source": "kaggle", "kernel": slug, "folder": _folder_ref(folder),
              "job": job.__dict__, "versions": [], "resumes": 0, "finished": False, "last_progress": None,
              "note": None, "blocked": None}
        self._push(st, job, resume=False)
        return st

    def unblock(self, name: str) -> dict:
        """After the owner fixes what blocked a job (e.g. phone verification), push it again from step 0. A blocked
        run didn't run as asked (a CPU fallback), and resuming from it would mount its output, including a `done`
        record that makes the job exit at once and carry the old device forward."""
        st = self.load_state(name)
        st["blocked"], st["finished"], st["last_progress"] = None, False, None
        self._push(st, Job(**st["job"]), resume=False)
        return st

    def _push(self, st: dict, job: Job, *, resume: bool) -> None:
        stage = self.root / "jobs" / job.name / "push"
        shutil.rmtree(stage, ignore_errors=True)
        build_kernel(job, resolve_folder(st["folder"]), stage, st["kernel"], resume=resume)
        v = self.k.push(stage, job.accelerator if job.needs_gpu else None,
                        timeout_s=job.kill_after_s or int(job.max_run_hours * 3600) + 600)
        st["versions"].append({"v": v, "pushed_at": _iso(self.now()), "status": "QUEUED", "pulled": False})
        self.save_state(st)

    def _gpu_left(self) -> float | None:
        try:
            return self.k.quota()["GPU"].remaining_h
        except (KaggleError, KeyError, ValueError):
            return None

    def sweep(self) -> dict:
        rows, quota, quota_err = [], {}, None
        try:
            quota = {r: q.__dict__ for r, q in self.k.quota().items()}
        except (KaggleError, ValueError) as e:
            quota_err = str(e)
        for st in self.states():
            try:
                rows.append(self._sweep_one(st, quota))
            except (KaggleError, OSError, ValueError) as e:
                rows.append(self._row(st, "unknown", f"couldn't check: {e}"))
        status = {"generated_at": _iso(self.now()), "ok": quota_err is None, "error": quota_err,
                  "sources": {"kaggle": {"gpu": quota.get("GPU"), "tpu": quota.get("TPU")}}, "jobs": rows}
        self.root.mkdir(parents=True, exist_ok=True)
        tmp = self.root / "status.json.tmp"
        tmp.write_text(json.dumps(status, indent=1))
        tmp.replace(self.root / "status.json")
        return status

    def _row(self, st: dict, severity: str, detail: str) -> dict:
        lp = st.get("last_progress") or {}
        age = None
        if lp.get("saved_at"):
            age = round((self.now().timestamp() - lp["saved_at"]) / 60, 1)
        cur = st["versions"][-1] if st["versions"] else {}
        return {"name": st["name"], "source": st["source"], "kernel": st["kernel"], "version": cur.get("v"),
                "state": cur.get("status"), "severity": severity, "detail": detail,
                "last_checkpoint_step": lp.get("step"), "last_checkpoint_age_min": age,
                "checkpoint_interval_min": st["job"]["checkpoint_interval_min"], "resumes": st["resumes"],
                "finished": st["finished"]}

    def _sweep_one(self, st: dict, quota: dict) -> dict:
        job = Job(**st["job"])
        if st.get("blocked"):
            return self._row(st, "red", st["blocked"])
        if st["finished"]:
            return self._row(st, "green", st.get("note") or "finished")
        cur = st["versions"][-1]
        status = self.k.status(st["kernel"])
        cur["status"] = status
        if status in RUNNING:
            self.save_state(st)
            ran_h = (self.now() - datetime.fromisoformat(cur["pushed_at"])).total_seconds() / 3600
            if ran_h > job.max_run_hours + 1:
                return self._row(st, "red", f"version {cur['v']} has run {ran_h:.1f} h, past its "
                                            f"{job.max_run_hours} h limit")
            return self._row(st, "green", f"version {cur['v']} {status.lower()} ({ran_h:.1f} h)")
        if status not in CUT and status != "COMPLETE":
            self.save_state(st)
            return self._row(st, "unknown", f"Kaggle reports {status}")

        # The version stopped. Pull its output once; it holds the checkpoint even when the run was cut.
        out = self.root / "jobs" / st["name"] / f"v{cur['v']}"
        if not cur["pulled"]:
            self.k.output(st["kernel"], out)
            cur["pulled"] = True
        prog = _read_progress(out)
        if prog:
            st["last_progress"] = prog
        lp = st["last_progress"] or {}
        if job.needs_gpu and prog and prog.get("device") != "cuda":
            st["blocked"] = ("Kaggle ran it without a GPU. The account's phone number must be verified "
                             "(kaggle.com > Settings > Phone verification); then run `gpu_pool unblock " + st["name"] + "`")
            self.save_state(st)
            return self._row(st, "red", st["blocked"])
        if lp.get("done"):
            st["finished"], st["note"] = True, f"finished at step {lp['step']} (version {cur['v']})"
            self.save_state(st)
            return self._row(st, "green", st["note"])

        stopped = (f"version {cur['v']} stopped ({status.lower()}) without finishing"
                   + (f", last checkpoint step {lp['step']}" if lp else ", no checkpoint yet"))
        # Cut or paused at its own deadline: resume from the last checkpoint on the next free slot.
        if st["resumes"] >= job.max_resumes:
            self.save_state(st)
            return self._row(st, "red", f"{stopped}; {job.max_resumes} resumes used, not resuming")
        left = (quota.get("GPU") or {}).get("remaining_h") if job.needs_gpu else None
        if job.needs_gpu and (left is None or left < min(job.slice_gpu_hours, 1.0)):
            self.save_state(st)
            return self._row(st, "red", f"{stopped}; waiting for GPU quota ({left} h left)")
        if status in CUT and lp:
            # Kaggle mounts a kernel's own previous output only when that version completed; a cut version's
            # output can be downloaded but not mounted. So the checkpoint goes back up as a private dataset.
            self._stage_checkpoint_dataset(st, job)
        st["resumes"] += 1
        self._push(st, job, resume=True)
        sev = "yellow" if status == "COMPLETE" else "red"
        return self._row(st, sev, f"{stopped}; resumed as version {st['versions'][-1]['v']}")

    def _stage_checkpoint_dataset(self, st: dict, job: Job) -> None:
        """Upload the newest checkpoint we hold on the cold drive (the cut version's, or an earlier one if it was cut
        before its first save) as a private dataset, and mount it on the resume."""
        best = None
        for v in reversed(st["versions"]):
            d = self.root / "jobs" / st["name"] / f"v{v['v']}"
            if _read_progress(d) and (d / "ckpt").is_dir():
                best = d
                break
        if best is None:
            return
        slug = f"{st['kernel'].split('/')[0]}/seal-{job.name}-ckpt"
        stage = self.root / "jobs" / st["name"] / "ckpt-dataset"
        shutil.rmtree(stage, ignore_errors=True)
        shutil.copytree(best / "ckpt", stage / "ckpt")
        shutil.copy(best / "progress.json", stage / "progress.json")
        (stage / "dataset-metadata.json").write_text(json.dumps(
            {"title": f"seal-{job.name}-ckpt", "id": slug, "licenses": [{"name": "other"}], "isPrivate": True}))
        self.k.dataset_version(stage, slug, f"checkpoint from {best.name}")
        if slug not in st["job"]["datasets"]:
            st["job"]["datasets"].append(slug)
            job.datasets.append(slug)


def _folder_ref(folder: Path) -> str:
    """How a job's folder is recorded. A job inside this package is stored relative to it (`jobs/<name>`), so the
    state survives the checkout moving (a worktree removed, main pulled elsewhere). Anything else stays absolute."""
    f = folder.resolve()
    try:
        return f.relative_to(HERE).as_posix()
    except ValueError:
        return str(f)


def resolve_folder(ref: str, here: Path | None = None) -> Path:
    """Find a job's folder from its recorded reference, at run time, against this checkout. Older states pinned an
    absolute path into whatever worktree submitted them; if that path is gone, its `gpu_pool/jobs/<name>` tail is
    looked up in this package instead."""
    here = here or HERE
    p = Path(ref)
    if not p.is_absolute():
        return here / p
    if p.exists():
        return p
    parts = p.parts
    for i in range(len(parts) - 1, 0, -1):
        if parts[i - 1] == "gpu_pool" and parts[i] == "jobs" and i + 1 < len(parts):
            cand = here.joinpath("jobs", *parts[i + 1:])
            if cand.exists():
                return cand
            break
    raise FileNotFoundError(f"job folder {ref} is gone and no gpu_pool/jobs match exists in {here}")


def _read_progress(folder: Path) -> dict | None:
    try:
        d = json.loads((folder / "progress.json").read_text())
        int(d["step"])
        return d
    except (OSError, ValueError, KeyError, TypeError):
        return None
