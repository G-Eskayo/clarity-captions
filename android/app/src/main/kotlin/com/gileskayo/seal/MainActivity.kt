package com.gileskayo.seal

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.Crossfade
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.gileskayo.seal.engine.ParakeetEngine
import com.gileskayo.seal.measure.ConversationMeter
import com.gileskayo.seal.measure.DeviceProbes
import com.gileskayo.seal.measure.EndedBy
import com.gileskayo.seal.measure.ResultsShare
import com.gileskayo.seal.model.CaptionState
import com.gileskayo.seal.model.ControlAction
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.MicrophoneAccess
import com.gileskayo.seal.packs.DownloadProblem
import com.gileskayo.seal.packs.PackPlace
import com.gileskayo.seal.packs.PackSetup
import com.gileskayo.seal.packs.SetupState
import com.gileskayo.seal.ui.CaptionsScreen
import com.gileskayo.seal.ui.SetupScreen
import com.gileskayo.seal.ui.CaptionsUi
import com.gileskayo.seal.ui.Fluid
import com.gileskayo.seal.ui.TestVersionPage
import java.io.File
import java.util.concurrent.Executors

/**
 * The captions screen (#411). For the emulator, which has no microphone, intent extras play recorded audio in, as
 * the #341 test build does: fixture=<file in the app's external files/fixtures>, fixture_seconds, speed (1.0 = real
 * time), autostart=true. A fixture conversation also copies its numbers-only results where adb can read them.
 * Debug builds only: demo=static|paused and theme=<look id> show the iPhone's demo conversation for screenshots.
 */
class MainActivity : ComponentActivity() {
    private lateinit var controller: CaptionsController
    private lateinit var setup: PackSetup
    private var look by mutableStateOf(Look.standard)
    private var page by mutableStateOf(Page.CAPTIONS)
    private var measured by mutableIntStateOf(0)
    private val io = Executors.newSingleThreadExecutor()

    private enum class Page { CAPTIONS, TEST_VERSION }

    private val askMicrophone = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        Log.i(CaptionsController.TAG, "MIC_ANSWER granted=$granted")
        val next = MicrophoneAccess.answered(granted, shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO))
        if (next == CaptionState.Preparing) controller.start() else controller.state = next
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setup = PackSetup(applicationContext)
        controller = CaptionsController(applicationContext, { fixtureSpec() },
            model = { (setup.state as SetupState.Ready).place.model }, onStopped = ::exportForAdb)
        if (BuildConfig.DEBUG) controller.pushedPackDir().mkdirs()
        getExternalFilesDir("fixtures")   // made by the app, so adb can push into them
        if (BuildConfig.DEBUG) demoSetup()?.let(setup::show)
        // The demo conversation needs no engine: straight to the captions screen.
        if (BuildConfig.DEBUG && intent.getStringExtra("demo") != null) setup.show(SetupState.Ready(PackPlace.Folder(controller.pushedPackDir())))
        if (BuildConfig.DEBUG) Look.namedOrNull(intent.getStringExtra("theme"))?.let { look = it }
        applySystemBars()
        val reduceMotion = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        setContent {
            LaunchedEffect(controller.state) {
                if (controller.state == CaptionState.Listening) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            BackHandler(page != Page.CAPTIONS) { page = Page.CAPTIONS }
            val ready = setup.state is SetupState.Ready
            // Autostart (the emulator runs) waits for the pack, as a person would.
            LaunchedEffect(ready) {
                if (ready && intent.getBooleanExtra("autostart", false) && !controller.isRunning) onControl(ControlAction.START)
            }
            Crossfade(ready, animationSpec = Fluid.curve(Fluid.Timing(reduceMotion).fade), label = "setup") { isReady ->
                if (!isReady) SetupScreen(look, setup.state, reduceMotion, onButton = ::retrySetup)
                else Crossfade(page, animationSpec = Fluid.curve(Fluid.Timing(reduceMotion).fade), label = "page") { p ->
                    when (p) {
                        Page.CAPTIONS -> CaptionsScreen(
                            CaptionsUi(look, controller.state, controller.lines, controller.veilShown, askingNew = controller.askingNew,
                                reduceMotion = reduceMotion),
                            onControl = ::onControl,
                            onNew = controller::requestNew,
                            onAnswerNew = controller::answerNew,
                            onClearVeil = controller::clearVeil,
                            onGear = { refreshMeasured(); page = Page.TEST_VERSION },
                        )
                        Page.TEST_VERSION -> TestVersionPage(look, measured, onSend = ::sendResults, onBack = { page = Page.CAPTIONS })
                    }
                }
            }
        }
        setup.begin()
        val demo = if (BuildConfig.DEBUG) intent.getStringExtra("demo") else null
        if (demo != null) controller.demoShow({ Demo.static(this) }, listening = demo == "static")
    }

    /** Try again (checks and downloads again); Use mobile data first shows Google Play's own question. */
    private fun retrySetup() {
        if (!setup.play.confirm(confirmDownload)) setup.begin()
    }

    private val confirmDownload = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        Log.i(CaptionsController.TAG, "PACK_CONFIRM result=${r.resultCode}")
        setup.begin()
    }

    /** Debug screenshots: --es setup checking|downloading|offline|stalled|failed|nospace|mobile|reinstall [--ef progress 0.42]. */
    private fun demoSetup(): SetupState? = when (intent.getStringExtra("setup")) {
        null -> null
        "checking" -> SetupState.Checking
        "downloading" -> SetupState.Downloading(intent.getFloatExtra("progress", 0.42f).toDouble())
        "offline" -> SetupState.Stopped(DownloadProblem.Offline)
        "stalled" -> SetupState.Stopped(DownloadProblem.Stalled)
        "nospace" -> SetupState.Stopped(DownloadProblem.NoSpace)
        "mobile" -> SetupState.Stopped(DownloadProblem.MobileData(setup.pack.expectedBytes))
        "reinstall" -> SetupState.Stopped(DownloadProblem.Reinstall)
        else -> SetupState.Stopped(DownloadProblem.Failed)
    }

    private fun applySystemBars() {
        val bg = look.background.argb().toInt()
        val style = if (look.background.isDark) SystemBarStyle.dark(bg) else SystemBarStyle.light(bg, bg)
        enableEdgeToEdge(style, style)
    }

    private fun fixtureSpec(): FixtureSpec? {
        val name = intent.getStringExtra("fixture") ?: return null
        return FixtureSpec(File(getExternalFilesDir("fixtures"), name), intent.getDoubleExtra("fixture_seconds", 60.0),
            intent.getDoubleExtra("speed", 1.0))
    }

    private fun hasMicrophone() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun onControl(action: ControlAction) {
        when (action) {
            ControlAction.START -> when {
                fixtureSpec() != null || hasMicrophone() -> controller.start()
                else -> askMicrophone.launch(Manifest.permission.RECORD_AUDIO)
            }
            ControlAction.STOP -> controller.stop(EndedBy.STOPPED)
            ControlAction.OPEN_SETTINGS -> startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            ControlAction.NONE -> Unit
        }
    }

    override fun onResume() {
        super.onResume()
        // Recorded audio needs no microphone, and the demo conversation shows a pretend state.
        if (fixtureSpec() != null || (BuildConfig.DEBUG && intent.getStringExtra("demo") != null)) return
        val before = controller.state
        controller.state = MicrophoneAccess.resumed(hasMicrophone(),
            shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO), before)
        if (controller.state != before) Log.i(CaptionsController.TAG, "MIC_RESUMED state=${controller.state}")
        if (before == CaptionState.Listening && controller.state != before) controller.stop(EndedBy.STOPPED)
    }

    /** Emulator runs only (fixture audio): a copy of the numbers-only results where adb can read them. */
    private fun exportForAdb() {
        if (fixtureSpec() == null) return
        controller.afterWork {
            val device = DeviceProbes.device(this, ParakeetEngine.PACK_ID, ParakeetEngine.THREADS, "cpu")
            val files = ConversationMeter.store(this).writeResults(device, System.currentTimeMillis())
            val out = getExternalFilesDir("results")!!
            files.json.copyTo(File(out, files.json.name), overwrite = true)
            files.summary.copyTo(File(out, files.summary.name), overwrite = true)
            Log.i(CaptionsController.TAG, "RESULTS_EXPORTED")
        }
    }

    private fun refreshMeasured() = io.execute {
        val n = ConversationMeter.store(this).conversations().size
        runOnUiThread { measured = n }
    }

    private fun sendResults() = io.execute {
        val device = DeviceProbes.device(this, ParakeetEngine.PACK_ID, ParakeetEngine.THREADS, "cpu")
        val chooser = ResultsShare.intent(this, device)
        runOnUiThread { startActivity(chooser) }
    }

    override fun onDestroy() {
        if (isFinishing) controller.stop(EndedBy.APP_CLOSED)
        super.onDestroy()
    }
}
