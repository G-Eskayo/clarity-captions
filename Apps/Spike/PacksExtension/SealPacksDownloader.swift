import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The system's downloader for Seal's Apple-hosted language packs (#337, ADR 0029). Apple's default behaviour is all
/// Seal needs: the speaker labels come with the install (#387), and a caption engine only when the app asks for it.
@main
struct SealPacksDownloader: StoreDownloaderExtension {}
