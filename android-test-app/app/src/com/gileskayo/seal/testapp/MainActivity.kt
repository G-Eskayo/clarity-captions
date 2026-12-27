package com.gileskayo.seal.testapp

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.gileskayo.seal.measure.CaptionWord
import com.gileskayo.seal.measure.ConversationMeter
import com.gileskayo.seal.measure.DeviceProbes
import com.gileskayo.seal.measure.EndedBy
import com.gileskayo.seal.measure.ResultsConfig
import com.gileskayo.seal.measure.ResultsShare
import com.gileskayo.seal.test.R
import com.gileskayo.seal.engine.AudioSource
import com.gileskayo.seal.engine.FixtureSource
import com.gileskayo.seal.engine.LiveCaptioner
import com.gileskayo.seal.engine.MicSource
import com.gileskayo.seal.engine.ParakeetEngine
import java.io.File
import java.util.concurrent.Executors

/**
 * The minimal test screen (#341): Start/Stop, the live captions, and "Send results". Deliberately plain; the real
 * captions screen is #411, which plugs into the same ConversationMeter. Measuring needs nothing from the tester.
 *
 * For the emulator (no microphone), intent extras play recorded audio in instead:
 *   fixture=<file in the app's external files/fixtures>, fixture_seconds=<audio length>, speed=<1.0 = real time>,
 *   autostart=true. When the fixture ends the conversation stops by itself and the results are also copied to the
 *   external files folder (numbers only), so adb can pull them from a non-debuggable build.
 */
class MainActivity : Activity() {
    private val ui = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private lateinit var status: TextView
    private lateinit var captions: TextView
    private lateinit var scroll: ScrollView
    private lateinit var startStop: Button
    private lateinit var footer: TextView

    private var session: Session? = null
    private val finalText = StringBuilder()
    private var volatileText = ""

    private class Session(val meter: ConversationMeter, val captioner: LiveCaptioner, val source: AudioSource, val startedAt: Long)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        actionBar?.hide()   // the screen's own title is enough
        setContentView(layout())
        // Made by the app, so it owns them: adb can push the pack and fixtures in, and the app can still read them.
        packDir().mkdirs(); getExternalFilesDir("fixtures")
        refreshFooter()
        if (intent.getBooleanExtra("autostart", false)) ui.postDelayed({ start() }, 500)
    }

    private fun dp(v: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()

    private fun themeColor(attr: Int): Int {
        val tv = TypedValue(); theme.resolveAttribute(attr, tv, true)
        return if (tv.resourceId != 0) getColor(tv.resourceId) else tv.data
    }

    private fun layout(): View {
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(16), dp(20), dp(16)) }
        root.setOnApplyWindowInsetsListener { v, insets ->
            val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
            v.setPadding(dp(20) + bars.left, dp(16) + bars.top, dp(20) + bars.right, dp(16) + bars.bottom); insets
        }
        root.addView(TextView(this).apply { text = getString(R.string.title); textSize = 22f; setTextColor(themeColor(android.R.attr.textColorPrimary)); setTypeface(typeface, Typeface.BOLD) })
        root.addView(TextView(this).apply {
            text = getString(R.string.privacy_note); textSize = 14f; setTextColor(themeColor(android.R.attr.textColorSecondary))
            setPadding(0, dp(4), 0, dp(12))
        })
        status = TextView(this).apply { text = getString(R.string.status_ready); textSize = 16f; setTextColor(themeColor(android.R.attr.textColorPrimary)); contentDescription = "Status" }
        root.addView(status)
        captions = TextView(this).apply { textSize = 24f; setLineSpacing(0f, 1.15f); setTextColor(themeColor(android.R.attr.textColorPrimary)) }
        scroll = ScrollView(this).apply { addView(captions); isFillViewport = true }
        root.addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f).apply { topMargin = dp(12); bottomMargin = dp(12) })
        val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        startStop = Button(this).apply { text = getString(R.string.start); minHeight = dp(56); setOnClickListener { if (session == null) start() else stop(EndedBy.STOPPED) } }
        val send = Button(this).apply { text = getString(R.string.send_results); minHeight = dp(56); setOnClickListener { sendResults() } }
        row.addView(startStop, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = dp(12) })
        row.addView(send, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        root.addView(row)
        footer = TextView(this).apply { textSize = 13f; setTextColor(themeColor(android.R.attr.textColorSecondary)); setPadding(0, dp(8), 0, 0) }
        root.addView(footer)
        return root
    }

    private fun packDir() = File(getExternalFilesDir(null), "packs/${ParakeetEngine.PACK_ID}")

    private fun start() {
        if (session != null) return
        val fixture = intent.getStringExtra("fixture")
        if (fixture == null && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1); return
        }
        startStop.isEnabled = false
        status.text = getString(R.string.status_loading)
        work.execute {
            try {
                val engine = engineOrLoad()
                val meter = ConversationMeter.start(this, ParakeetEngine.PACK_ID, engine.threads, engine.provider)
                val captioner = LiveCaptioner(engine, meter, { DeviceProbes.thermalStatus(this) }) { f, v -> ui.post { show(f, v) } }
                val source: AudioSource = if (fixture != null) FixtureSource(File(getExternalFilesDir("fixtures"), fixture),
                    intent.getDoubleExtra("fixture_seconds", 60.0), intent.getDoubleExtra("speed", 1.0)) else MicSource()
                val s = Session(meter, captioner, source, SystemClock.elapsedRealtime())
                captioner.start()
                source.start(onChunk = captioner::feed, onEnd = { ui.post { if (session === s) stop(EndedBy.STOPPED) } })
                ui.post {
                    session = s; finalText.setLength(0); volatileText = ""; show(emptyList(), emptyList())
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    startStop.text = getString(R.string.stop); startStop.isEnabled = true; tick()
                }
                Log.i(TAG, "CONVERSATION_STARTED")
            } catch (t: Throwable) {
                Log.e(TAG, "start failed", t)
                ui.post { status.text = getString(R.string.status_failed, t.message ?: t.javaClass.simpleName); startStop.isEnabled = true }
            }
        }
    }

    private var engine: ParakeetEngine? = null
    private fun engineOrLoad(): ParakeetEngine = engine ?: ParakeetEngine(packDir()).also { engine = it }

    private fun stop(endedBy: EndedBy) {
        val s = session ?: return
        session = null
        startStop.isEnabled = false
        status.text = getString(R.string.status_saving)
        work.execute {
            s.source.stop()
            s.captioner.stop()
            val rec = s.meter.stop(endedBy)
            if (intent.getStringExtra("fixture") != null) exportForAdb()
            Log.i(TAG, "CONVERSATION_DONE seconds=${rec?.number("conversation_seconds")}")
            ui.post {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                status.text = getString(R.string.status_saved); startStop.text = getString(R.string.start); startStop.isEnabled = true
                refreshFooter()
            }
        }
    }

    /** Emulator runs only (fixture audio): a copy of the numbers-only results where adb can read them. */
    private fun exportForAdb() {
        val device = DeviceProbes.device(this, ParakeetEngine.PACK_ID, ParakeetEngine.THREADS, "cpu")
        val files = ConversationMeter.store(this).writeResults(device, System.currentTimeMillis())
        val out = getExternalFilesDir("results")!!
        files.json.copyTo(File(out, files.json.name), overwrite = true)
        files.summary.copyTo(File(out, files.summary.name), overwrite = true)
    }

    private fun tick() {
        val s = session ?: return
        val secs = (SystemClock.elapsedRealtime() - s.startedAt) / 1000
        status.text = getString(R.string.status_listening, secs / 60, secs % 60)
        ui.postDelayed(::tick, 1000)
    }

    private fun show(final: List<CaptionWord>, volatile: List<CaptionWord>) {
        for (w in final) { if (finalText.isNotEmpty()) finalText.append(' '); finalText.append(w.text) }
        if (finalText.length > MAX_CHARS) finalText.delete(0, finalText.length - MAX_CHARS)
        volatileText = volatile.joinToString(" ") { it.text }
        val sb = SpannableStringBuilder(finalText)
        if (volatileText.isNotEmpty()) {
            if (sb.isNotEmpty()) sb.append(' ')
            val from = sb.length; sb.append(volatileText)
            sb.setSpan(ForegroundColorSpan(themeColor(android.R.attr.textColorSecondary)), from, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        captions.text = if (sb.isEmpty() && session != null) getString(R.string.captions_waiting) else sb
        scroll.post { scroll.fullScroll(View.FOCUS_DOWN) }
    }

    private fun refreshFooter() = work.execute {
        val n = ConversationMeter.store(this).conversations().size
        val addr = if (ResultsConfig.recipients().isEmpty()) getString(R.string.address_not_set) else ""
        ui.post { footer.text = resources.getQuantityString(R.plurals.saved, n, n) + addr }
    }

    private fun sendResults() = work.execute {
        val device = DeviceProbes.device(this, ParakeetEngine.PACK_ID, ParakeetEngine.THREADS, "cpu")
        val chooser = ResultsShare.intent(this, device)
        ui.post { startActivity(chooser) }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) start() else status.text = getString(R.string.status_no_mic)
    }

    override fun onDestroy() {
        if (isFinishing) stop(EndedBy.APP_CLOSED)
        super.onDestroy()
    }

    companion object {
        private const val TAG = "SealTestApp"
        private const val MAX_CHARS = 4000
    }
}
