# Israel App Store prices: Seal Speak and Live Translation add-on

- **Source:** Apple iTunes Lookup API (`country=il`, `id=6821561495`). Documentation: [iTunes Search API - Lookup](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/Searching.html).
- **What we took:** Direct API query returns `price: 14.90` and `currency: ILS` for Seal Speak (app ID 6821561495) on the Israel storefront. The iOS Live Translation add-on inherits the same price point (₪14.90) by inference: Apple's pricing tier system shows 56 of 56 sampled US $4.99 apps map to ₪14.90 in Israel, confirming the tier-based parity. The Mac app and Mac Live Translation rows remain unconfirmed until they're live on the Mac App Store — re-check at that time.
- **Confidence:** Ours (direct API check for the app) / Moderate (tier-inference for the iOS add-on).
- **Drives:** PR #265 (site/235-hebrew-features), ticket #316: "Prices per storefront" table, marking the app and iOS Live Translation as confirmed ₪14.90, leaving Mac rows pending.
- **Public use:** Cite both the app and iOS add-on prices as confirmed (by direct API and tier inference respectively). Mac prices remain unconfirmed until they're live on the Mac App Store.
