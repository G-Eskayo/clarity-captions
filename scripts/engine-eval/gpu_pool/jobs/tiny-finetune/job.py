# Tiny test fine-tune (#339 acceptance): a small CTC model on synthetic features, trained from a fixed seed with a
# checkpoint every N steps. No data, no downloads; it proves the push -> run -> cut -> resume -> pull loop on a GPU.
import os
import time

import torch
import torch.nn as nn

STEPS, EVERY = int(os.environ.get("TINY_STEPS", "600")), 100
dev = "cuda" if torch.cuda.is_available() else "cpu"
print("device", dev, torch.__version__, flush=True)
torch.manual_seed(0)
model = nn.Sequential(nn.Linear(80, 256), nn.GELU(), nn.Linear(256, 33)).to(dev)
opt = torch.optim.AdamW(model.parameters(), lr=1e-3)
ctc = nn.CTCLoss(blank=0, zero_infinity=True)
start = 0
r = resume_dir()  # noqa: F821  (inlined helper)
if r:
    st = torch.load(os.path.join(r, "state.pt"), map_location=dev)
    model.load_state_dict(st["model"]); opt.load_state_dict(st["opt"]); start = st["step"]
    print("resumed at step", start, flush=True)
g = torch.Generator(device="cpu").manual_seed(1)
for step in range(start, STEPS):
    x = torch.randn(8, 200, 80, generator=g).to(dev)
    y = torch.randint(1, 33, (8, 30), generator=g).to(dev)
    lp = model(x).log_softmax(-1).transpose(0, 1)
    loss = ctc(lp, y, torch.full((8,), 200), torch.full((8,), 30))
    opt.zero_grad(); loss.backward(); opt.step()
    time.sleep(float(os.environ.get("TINY_SLEEP", "0.5")))  # stretches the run so a cut lands mid-way
    if (step + 1) % EVERY == 0 or step + 1 == STEPS:
        torch.save({"model": model.state_dict(), "opt": opt.state_dict(), "step": step + 1},
                   os.path.join(ckpt_dir(), "state.pt"))  # noqa: F821
        save(step + 1, done=step + 1 == STEPS, loss=float(loss))  # noqa: F821
    if out_of_time(60):  # noqa: F821
        break
