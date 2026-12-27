"""Thin wrapper over the Kaggle CLI. The API token comes from the keychain into the child's environment only: it is
never printed, logged, written to a file or put in a kernel."""
from __future__ import annotations

import json
import os
import re
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Sequence

CLI = ("uvx", "-q", "--with", "six", "kaggle@latest")
KEYCHAIN = ("security", "find-generic-password", "-a", "kaggle", "-s", "kaggle-api-token", "-w")

Run = Callable[[Sequence[str], dict], "subprocess.CompletedProcess[str]"]


class KaggleError(RuntimeError):
    pass


def _token() -> str:
    if os.environ.get("KAGGLE_API_TOKEN"):
        return os.environ["KAGGLE_API_TOKEN"]
    p = subprocess.run(KEYCHAIN, capture_output=True, text=True)
    if p.returncode != 0 or not p.stdout.strip():
        raise KaggleError("no Kaggle token in the keychain (account kaggle, service kaggle-api-token)")
    return p.stdout.strip()


CLI_TIMEOUT_S = 600
# A finished run's whole output is pulled at once; a 300M-parameter run's checkpoint is ~5 GB (#453)
OUTPUT_TIMEOUT_S = 3600


def _default_run(args: Sequence[str], env: dict, timeout: int = CLI_TIMEOUT_S) -> "subprocess.CompletedProcess[str]":
    return subprocess.run(list(args), capture_output=True, text=True, env=env, timeout=timeout)


@dataclass
class Quota:
    used_h: float
    remaining_h: float
    total_h: float
    refresh_at: str


class Kaggle:
    def __init__(self, run: Run | None = None, token: Callable[[], str] = _token, sleep=time.sleep):
        self._run = run or _default_run
        self._sleep = sleep
        self._token = token

    def _cli(self, *args: str, timeout: int = CLI_TIMEOUT_S) -> str:
        env = {**os.environ, "KAGGLE_API_TOKEN": self._token()}
        try:  # a timeout is the CLI failing too: as a KaggleError it stays inside its own job's sweep row
            p = self._run([*CLI, *args], env, **({} if timeout == CLI_TIMEOUT_S else {"timeout": timeout}))
        except subprocess.TimeoutExpired:
            raise KaggleError(f"kaggle {args[0]} {args[1] if len(args) > 1 else ''}: timed out after {timeout} s")
        if p.returncode != 0:
            # The CLI never echoes the token; still, scrub anything token-shaped before it reaches a log.
            msg = re.sub(r"KGAT_[A-Za-z0-9]+", "<token>", (p.stderr or p.stdout or "").strip())
            raise KaggleError(f"kaggle {args[0]} {args[1] if len(args) > 1 else ''}: {msg[-400:]}")
        return p.stdout

    def username(self) -> str:
        out = self._cli("config", "view")
        m = re.search(r"username:\s*(\S+)", out)
        if not m:
            raise KaggleError("kaggle config view shows no username")
        return m.group(1)

    def push(self, folder: Path, accelerator: str | None = None, timeout_s: int | None = None) -> int:
        args = ["kernels", "push", "-p", str(folder)]
        if accelerator:
            args += ["--accelerator", accelerator]
        if timeout_s:
            args += ["-t", str(int(timeout_s))]
        out = self._cli(*args)
        m = re.search(r"[Kk]ernel version (\d+) successfully pushed", out)
        if not m:
            raise KaggleError(f"push gave no version: {out.strip()[-300:]}")
        return int(m.group(1))

    def status(self, slug: str) -> str:
        """RUNNING, QUEUED, COMPLETE, ERROR, CANCEL_REQUESTED, CANCEL_ACKNOWLEDGED, ..."""
        out = self._cli("kernels", "status", slug)
        m = re.search(r'status "(?:KernelWorkerStatus\.)?([A-Z_]+)"', out)
        if not m:
            raise KaggleError(f"status not understood: {out.strip()[-200:]}")
        return m.group(1)

    def output(self, slug: str, dest: Path) -> None:
        dest.mkdir(parents=True, exist_ok=True)
        self._cli("kernels", "output", slug, "-p", str(dest), "-o", timeout=OUTPUT_TIMEOUT_S)

    def quota(self) -> dict[str, Quota]:
        rows = json.loads(self._cli("quota", "--format", "json"))
        h = lambda s: float(str(s).rstrip("h") or 0)  # noqa: E731
        return {r["resource"]: Quota(h(r["used"]), h(r["remaining"]), h(r["total"]), r.get("refreshAt", ""))
                for r in rows}

    def dataset_version(self, folder: Path, slug: str, message: str, ready_timeout_s: float = 900) -> None:
        """Create the private dataset on first use, then add versions."""
        try:
            self._cli("datasets", "status", slug)
            exists = True
        except KaggleError:
            exists = False
        if exists:
            self._cli("datasets", "version", "-p", str(folder), "-m", message, "-r", "tar")
        else:
            self._cli("datasets", "create", "-p", str(folder), "-r", "tar")
        # A kernel pushed before the new version is processed would mount the old one. This is one bounded wait
        # for one upload to settle, not a monitor.
        for _ in range(int(ready_timeout_s // 15)):
            if "ready" in self._cli("datasets", "status", slug).lower():
                return
            self._sleep(15)
        raise KaggleError(f"dataset {slug} not ready after {ready_timeout_s} s")
