package com.gileskayo.seal.fakemail

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import android.widget.ScrollView
import android.widget.TextView
import java.io.File
import java.security.MessageDigest

/** Records the SEND intent it gets into its external files folder (received.txt + the attachment) and shows it. */
class FakeMailActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val r = StringBuilder()
        val i = intent
        r.append("action=").append(i.action).append('\n')
        r.append("type=").append(i.type).append('\n')
        r.append("to=").append(i.getStringArrayExtra(Intent.EXTRA_EMAIL)?.joinToString(",") ?: "(none)").append('\n')
        r.append("subject=").append(i.getStringExtra(Intent.EXTRA_SUBJECT)).append('\n')
        val body = i.getStringExtra(Intent.EXTRA_TEXT) ?: ""
        r.append("body_chars=").append(body.length).append('\n')
        @Suppress("DEPRECATION") val uri = i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        r.append("stream=").append(uri).append('\n')
        val out = getExternalFilesDir(null)!!
        if (uri != null) try {
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    r.append("name=").append(c.getString(c.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME))).append('\n')
                    r.append("size=").append(c.getLong(c.getColumnIndexOrThrow(OpenableColumns.SIZE))).append('\n')
                }
            }
            val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
            File(out, "attachment.json").writeBytes(bytes)
            r.append("read_bytes=").append(bytes.size).append('\n')
            r.append("sha256=").append(MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }).append('\n')
            r.append("mime=").append(contentResolver.getType(uri)).append('\n')
            try { contentResolver.openOutputStream(uri)!!.close(); r.append("write=ALLOWED (bad)\n") }
            catch (e: Exception) { r.append("write=refused (good): ").append(e.javaClass.simpleName).append('\n') }
        } catch (e: Exception) { r.append("read_failed=").append(e).append('\n') }
        File(out, "body.txt").writeText(body)
        File(out, "received.txt").writeText(r.toString())
        r.lines().forEach { Log.i("FakeMail", it) }
        Log.i("FakeMail", "RECEIVED")
        setContentView(ScrollView(this).apply { addView(TextView(this@FakeMailActivity).apply { text = "$r\n$body"; setPadding(40, 120, 40, 40) }) })
    }
}
