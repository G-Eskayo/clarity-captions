# Kaggle keeps a cut run's output but won't mount it, and silently runs GPU kernels on CPU before phone verification

- **Source:** our own probes on Kaggle (Kaggle CLI 2.2.5, 2026-12-19, #339): `seal-gpu-probe` (four versions) and
  `seal-cut-probe` (a script that saves a step counter every 15 s, pushed with a 120 s time limit).
- **What we took:** (1) A run cut by its time limit ends as `CANCEL_ACKNOWLEDGED` and `kernels output` still returns
  everything it wrote to `/kaggle/working` up to the cut (step 8 of 20 here). (2) A kernel listing itself in
  `kernel_sources` gets its previous version's output mounted at `/kaggle/input/<slug>/`, but only when that version
  completed: after a cut version the next one found no checkpoint and started again from step 0
  (`seal-tiny-cpu-cut` version 2). A cut run's checkpoint has to go back up as a dataset. (3) `kernels logs` returns nothing while a run is still going, so checkpoint age can
  only be read once a version stops. (4) Before the account's phone number is verified, a kernel pushed with
  `enable_gpu`, `machine_shape: NvidiaTeslaT4` and `--accelerator NvidiaTeslaT4` is accepted, runs to `COMPLETE` on the
  CPU image (`torch 2.11.0+cpu`, no `nvidia-smi`) and uses no GPU quota. Nothing reports the fallback.
- **Confidence:** Ours. One account, one day; Kaggle can change any of it.
- **Drives:** the GPU pool's design (`scripts/engine-eval/gpu_pool`): resume from the kernel's own output after a clean pause,
  re-upload the checkpoint as a private dataset after a cut, pull every stopped version to the cold drive, record the device in every checkpoint and show a CPU fallback as red instead of
  as a finished run.
- **Public use:** No (internal tooling).
