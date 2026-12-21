# LittleBit, low-rank binary model compression: Samsung's patent applications are real and pending

- **Sources:** [WO2026230914A1](https://patents.google.com/patent/WO2026230914A1/en) and
  [KR20260160163A](https://patents.google.com/patent/KR20260160163A/en) on Google Patents, opened 2026-12-20 (on
  2026-12-10 both were blocked); [LittleBit licence](https://github.com/SamsungLabs/LittleBit), read 2026-12-09.
- **What we took:**
  - **Read on the records:** applicant Samsung Electronics, four inventors, both pending. Priority 2025-04-29. The
    international application is PCT/KR2026/096314, filed 2026-04-24; the Korean one is KR10-2025-0112593, filed
    2025-08-13. Both were published 2026-11-05. The descriptions cover low-rank factorization of a trained model's
    weights, binarizing each factor to +1/-1, row, column and latent scales, and a second matrix for the residual.
  - **Not read:** the claims. Neither page showed them in the text we could get, so what is legally claimed is
    unknown. The 2026-12-09 research listed 15 claims from one source; nothing here confirms that list.
  - **Not on the records:** the name LittleBit. We link them because the method described is the same and the research
    note gives the same four people as the paper's authors.
  - The LittleBit code is CC BY-NC 4.0: no commercial use, and no patent rights licensed.
- **Confidence:** Strong that the applications exist, who filed them and when. Weak on their legal reach, because the
  claims are unread. Google marks its status and dates as assumptions, not legal conclusions.
- **Drives:** ADR 0035 (no low-rank binary factorization without a freedom-to-operate review) and the check of US and
  European filings before 2027-10-29, 30 months after the priority date.
- **Public use:** Internal (legal and process detail).
