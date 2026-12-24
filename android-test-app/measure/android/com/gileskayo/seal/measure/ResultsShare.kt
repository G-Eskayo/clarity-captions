package com.gileskayo.seal.measure

import android.content.ClipData
import android.content.Context
import android.content.Intent

/**
 * "Send results": writes the results file and opens Android's share sheet with an email addressed to the owner
 * (ResultsConfig.RESULTS_EMAIL), the JSON attached through [ResultsProvider] and the readable summary as the body.
 * Nothing is sent until the tester presses Send in their mail app. No network code anywhere in the meter.
 */
object ResultsShare {
    fun intent(ctx: Context, device: DeviceInfo): Intent {
        val store = ConversationMeter.store(ctx)
        val files = store.writeResults(device, System.currentTimeMillis())
        val uri = ResultsProvider.uriFor(ctx, files.json)
        val count = store.conversations().size
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "message/rfc822"
            putExtra(Intent.EXTRA_EMAIL, ResultsConfig.recipients())
            putExtra(Intent.EXTRA_SUBJECT, ResultsConfig.subject(device.model, count))
            putExtra(Intent.EXTRA_TEXT, files.summary.readText())
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(files.json.name, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Intent.createChooser(send, "Send results").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}
