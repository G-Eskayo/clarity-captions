"""GPU pool (#339): each test tries to break a promise Health relies on. A cut job must show red within one sweep and
resume from its checkpoint; a CPU fallback must never pass as a GPU run; quota, resume limits and session limits must
hold; the token must never reach a kernel, a file or an error message."""
from __future__ import annotations

import json
import subprocess
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

from gpu_pool import checkpoint
from gpu_pool.kaggle import Kaggle, KaggleError, Quota
from gpu_pool.pool import Job, Pool, build_kernel

T0 = datetime(2026, 12, 19, 12, 0, tzinfo=timezone.utc)
FAKE_TOKEN = "KGAT_notarealtoken0000"


class FakeKaggle:
    """Stands in for the CLI: one kernel whose next status and output the test scripts."""

    def __init__(self, gpu_left=30.0):
        self.v = 0
        self.statuses: list[str] = []
        self.outputs: dict[int, dict | None] = {}
        self.pushed: list[dict] = []
        self.output_calls = 0
        self.gpu_left = gpu_left
        self.datasets: list[tuple[Path, str]] = []

    def username(self):
        return "tester"

    def push(self, folder, accelerator=None, timeout_s=None):
        self.v += 1
        self.pushed.append({"meta": json.loads((folder / "kernel-metadata.json").read_text()),
                            "code": (folder / "job.py").read_text(), "timeout": timeout_s})
        return self.v

    def status(self, slug):
        return self.statuses.pop(0) if self.statuses else "RUNNING"

    def output(self, slug, dest):
        self.output_calls += 1
        dest.mkdir(parents=True, exist_ok=True)
        prog = self.outputs.get(self.v)
        if prog is not None:
            (dest / "progress.json").write_text(json.dumps(prog))
            (dest / "ckpt").mkdir(exist_ok=True)
            (dest / "ckpt" / "state.pt").write_text(f"step {prog['step']}")

    def quota(self):
        return {"GPU": Quota(30 - self.gpu_left, self.gpu_left, 30, "2026-12-26T00:00:00+00:00")}

    def dataset_version(self, folder, slug, message):
        self.datasets.append((folder, slug))


@pytest.fixture
def job_dir(tmp_path):
    d = tmp_path / "job"
    d.mkdir()
    (d / "job.json").write_text(json.dumps({"name": "t", "script": "job.py", "checkpoint_interval_min": 10,
                                            "max_run_hours": 2, "slice_gpu_hours": 2, "max_resumes": 2}))
    (d / "job.py").write_text("print('hi')\n")
    return d


def _pool(tmp_path, fk, now=T0):
    return Pool(kaggle=fk, root=tmp_path / "root", now=lambda: now)


def _prog(step, done=False, device="cuda", saved_at=None):
    return {"step": step, "done": done, "device": device, "saved_at": saved_at or T0.timestamp()}


def test_cut_run_is_red_in_one_sweep_and_resumes_from_its_own_output(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    assert fk.pushed[0]["meta"]["kernel_sources"] == []
    fk.outputs[1] = _prog(300)
    fk.statuses = ["CANCEL_ACKNOWLEDGED"]
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "red"
    assert "step 300" in row["detail"] and "resumed as version 2" in row["detail"]
    assert fk.pushed[1]["meta"]["kernel_sources"] == ["tester/seal-t"]
    # A cut version's output isn't mountable on Kaggle, so its checkpoint goes back up as a dataset.
    assert fk.datasets[-1][1] == "tester/seal-t-ckpt"
    assert json.loads((fk.datasets[-1][0] / "progress.json").read_text())["step"] == 300
    assert "tester/seal-t-ckpt" in fk.pushed[1]["meta"]["dataset_sources"]
    assert json.loads((tmp_path / "root/status.json").read_text())["jobs"][0]["severity"] == "red"
    # Next sweep: the resumed version is running, so it is green again.
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "green" and row["version"] == 2


def test_error_status_counts_as_cut(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(10)
    fk.statuses = ["ERROR"]
    assert pool.sweep()["jobs"][0]["severity"] == "red"


def test_finished_job_is_green_and_never_pushed_again(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(600, done=True)
    fk.statuses = ["COMPLETE"]
    assert pool.sweep()["jobs"][0]["severity"] == "green"
    fk.statuses = ["ERROR"]  # even if Kaggle later said something odd
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "green" and row["finished"]
    assert len(fk.pushed) == 1


def test_cpu_fallback_is_red_and_stays_red(tmp_path, job_dir):
    """Kaggle silently runs a GPU kernel on CPU when the account isn't phone-verified."""
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(600, done=True, device="cpu")
    fk.statuses = ["COMPLETE"]
    for _ in range(3):
        row = pool.sweep()["jobs"][0]
        assert row["severity"] == "red" and "Phone verification" in row["detail"]
    assert len(fk.pushed) == 1
    pool.unblock("t")
    # Fresh start: mounting the CPU run's output would hand back its `done` record and re-block the job.
    assert fk.pushed[-1]["meta"]["kernel_sources"] == [] and fk.pushed[-1]["meta"]["dataset_sources"] == []
    fk.outputs[2] = _prog(600, done=True, device="cuda")
    fk.statuses = ["COMPLETE"]
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "green" and row["finished"]


def test_no_resume_without_quota(tmp_path, job_dir):
    fk = FakeKaggle(gpu_left=0.4)
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(5)
    fk.statuses = ["CANCEL_ACKNOWLEDGED"]
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "red" and "waiting for GPU quota" in row["detail"]
    assert len(fk.pushed) == 1
    # Quota refreshes: the next sweep resumes without pulling the output again.
    fk.gpu_left = 30
    fk.statuses = ["CANCEL_ACKNOWLEDGED"]
    row = pool.sweep()["jobs"][0]
    assert "resumed as version 2" in row["detail"]
    assert fk.output_calls == 1


def test_resume_limit_holds(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    for v in (1, 2, 3):
        fk.outputs[v] = _prog(v * 10)
        fk.statuses = ["ERROR"]
        row = pool.sweep()["jobs"][0]
    assert len(fk.pushed) == 3  # first push + max_resumes (2)
    assert row["severity"] == "red" and "2 resumes used" in row["detail"]


def test_clean_pause_at_deadline_is_yellow_not_red(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(100)
    fk.statuses = ["COMPLETE"]
    row = pool.sweep()["jobs"][0]
    assert row["severity"] == "yellow" and "resumed" in row["detail"]
    assert fk.datasets == []  # a completed version's own output is mounted; no upload needed


def test_running_past_its_limit_is_red(tmp_path, job_dir):
    fk = FakeKaggle()
    _pool(tmp_path, fk).submit(job_dir)
    later = _pool(tmp_path, fk, now=T0 + timedelta(hours=3.5))
    fk.statuses = ["RUNNING"]
    assert later.sweep()["jobs"][0]["severity"] == "red"


def test_cut_before_first_save_remounts_the_last_checkpoint_from_the_cold_drive(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.outputs[1] = _prog(200)
    fk.statuses = ["ERROR"]
    pool.sweep()  # pulls v1 (step 200), pushes v2
    fk.outputs[2] = None  # v2 cut before it saved anything and its output is empty
    fk.statuses = ["ERROR"]
    row = pool.sweep()["jobs"][0]
    assert fk.datasets and fk.datasets[-1][1] == "tester/seal-t-ckpt"
    staged = fk.datasets[-1][0]
    assert json.loads((staged / "progress.json").read_text())["step"] == 200
    assert "tester/seal-t-ckpt" in fk.pushed[-1]["meta"]["dataset_sources"]
    assert row["last_checkpoint_step"] == 200


def test_checkpoint_age_is_reported(tmp_path, job_dir):
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk, now=T0 + timedelta(minutes=45))
    pool.submit(job_dir)
    fk.outputs[1] = _prog(5, saved_at=T0.timestamp())
    fk.statuses = ["ERROR"]
    assert pool.sweep()["jobs"][0]["last_checkpoint_age_min"] == 45.0


def test_session_limit_enforced(tmp_path, job_dir):
    d = json.loads((job_dir / "job.json").read_text())
    d["max_run_hours"] = 12
    (job_dir / "job.json").write_text(json.dumps(d))
    with pytest.raises(ValueError):
        Job.load(job_dir)


def test_kernel_carries_no_secret_and_stays_private(tmp_path, job_dir, monkeypatch):
    monkeypatch.setenv("KAGGLE_API_TOKEN", FAKE_TOKEN)
    out = build_kernel(Job.load(job_dir), job_dir, tmp_path / "k", "tester/seal-t", resume=False)
    for f in out.iterdir():
        assert FAKE_TOKEN not in f.read_text() and "KAGGLE" not in f.read_text()
    meta = json.loads((out / "kernel-metadata.json").read_text())
    assert meta["is_private"] is True and meta["enable_internet"] is False


def test_cli_errors_scrub_the_token():
    def run(args, env):
        assert env["KAGGLE_API_TOKEN"] == FAKE_TOKEN
        return subprocess.CompletedProcess(args, 1, "", f"401 bad token {FAKE_TOKEN}")
    k = Kaggle(run=run, token=lambda: FAKE_TOKEN)
    with pytest.raises(KaggleError) as e:
        k.status("a/b")
    assert FAKE_TOKEN not in str(e.value)


def test_cli_parsing():
    outs = {"status": 'tester/x has status "KernelWorkerStatus.CANCEL_ACKNOWLEDGED"\n',
            "push": "Kernel version 7 successfully pushed.  Please check progress at ...\n",
            "quota": json.dumps([{"resource": "GPU", "used": "1.50h", "remaining": "28.50h", "total": "30.00h",
                                  "refreshAt": "2026-12-26T00:00:00+00:00"}])}

    def run(args, env):
        key = "quota" if "quota" in args else args[6]
        return subprocess.CompletedProcess(args, 0, outs[key], "")
    k = Kaggle(run=run, token=lambda: FAKE_TOKEN)
    assert k.status("tester/x") == "CANCEL_ACKNOWLEDGED"
    assert k.push(Path("/nonexistent")) == 7
    assert k.quota()["GPU"].remaining_h == 28.5


def test_helper_resumes_from_the_furthest_checkpoint_and_carries_it_forward(tmp_path, monkeypatch):
    inp, work = tmp_path / "input", tmp_path / "work"
    for name, step in (("own-output", 300), ("ckpt-dataset", 200), ("broken", 900)):
        d = inp / name
        (d / "ckpt").mkdir(parents=True)
        (d / "ckpt" / "state.pt").write_text(str(step))
        (d / "progress.json").write_text(json.dumps({"step": step}))
    (inp / "broken" / "progress.json").write_text("{not json")
    (inp / "no-ckpt").mkdir()
    (inp / "no-ckpt" / "progress.json").write_text(json.dumps({"step": 5000}))  # record without checkpoint files
    work.mkdir()
    monkeypatch.setattr(checkpoint, "SEAL_INPUT", str(inp))
    monkeypatch.setattr(checkpoint, "SEAL_WORK", str(work))
    r = checkpoint.resume_dir()
    assert Path(r, "state.pt").read_text() == "300"
    assert json.loads((work / "progress.json").read_text())["step"] == 300
    checkpoint.save(301, loss=1.0)
    rec = json.loads((work / "progress.json").read_text())
    assert rec["step"] == 301 and rec["done"] is False and not (work / "progress.json.tmp").exists()


def test_helper_fresh_start(tmp_path, monkeypatch):
    monkeypatch.setattr(checkpoint, "SEAL_INPUT", str(tmp_path / "none"))
    monkeypatch.setattr(checkpoint, "SEAL_WORK", str(tmp_path))
    assert checkpoint.resume_dir() is None
    monkeypatch.setattr(checkpoint, "SEAL_START", time.time() - 100)
    monkeypatch.setattr(checkpoint, "SEAL_MAX_RUN_S", 150)
    assert checkpoint.out_of_time(60) is True and checkpoint.out_of_time(10) is False


def test_helper_unpacks_an_archived_checkpoint_from_a_dataset(tmp_path, monkeypatch):
    import shutil as sh
    src = tmp_path / "src"
    (src / "ckpt").mkdir(parents=True)
    (src / "ckpt" / "state.pt").write_text("200")
    ds = tmp_path / "input" / "seal-t-ckpt"
    ds.mkdir(parents=True)
    sh.make_archive(str(ds / "ckpt"), "tar", root_dir=src, base_dir="ckpt")
    (ds / "progress.json").write_text(json.dumps({"step": 200}))
    work = tmp_path / "work"
    work.mkdir()
    monkeypatch.setattr(checkpoint, "SEAL_INPUT", str(tmp_path / "input"))
    monkeypatch.setattr(checkpoint, "SEAL_WORK", str(work))
    assert Path(checkpoint.resume_dir(), "state.pt").read_text() == "200"


def test_job_state_survives_the_checkout_moving(tmp_path):
    """State from a removed worktree pinned its absolute path; it must resolve against the current checkout."""
    from gpu_pool import pool as P
    here = tmp_path / "main" / "scripts" / "engine-eval" / "gpu_pool"
    (here / "jobs" / "tiny").mkdir(parents=True)
    gone = "/nowhere/clarity-captions-339/scripts/engine-eval/gpu_pool/jobs/tiny"
    assert P.resolve_folder(gone, here) == here / "jobs" / "tiny"
    assert P.resolve_folder("jobs/tiny", here) == here / "jobs" / "tiny"
    with pytest.raises(FileNotFoundError):
        P.resolve_folder("/nowhere/other/thing", here)
    with pytest.raises(FileNotFoundError):
        P.resolve_folder("/nowhere/x/gpu_pool/jobs/missing", here)


def test_submit_records_a_package_job_relative_to_the_package(tmp_path):
    from gpu_pool import pool as P
    fk = FakeKaggle()
    st = _pool(tmp_path, fk).submit(P.HERE / "jobs" / "tiny-finetune")
    assert st["folder"] == "jobs/tiny-finetune"


def test_unblock_runs_from_a_moved_checkout(tmp_path, job_dir, monkeypatch):
    from gpu_pool import pool as P
    fk = FakeKaggle()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    st = pool.load_state("t")
    moved = tmp_path / "moved" / "gpu_pool"
    (moved / "jobs").mkdir(parents=True)
    import shutil as sh
    sh.copytree(job_dir, moved / "jobs" / "t")
    st["folder"] = "/gone/wt/scripts/engine-eval/gpu_pool/jobs/t"
    st["blocked"] = "x"
    pool.save_state(st)
    sh.copy(P.HERE / "checkpoint.py", moved / "checkpoint.py")
    monkeypatch.setattr(P, "HERE", moved)
    pool.unblock("t")
    assert len(fk.pushed) == 2 and "print('hi')" in fk.pushed[-1]["code"]


def test_a_cli_timeout_is_a_kaggle_error_so_one_slow_pull_cannot_stop_the_sweep(tmp_path, job_dir):
    """#453: a 300M-parameter run's output (~6 GB of checkpoint) outlasted the CLI's 600 s; the TimeoutExpired was
    not a KaggleError, so it escaped `sweep` and no other job was checked or written to status.json."""
    def run(args, env, timeout=600):
        raise subprocess.TimeoutExpired(args, timeout)
    k = Kaggle(run=run, token=lambda: FAKE_TOKEN)
    with pytest.raises(KaggleError, match="timed out"):
        k.output("a/b", tmp_path / "o")

    class SlowPull(FakeKaggle):
        def output(self, slug, dest):
            raise KaggleError("kaggle kernels output: timed out")
    fk = SlowPull()
    pool = _pool(tmp_path, fk)
    pool.submit(job_dir)
    fk.statuses = ["COMPLETE"]
    rows = pool.sweep()["jobs"]
    assert rows[0]["severity"] == "unknown" and "timed out" in rows[0]["detail"]
    assert json.loads((tmp_path / "root/status.json").read_text())["jobs"]


def test_output_pulls_get_a_longer_timeout_than_other_calls():
    seen = {}

    def run(args, env, timeout=600):
        seen[args[6] if len(args) > 6 else args[-1]] = timeout
        return subprocess.CompletedProcess(args, 0, 'tester/x has status "KernelWorkerStatus.RUNNING"\n', "")
    k = Kaggle(run=run, token=lambda: FAKE_TOKEN)
    k.status("tester/x")
    k.output("tester/x", Path("/tmp/never-written-by-this-test"))
    assert seen["status"] == 600 and seen["output"] >= 3600
