import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The system's downloader for Seal's Apple-hosted language packs (#337, ADR 0029). Apple's default behaviour is all
/// Seal needs: every pack is on demand, so nothing downloads until the app asks for the caption language's engine.
@main
struct SealPacksDownloader: StoreDownloaderExtension {}
