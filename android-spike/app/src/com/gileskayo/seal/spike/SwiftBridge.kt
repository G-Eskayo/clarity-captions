package com.gileskayo.seal.spike

/** The Swift side: android-spike/swift/Sources/SealJNI. One .so per ABI, built with the Swift SDK for Android. */
object SwiftBridge {
    init { System.loadLibrary("SealJNI") }

    /** UTF-8 JSON scenarios in, UTF-8 text out (one line per committer step). */
    external fun runScenarios(json: ByteArray): ByteArray
    /** Same, but the text crosses as Java strings (UTF-16 on both sides). */
    external fun runScenariosString(json: String): String
    /** What Swift receives through GetStringUTFChars ("modified UTF-8"), as raw bytes. */
    external fun echoModifiedUtf8(s: String): ByteArray

    external fun noop(x: Int): Int
    external fun echoBytes(b: ByteArray): ByteArray

    external fun committerNew(): Long
    external fun committerFree(handle: Long)
    /** Returns final count shl 32 or volatile count. */
    external fun committerIngest(handle: Long, texts: ByteArray, times: DoubleArray, windowStart: Double, audioEnd: Double): Long
    external fun committerWindowStart(handle: Long, audioEnd: Double): Double
    /** The same hop loop run inside Swift, ns per hop. */
    external fun benchHopsInSwift(n: Int): Double
}
