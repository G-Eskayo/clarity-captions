package com.gileskayo.seal.measure

/** Facts about the phone and build, filled by the Android side (DeviceProbes) or by a test. */
data class DeviceInfo(
    val manufacturer: String,
    val model: String,
    val androidVersion: String,
    val sdk: Int,
    val abi: String,
    val emulator: Boolean,
    val appVersionName: String,
    val appVersionCode: Long,
    val pack: String,
    val engineThreads: Int,
    val engineProvider: String,
)

enum class EndedBy(val word: String) {
    STOPPED("stopped"), APP_CLOSED("app_closed"), CRASH("crash"), ANR("anr"), KILLED("killed"),
    LOW_MEMORY("low_memory"), UNKNOWN("unknown"), IN_PROGRESS("in_progress");
}

/** One battery reading. [chargeMicroAh] is BatteryManager's charge counter (null or nonsense on many phones). */
data class BatterySample(val percent: Double, val chargeMicroAh: Long?, val plugged: Boolean, val tempDeciC: Int?)

/** A word on screen. Only [CaptionTap] ever sees one; the text goes no further. */
class CaptionWord(val text: String, val start: Double, val end: Double)

/** An ApplicationExitInfo, reduced to when and why. Never its description or trace: those can hold any text. */
data class ExitEvent(val timestampEpochMs: Long, val reason: Int)

/** ApplicationExitInfo.REASON_* (API 30), copied so the core runs on a plain JVM. */
object ExitReasons {
    const val UNKNOWN = 0; const val EXIT_SELF = 1; const val SIGNALED = 2; const val LOW_MEMORY = 3
    const val CRASH = 4; const val CRASH_NATIVE = 5; const val ANR = 6; const val INITIALIZATION_FAILURE = 7
    const val PERMISSION_CHANGE = 8; const val EXCESSIVE_RESOURCE_USAGE = 9; const val USER_REQUESTED = 10
    const val USER_STOPPED = 11; const val DEPENDENCY_DIED = 12; const val OTHER = 13; const val FREEZER = 14
    const val PACKAGE_STATE_CHANGE = 15; const val PACKAGE_UPDATED = 16

    fun isCrash(r: Int) = r == CRASH || r == CRASH_NATIVE || r == INITIALIZATION_FAILURE
    fun isAnr(r: Int) = r == ANR

    fun endedBy(r: Int): EndedBy = when {
        isCrash(r) -> EndedBy.CRASH
        isAnr(r) -> EndedBy.ANR
        r == LOW_MEMORY -> EndedBy.LOW_MEMORY
        r == USER_REQUESTED || r == USER_STOPPED || r == EXIT_SELF -> EndedBy.APP_CLOSED
        r == SIGNALED || r == EXCESSIVE_RESOURCE_USAGE || r == FREEZER || r == OTHER -> EndedBy.KILLED
        else -> EndedBy.UNKNOWN
    }
}

/** One conversation's numbers, keyed by [Schema] field. */
class ConversationRecord(val values: Map<String, Any?>) {
    fun number(key: String): Double? = (values[key] as? Number)?.toDouble()
    fun with(changes: Map<String, Any?>) = ConversationRecord(values + changes)
}
