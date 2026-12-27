package com.gileskayo.seal.measure

enum class FieldType { NUMBER, INTEGER, FLAG, TEXT }

class Field(val key: String, val type: FieldType, val label: String)

/**
 * Everything one conversation's record holds, in file order. Numbers only, apart from a few device and build facts
 * (NumbersOnlyTest pins that list). Units are in the names: _ms, _seconds, _mb, _k (kelvin), _percent.
 * A null means "not measurable here" (for example battery drain on a short conversation), never zero.
 */
object Schema {
    const val VERSION = 1
    const val NAME = "seal-android-results"

    private fun n(k: String, l: String) = Field(k, FieldType.NUMBER, l)
    private fun i(k: String, l: String) = Field(k, FieldType.INTEGER, l)
    private fun f(k: String, l: String) = Field(k, FieldType.FLAG, l)
    private fun t(k: String, l: String) = Field(k, FieldType.TEXT, l)

    val thermalNames = listOf("none", "light", "moderate", "severe", "critical", "emergency", "shutdown")

    val fields: List<Field> = listOf(
        t("conversation_id", "Conversation"),
        t("started_at", "Started (UTC)"),
        i("started_epoch_ms", "Started (epoch ms)"),
        i("updated_epoch_ms", "Last saved (epoch ms)"),
        t("ended_by", "Ended by"),
        n("conversation_seconds", "Conversation length (s)"),
        n("audio_seconds", "Audio heard (s)"),
        n("caption_delay_median_ms", "Caption delay, median (ms)"),
        n("caption_delay_p95_ms", "Caption delay, 95th percentile (ms)"),
        i("caption_delay_samples", "Words timed"),
        n("final_delay_median_ms", "Delay until a word is settled, median (ms)"),
        n("final_delay_p95_ms", "Delay until a word is settled, 95th percentile (ms)"),
        n("real_time_factor", "Real-time factor (decode time / audio time)"),
        n("decode_rtf_median", "Real-time factor of one decode, median"),
        n("decode_seconds_p95", "One decode, 95th percentile (s)"),
        i("decodes", "Decodes"),
        n("memory_peak_mb", "Memory, peak (MB)"),
        n("memory_steady_mb", "Memory, steady (MB)"),
        i("memory_samples", "Memory samples"),
        n("battery_start_percent", "Battery at start (%)"),
        n("battery_end_percent", "Battery at end (%)"),
        n("battery_drain_percent_per_hour", "Battery drain (% per hour)"),
        n("battery_drain_mah_per_hour", "Battery drain (mAh per hour)"),
        n("battery_measured_seconds", "Battery measured over (s, unplugged)"),
        f("battery_charging", "Plugged in at some point"),
        n("battery_temp_start_k", "Battery temperature at start (K)"),
        n("battery_temp_max_k", "Battery temperature, highest (K)"),
        i("thermal_status_max", "Thermal status, worst (Android 0-6)"),
        t("thermal_status_max_name", "Thermal status, worst"),
        n("thermal_headroom_max", "Thermal headroom, highest (1.0 = throttling)"),
    ) + thermalNames.map { n("thermal_seconds_$it", "Time at thermal status $it (s)") } + listOf(
        i("crashes", "Crashes"),
        i("anrs", "Not responding (ANR)"),
        i("exit_reason_code", "Android exit reason code"),
        t("phone_manufacturer", "Manufacturer"),
        t("phone_model", "Phone model"),
        t("android_version", "Android version"),
        i("android_sdk", "Android API level"),
        t("abi", "Processor ABI"),
        f("emulator", "Emulator"),
        t("app_version_name", "App build"),
        i("app_version_code", "App build number"),
        t("pack", "Speech pack"),
        i("engine_threads", "Engine threads"),
        t("engine_provider", "Engine execution provider"),
    )

    val byKey: Map<String, Field> = fields.associateBy { it.key }

    /** Keys the results file adds around the conversations. */
    val fileKeys = setOf("schema", "schema_version", "generated_at", "conversation_count", "conversations",
        "exits_outside_conversations", "crashes", "anrs", "other", "device")
    val fileTextKeys = setOf("schema", "generated_at")
}
