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
import androidx.lifecycle.lifecycleScope
import com.gileskayo.seal.labels.LabelEngines
import com.gileskayo.seal.model.ListeningActivity
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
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
import com.gileskayo.seal.model.CaptionAlphabet
import com.gileskayo.seal.model.CaptionFont
import com.gileskayo.seal.model.CaptionLanguage
import com.gileskayo.seal.model.CaptionLanguageList
import com.gileskayo.seal.model.CaptionLanguageSwitch
import com.gileskayo.seal.model.CaptionState
import com.gileskayo.seal.model.CaptionStyle
import com.gileskayo.seal.model.CaptionTextSize
import com.gileskayo.seal.model.ControlAction
import com.gileskayo.seal.model.IdleStopSetting
import com.gileskayo.seal.model.KeyValues
import com.gileskayo.seal.model.Lang
import com.gileskayo.seal.model.LanguageWords
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.MicrophoneAccess
import com.gileskayo.seal.model.SerbianScript
import com.gileskayo.seal.model.SettingsStore
import com.gileskayo.seal.packs.LanguageChooser
import com.gileskayo.seal.packs.LanguagePacks
import com.gileskayo.seal.packs.SealPacks
import com.gileskayo.seal.packs.DownloadProblem
import com.gileskayo.seal.packs.PackPlace
import com.gileskayo.seal.packs.PackSetup
import com.gileskayo.seal.packs.SetupState
import com.gileskayo.seal.ui.CaptionsScreen
import com.gileskayo.seal.ui.SavedConversationPage
import com.gileskayo.seal.ui.SavedConversationUi
import com.gileskayo.seal.ui.SavedConversationsPage
import com.gileskayo.seal.ui.SavedListUi
import com.gileskayo.seal.model.SavedConversation
import com.gileskayo.seal.model.SavedConversationExport
import com.gileskayo.seal.model.SavedConversationStore
import java.time.Instant
import com.gileskayo.seal.ui.SetupScreen
import com.gileskayo.seal.ui.CaptionsUi
import com.gileskayo.seal.ui.Fluid
import com.gileskayo.seal.ui.TestVersionPage
import com.gileskayo.seal.ui.CaptionLanguagePage
import com.gileskayo.seal.ui.CreditsPage
import com.gileskayo.seal.ui.LanguageUi
import com.gileskayo.seal.ui.LicenseTextPage
import com.gileskayo.seal.ui.SettingsActions
import com.gileskayo.seal.ui.SettingsPage
import com.gileskayo.seal.ui.SettingsUi
import com.gileskayo.seal.ui.orderedRows
import android.content.ActivityNotFoundException
import android.os.LocaleList
import java.text.Collator
import java.util.Locale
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
    private lateinit var store: SettingsStore
    private var style by mutableStateOf(CaptionStyle())
    private val look: Look get() = style.look
    private var idleStop by mutableStateOf(IdleStopSetting.standard)
    private var page by mutableStateOf(Page.CAPTIONS)
    private var measured by mutableIntStateOf(0)
    private val io = Executors.newSingleThreadExecutor()

    // The caption language (#440): Android's own packs, the saved choice or the phone's language, and its switch.
    private lateinit var languagePacks: LanguagePacks
    private lateinit var chooser: LanguageChooser
    private var languageSwitch by mutableStateOf(CaptionLanguageSwitch(Lang.of("en-US")))
    private var followsDevice by mutableStateOf(true)
    private var serbianScript by mutableStateOf(SerbianScript.standard)
    private val words by lazy { LanguageWords(Locale.getDefault(), deviceWord()) }
    private var noticeText: String? = null

    private enum class Page { CAPTIONS, SETTINGS, CAPTION_LANGUAGE, CREDITS, LICENSE, TEST_VERSION, SAVED, SAVED_CONVERSATION }

    /** Settings' own pages go back to Settings; Settings goes back to the captions. Saved opens only from the captions'
     *  list icon (the iPhone's Settings has no Saved section), so it goes back there; a saved conversation goes back to
     *  the list. */
    private fun Page.back(): Page = when (this) {
        Page.CAPTIONS, Page.SETTINGS, Page.SAVED -> Page.CAPTIONS
        Page.LICENSE -> Page.CREDITS
        Page.SAVED_CONVERSATION -> Page.SAVED
        else -> Page.SETTINGS
    }

    // Saved conversations (#442): one JSON file each in the app's private storage; never backed up or sent.
    private lateinit var savedStore: SavedConversationStore
    private lateinit var prefs: android.content.SharedPreferences
    private var savedList by mutableStateOf<List<SavedConversation>?>(null)
    private var openConversation by mutableStateOf<SavedConversation?>(null)
    private val savedIo = Executors.newSingleThreadExecutor()

    // The face-to-face split (#443): 1.2 with translation; a 1.1 build never opens it. Debug demos force it on.
    private lateinit var faceToFace: FaceToFaceHost
    private val faceToFaceDemo: DemoFaceToFace.Step? get() = if (!BuildConfig.DEBUG) null
        else intent.getStringExtra("facetoface")?.let { s -> DemoFaceToFace.Step.entries.firstOrNull { it.name.equals(s, ignoreCase = true) } }
    private val features: com.gileskayo.seal.model.SealFeatures get() =
        com.gileskayo.seal.model.SealFeatures(translation = BuildConfig.SEAL_TRANSLATION || faceToFaceDemo != null)

    private val askMicrophone = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        Log.i(CaptionsController.TAG, "MIC_ANSWER granted=$granted")
        val next = MicrophoneAccess.answered(granted, shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO))
        if (next == CaptionState.Preparing) controller.start() else controller.state = next
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setup = PackSetup(applicationContext)
        prefs = getSharedPreferences("seal-settings", MODE_PRIVATE)
        store = SettingsStore(PrefsValues(prefs))
        savedStore = SavedConversationStore(File(filesDir, "SavedConversations"))
        savedIo.execute { try { savedStore.purgeExpired(Instant.now()) } catch (t: Throwable) { Log.w(CaptionsController.TAG, "purge failed", t) } }
        style = store.style
        idleStop = store.idleStop
        serbianScript = store.serbianScript
        controller = CaptionsController(applicationContext, { fixtureSpec() },
            model = { (setup.state as SetupState.Ready).place.model }, onStopped = ::exportForAdb, idleStop = { idleStop },
            saved = savedStore, hintCount = { prefs.getInt(it, 0) }, setHintCount = { k, v -> prefs.edit().putInt(k, v).apply() },
            speakerEngine = ::speakerEngine, soundClassifier = { LabelEngines.sound(getExternalFilesDir("packs")) })
        setUpLanguage()
        faceToFace = FaceToFaceHost(features, controller, lifecycleScope,
            demo = faceToFaceDemo != null, demoSpeed = if (BuildConfig.DEBUG && intent.getBooleanExtra("fast", false)) 0.0 else 1.0)
        if (BuildConfig.DEBUG) controller.pushedPackDir().mkdirs()
        getExternalFilesDir("fixtures")   // made by the app, so adb can push into them
        if (BuildConfig.DEBUG) demoSetup()?.let(setup::show)
        // The demo conversation needs no engine: straight to the captions screen.
        if (BuildConfig.DEBUG && intent.getStringExtra("demo") != null) setup.show(SetupState.Ready(PackPlace.Folder(controller.pushedPackDir())))
        if (BuildConfig.DEBUG) demoLook()
        applySystemBars()
        val reduceMotion = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        setContent {
            LaunchedEffect(controller.state) {
                if (controller.state == CaptionState.Listening) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            BackHandler(page != Page.CAPTIONS) { page = page.back() }
            // Android's back gesture in the split leaves it, as Stop does (the iPhone has no back gesture there).
            BackHandler(page == Page.CAPTIONS && faceToFace.isOpen) { faceToFace.back() }
            // Captions that stop on their own (the quiet stop, an error) leave the split open, paused.
            LaunchedEffect(controller.state) {
                val s = controller.state
                if (faceToFace.isOpen && faceToFaceDemo == null && (s == CaptionState.Idle || s is CaptionState.Failed || s is CaptionState.PausedQuiet))
                    faceToFace.captionsEnded()
            }
            LaunchedEffect(faceToFace.needsSetup) { if (faceToFace.needsSetup) { faceToFace.setupShown(); page = Page.SETTINGS } }
            LaunchedEffect(style.look) { applySystemBars() }
            val ready = setup.state is SetupState.Ready
            // Autostart (the emulator runs) waits for the pack, as a person would.
            LaunchedEffect(ready) {
                if (ready && intent.getBooleanExtra("autostart", false) && !controller.isRunning) onControl(ControlAction.START)
            }
            Crossfade(ready, animationSpec = Fluid.curve(Fluid.Timing(reduceMotion).fade), label = "setup") { isReady ->
                if (!isReady) SetupScreen(look, setup.state, reduceMotion, onButton = ::retrySetup)
                else Crossfade(page, animationSpec = Fluid.curve(Fluid.Timing(reduceMotion).fade), label = "page") { p ->
                    when (p) {
                        Page.CAPTIONS -> if (faceToFace.isOpen && offersFaceToFace(androidx.compose.ui.platform.LocalConfiguration.current)) com.gileskayo.seal.ui.FaceToFaceScreen(
                            faceToFace.ui(style, controller.state, tablet = androidx.compose.ui.platform.LocalConfiguration.current.smallestScreenWidthDp >= 600,
                                reduceMotion = reduceMotion, demoOpensNewestSaid = BuildConfig.DEBUG && intent.getBooleanExtra("saidOpen", false)),
                            choose = faceToFace::pick, pickAgain = faceToFace::pickAgain,
                            onControl = { faceToFace.perform() }, onLeave = faceToFace::leave,
                        ) else CaptionsScreen(
                            CaptionsUi(look, controller.state, controller.lines, controller.veilShown, askingNew = controller.askingNew,
                                saveButton = controller.saveButton, showingSaveCheck = controller.showingSaveCheck, veilHint = controller.veilHint,
                                language = words.captionName(captionLanguage()), reduceMotion = reduceMotion,
                                captionStyle = style, alphabet = CaptionAlphabet.of(captionLanguage()), offersFaceToFace = offersFaceToFace(androidx.compose.ui.platform.LocalConfiguration.current),
                                activity = controller.activity, roomLevelDbfs = controller.roomLevelDbfs, labelsSpeakers = controller.labelsSpeakers),
                            onControl = ::onControl,
                            onNew = controller::requestNew,
                            onAnswerNew = controller::answerNew,
                            onClearVeil = controller::clearVeil,
                            onGear = { refreshMeasured(); page = Page.SETTINGS },
                            onSave = { controller.save() },
                            onSavedList = ::openSavedList,
                            onHoldEmptySpace = controller::holdOnEmptySpace,
                            onFaceToFace = { faceToFace.open() },
                        )
                        Page.SAVED -> SavedConversationsPage(SavedListUi(look, savedList), reduceMotion,
                            onBack = { page = Page.CAPTIONS }, onOpen = ::openSaved, onDeleteAll = ::deleteAllSaved,
                            askDeleteAll = BuildConfig.DEBUG && intent.getStringExtra("open") == "deleteall")
                        Page.SAVED_CONVERSATION -> SavedConversationPage(SavedConversationUi(look, openConversation), reduceMotion,
                            hintsShownBefore = prefs.getInt(SAVED_HINT_KEY, 0),
                            onHintShown = { prefs.edit().putInt(SAVED_HINT_KEY, prefs.getInt(SAVED_HINT_KEY, 0) + 1).apply() },
                            onBack = { page = Page.SAVED }, onShare = ::shareSaved, onDelete = ::deleteSaved,
                            startCleared = BuildConfig.DEBUG && intent.getBooleanExtra("veilCleared", false),
                            showHint = BuildConfig.DEBUG && intent.getBooleanExtra("veilCleared", false),
                            askDelete = BuildConfig.DEBUG && intent.getStringExtra("open") == "delete")
                        Page.SETTINGS -> SettingsPage(settingsUi(), settingsActions)
                        Page.CAPTION_LANGUAGE -> CaptionLanguagePage(look, languageRows(), languageSwitch.phase, words,
                            onBack = { page = Page.SETTINGS }, onChoose = ::chooseLanguage, onUseMobileData = ::retrySetup,
                            scrollToRow = if (BuildConfig.DEBUG) intent.getStringExtra("languageRow") else null)
                        Page.CREDITS -> CreditsPage(look, onBack = { page = Page.SETTINGS }, onLicenseText = { page = Page.LICENSE })
                        Page.LICENSE -> LicenseTextPage(look, notice(), onBack = { page = Page.CREDITS })
                        Page.TEST_VERSION -> TestVersionPage(look, measured, onSend = ::sendResults, onBack = { page = Page.SETTINGS })
                    }
                }
            }
        }
        setup.begin()
        val demo = if (BuildConfig.DEBUG) intent.getStringExtra("demo") else null
        // The split's demo starts from an empty screen, as the iPhone's (its one-way script is empty in face to face).
        if (demo != null && faceToFaceDemo == null) {
            if (demo == "sounds") controller.demoLines { Demo.sounds(this) }
            else controller.demoShow({ Demo.static(this) }, listening = demo == "static")
        }
        if (BuildConfig.DEBUG) demoRoom()
        if (BuildConfig.DEBUG) demoPage()?.let { page = it; refreshMeasured() }
        if (BuildConfig.DEBUG) demoSaved()
        faceToFaceDemo?.let { faceToFace.runFlow(it) }
    }

    /**
     * Whether this window offers the split: big enough for two halves (FaceToFace.offersSplit on the window's dp),
     * with translation on. Android has no translation yet (1.2), so only a build with it, or the debug demo, says yes.
     */
    private fun offersFaceToFace(c: android.content.res.Configuration = resources.configuration): Boolean {
        val translationOn = features.translation
        return com.gileskayo.seal.model.FaceToFace.offersSplit(c.screenWidthDp.toDouble(), c.screenHeightDp.toDouble(), translationOn)
    }

    // MARK: Saved conversations (#442)

    private fun openSavedList() { savedList = null; page = Page.SAVED; loadSaved() }

    private fun loadSaved(then: (List<SavedConversation>) -> Unit = {}) = savedIo.execute {
        val listing = try { savedStore.all() } catch (t: Throwable) { Log.e(CaptionsController.TAG, "saved list failed", t); SavedConversationStore.Listing(emptyList(), 0) }
        if (listing.unreadable > 0) Log.w(CaptionsController.TAG, "SAVED_UNREADABLE count=${listing.unreadable}")
        runOnUiThread { savedList = listing.conversations; then(listing.conversations) }
    }

    /** A row opens its conversation, read again from the phone: if it has gone meanwhile, the list comes back. */
    private fun openSaved(id: String) {
        openConversation = savedList?.firstOrNull { it.id == id }
        page = Page.SAVED_CONVERSATION
        savedIo.execute {
            val c = savedStore.find(id)
            runOnUiThread {
                if (page != Page.SAVED_CONVERSATION) return@runOnUiThread
                if (c == null) { page = Page.SAVED; loadSaved() } else openConversation = c
            }
        }
    }

    private fun deleteSaved(id: String) {
        page = Page.SAVED
        savedList = savedList?.filterNot { it.id == id }
        savedIo.execute {
            try { savedStore.delete(id) } catch (t: Throwable) { Log.e(CaptionsController.TAG, "delete failed", t) }
            loadSaved()
        }
    }

    private fun deleteAllSaved() {
        savedList = emptyList()
        savedIo.execute {
            try { savedStore.deleteAll() } catch (t: Throwable) { Log.e(CaptionsController.TAG, "delete all failed", t) }
            loadSaved()
        }
    }

    /** [ Share ]: Android's share sheet, only when she taps it. The words go to the app she picks there and nowhere else. */
    private fun shareSaved(c: SavedConversation) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, SavedConversationExport.text(c))
            putExtra(Intent.EXTRA_TITLE, SavedConversationExport.fileName(c))
        }
        try { startActivity(Intent.createChooser(send, null)) } catch (_: ActivityNotFoundException) { Log.w(CaptionsController.TAG, "no share sheet") }
    }

    /** Debug screenshots: --es saved seed|empty|rtl|huge|corrupt fills the saved list first (the iPhone's
     *  -ClarityDemoSavedSeed); --es open saved|deleteall|conversation|delete opens that page; --ez savedState true shows
     *  [ Saved ] (-ClarityDemoSaved); --ez veilCleared true clears the dim and shows the hint. */
    private fun demoSaved() {
        if (intent.getStringExtra("demo") == null) return
        prefs.edit().remove(CaptionsController.HINT_KEY).remove(SAVED_HINT_KEY).apply()   // every demo shows the hints as a first time would
        val seed = intent.getStringExtra("saved")
        val open = intent.getStringExtra("open")
        if (seed != null) savedIo.execute { DemoSaved.seed(savedStore, seed, Instant.now()) }
        if (intent.getBooleanExtra("savedState", false)) controller.save()
        if (intent.getBooleanExtra("veilCleared", false) && open == null) controller.clearVeil()
        when (open) {
            null -> Unit
            "saved", "deleteall" -> { page = Page.SAVED; loadSaved() }
            else -> { page = Page.SAVED; loadSaved { list -> list.firstOrNull()?.let { openSaved(it.id) } } }
        }
    }

    // MARK: Settings (#440)

    private val settingsActions by lazy {
        SettingsActions(
            onGear = { page = Page.CAPTIONS },
            onStyle = { style = it; store.style = it },
            onIdleStop = { idleStop = it; store.idleStop = it },
            onChooseCaptionLanguage = { page = Page.CAPTION_LANGUAGE },
            onSerbianScript = { serbianScript = it; store.serbianScript = it },
            onUseMobileData = ::retrySetup,
            onTestVersion = { refreshMeasured(); page = Page.TEST_VERSION },
            onPrivacyPolicy = { open(SUPPORT_BASE + "privacy.html") },
            onHelp = { open(SUPPORT_BASE + "support.html") },
            onCredits = { page = Page.CREDITS },
        )
    }

    private fun settingsUi(): SettingsUi {
        val captions = captionLanguage()
        return SettingsUi(style, idleStop,
            LanguageUi(languageSwitch.current, followsDevice, SerbianScript.of(captions)?.let { serbianScript }, languageSwitch.phase),
            words, testVersion = if (BuildConfig.TEST_BUILD) measured else null,
            scrollTo = if (BuildConfig.DEBUG) intent.getStringExtra("section") else null)
    }

    /** What captions are in now: the switch's language, Serbian in its chosen script. */
    private fun captionLanguage(): Lang = languageSwitch.current.let { if (SerbianScript.of(it) != null) serbianScript.applied(it) else it }

    private fun setUpLanguage() {
        languagePacks = if (BuildConfig.DEBUG && intent.getStringExtra("languages") == "iphone") DemoLanguages.packs(setup.pack) else LanguagePacks.of(setup.pack)
        val saved = store.captionLanguage
        val preferred = LocaleList.getDefault().toLanguageTags().split(',').filter { it.isNotBlank() }
        val region = Locale.getDefault().country.ifEmpty { null }
        val start = CaptionLanguage.settle(CaptionLanguage.resolve(saved, preferred, languagePacks.languages, region))
        followsDevice = saved == null
        chooser = LanguageChooser(start, languagePacks, isReady = setup::isHere, install = { p, progress, stop -> setup.install(p, progress, stop) },
            background = io::execute, onChange = { s -> runOnUiThread { languageSwitch = s } })
        languageSwitch = chooser.switch
    }

    private fun chooseLanguage(l: Lang) {
        chooser.choose(l)
        followsDevice = false
        store.captionLanguage = l
    }

    private fun languageRows(): List<CaptionLanguageList.Row> {
        val all = languagePacks.languages
        val installed = if (BuildConfig.DEBUG && intent.getStringExtra("languages") == "iphone")
            DemoLanguages.installed(packDemo = intent.getStringExtra("languageDownload") != null)
            else all.filter { l -> languagePacks.packFor(l)?.let(setup::isHere) ?: true }
        val rows = CaptionLanguageList.rows(all, installed, languageSwitch.current, Locale.getDefault().country.ifEmpty { null })
        return orderedRows(rows, words, Collator.getInstance(Locale.getDefault()))
    }

    /** "phone", or "tablet" on a big screen: for "matches this phone" and "On this phone". */
    private fun deviceWord(): String = if (resources.configuration.smallestScreenWidthDp >= 600) "tablet" else "phone"

    private fun open(url: String) {
        try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } catch (_: ActivityNotFoundException) { Log.w(CaptionsController.TAG, "no browser for $url") }
    }

    /** The licence page: assets/NOTICE.md, written by android/tools/make_notice.py. */
    private fun notice(): String = noticeText ?: (try { assets.open("NOTICE.md").bufferedReader().use { it.readText() } }
        catch (_: Exception) { "The license text could not be loaded from this build." }).also { noticeText = it }

    /** Debug screenshots (the iPhone's -ClarityDemo* flags): --es theme paper|harbor, --es font <id>, --ei size 0-4,
     *  --es language <tag>, --es serbian latin, --es languageDownload <tag> [--ef progress 0.42] [--es languageProblem offline]. */
    private fun demoLook() {
        Look.namedOrNull(intent.getStringExtra("theme"))?.let { style = style.copy(look = it) }
        intent.getStringExtra("font")?.let { style = style.copy(font = CaptionFont.of(it)) }
        if (intent.hasExtra("size")) style = style.copy(size = CaptionTextSize.of(intent.getIntExtra("size", 2)))
        intent.getStringExtra("serbian")?.let { serbianScript = SerbianScript.chosen(it) }
        intent.getStringExtra("idle")?.let { idleStop = IdleStopSetting.of(it) }
        intent.getStringExtra("language")?.let { id ->
            val l = Lang.of(id)
            languageSwitch = CaptionLanguageSwitch(l)
            followsDevice = LocaleList.getDefault()[0]?.toLanguageTag() == l.tag
        }
        intent.getStringExtra("languageDownload")?.let { id ->
            val l = Lang.of(id)
            val problem = when (intent.getStringExtra("languageProblem")) {
                null -> null
                "offline" -> DownloadProblem.Offline
                "nospace" -> DownloadProblem.NoSpace
                "mobile" -> DownloadProblem.MobileData(setup.pack.expectedBytes)
                "stalled" -> DownloadProblem.Stalled
                else -> DownloadProblem.Failed
            }
            languageSwitch = languageSwitch.copy(phase = problem?.let { CaptionLanguageSwitch.Phase.Failed(l, it) }
                ?: CaptionLanguageSwitch.Phase.Downloading(l, intent.getFloatExtra("progress", 0.42f).toDouble()))
        }
    }

    /** --es settings main|language|credits|license|test opens that page (the iPhone's -ClarityDemoSettings / SettingsPush). */
    private fun demoPage(): Page? = when (intent.getStringExtra("settings")) {
        null -> null
        "language" -> Page.CAPTION_LANGUAGE
        "credits" -> Page.CREDITS
        "license" -> Page.LICENSE
        "test" -> Page.TEST_VERSION
        else -> Page.SETTINGS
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

    /**
     * The speaker engine for a new conversation (#438): none on a phone today (the model waits on the owner's OK).
     * Debug builds with `--es speakers <golden speakers file in fixtures>` replay the iPhone engine's segments for the
     * fixture recording, so the whole Android label path runs on real captions.
     */
    private fun speakerEngine(): com.gileskayo.seal.labels.SpeakerEngine? {
        val name = if (BuildConfig.DEBUG) intent.getStringExtra("speakers") else null
        if (name == null) return LabelEngines.speaker(getExternalFilesDir("packs"))
        val fx = fixtureSpec() ?: return null
        val loop = fx.file.length() / 2 / 16_000.0
        Log.i(CaptionsController.TAG, "SPEAKER_ENGINE scripted $name loop=${loop}s")
        return com.gileskayo.seal.labels.ScriptedSpeakers.fromGolden(File(getExternalFilesDir("fixtures"), name).readText(), loop)
    }

    /**
     * Debug only (--es show listening|canthear|noonetalking, the iPhone's -ClarityDemoShow): the room as those states
     * draw it. listening: someone talks, pauses, talks louder (AliveDemoView.roomLevels, every 0.6 s).
     */
    private fun demoRoom() {
        when (intent.getStringExtra("show")) {
            // As on the simulator: the demo's words never reach the activity tracker, so after its first second the
            // iPhone's own activity loop says "No one is talking right now" while the light follows the pretend room.
            "listening" -> lifecycleScope.launch {
                val t0 = android.os.SystemClock.elapsedRealtime()
                repeat(20) { for (level in ROOM_LEVELS) {
                    val quiet = android.os.SystemClock.elapsedRealtime() - t0 >= 1000
                    controller.demoRoom(if (quiet) ListeningActivity.NO_ONE_TALKING else ListeningActivity.ACTIVELY_LISTENING, level)
                    delay(600)
                } }
            }
            "noonetalking" -> controller.demoRoom(ListeningActivity.NO_ONE_TALKING, intent.getStringExtra("level")?.toDoubleOrNull() ?: -50.0)
            "canthear" -> controller.demoRoom(ListeningActivity.CANT_HEAR_ANYTHING, -70.0)
        }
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
            ControlAction.STOP -> if (faceToFace.isOpen) faceToFace.leave() else controller.stop(EndedBy.STOPPED)
            ControlAction.OPEN_SETTINGS -> startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            ControlAction.NONE -> Unit
        }
    }

    override fun onResume() {
        super.onResume()
        controller.resumed()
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
        val n = if (BuildConfig.DEBUG && intent.hasExtra("measured")) intent.getIntExtra("measured", 0)
            else ConversationMeter.store(this).conversations().size
        runOnUiThread { measured = n }
    }

    private fun sendResults() = io.execute {
        val device = DeviceProbes.device(this, ParakeetEngine.PACK_ID, ParakeetEngine.THREADS, "cpu")
        val chooser = ResultsShare.intent(this, device)
        runOnUiThread { startActivity(chooser) }
    }

    companion object {
        /** SupportLinks.base: the public privacy policy and help pages, published from the repo's site/ folder. */
        const val SUPPORT_BASE = "https://g-eskayo.github.io/clarity-captions/"
        /** The saved conversation page's hint, shown once ever (SavedConversationPage.hintKey). */
        const val SAVED_HINT_KEY = "savedVeilHintCount"
        /** AliveDemoView.roomLevels: a pretend room for the Listening light. */
        val ROOM_LEVELS = listOf(-50.0, -40.0, -34.0, -45.0, -58.0, -38.0, -31.0, -48.0)
    }

    override fun onDestroy() {
        savedIo.shutdown()
        if (isFinishing) controller.stop(EndedBy.APP_CLOSED)
        super.onDestroy()
    }
}

/** Settings saved in SharedPreferences (the iPhone's UserDefaults). */
private class PrefsValues(private val prefs: android.content.SharedPreferences) : KeyValues {
    override fun string(key: String): String? = try { prefs.getString(key, null) } catch (_: ClassCastException) { null }
    override fun int(key: String): Int? = if (!prefs.contains(key)) null else try { prefs.getInt(key, 0) } catch (_: ClassCastException) { null }
    override fun put(key: String, value: String?) { prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply() }
    override fun put(key: String, value: Int) { prefs.edit().putInt(key, value).apply() }
}
