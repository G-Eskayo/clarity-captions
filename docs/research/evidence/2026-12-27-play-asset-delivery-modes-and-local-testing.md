# Play Asset Delivery: install-time packs need twice their size free, and local testing can't show a network drop

- **Source:** Android's own pages, read 2026-12-27: [Play Asset Delivery](https://developer.android.com/guide/playcore/asset-delivery),
  [testing asset delivery](https://developer.android.com/guide/playcore/asset-delivery/test),
  [Google Play size limits](https://support.google.com/googleplay/android-developer/answer/9859372).
- **What we took:** limits are on the compressed download: base module 500 MB, one asset pack 1.5 GB, all modules plus
  install-time packs 4 GB, fast-follow plus on-demand packs 30 GB. Install-time packs are split APKs, usable at launch,
  counted in the store's listed size, and need about twice the packs' size free to install or update. Fast-follow and
  on-demand packs are archives unpacked into the app's internal storage, need only a few hundred MB extra, may be deleted
  by the user, and are invalidated then re-patched on every app update. With `bundletool --local-testing`, fast-follow
  acts as on-demand, packs come from the phone's own storage, network errors and wait-for-Wi-Fi can't be tested, and
  updates aren't supported.
- **Confidence:** Strong (official documentation).
- **Drives:** #437. English (672 MB) ships install-time, because Android has no Apple engine to caption while a pack
  downloads. Later languages ship on-demand. Network-drop handling is proven in JVM tests against a fake Play, not on the
  emulator.
- **Public use:** Internal.
