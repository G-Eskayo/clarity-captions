"""Free GPU pool for Seal Speak's training jobs (#339). Kaggle first.

A job is a folder with `job.json` and one Python script. `submit` pushes it as a private Kaggle kernel with the
kernel-side checkpoint helper (`checkpoint.py`) inlined. `sweep` (run by launchd, never a busy loop) checks every
unfinished job, pulls finished or cut versions to the cold drive, resumes a cut job from its last checkpoint while
quota lasts, and writes `status.json` for MARVIN Health."""
