package com.gileskayo.seal.packs

/** Why a pack couldn't be made ready (CaptionCore `ModelPackError`, plus what Google Play adds). */
sealed class PackError(message: String) : Exception(message) {
    /** No network, and the pack isn't on the phone. */
    object Offline : PackError("offline")
    /** Not enough free space for the download and its unpacking ([needed] is null when Play said so, not us). */
    data class LowDisk(val needed: Long?, val free: Long?) : PackError("low disk: need $needed, free $free")
    /** The pack failed its sha256 check twice in a row (deleted and asked for again in between), or once for a pack
     *  that can't be downloaded again (install-time). */
    data class Corrupt(val problems: List<String>) : PackError("corrupt: ${problems.joinToString("; ")}")
    data class NeedsNewerApp(val minAppBuild: Int) : PackError("needs app build $minAppBuild")
    /** Google Play holds a big download for Wi-Fi until the person says mobile data is fine. */
    data class MobileData(val bytes: Long) : PackError("waiting for Wi-Fi: $bytes bytes")
    /** Nothing moved for the stall limit: a dead connection, or a download that never started. */
    object Stalled : PackError("stalled")
    /** The person (or the app closing) stopped it. */
    object Cancelled : PackError("cancelled")
    /** Google Play said no for another reason (its error code, for the log). */
    data class Failed(val why: String) : PackError("failed: $why")
    /** An install-time pack that isn't whole: only reinstalling the app brings it back. */
    data class Reinstall(val why: String) : PackError("reinstall: $why")

    val problem: DownloadProblem get() = when (this) {
        Offline -> DownloadProblem.Offline
        is LowDisk -> DownloadProblem.NoSpace
        is MobileData -> DownloadProblem.MobileData(bytes)
        Stalled -> DownloadProblem.Stalled
        is Reinstall -> DownloadProblem.Reinstall
        is Corrupt, is NeedsNewerApp, is Failed, Cancelled -> DownloadProblem.Failed
    }
}

/** The words the download screen shows (CaptionCore `DownloadProblem`): the reason on the second line, and the button. */
sealed class DownloadProblem {
    object Offline : DownloadProblem()
    object Stalled : DownloadProblem()
    object Failed : DownloadProblem()
    object NoSpace : DownloadProblem()
    data class MobileData(val bytes: Long) : DownloadProblem()
    object Reinstall : DownloadProblem()

    val button: String get() = if (this is MobileData) "Use mobile data" else "Try again"

    /** The iPhone's words. Two forced differences: the speech files are Seal's own here (the iPhone's offline line names
     *  Apple's), and an install-time pack that isn't whole can only come back with a reinstall. */
    fun message(language: String = "English"): String = when (this) {
        Offline -> "Seal needs the internet once, for its $language speech files. Turn on Wi-Fi and try again."
        Stalled -> "The download stopped moving. Check that Wi-Fi is on and try again."
        Failed -> "Seal couldn't finish the download. Check that Wi-Fi is on and try again."
        NoSpace -> "Not enough space for $language. Free up some space and try again."
        is MobileData -> "Waiting for Wi-Fi · ${size(bytes)}"
        Reinstall -> "Seal's $language speech files are damaged. Reinstall Seal Speak from Google Play."
    }

    companion object {
        /** Whole megabytes, as the iPhone's file-style count: "672 MB"; from a gigabyte up, one decimal: "1.5 GB". */
        fun size(bytes: Long): String {
            val mb = maxOf(1L, (bytes + 500_000) / 1_000_000)
            if (mb < 1000) return "$mb MB"
            val tenths = (mb + 50) / 100
            return if (tenths % 10 == 0L) "${tenths / 10} GB" else "${tenths / 10}.${tenths % 10} GB"
        }
    }
}
