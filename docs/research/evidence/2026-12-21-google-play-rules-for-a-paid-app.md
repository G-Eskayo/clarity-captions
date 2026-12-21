# Google Play's rules for a new paid app: price first, 12 testers for 14 days, API 36, 16 KB pages

- **Source:** Google's own pages, read 2026-12-21: [app price](https://support.google.com/googleplay/android-developer/answer/6334373),
  [testing for new personal accounts](https://support.google.com/googleplay/android-developer/answer/14151465),
  [test tracks](https://support.google.com/googleplay/android-developer/answer/9845334),
  [promo codes](https://support.google.com/googleplay/android-developer/answer/6321495),
  [size limits](https://support.google.com/googleplay/android-developer/answer/9859372),
  [target API level](https://support.google.com/googleplay/android-developer/answer/11926878),
  [service fees](https://support.google.com/googleplay/android-developer/answer/112622),
  [16 KB pages](https://developer.android.com/guide/practices/page-sizes),
  [background microphone](https://developer.android.com/develop/background-work/services/fgs/service-types). Swift:
  [Swift SDK for Android](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html).
- **What we took:** an app offered for free can never become paid. Personal accounts made after 2023-11-13 need a closed
  test with 12 testers for 14 days in a row. Closed testers must buy a paid app; promo codes give it free, 500 a quarter.
  New apps must target API 36. Updates without 16 KB page support are blocked from 2027-02-01. Asset packs go up to
  1.5 GB each and 30 GB in total after install.
- **Confidence:** Strong (official documentation). Not stated there: whether promo codes work inside a closed test, and
  that organisation accounts are exempt (the rule names personal accounts only).
- **Drives:** the Android plan (#259), `docs/design/android-plan.md`.
- **Public use:** Internal.
