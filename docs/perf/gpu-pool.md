# Free GPU pool: Kaggle runner and monitors (#339)

Training jobs run on free GPUs first. This covers the Kaggle part; Colab, TPU Research Cloud and the credit
programmes come later in #339.

## How a job runs

A job is a folder with `job.json` and one Python script (`scripts/engine-eval/gpu_pool/jobs/<name>/`).

```
cd scripts/engine-eval
python -m gpu_pool submit gpu_pool/jobs/tiny-finetune   # push as a private kernel, then sweep
python -m gpu_pool sweep                                # what launchd runs every 30 min
python -m gpu_pool status                               # print the last status.json
python -m gpu_pool unblock <name>                       # after the owner fixes a blocker
```

- **Push.** The pushed script is a header (`SEAL_MAX_RUN_S`), the kernel-side helper `checkpoint.py` and the job's
  script. Kernels are private, have no internet unless the job asks, and get no secrets: only the datasets the job
  lists and, on a resume, their own previous output.
- **Big outputs (#453).** A finished run's output is pulled whole, so a pull gets an hour (other CLI calls keep
  600 s), and a CLI timeout counts as a Kaggle error: it shows on that job's row instead of stopping the sweep for
  every job. A 300M-parameter run's checkpoint is about 5 GB; the Luganda job deletes it once its export is written.
- **Repo code and settings (#319).** A job that needs our own modules keeps its source and a `bundle.json`
  (`source`, `include`: paths relative to `scripts/engine-eval`, `env`: plain settings) next to `job.json`, whose
  `script` is `kernel.py`. `python -m gpu_pool bundle <job folder>` writes `kernel.py`: the settings as environment
  defaults, the included files zipped in and unpacked at run time to `/tmp/seal-src` (outside the output folder, so
  never pulled back) on `sys.path`, then the source. Paths leaving `scripts/engine-eval` and credential-like setting
  names are refused; the same inputs give the same file. `job.json` keeps its schema, so the launchd sweep from any
  checkout can still resume the job. `kernel.py` is generated, not committed: rerun `bundle` after changing the source.
- **Checkpoints.** The job calls `resume_dir()`, then `save(step, done, ...)` after each checkpoint, and stops cleanly
  when `out_of_time()` says it is within 15 minutes of its own limit (`max_run_hours`, under Kaggle's 12 h).
  `progress.json` is written after the checkpoint files, with the device the run had.
- **Sweep.** For each unfinished job: if the current version stopped, pull its output once to
  `/Volumes/MARVIN-Cold/cache/seal-engines/gpu-pool/jobs/<name>/v<N>/`, then
  - `done` → green, finished;
  - ran on CPU when it needs a GPU → red, blocked (phone verification), never retried on its own;
  - cut (`ERROR`, `CANCEL_*`) → red for that sweep and resumed from the last checkpoint as the next version, if GPU
    quota covers a slice and `max_resumes` isn't used up; otherwise red and waiting;
  - paused at its own deadline (`COMPLETE`, not done) → yellow, resumed the same way.
  - Kaggle mounts a kernel's own previous output only when that version completed. After a cut, the newest
    checkpoint on the cold drive (the cut version's, or an earlier one if it was cut before its first save) is
    uploaded as a private dataset (`<user>/seal-<name>-ckpt`) and mounted on the resume.
- **Status for Health.** Each sweep writes `gpu-pool/status.json`: per job its source, version, Kaggle state,
  severity, detail, last checkpoint step and age, and per source the GPU/TPU hours used, left and the refresh time.
- **Trigger.** Kaggle has no completion webhook, so the trigger is a launchd interval like MARVIN's other sweeps
  (`gpu_pool/com.marvin.seal-gpu-pool.plist`, installed by `install-launchd.sh`). A sweep is a few CLI calls and exits.

Kaggle's behaviour this relies on (cut runs keep their output, only completed ones mount, no logs mid-run, silent CPU
fallback) is
in evidence `2026-12-19-kaggle-cut-runs-keep-output`.

## Token

The token is read from the keychain (account `kaggle`, service `kaggle-api-token`) into the CLI's environment only.
CLI errors are scrubbed of anything token-shaped before they reach a log or `status.json`.

## End-to-end run, 2026-12-19

- `tiny-cpu-cut` (the tiny job on CPU, Kaggle told to cut every run after 150 s): versions 1 to 4 were each cut at
  their limit; each sweep showed the job red with the step it reached, and resumed it. Version 2 restarted from step 0
  (own output of a cut version isn't mounted), which is why cut runs now re-upload their checkpoint. Versions 4 and 5
  resumed from the uploaded checkpoint (steps 200 and 400) and version 5 finished at step 600: green. Every version's
  output is on the cold drive under `gpu-pool/jobs/tiny-cpu-cut/`.
- `tiny-finetune` (the same job asking for a T4): Kaggle ran it on CPU because the account isn't phone-verified yet.
  The sweep marked it red and blocked, not finished. GPU quota used: 0 h of 30 h.
