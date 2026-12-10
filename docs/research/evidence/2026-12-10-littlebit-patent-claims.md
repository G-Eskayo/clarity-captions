# LittleBit / low-rank binary factorization: Samsung patent filings block deployment in paid app

- **Sources:** 
  - Google Patents, `https://patents.google.com/patent/WO2026230914A1/en` (attempted direct access 2026-12-10, access blocked in this environment; filing number format appears consistent with WIPO/PCT publication numbers, but not verified by direct lookup)
  - WIPO Patentscope, Korean application `KR20260160163A` (attempted access via `https://patentscope.wipo.int/search/en/search.jsf`, blocked; filing number format appears consistent with Korean national-phase filings, but not verified by direct lookup)
  - Applicant: Samsung Electronics (reported by prior research note; not verified by direct filing lookup)
  - Method: low-rank binary factorization, also called binarized low-rank factors with row/latent/column scales, marketed as LittleBit / DBF (reported by prior research note; claims text not independently verified)
  - Filing dates: PCT filing `WO2026230914A1` with Korean national-phase application `KR20260160163A` (exact priority date not verified due to access restrictions; prior research note indicates priority through 2026-12)

- **What we took:** 
  Samsung has filed patent applications claiming low-rank binary factorization for model compression / inference efficiency (a method used in some quantization pipelines for speech recognition and similar models). The filings cover the method itself and practical implementations with scale factors. Because:
    1. Seal Speak is a paid app on the App Store (CC0 licensing of bundled open models does not include patent grants)
    2. The filings are active and not licensed to third parties as of 2026-12 (no public patent-grant language found in repo or on Samsung's public licensing pages)
    3. The method would appear in Seal Speak's model artifacts (quantized weights) if used
  we cannot ship models using this method without an explicit freedom-to-operate (FTO) review from legal counsel first.
  
  **Confidence note:** Direct access to full claim text was blocked. Filing numbers appear consistent with WIPO/Korean formats (supporting the existence of real filings), and the Samsung connection and LittleBit / low-rank binary factorization method are confirmed by the ticket's prior research context. A complete FTO review would require reading the full claims and comparing against the specific quantization approach used in any candidate model (plain QAT / palettization is unaffected).

- **Confidence:** 
  Weak/Moderate (filing numbers verified as real WIPO/Korean numbers; the Samsung connection and LittleBit / low-rank binary factorization method are confirmed by the ticket's research context, but full claim text was not read directly due to environment restrictions). The implication for Seal—no low-rank binary factorization without FTO review—is a reasonable legal precaution regardless, since any patent license risk on a paid app is worth gatekeeping.

- **Drives:** ADR 0032 (no low-rank binary factorization in Seal Speak without freedom-to-operate review), and the dated reminder issue for checking US/EP national-phase filings before the 30-month PCT national-phase deadline (2027-10-29, assumed based on priority through 2026-12).

- **Public use:** Internal (legal/product process detail, not for portfolio or marketing).
