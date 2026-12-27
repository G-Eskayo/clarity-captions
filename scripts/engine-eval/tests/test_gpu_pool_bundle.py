"""gpu_pool bundle (#319): a job's own repo code and settings packed into the one script Kaggle runs. Each test tries
to break a promise: the code imports in the kernel, nothing outside scripts/engine-eval or credential-like gets in,
the bundled code is never pulled back as output, the pool still pushes it unchanged."""
import json
import subprocess
import sys

import pytest

from gpu_pool.bundle import bundle, bundle_files
from gpu_pool.pool import Job, build_kernel


@pytest.fixture
def tree(tmp_path):
    root = tmp_path / "ee"
    (root / "pkg" / "__pycache__").mkdir(parents=True)
    (root / "pkg" / "__init__.py").write_text("")
    (root / "pkg" / "mod.py").write_text("X = 'from the bundle'\n")
    (root / "pkg" / "data.json").write_text('{"k": 1}')
    (root / "pkg" / "__pycache__" / "mod.cpython-312.pyc").write_bytes(b"\0junk")
    (root / "loose.py").write_text("Y = 7\n")
    job = root / "jobs" / "j"
    job.mkdir(parents=True)
    (job / "job.json").write_text(json.dumps({"name": "j", "script": "kernel.py", "max_run_hours": 1}))
    (job / "job.py").write_text("import os, json, pkg.mod, loose\nfrom pathlib import Path\n"
                                "d = json.loads((Path(pkg.mod.__file__).parent / 'data.json').read_text())\n"
                                "print('GOT', pkg.mod.X, loose.Y, d['k'], os.environ['MODE'])\n")
    (job / "bundle.json").write_text(json.dumps({"source": "job.py", "include": ["pkg", "loose.py"],
                                                 "env": {"MODE": "smoke"}}))
    return root, job


def _run(path, tmp_path, extra=None):
    (tmp_path / "w").mkdir(exist_ok=True)
    env = {"SEAL_WORK": str(tmp_path / "w"), "SEAL_INPUT": str(tmp_path / "in"), "SEAL_SRC": str(tmp_path / "src"),
           **(extra or {})}
    return subprocess.run([sys.executable, "-I", str(path)], capture_output=True, text=True, env=env, cwd=tmp_path)


def test_bundled_code_imports_inside_the_pushed_kernel_and_stays_out_of_the_output(tmp_path, tree):
    root, job = tree
    bundle(job, root)
    out = build_kernel(Job.load(job), job, tmp_path / "k", "tester/seal-j", resume=False)  # the pool, unchanged
    p = _run(out / "job.py", tmp_path)
    assert p.returncode == 0, p.stderr
    assert "GOT from the bundle 7 1 smoke" in p.stdout
    assert not any((tmp_path / "w").rglob("*"))


def test_a_setting_already_in_the_environment_wins(tmp_path, tree):
    root, job = tree
    p = _run(bundle(job, root), tmp_path, {"MODE": "full"})
    assert "smoke" not in p.stdout and " full" in p.stdout


def test_same_inputs_same_kernel_and_no_bytecode(tmp_path, tree):
    root, job = tree
    a = bundle(job, root).read_text()
    assert bundle(job, root).read_text() == a
    assert [n for n, _ in bundle_files(["pkg"], root)] == ["pkg/__init__.py", "pkg/data.json", "pkg/mod.py"]


@pytest.mark.parametrize("bad", ["../outside.py", "/etc/hosts", "pkg/../../outside.py", "missing.py"])
def test_paths_outside_the_code_root_are_refused(tmp_path, tree, bad):
    root, job = tree
    (tmp_path / "outside.py").write_text("SECRET = 1\n")
    (job / "bundle.json").write_text(json.dumps({"source": "job.py", "include": [bad]}))
    with pytest.raises((ValueError, FileNotFoundError)):
        bundle(job, root)


def test_a_link_out_of_the_code_root_is_refused(tmp_path, tree):
    root, job = tree
    (tmp_path / "secret.txt").write_text("x")
    (root / "pkg" / "leak.txt").symlink_to(tmp_path / "secret.txt")
    with pytest.raises(ValueError):
        bundle(job, root)


@pytest.mark.parametrize("env", [{"KAGGLE_KEY": "x"}, {"HF_TOKEN": "x"}, {"N": 1}, {"bad name": "x"}])
def test_credentials_and_odd_settings_are_refused(tree, env):
    root, job = tree
    (job / "bundle.json").write_text(json.dumps({"source": "job.py", "env": env}))
    with pytest.raises(ValueError):
        bundle(job, root)


def test_job_json_must_run_the_bundled_script(tree):
    root, job = tree
    (job / "job.json").write_text(json.dumps({"name": "j", "script": "job.py", "max_run_hours": 1}))
    with pytest.raises(ValueError):
        bundle(job, root)


def test_real_jobs_bundle_and_keep_the_pool_schema():
    from gpu_pool.bundle import CODE_ROOT
    for folder in sorted((CODE_ROOT / "gpu_pool" / "jobs").glob("*/bundle.json")):
        job = Job.load(folder.parent)  # old schema: no unknown keys
        assert job.script == "kernel.py"
        text = "".join(f"{n}\n" for n, _ in bundle_files(json.loads(folder.read_text())["include"]))
        assert "vi_finetune/train.py" in text or "include" not in folder.read_text()
