package com.gileskayo.seal.measure

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import java.io.File

/** Reads the phone. Each call is cheap and safe to make every few seconds; failures give nothing, never a fake 0. */
object DeviceProbes {
    /** Resident memory of this process, from /proc/self/status VmRSS (the method in #375's MetricsCollector). */
    fun rssBytes(): Long = try {
        File("/proc/self/status").useLines { lines ->
            lines.firstOrNull { it.startsWith("VmRSS:") }?.split(Regex("\\s+"))?.getOrNull(1)?.toLongOrNull()?.times(1024) ?: 0L
        }
    } catch (e: Exception) { 0L }

    fun battery(ctx: Context): BatterySample? {
        val i = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) return null
        val bm = ctx.getSystemService(BatteryManager::class.java)
        val counter = bm?.getLongProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
        val temp = i.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        return BatterySample(
            percent = level * 100.0 / scale,
            chargeMicroAh = counter?.takeIf { it > 0 && it != Long.MIN_VALUE && it != Int.MIN_VALUE.toLong() },
            plugged = i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0,
            tempDeciC = temp.takeIf { it != Int.MIN_VALUE },
        )
    }

    fun thermalStatus(ctx: Context): Int = ctx.getSystemService(PowerManager::class.java)?.currentThermalStatus ?: -1

    /** PowerManager.getThermalHeadroom (API 30): 1.0 means throttling; NaN when the phone doesn't say. */
    fun thermalHeadroom(ctx: Context): Float? = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) null else
        ctx.getSystemService(PowerManager::class.java)?.getThermalHeadroom(0)?.takeIf { it.isFinite() }

    fun isEmulator(): Boolean = Build.FINGERPRINT.startsWith("generic") || Build.FINGERPRINT.contains("emulator") ||
        Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish" || Build.PRODUCT.startsWith("sdk") ||
        Build.MODEL.contains("sdk_gphone")

    fun device(ctx: Context, pack: String, threads: Int, provider: String): DeviceInfo {
        val pi = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        return DeviceInfo(
            manufacturer = Build.MANUFACTURER, model = Build.MODEL, androidVersion = Build.VERSION.RELEASE,
            sdk = Build.VERSION.SDK_INT, abi = Build.SUPPORTED_ABIS.firstOrNull() ?: "", emulator = isEmulator(),
            appVersionName = pi.versionName ?: "", appVersionCode = pi.longVersionCode,
            pack = pack, engineThreads = threads, engineProvider = provider,
        )
    }

    /** Every exit Android remembers for this app (API 30), reduced to time and reason. Android 10 keeps none. */
    fun exits(ctx: Context): List<ExitEvent> = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) emptyList() else try {
        ctx.getSystemService(ActivityManager::class.java)
            ?.getHistoricalProcessExitReasons(ctx.packageName, 0, 0)
            ?.map { ExitEvent(it.timestamp, it.reason) } ?: emptyList()
    } catch (e: Exception) { emptyList() }
}
