import CaptionCore
import Foundation

/// A scripted conversation for screenshots and demos (portfolio page, App Store). Debug builds only, and only when
/// launched with a flag, so it can never run in a shipped app:
///   -ClarityDemo          plays the conversation at speaking pace, words firming up as they would live
///   -ClarityDemoStatic    shows the whole conversation at once, for repeatable screenshots
///   -ClarityDemoSounds    with -ClarityDemoStatic: music, a doorbell heard mid-sentence, and the music stopping (#394)
///   -ClarityDemoSettings  also opens the appearance settings
///   -ClarityDemoSettingsSection idleStop   scrolls those settings to a section (simctl can't scroll)
///   -ClarityDemoTheme night  -ClarityDemoFont serif   start with this look
///   -ClarityDemoGummy     a screen of gummy buttons pressing by themselves
///   -ClarityDemoAlive     the Listening light in a pretend room and buttons pressing by themselves (#180)
///   -ClarityDemoPaused    pauses after the conversation: the dim with [ Save ] / [ New ] (#102)
///   -ClarityDemoNote names|memory|hot|other   the line shown when captions aren't at their best (#284)
///   -ClarityDemoSaved     paused and saved: [ Saved ] in green
///   -ClarityDemoVeilCleared  paused with the dim tapped away, and the hint
///   -ClarityDemoFlow save|clear|new|copy|start   plays a flow for screen recordings: pause, save, resume and pause again;
///                         tap the dim away and hold to bring it back; [ New ] asking first; select across lines,
///                         wait for Copy, resize, copy (#107: simctl can't touch, so the selection is scripted)
///   -ClarityDemoSelect    a selection across three captions with its handles and, after half a second, Copy (#107)
///   -ClarityDemoPreset <id>   shows a color preset (e.g. night, paper)
///   -ClarityDemoLandscape rotates to landscape (simctl can't rotate)
///   -ClarityDemoTour flow|1-4   the how-to-use tour v3 (#137): the whole tour done by a scripted user
///                         (simctl can't tap), or one step as a still
///   -ClarityDemoLaunch ordinary|first|fail   runs the real launch animation and first-run flow with a pretend system
///                         (#104): ordinary = everything ready; first = a slow speech download, then the warm-up,
///                         through the real SpeechDownload path; fail = the download stops partway, for Try again;
///                         mobile = a big engine on mobile data, waiting for Wi-Fi (#387);
///                         welcome / microphone / micdenied / unsupported open on that first-run screen; firstrun taps
///                         through welcome and microphone by itself, then setup runs behind the launch (#122)
///   -ClarityDemoBeta      behave as a TestFlight install (ADR 0023): rating card, Settings' Test version section
///   -ClarityDemoBetaSeed  with four recorded conversations to send (measurements only), as in mock-up 04
///   -ClarityDemoBetaCard  paused, with the rating card up (mock-up 01); -ClarityDemoBetaNote with a note open (02)
///   -ClarityDemoBetaNotice  the one-time test-version notice (06), even if it was seen
///   -ClarityDemoBetaPreview opens Settings' "What will be sent" (04)
///   -ClarityDemoBetaCutOff  adds a conversation she left mid-captioning 2 hours ago and never came back to (#287)
///   -ClarityDemoFlow rate|feedback   pause, [ New ], tap 8 and the card fades; or Settings → preview → Messages
///   -ClarityDemoShow <id>  one state for the UI audit (2026-10-10; simctl can't tap): savedfromcaptions (#137), banner, preparing, confirmnew,
///                         namespeaker, jump, canthear, listening, failed, quiet, tour4save, savebeta
///   -ClarityDemoSettingsPush saved|credits|deleteall   Settings opened on a sub-screen (with -ClarityDemoSettings)
///   -ClarityDemoLanguage <id>  -ClarityDemoTranslate <id>  -ClarityDemoTranslateProgress <0-1>   caption language and translation (#37, #53)
///   -ClarityDemoTranslationOwned   translation bought, but off (#171); -ClarityDemoTranslate implies bought
///   -ClarityDemoFaceToFace  opens the face-to-face split (#60) and plays #208's flow with scripted taps, English and Spanish
///   -ClarityDemoFaceToFaceUntil choose|one|both|repick|paused|resumed   the same flow, held at that moment
///   -ClarityDemoEar mark|speak|settings|noheadphones   Live Translation in your ear (#233), EarCenter.swift: on, and
///                     headphones taken as connected (the simulator's only output is its speaker) except `noheadphones`.
///                     `mark` holds the newest spoken line part-way said; `speak` really speaks it. With
///                     -ClarityDemoTranslate sr: a language with no voice (Serbian).
///   -ClarityDemoSaidOpen   #246: with -ClarityDemoTranslate (one-way) or -ClarityDemoFaceToFace (the split), the newest
///                     translated line but one starts opened, showing what was said (screenshots of both states)
///   -ClarityDemoEarMatch on|one   with -ClarityDemoEar: Sound like the speaker on (#247, PR #254), matching, or `one`:
///                     the language has no measured voice, so everyone gets the same one.
///   -ClarityDemoFaceToFaceStopAfter <step>   the same flow, then Stop tapped at that moment (#245: it always leaves)
///   -ClarityDemoFaceToFaceHung   the split's engines never finish starting or stopping (#245, the owner's iPad)
///   -ClarityDemoFaceToFaceReady one   only one language is ready: Face to face opens Settings' setup (#245)
///   -ClarityDemoIntoSpeechProgress 0.4   Into's speech model mid-download in Settings (#245)
///   -ClarityDemoPack hold|done|offline|lowdisk|mobile|corrupt   a pretend Apple pack store (#337, #387, DemoPackSource.swift): packs download
///                     through the real pack path; with -ClarityDemoPackChoose he-IL launch picks Hebrew as a tap would
///   -ClarityDemoLanguageRow he-IL   with -ClarityDemoSettingsPush language: the list scrolled to that language (#337)
///   -ClarityDemoDeveloperPanel  opens the developer panel (mic mode, Engine picker, #150): simctl can't do the 1.5 s hold
///   -ClarityDemoLocaleDumpCopied  #36: pre-shows the "Copied N locales" confirmation after the Copy button
/// It feeds the same CaptionStream the real engine feeds, so what you see is the real caption view: speaker colours,
/// names, line breaks and sound labels. No microphone, speech model or network is involved.
enum DemoMode {
    static var isOn: Bool { flag("-ClarityDemo") || isStatic || tour != nil || show != nil }
    static var isStatic: Bool { flag("-ClarityDemoStatic") }
    static var sounds: Bool { flag("-ClarityDemoSounds") }
    static var opensSettings: Bool { flag("-ClarityDemoSettings") }
    static var opensDeveloperPanel: Bool { flag("-ClarityDemoDeveloperPanel") }
    /// #36: pre-shows the locale dump confirmation for pipeline screenshots.
    static var showsLocaleDumpCopied: Bool { flag("-ClarityDemoLocaleDumpCopied") }
    /// The section id to scroll Settings to, from `-ClarityDemoSettingsSection <id>`. Debug builds only.
    static var settingsSection: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-ClarityDemoSettingsSection"), i + 1 < args.count else { return nil }
        return args[i + 1]
        #else
        return nil
        #endif
    }

    /// `-ClarityDemoTheme <id>` and `-ClarityDemoFont <rawValue>`: start with this look (saved, like a user's choice),
    /// for screenshots of every theme and lettering. Debug builds only.
    static var theme: CaptionPreset? { value(after: "-ClarityDemoTheme").flatMap { id in CaptionPreset.all.first { $0.id == id } } }
    static var font: CaptionFont? { value(after: "-ClarityDemoFont").flatMap(CaptionFont.init(rawValue:)) }
    /// `-ClarityDemoGummy`: a screen of gummy buttons that press and release by themselves (simctl can't tap).
    static var gummyDemo: Bool { flag("-ClarityDemoGummy") }
    /// `-ClarityDemoAlive`: the Listening light in a pretend room and the buttons pressing by themselves (#180).
    static var aliveDemo: Bool { flag("-ClarityDemoAlive") }

    /// Applies -ClarityDemoTheme / -ClarityDemoFont before the main screen reads the saved style.
    static func applyLookOverrides() {
        guard theme != nil || font != nil else { return }
        let store = CaptionStyleStore()
        var style = store.load()
        if let theme { style = style.applying(theme) }
        if let font { style.font = font }
        store.save(style)
    }

    static var paused: Bool { flag("-ClarityDemoPaused") || saved || veilCleared  }
    static var saved: Bool { flag("-ClarityDemoSaved") }
    static var note: CaptionNote? {
        switch value(after: "-ClarityDemoNote") {
        case "names": .namesPaused
        case "memory": .backupEngine(.memoryWarning)
        case "hot": .backupEngine(.thermalCritical)
        case "other": .backupEngine(.noWordsFromSpeech)
        default: nil
        }
    }
    static var veilCleared: Bool { flag("-ClarityDemoVeilCleared") }
    static var select: Bool { flag("-ClarityDemoSelect") }
    static var landscape: Bool { flag("-ClarityDemoLandscape") }
    static var flow: String? { value(after: "-ClarityDemoFlow") }
    static var preset: String? { value(after: "-ClarityDemoPreset") }
    static var launch: String? { value(after: "-ClarityDemoLaunch") }
    /// `-ClarityDemoTour flow` plays the whole tour; `<1-8>` pins one step, `2b`/`4b` a step's follow-up (#121).
    static var tour: String? { value(after: "-ClarityDemoTour") }
    static var show: String? { value(after: "-ClarityDemoShow") }
    static var settingsPush: String? { value(after: "-ClarityDemoSettingsPush") }
    /// `-ClarityDemoLanguage es-ES`: captions in this language (#37). `-ClarityDemoTranslate en-US`: translation on,
    /// into this language (#53). `-ClarityDemoTranslateProgress 0.42`: its language pack mid-download.
    static var language: String? { value(after: "-ClarityDemoLanguage") }
    /// `-ClarityDemoSerbianScript latin` (#204): Serbian captions in this script.
    static var serbianScript: SerbianScript? { value(after: "-ClarityDemoSerbianScript").flatMap(SerbianScript.init(rawValue:)) }
    /// #220: captions replay this sound file through the real engine instead of the microphone (the simulator's
    /// microphone hears nothing useful), so a screenshot shows a real engine's words.
    static var audioFile: URL? { value(after: "-ClarityDemoAudio").map { URL(fileURLWithPath: $0) } }
    static var translate: String? { value(after: "-ClarityDemoTranslate") }
    static var translateProgress: Double? { value(after: "-ClarityDemoTranslateProgress").flatMap(Double.init) }
    static var translationOwned: Bool { flag("-ClarityDemoTranslationOwned") }
    /// `-ClarityDemoEar <variant>`: Live Translation in your ear (#233), on, in one of its states.
    static var ear: String? { value(after: "-ClarityDemoEar") }
    /// `-ClarityDemoSaidOpen`: #246, one translated line starts opened (screenshots).
    static var saidOpen: Bool { flag("-ClarityDemoSaidOpen") }
    /// `-ClarityDemoEarMatch on|one`: Sound like the speaker (#247, PR #254) on, matching or with one voice for everyone.
    static var earMatch: String? { value(after: "-ClarityDemoEarMatch") }
    /// `-ClarityDemoIntoSpeechProgress 0.4` (#245): Into's speech model mid-download in Settings.
    static var intoSpeechProgress: Double? { value(after: "-ClarityDemoIntoSpeechProgress").flatMap(Double.init) }
    /// `-ClarityDemoPack <mode>` (#337): the pack store is DemoPackSource. `-ClarityDemoPackChoose <id>`: launch chooses it.
    static var pack: String? { value(after: "-ClarityDemoPack") }
    static var packChoose: String? { value(after: "-ClarityDemoPackChoose") }
    /// `-ClarityDemoLanguageRow <id>` (#337): the caption language list scrolled to this row.
    static var languageRow: String? { value(after: "-ClarityDemoLanguageRow") }
    /// `-ClarityDemoFaceToFace` (#208): opens the split and taps through it the way two people would, through the real
    /// split state, voice matching and NaturalLanguage: her half picks English, the other half Español, they talk,
    /// she opens her list and keeps English, captions stop on their own, and Start carries on. Only the engines'
    /// words (`faceToFaceScript`) and the translations are stand-ins: the simulator can't caption or translate.
    static var faceToFace: Bool { flag("-ClarityDemoFaceToFace") || faceToFaceUntil != nil || faceToFaceStopAfter != nil }
    /// `-ClarityDemoFaceToFaceUntil <step>`: the same flow, held once `step` has played out, for still screenshots.
    static var faceToFaceUntil: FaceToFaceStep? { value(after: "-ClarityDemoFaceToFaceUntil").flatMap(FaceToFaceStep.init(rawValue:)) }
    enum FaceToFaceStep: String, CaseIterable { case choose, one, both, repick, paused, resumed }
    /// `-ClarityDemoFaceToFaceStopAfter <step>` (#245): the flow up to `step`, then Stop, held on what's left.
    static var faceToFaceStopAfter: FaceToFaceStep? {
        value(after: "-ClarityDemoFaceToFaceStopAfter").flatMap(FaceToFaceStep.init(rawValue:))
    }
    /// `-ClarityDemoFaceToFaceHung` (#245): the owner's iPad, where a start sat in a download and Stop waited for it.
    static var faceToFaceHung: Bool { flag("-ClarityDemoFaceToFaceHung") }
    /// Stand-ins for the iPad's ready languages (the simulator has none): the owner's example on #199, every pair
    /// downloaded. `-ClarityDemoFaceToFaceReady one`: only English is ready, so Face to face opens the setup.
    static var faceToFaceReady: FaceToFaceReadyLanguages {
        let all = ["en-US", "fr-FR", "es-ES"].map(Locale.init(identifier:))
        let speech = value(after: "-ClarityDemoFaceToFaceReady") == "one" ? [all[0]] : all
        return FaceToFaceReadyLanguages(candidates: all, speechInstalled: speech, pairInstalled: { _, _ in true })
    }
    /// `-ClarityDemoFakeStore`: the translation purchase without the App Store (#53), for recordings of the flow on a
    /// simulator run from the command line, where StoreKit's test file doesn't apply. Bought state is remembered.
    static var fakeStore: Bool { flag("-ClarityDemoFakeStore") }
    static var fakeStoreOwned: Bool {
        get { UserDefaults.standard.bool(forKey: "demoFakeStoreOwned") }
        set { UserDefaults.standard.set(newValue, forKey: "demoFakeStoreOwned") }
    }
    /// `-ClarityDemoLaunch language`: first run asks for the caption language (#37).
    static var asksLanguage: Bool { launch == "language" }
    /// Round 2 (#118): three saved conversations to show the saved list (mock-up round2/02), written once on launch.
    static var seedsSaved: Bool {
        flag("-ClarityDemoSavedSeed") || settingsPush == "saved" || settingsPush == "deleteall" || settingsPush == "conversation" || flow == "saved" || flow == "delete"
    }
    static var forcesBeta: Bool { flag("-ClarityDemoBeta") || betaSeed || betaCard || betaNotice || betaPreview || flow == "rate" || flow == "feedback" }
    static var betaSeed: Bool { flag("-ClarityDemoBetaSeed") || betaPreview || flow == "feedback" }
    static var betaCard: Bool { flag("-ClarityDemoBetaCard") || betaNote }
    static var betaNote: Bool { flag("-ClarityDemoBetaNote") }
    static var betaNotice: Bool { flag("-ClarityDemoBetaNotice") }
    static var betaPreview: Bool { flag("-ClarityDemoBetaPreview") }
    static var betaCutOff: Bool { flag("-ClarityDemoBetaCutOff") }
    /// Caption-screen demos and the gummy screen go straight in, so their screenshots stay repeatable.
    static var skipsLaunchAnimation: Bool { launch == nil && (isOn || gummyDemo || aliveDemo) }

    /// The pretend system behind `-ClarityDemoLaunch`, or nil (always nil in a shipped app).
    static var launchDemoSystem: FirstRunSystem? {
        #if DEBUG
        guard let kind = launch else { return nil }
        let state = LaunchDemoState(ready: kind == "ordinary")
        return FirstRunSystem(
            // "microphone" opens on the microphone screen; "firstrun" walks welcome → microphone → setup (#122 evidence).
            microphone: {
                switch kind {
                case "welcome": .undetermined
                case "micdenied": .denied
                case "microphone", "firstrun": state.micGranted ? .granted : .undetermined
                default: .granted
                }
            },
            requestMicrophone: { state.micGranted = true },
            speechModelInstalled: { state.installed },
            speechSupport: { kind == "unsupported" ? .unsupportedDevice : .supported },
            hasSeenWelcome: { kind == "welcome" ? false : kind == "firstrun" ? state.welcomeSeen : true },
            markWelcomeSeen: { state.welcomeSeen = true },
            speakerModelWarm: { state.warm },
            warmUpSpeakerModel: {
                try? await Task.sleep(for: .seconds(3))
                state.warm = true
            },
            speechDownload: SpeechDownload(install: { progress in
                // Uneven like a real download: quick at first, a slower stretch, then done (about 7 s).
                let points: [(Double, Double)] = [(0, 0), (3.5, 0.55), (5.25, 0.65), (7, 1)]
                for i in 1..<points.count {
                    let (t0, p0) = points[i - 1], (t1, p1) = points[i]
                    for step in 1...Int((t1 - t0) * 10) {
                        try await Task.sleep(for: .milliseconds(100))
                        let p = p0 + (p1 - p0) * Double(step) / ((t1 - t0) * 10)
                        if kind == "fail" && p >= 0.4 { throw URLError(.notConnectedToInternet) }
                        if kind == "mobile" { throw ModelPackError.mobileData(bytes: ModelPackID.parakeet.expectedBytes) }
                        progress(p)
                    }
                }
                state.installed = true
            }),
            // "language": first run asks for the caption language, as on a device whose language doesn't settle it (#37).
            readsCaptionLanguage: kind == "language")
        #else
        return nil
        #endif
    }

    private static func value(after name: String) -> String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
        #else
        return nil
        #endif
    }

    private static func flag(_ name: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(name)
        #else
        return false
        #endif
    }

    enum Step {
        case line(speaker: Int, text: String)
        case sound(SoundLabelKind)
    }

    /// No names: naming speakers is out of v1, and the demo feeds screenshots, store images and the website (#137).
    static let speakers: [Int: String] = [:]

    /// Honest by construction (docs/design/honest-claims-2026-10-10.md): Speaker 1 / Speaker 2, no price, no promise
    /// to know who is talking. The same conversation as the website demo (site/seal-data.js).
    static let script: [Step] = [
        .line(speaker: 0, text: "Is it on? Say something so we can see."),
        .line(speaker: 1, text: "Hi. My words are showing up on the screen."),
        .line(speaker: 0, text: "It works in airplane mode too. Nothing leaves the phone."),
        .sound(.laughter),
        .line(speaker: 1, text: "And it starts a new line when someone else talks?"),
        .line(speaker: 0, text: "When the voice changes, yes. It can mix up voices that sound alike."),
        .line(speaker: 1, text: "Good to know. So what should we try first"),
    ]

    /// The same conversation in Spanish, for `-ClarityDemoLanguage es-*` (#37, #53): what a translation demo translates.
    static let spanishScript: [Step] = [
        .line(speaker: 0, text: "¿Está encendido? Di algo para que lo veamos."),
        .line(speaker: 1, text: "Hola. Mis palabras aparecen en la pantalla."),
        .line(speaker: 0, text: "También funciona en modo avión. Nada sale del teléfono."),
        .sound(.laughter),
        .line(speaker: 1, text: "¿Y empieza una línea nueva cuando habla otra persona?"),
        .line(speaker: 0, text: "Cuando cambia la voz, sí. Puede confundir voces que se parecen."),
        .line(speaker: 1, text: "Bueno saberlo. Entonces, qué probamos primero"),
    ]

    /// The start of the same conversation in other alphabets, for `-ClarityDemoLanguage ru-RU`, `el-GR`, `he-IL` or `hi-IN`: how
    /// each lettering draws them (#400). The Russian has a Latin name inside a line and one that starts with one.
    static let otherAlphabets: [String: [Step]] = [
        "ru": [
            .line(speaker: 0, text: "Привет! Мои слова появляются на экране."),
            .line(speaker: 1, text: "Да, вижу. Это новый iPhone?"),
            .sound(.laughter),
            .line(speaker: 0, text: "Google говорит, что завтра будет дождь."),
            .line(speaker: 1, text: "Жаль. Хорошо, что мы ещё успеем съездить за город"),
        ],
        "el": [
            .line(speaker: 0, text: "Γεια σου! Τα λόγια μου φαίνονται στην οθόνη."),
            .line(speaker: 1, text: "Ναι, τα βλέπω. Είναι καινούριο iPhone;"),
            .line(speaker: 0, text: "Ας κλείσουμε ένα τραπέζι για επτά"),
        ],
        // Hindi (#428) as Seal's Hindi engine writes it: Devanagari only, no punctuation, English words in Devanagari.
        "hi": [
            .line(speaker: 0, text: "नमस्ते मेरे शब्द स्क्रीन पर दिख रहे हैं"),
            .line(speaker: 1, text: "हाँ मैं देख रहा हूँ क्या यह नया आईफ़ोन है"),
            .sound(.laughter),
            .line(speaker: 0, text: "चलो सात लोगों के लिए एक टेबल बुक करते हैं"),
        ],
        "he": [
            .line(speaker: 0, text: "שלום! המילים שלי מופיעות על המסך."),
            .line(speaker: 1, text: "כן, אני רואה. זה iPhone חדש?"),
            .line(speaker: 0, text: "בוא נזמין שולחן לשבעה"),
        ],
    ]

    /// The English line a Spanish demo line was translated from: the simulator's stand-in for Translation (#53).
    static func englishLine(for spanish: String) -> String? {
        let pairs = zip(spanishScript, script).compactMap { pair -> (String, String)? in
            if case .line(_, let es) = pair.0, case .line(_, let en) = pair.1 { return (es, en) }
            return nil
        }
        return pairs.first { $0.0.hasPrefix(spanish) || spanish.hasPrefix($0.0) }?.1
    }

    /// #60: two people at a ticket counter. Speaker 0 speaks Spanish (the other person's half), speaker 1 English (the
    /// owner's half). Each line carries its stand-in translation, since the simulator has no Translation languages.
    static let faceToFaceScript: [(speaker: Int, said: String, translated: String)] = [
        (0, "Hola, buenas tardes. ¿En qué le puedo ayudar?", "Hi, good afternoon. How can I help you?"),
        (1, "I need the train to the airport.", "Necesito el tren al aeropuerto."),
        (0, "Sale del andén cuatro, cada veinte minutos.", "It leaves from platform four, every twenty minutes."),
        (1, "Do I buy the ticket here or on the train?", "¿Compro el billete aquí o en el tren?"),
        (0, "Aquí, en la máquina. Acepta tarjeta.", "Here, at the machine. It takes cards."),
        (1, "Great, thank you so much", "Genial, muchas gracias"),
    ]

    /// #208: what she says while only her half has picked (the other person is still finding theirs).
    static let faceToFaceOpening: (speaker: Int, said: String, translated: String) =
        (0, "Hi! Could you tap your language up there?", "¡Hola! ¿Puede tocar su idioma ahí arriba?")
    /// #208: after Start in the paused split, the conversation carries on.
    static let faceToFaceResumed: [(speaker: Int, said: String, translated: String)] = [
        (0, "¿Necesita algo más para el viaje?", "Do you need anything else for the trip?"),
        (1, "No, that's everything. Thanks again!", "No, eso es todo. ¡Gracias de nuevo!"),
    ]

    /// The face-to-face demo's stand-in translation of a line, or nil.
    static func faceToFaceTranslation(of said: String) -> String? {
        ([faceToFaceOpening] + faceToFaceScript + faceToFaceResumed)
            .first { $0.said.hasPrefix(said) || said.hasPrefix($0.said) }?.translated
    }

    /// The script in the demo's caption language.
    static var activeScript: [Step] {
        if faceToFace { return [] }
        if let words = otherAlphabets[String(language?.prefix(2) ?? "")] { return words }
        return language?.hasPrefix("es") == true ? spanishScript : script
    }
}

extension CaptionModel {
    /// Plays DemoMode.script through the caption stream. The last line stays unfinished, the way a live caption looks
    /// mid-sentence.
    func runDemo() {
        state = .listening
        if DemoMode.sounds { showSounds(); return }
        for (speaker, name) in DemoMode.speakers { speakerNames.apply(name, to: speaker) }
        let steps = DemoMode.activeScript
        captionNote = DemoMode.note
        if DemoMode.isStatic, DemoMode.note != nil {
            // #284: the labels stop half-way, as a memory warning leaves them.
            for (i, step) in steps.enumerated() {
                if i == steps.count / 2 { stream.breakLine(); stream.pauseLabels() }
                guard i >= steps.count / 2, case .line(_, let text) = step else { play(step, isFinal: true); continue }
                stream.apply(text: text, isFinal: i < steps.count - 1)
            }
            return
        }
        if DemoMode.isStatic {
            for (i, step) in steps.enumerated() { play(step, isFinal: i < steps.count - 1) }
            return
        }
        Task { @MainActor in
            for (i, step) in steps.enumerated() {
                if case .line(_, let text) = step {
                    // Words arrive a few at a time, as the live engine's volatile results do.
                    let words = text.split(separator: " ")
                    for n in stride(from: 3, to: words.count, by: 3) {
                        play(.line(speaker: speakerOf(step), text: words.prefix(n).joined(separator: " ")), isFinal: false)
                        try? await Task.sleep(nanoseconds: 350_000_000)
                    }
                }
                play(step, isFinal: i < steps.count - 1)
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
        }
    }

    /// `-ClarityDemoSounds` (#394): the calls the live engine makes, in its order and at its times. The doorbell rings while
    /// "Did you want more coffee" is still being said.
    private func showSounds() {
        func at(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
        func say(_ speaker: Int, _ text: String, _ from: Double, _ to: Double, isFinal: Bool = true) {
            stream.apply(text: text, isFinal: isFinal, speaker: speaker, range: from...to, at: at(to))
        }
        stream.hearSound(.music, at: at(0))
        say(0, "Oh, I love this one.", 1, 2.5)
        say(1, "We danced to it at your wedding.", 3, 5)
        say(0, "Did you want more coffee,", 6, 8, isFinal: false)
        stream.hearSound(.doorbell, at: at(8.2))
        say(0, "Did you want more coffee, or are you all right for now?", 6, 10)
        say(1, "I'm fine. Who's at the door?", 10.5, 12)
        stream.hearSound(.musicStops, at: at(15))
        say(0, "I'll go and see", 16, 17, isFinal: false)
    }

    /// `-ClarityDemoFaceToFace` (#208): the taps two people make, through the same calls the split's buttons make.
    func runFaceToFaceFlow() async {
        let until = DemoMode.faceToFaceUntil
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func reached(_ step: DemoMode.FaceToFaceStep) async -> Bool {
            await splitQueue.drained()
            if !DemoMode.faceToFaceHung { await demoSplitPlayer?.value }
            if step == DemoMode.faceToFaceStopAfter {
                performInSplit(.stop)
                await splitQueue.drained()
                return true
            }
            return step == until
        }
        let english = Locale(identifier: "en-US"), spanish = Locale(identifier: "es-ES")
        await pause(1.5)
        startFaceToFace()
        if await reached(.choose) || !faceToFace { return }
        await pause(2.5)
        pickFaceToFace(english, for: .owner)
        if await reached(.one) { return }
        await pause(2)
        pickFaceToFace(spanish, for: .partner)
        if await reached(.both) { return }
        await pause(2)
        openFaceToFaceList(.owner)
        if await reached(.repick) { return }
        await pause(2.5)
        pickFaceToFace(english, for: .owner)   // the same language: the list closes, nothing restarts
        await pause(2)
        demoSetState(.pausedQuiet(minutes: 5))   // the quiet stop, as the controller reports it
        if await reached(.paused) { return }
        await pause(3)
        performInSplit(.start)
        _ = await reached(.resumed)
    }

    /// Stand-in for the split's engines (the simulator has none): `captions` as the engines would write them. One half
    /// picked: one engine writes everything, as said, no lane. Both: each line as both engines report it, a few words
    /// at a time, until its voice is matched; after that only its own language's engine hears it (the router's rule).
    func runSplitDemo(_ captions: FaceToFaceSplit.Captions) {
        demoSetState(.preparing)
        if DemoMode.faceToFaceHung { return }   // the start never returns
        demoSetState(.listening)
        let round = demoSplitRound
        demoSplitRound += 1
        demoSplitPlayer = Task { @MainActor in
            await self.playSplitDemo(captions, round: round)
        }
    }

    private func playSplitDemo(_ captions: FaceToFaceSplit.Captions, round: Int) async {
        try? await Task.sleep(nanoseconds: 900_000_000)
        guard case .both = captions, let pair = split.languagePair else {
            let line = DemoMode.faceToFaceOpening
            let words = line.said.split(separator: " ").map(String.init)
            for n in Array(stride(from: 3, to: words.count, by: 3)) + [words.count] {
                if Task.isCancelled { return }
                stream.apply(text: words.prefix(n).joined(separator: " "), isFinal: n == words.count, speaker: line.speaker,
                             range: 0.5...(0.5 + Double(n) * 0.4))
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            return
        }
        let lines = round <= 1 ? DemoMode.faceToFaceScript : DemoMode.faceToFaceResumed
        var t = 0.5
        for line in lines {
            let words = line.said.split(separator: " ").map(String.init)
            for n in Array(stride(from: 3, through: words.count, by: 3)) + (words.count % 3 == 0 ? [] : [words.count]) {
                if Task.isCancelled { return }
                for lane in speakerLanguages.lanes(for: line.speaker).sorted(by: { $0 == .partner && $1 == .owner }) {
                    demoFaceToFaceHeard(Array(words.prefix(n)), speaker: line.speaker, lane: lane, at: t, isFinal: n == words.count, pair: pair)
                }
                try? await Task.sleep(nanoseconds: 550_000_000)
            }
            t += Double(words.count) * 0.4 + 1.5
            try? await Task.sleep(nanoseconds: 900_000_000)
        }
    }

    /// Stand-in for Stop reaching the engines: the player ends and the controller's state change follows.
    /// With `-ClarityDemoFaceToFaceHung` the start never returns; like CaptionSessionController (#245), a stop while
    /// still starting leaves it behind at once.
    func demoStopSplit() {
        demoSplitPlayer?.cancel()
        demoSplitPlayer = nil
        switch state {
        case .preparing, .listening: handleCaptionStateChange(.idle)
        default: break
        }
    }

    private func speakerOf(_ step: DemoMode.Step) -> Int {
        if case .line(let speaker, _) = step { return speaker }
        return 0
    }

    private func play(_ step: DemoMode.Step, isFinal: Bool) {
        switch step {
        case .line(let speaker, let text): stream.apply(text: text, isFinal: isFinal, speaker: speaker)
        case .sound(let kind): stream.insertSoundLabel(kind)
        }
    }
}

extension CaptionModel {
    /// Debug only: moves the screen between captioning and paused the way the real controller's states do.
    func demoSetState(_ newState: CaptionState) {
        handleCaptionStateChange(newState)
    }

    /// Debug only: a few more words after resuming, so the saved state visibly turns back into [ Save ].
    func demoSay(_ text: String, speaker: Int) {
        stream.apply(text: text, isFinal: true, speaker: speaker)
    }

    /// Debug only: applies `-ClarityDemoPreset <id>` for screenshots in each look.
    func demoApplyPreset() {
        guard let id = DemoMode.preset, let preset = CaptionPreset.all.first(where: { $0.id == id }) else { return }
        style = style.applying(preset)
    }
}

#if DEBUG
/// What the pretend system behind `-ClarityDemoLaunch` has done so far.
private final class LaunchDemoState: @unchecked Sendable {
    private let lock = NSLock()
    private var _installed: Bool
    private var _warm: Bool
    private var _welcomeSeen = false
    private var _micGranted = false
    init(ready: Bool) { _installed = ready; _warm = ready }
    var welcomeSeen: Bool { get { lock.withLock { _welcomeSeen } } set { lock.withLock { _welcomeSeen = newValue } } }
    var micGranted: Bool { get { lock.withLock { _micGranted } } set { lock.withLock { _micGranted = newValue } } }
    var installed: Bool { get { lock.withLock { _installed } } set { lock.withLock { _installed = newValue } } }
    var warm: Bool { get { lock.withLock { _warm } } set { lock.withLock { _warm = newValue } } }
}
#endif
