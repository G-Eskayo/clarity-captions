import CaptionCore
import Speech
import SwiftUI
import Translation

/// #37 / #53: the language people around her speak, chosen from every language Apple's speech engine has on this
/// device. Opened from Settings' "Caption language" row and from translation's "From" row: one setting, one list.
/// Same page style as Credits: a short intro, then a name and one line per entry, one thin line between them.
struct CaptionLanguagePage: View {
    let style: CaptionStyle
    let language: LanguageSettingsState
    let onBack: () -> Void
    var onChoose: ((Locale) -> Void)?
    @State private var rows: [CaptionLanguageList.Row] = []

    private var translatingInto: Locale? { language.translationOwned && language.translationOn ? language.target : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(style: style, title: String(localized: "Caption language"), backTitle: String(localized: "Settings"), onBack: onBack)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(intro)
                            .font(.body)
                            .foregroundStyle(mutedColor(style))
                            .padding(.top, 18)
                            .padding(.bottom, 10)
                        CaptionLanguageDownloadLine(style: style, phase: language.captionDownload, packs: language.packs, captions: language.captions)
                        CaptionLanguageRows(style: style, rows: rows, translatingInto: translatingInto, onChoose: onChoose)
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 40)
                }
                #if DEBUG
                .onChange(of: rows.count) { if let id = DemoMode.languageRow { proxy.scrollTo(id, anchor: .center) } }
                #endif
            }
        }
        .foregroundStyle(style.text.color)
        // Ticks move as soon as a language is on the device: the list follows the caption language.
        .task(id: CaptionLanguage.bcp47(language.captions)) { rows = await Self.loadRows(current: language.captions, into: translatingInto) }
    }

    private var intro: String {
        if let into = translatingInto {
            return String(format: String(localized: "Pick the language people around you speak. Seal captions it and translates it into %@."), LanguageSettingsState.name(into))
        }
        return String(localized: "Pick the language people around you speak. Seal captions it.")
    }

    /// What the engine has on this device. Debug demo launches use the list Apple reported on the Mini (2026-10-28),
    /// so screenshots don't depend on what the simulator has installed.
    static func loadRows(current: Locale, into: Locale?) async -> [CaptionLanguageList.Row] {
        var speech = await SpeechTranscriber.supportedLocales
        var installed = Array(await SpeechTranscriber.installedLocales)
        var translatable = await LanguageAvailability().supportedLanguages
        #if DEBUG
        if DemoMode.isOn || DemoMode.opensSettings || DemoMode.settingsPush != nil || DemoMode.asksLanguage {
            speech = DemoLanguages.speech.map(Locale.init(identifier:))
            installed = DemoLanguages.installed.map(Locale.init(identifier:))
            translatable = DemoLanguages.translation.map(Locale.Language.init(identifier:))
        }
        #endif
        // Languages Seal captions with its own engine (#220): listed; on the device when in the app or its pack is
        // downloaded (#337), otherwise "Downloads once" like any other language.
        speech = CaptionLanguage.adding(CaptionEngineFactory.sealLanguages, to: speech)
        installed = CaptionLanguage.adding(CaptionEngineFactory.bundledLanguages, to: installed)
        // One row per language (#419): the phone's region picks the Apple version behind each.
        let rows = CaptionLanguageList.rows(speech: speech, installed: installed, current: current,
                                            translation: into.map { (into: $0, supported: translatable) },
                                            region: Locale.current.region?.identifier)
        // The chosen language stays first; the rest keep their groups and read in her own alphabet inside each.
        guard let first = rows.first else { return rows }
        return [first] + rows.dropFirst().sorted {
            if $0.translation.listGroup != $1.translation.listGroup { return $0.translation.listGroup < $1.translation.listGroup }
            return LanguageSettingsState.captionName($0.locale).localizedStandardCompare(LanguageSettingsState.captionName($1.locale)) == .orderedAscending
        }
    }
}

/// #53: the language captions are translated into: every language Apple's Translation has on this device, except
/// the one being captioned. Each says whether its language pack is here, downloads once, or can't be done from the
/// caption language (said plainly, not hidden).
struct TranslationTargetPage: View {
    let style: CaptionStyle
    let language: LanguageSettingsState
    let onBack: () -> Void
    var onChoose: ((Locale) -> Void)?
    @State private var rows: [TranslationTargetList.Row] = []
    @State private var status: [String: LanguageAvailability.Status] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(style: style, title: String(localized: "Translate into"), backTitle: String(localized: "Settings"), onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(format: String(localized: "Pick the language you read. Seal translates %@ into it, on this %@."),
                                LanguageSettingsState.captionName(language.captions), LanguageSettingsState.deviceWord))
                        .font(.body)
                        .foregroundStyle(mutedColor(style))
                        .padding(.top, 18)
                        .padding(.bottom, 10)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { ThinRule(style: style) }
                        rowView(row)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 40)
            }
        }
        .foregroundStyle(style.text.color)
        .task(id: language.target.map(CaptionLanguage.bcp47)) { await load() }
    }

    private func load() async {
        var supported = await LanguageAvailability().supportedLanguages
        #if DEBUG
        if DemoMode.isOn || DemoMode.opensSettings || DemoMode.settingsPush != nil {
            supported = DemoLanguages.translation.map(Locale.Language.init(identifier:))
        }
        #endif
        let list = TranslationTargetList.rows(supported: supported, from: language.captions, current: language.target)
        rows = list.sorted { a, b in
            if a.isCurrent != b.isCurrent { return a.isCurrent }
            return LanguageSettingsState.name(a.locale).localizedStandardCompare(LanguageSettingsState.name(b.locale)) == .orderedAscending
        }
        #if DEBUG && targetEnvironment(simulator)
        // The simulator has no Translation languages (every pair "unsupported"): demo runs show a device's view, the
        // current pack installed and the rest downloadable. Debug simulator builds only.
        if DemoMode.translate != nil || DemoMode.fakeStore {
            for row in rows { status[row.id] = row.isCurrent ? .installed : .supported }
            return
        }
        #endif
        let availability = LanguageAvailability()
        for row in rows { status[row.id] = await availability.status(from: language.captions.language, to: row.locale.language) }
    }

    private func rowView(_ row: TranslationTargetList.Row) -> some View {
        let unsupported = status[row.id] == .unsupported
        return Button { onChoose?(row.locale) } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: LanguageSettingsState.name(row.locale)).font(.headline.weight(.heavy))
                    Text(verbatim: detail(row)).font(.subheadline).foregroundStyle(mutedColor(style))
                }
                Spacer()
                if row.isCurrent {
                    Image(systemName: "checkmark").font(.body.weight(.heavy)).foregroundStyle(style.gear.color)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(unsupported)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isCurrent ? .isSelected : [])
    }

    private func detail(_ row: TranslationTargetList.Row) -> String {
        var parts: [String] = []
        let own = row.locale.localizedString(forIdentifier: row.locale.identifier) ?? ""
        if own != LanguageSettingsState.name(row.locale) { parts.append(own) }
        switch status[row.id] {
        case .installed: parts.append(String(format: String(localized: "On this %@"), LanguageSettingsState.deviceWord))
        case .supported: parts.append(String(localized: "Downloads once"))
        case .unsupported: parts.append(String(format: String(localized: "can't translate from %@ yet"), LanguageSettingsState.captionName(language.captions)))
        default: break
        }
        return parts.joined(separator: " · ")
    }
}

/// The rows of the caption language list: Settings' page and first run's question (#37).
struct CaptionLanguageRows: View {
    let style: CaptionStyle
    let rows: [CaptionLanguageList.Row]
    let translatingInto: Locale?
    var onChoose: ((Locale) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { ThinRule(style: style) }
                rowView(row)
            }
        }
    }

    private func rowView(_ row: CaptionLanguageList.Row) -> some View {
        Button { onChoose?(row.locale) } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: LanguageSettingsState.captionName(row.locale)).font(.headline.weight(.heavy))
                    Text(verbatim: detail(row)).font(.subheadline).foregroundStyle(mutedColor(style))
                }
                Spacer()
                if row.isCurrent {
                    Image(systemName: "checkmark").font(.body.weight(.heavy)).foregroundStyle(style.gear.color)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.supported)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isCurrent ? .isSelected : [])
    }

    /// Its own name (so the other person can find theirs), then what choosing it means.
    private func detail(_ row: CaptionLanguageList.Row) -> String {
        var parts: [String] = []
        if let own = LanguageSettingsState.captionOwnName(row.locale) { parts.append(own) }
        if !row.supported {
            parts.append(String(format: String(localized: "Not on this %@ any more"), LanguageSettingsState.deviceWord))
        } else {
            parts.append(row.onDevice ? String(format: String(localized: "On this %@"), LanguageSettingsState.deviceWord)
                                      : String(localized: "Downloads once"))
        }
        if row.isEarly { parts.append(String(localized: "early: more mistakes")) }
        switch row.translation {
        case .off, .translates: break
        case .captionsOnly:
            parts.append(String(format: String(localized: "can't be translated into %@ yet"), translatingInto.map(LanguageSettingsState.name) ?? ""))
        case .yourLanguage: parts.append(String(localized: "your language, nothing to translate"))
        }
        // A left-to-right mark first: a line starting "עברית" would otherwise read right to left, its parts reversed.
        return "\u{200E}" + parts.joined(separator: " · ")
    }
}

/// A caption language on its way (#37): real progress in plain words, or what went wrong (tapping the language again
/// tries again). Nothing when there's no download.
struct CaptionLanguageDownloadLine: View {
    let style: CaptionStyle
    let phase: CaptionLanguageSwitch.Phase
    /// Parakeet or the speaker labels coming in the background (#387), for `captions`. A language being switched to is
    /// what the user just asked for, so its line comes first.
    var packs: PackKeeper.Line?
    var captions: Locale?

    var body: some View {
        switch phase {
        case .ready: background
        case .downloading(let locale, let p): progress(LanguageSettingsState.captionName(locale), p)
        case .failed(let locale, let why): stopped(why, LanguageSettingsState.captionName(locale))
        }
    }

    @ViewBuilder private var background: some View {
        switch packs {
        case nil: EmptyView()
        case .downloading(let pack, let p): progress(name(pack), p)
        case .waitingForWiFi(let bytes): stopped(.mobileData(bytes: bytes), "")
        case .noSpace(let pack): stopped(.noSpace, name(pack))
        }
    }

    private func name(_ pack: ModelPackID) -> String {
        guard pack != .speakerLabels, let captions else { return String(localized: "speaker labels") }
        // One pack for the whole language, so no region: "English", not "English (United States)" (owner, 2026-12-21).
        return captions.language.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) }
            ?? LanguageSettingsState.captionName(captions)
    }

    private func progress(_ name: String, _ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: p).tint(style.gear.color)
            Text(String(format: String(localized: "Downloading %@ · %lld%%"), name, Int(p * 100)))
                .font(.subheadline.weight(.semibold)).foregroundStyle(mutedColor(style))
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func stopped(_ why: DownloadProblem, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(why.message(language: name))
                .font(.subheadline.weight(.semibold)).foregroundStyle(mutedColor(style))
            if case .mobileData = why {
                Button { CaptionLanguageCenter.shared.useMobileData() } label: {
                    RetroWordsText(word: why.button, color: style.gear.color, background: .clear, size: .subheadline)
                        .padding(.leading, -14)   // its bracket lines up with the words above
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(why.button)
            }
        }
        .padding(.vertical, 8)
    }
}

#if DEBUG
/// `SpeechTranscriber.supportedLocales` and `LanguageAvailability().supportedLanguages` on the M4 Mac mini, macOS
/// 26.5, 2026-10-28 (evidence E27). Installed: what a phone set to English with Spanish captions would have.
enum DemoLanguages {
    static let speech = ["de-AT", "de-CH", "de-DE", "en-AU", "en-CA", "en-GB", "en-IE", "en-IN", "en-NZ", "en-SG", "en-US",
                         "en-ZA", "es-CL", "es-ES", "es-MX", "es-US", "fr-BE", "fr-CA", "fr-CH", "fr-FR", "it-CH", "it-IT",
                         "ja-JP", "ko-KR", "pt-BR", "pt-PT", "yue-CN", "zh-CN", "zh-HK", "zh-TW"]
    static let installed = ["en-US", "es-ES"]
    static let translation = ["ar-Arab-AE", "da-Latn-DK", "de-Latn-CH", "de-Latn-DE", "en-Latn-US", "en-Latn-GB",
                              "es-Latn-ES", "es-Latn-MX", "es-Latn-US", "fr-Latn-CA", "fr-Latn-FR", "hi-Deva-IN",
                              "id-Latn-ID", "it-Latn-CH", "it-Latn-IT", "ja-Jpan-JP", "ko-Kore-KR", "nb-Latn-NO",
                              "nl-Latn-NL", "pl-Latn-PL", "pt-Latn-BR", "pt-Latn-PT", "ru-Cyrl-RU", "sv-Latn-SE",
                              "th-Thai-TH", "tr-Latn-TR", "uk-Cyrl-UA", "vi-Latn-VN", "zh-Hans-CN", "zh-Hant-HK", "zh-Hant-TW"]
}
#endif
