"""Transducer (RNN-T) loss, our own, for the VietASR fine-tune (#319).

torchaudio's `rnnt_loss` has no Apple GPU kernel, so: the joiner runs on the GPU one utterance at a time (under
activation checkpointing, so the T x (U+1) x vocab logits never stay in memory), only the blank and next-label log
probabilities come back, and the forward-variable recursion runs on the CPU in float64. The recursion is one row of
the lattice per encoder frame, each row solved in closed form with a log-cumulative-sum, so the Python loop is O(T)
and the work O(T * U). Tested against torchaudio's loss and gradients in tests/test_vi_finetune.py.
"""
from __future__ import annotations

import torch
from torch.utils.checkpoint import checkpoint


def lattice_logprobs(logits: torch.Tensor, labels: torch.Tensor, blank: int = 0) -> tuple[torch.Tensor, torch.Tensor]:
    """logits (T, U+1, V), labels (U,) -> blank log probs (T, U+1) and label log probs (T, U)."""
    lp = torch.log_softmax(logits.float(), dim=-1)
    blank_lp = lp[..., blank]
    if labels.numel() == 0:
        return blank_lp, lp.new_zeros(lp.shape[0], 0)
    idx = labels.to(lp.device).long().view(1, -1, 1).expand(lp.shape[0], -1, 1)
    emit_lp = torch.gather(lp[:, :-1, :], 2, idx).squeeze(2)
    return blank_lp, emit_lp


def forward_score(blank_lp: torch.Tensor, emit_lp: torch.Tensor) -> torch.Tensor:
    """log P(labels | audio) from the lattice: alpha[t, u] = logaddexp(alpha[t-1, u] + blank[t-1, u],
    alpha[t, u-1] + emit[t, u-1]); result alpha[T-1, U] + blank[T-1, U]. Inputs (T, U+1), (T, U)."""
    T = blank_lp.shape[0]
    zero = emit_lp.new_zeros(T, 1)
    cum = torch.cat([zero, torch.cumsum(emit_lp, dim=1)], dim=1)       # (T, U+1): sum of emits up to u in row t
    # row 0: only label moves
    alpha = cum[0]
    for t in range(1, T):
        above = alpha + blank_lp[t - 1]                                 # arriving from the row before
        alpha = cum[t] + torch.logcumsumexp(above - cum[t], dim=0)
    return alpha[-1] + blank_lp[T - 1, -1]


def rnnt_loss(enc: torch.Tensor, enc_lens: torch.Tensor, dec: torch.Tensor, labels: list[torch.Tensor],
              joiner, blank: int = 0, checkpointed: bool = True) -> torch.Tensor:
    """Mean over the batch of -log P(labels | audio).
    enc (B, T, D) encoder output; enc_lens (B,); dec (B, Umax+1, D) decoder output for [blank, y1..yU];
    labels: B tensors of token ids; joiner(enc_frames (T, 1, D), dec (1, U+1, D)) -> logits (T, U+1, V)."""
    losses = []
    for b, y in enumerate(labels):
        T, U = int(enc_lens[b]), len(y)
        e, d = enc[b, :T], dec[b, :U + 1]

        def lattice(e, d, y=y):
            return lattice_logprobs(joiner(e[:, None, :], d[None, :, :]), y, blank)

        if checkpointed and torch.is_grad_enabled():
            blank_lp, emit_lp = checkpoint(lattice, e, d, use_reentrant=False)
        else:
            blank_lp, emit_lp = lattice(e, d)
        losses.append(-forward_score(blank_lp.cpu().double(), emit_lp.cpu().double()))
    return torch.stack(losses).mean()
