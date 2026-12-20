# Apple-hosted asset packs, as the iOS 26.5 SDK and Xcode 26.6 ship them

- **Sources:** the BackgroundAssets framework in Xcode 26.6's iPhoneOS 26.5 SDK (`BackgroundAssets.swiftinterface`,
  `BAAssetPackManager.h`), Xcode's "Background Download Extension" template (Apple-Hosted, Managed), `xcrun ba-package
  help` and `xcrun ba-package template`, all read 2026-12-20; Apple, [Discover Apple-Hosted Background
  Assets](https://developer.apple.com/videos/play/wwdc2025/325/) (WWDC25 325); App Store Connect Help, [Overview of
  Apple-hosted asset packs](https://developer.apple.com/help/app-store-connect/manage-asset-packs/overview-of-apple-hosted-asset-packs),
  [Upload Apple-hosted asset packs](https://developer.apple.com/help/app-store-connect/manage-asset-packs/upload-apple-hosted-asset-packs)
  and [Test Apple-hosted asset packs](https://developer.apple.com/help/app-store-connect/test-a-beta-version/test-apple-hosted-asset-packs).
- **What we took:**
  - `AssetPackManager.url(for:)` "supports retrieving entire directories", merging every downloaded pack's slice of
    one shared namespace; it returns a well-formed URL even when nothing is there, must not be kept past the process
    and must not block the main thread (header comment). So each Seal pack is one folder named after its pack id, and
    the app resolves it off the main thread when it builds an engine.
  - `assetPackIsAvailableLocally(withID:)` is synchronous and local; `assetPack(withID:)` "might attempt to get the
    latest asset-pack information from the server". So the launch check never calls the latter: airplane mode must
    still caption.
  - `ensureLocalAvailability(of:)` downloads if needed; progress arrives on `statusUpdates(forAssetPackWithID:)` as
    `.began`, `.paused`, `.downloading(pack, Progress)`, `.finished`, `.failed(pack, error)`. `remove(assetPackWithID:)`
    deletes it. `checkForUpdates()` "gets the latest asset-pack information from the server, updates outdated asset
    packs, and removes obsolete asset packs".
  - The app needs a downloader extension conforming to `StoreDownloaderExtension` (StoreKit; the template's body is
    a two-line struct), extension point `com.apple.background-asset-downloader-extension`, one App Group shared by app
    and extension, and `BAHasManagedAssetPacks`, `BAUsesAppleHosting` and `BAAppGroupID` in the app's Info.plist (WWDC25 325).
  - `ba-package` manifest: `assetPackID`, `downloadPolicy` (`essential`, `prefetch` or `onDemand: {}`), `fileSelectors`,
    `platforms`; `userInfo` is not supported for Apple-hosted packs. `xcrun ba-package package <manifest> -o <x>.aar`.
  - Upload with Transporter, `iTMSTransporter`, `xcrun altool --upload-asset-pack` or the App Store Connect API
    (`backgroundAssets`, `backgroundAssetVersions`, `backgroundAssetUploadFiles`). Xcode's Organizer doesn't upload
    packs. Internal TestFlight gets the newest processed version; external TestFlight and the App Store need the
    version submitted to review. A live version reaches every installed app build. Sandbox accounts can't test it.
  - Not found anywhere: an integrity check or signature on pack files, and how pack downloads treat cellular data.
- **Confidence:** Strong (the shipping SDK and Apple's documentation).
- **Drives:** #337 (Hebrew as the first Apple-hosted pack: one folder per pack id, `pack.json` checked once per
  version before use, the downloader extension, the packaging script), ADR 0029 §4–§6.
- **Public use:** Internal.
