import SwiftUI
import CaptionCore

@main
struct CaptionMacApp: App {
    /// The app's name everywhere a person sees it: Dock, menu bar, window (#172; "CaptionMac" was the working name from #41).
    static let windowTitle = "Seal Speak"

    @StateObject private var model = CaptionMacModel()

    init() {
        BundledFonts.register()
        MarvinScreenshot.runIfRequested()
        CallAudioSelfTest.runIfRequested()
        MarvinScreenshot.scheduleLiveSnapshotIfRequested()
        HideCheck.runIfRequested()
    }

    var body: some Scene {
        WindowGroup(CaptionMacApp.windowTitle, id: "main") {
            CallPopupWindow(model: model, calls: model.calls)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 440, height: 420)
        .windowResizability(.contentMinSize)
        .commands {
            // ⌘, opens Settings in the pop-up, the same Settings page as the iPhone's (#172 parity).
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "Settings…")) { model.go { $0.openSettings() } }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra("Seal Speak", systemImage: MenuBarPresentation.symbolName(for: model.state)) {
            MenuBarControlView(model: model)
        }
    }
}

/// The live pop-up (#172): the model's captions in `CallPopupView`, kept above other windows (a full-screen FaceTime
/// call included; there's no pin to switch that off, owner 2026-10-28, ⌘H hides it). It opens with captions off, like
/// the iPhone app: the owner presses Start captions (#188). Starting on open turned the mic on unasked, and that first
/// session came up dead until Stop, Start.
struct CallPopupWindow: View {
    @ObservedObject var model: CaptionMacModel
    @ObservedObject var calls: CallFlow
    /// #378: the caption language, shared with the iPhone's Settings and list.
    @ObservedObject private var languages = CaptionLanguageCenter.shared
    @State private var window: NSWindow?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.nav.current == .captions {
                captionsPage.transition(.opacity)
            } else {
                page(model.nav.current)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(model.style.background.color)
                    .environment(\.colorScheme, model.style.background.isDark ? .dark : .light)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 360, minHeight: 300)
        .background(model.style.background.color)
        .background(WindowFinder(window: $window))
        .onChange(of: window) { _, _ in keepOnTop() }
        // No start on open (#188): captions start on Start captions. Only a screenshot scene acts on appear.
        .onAppear { if MarvinScene.isOn { MarvinScene.run(model) } else { calls.start() } }   // #178: watch for calls
        .task { await languages.refresh() }   // #378: what this Mac can caption in, and its own language if none is chosen
        // #380: Core ML compiles Parakeet for this Mac on its first load, so that happens now and not behind Start.
        .task(id: CaptionLanguage.bcp47(languages.current)) {
            guard !MarvinScene.isOn else { return }
            do { try await CaptionEngineFactory.warmUpSpeechModel() } catch { NSLog("[engine] warm-up failed: %@", "\(error)") }
            #if DEBUG
            if DemoMode.audioFile != nil { model.start() }
            #endif
        }
        .onChange(of: model.state) { _, state in NSLog("[calls] state %@", "\(state)") }
    }

    private var style: CaptionStyle { model.style }
    private var veilAnimation: Animation { Fluid.fade(reduceMotion) }

    private var captionsPage: some View {
        let control = PrimaryControl.for(model.state)
        let saveState = model.session.saveButton(lines: model.stream.lines, names: model.speakerNames)
        return VStack(spacing: 0) {
            ZStack {
                CallPopupView(
                    lines: model.popupLines,
                    status: CallPopupView.Status(model.state, hasLines: !model.popupLines.isEmpty),
                    style: style,
                    alphabet: CaptionLanguageCenter.alphabet(for: model.captionLocale),
                    control: control,
                    buttonEnabled: control.isEnabled && calls.arrival.step != .ended,   // #178: answer the save question first
                    onPrimary: { control.action == .stop ? model.stop() : model.start() },
                    onGear: { model.go { $0.gearTapped() } },
                    onSaved: { model.go { $0.openSavedFromCaptions() } },
                    onHoldEmptySpace: { withAnimation(veilAnimation) { model.veil.holdOnEmptySpace(state: model.state) } },
                    canSave: saveState == .save,
                    onSave: { withAnimation(Fluid.saveMorph(reduceMotion)) { model.save() } },
                    onNew: { withAnimation(veilAnimation) { model.requestNew() } },
                    captionsOverlay: AnyView(pauseVeil),
                    roomLevelDBFS: model.roomLevelDBFS,
                    statusOverride: calls.statusWords(for: model.state),
                    languageName: LanguageSettingsState.captionName(model.captionLocale),
                    languageWarning: CaptionLanguageMatch.check(captions: model.captionLocale, devicePreferred: Locale.preferredLanguages).warning(deviceWord: "Mac"),
                    note: model.captionNote?.words
                )
                .id(calls.conversationToken)   // #178: room and call conversations fade across
                .transition(.opacity)
            }
            CallBannerSlot(calls: calls, style: style)   // #178: a call arriving mid-conversation
        }
        .background(style.background.color)
    }

    /// The iPhone's dim over a paused conversation (mock-up 02): [ Save ] over [ New ], or New's question in their place.
    /// One click on the dim clears it, to read, scroll and copy.
    private var pauseVeil: some View {
        // #178: never over the call banner.
        DimLayer(visible: model.veilShowing && calls.arrival.banner == nil, color: style.background.color, reduceMotion: reduceMotion, onTap: {
            withAnimation(veilAnimation) {
                model.newQuestion.keep()
                model.veil.tap(state: model.state)
            }
        }) {
            if model.newQuestion.isAsking {
                InPlaceQuestionView(style: style,
                                    title: String(localized: "Start a new conversation?"),
                                    message: String(localized: "This one isn't saved."),
                                    yes: String(localized: "Start new"), yesIsDestructive: false,
                                    no: String(localized: "Keep it"), stacked: true,
                                    onYes: { withAnimation(veilAnimation) { if model.newQuestion.confirm() != nil { model.startNew() } } },
                                    onNo: { withAnimation(veilAnimation) { model.newQuestion.keep() } })
                    .transition(.opacity)
            } else {
                VStack(spacing: 24) {
                    saveButton
                    RetroWords(word: String(localized: "New"), color: style.text.color, background: style.background.color,
                               label: String(localized: "Start a new conversation"),
                               action: { withAnimation(veilAnimation) { model.requestNew() } })
                }
                .transition(.opacity)
            }
        }
    }

    /// [ Save ] → [ ✔ ] → [ Saved ], as on the iPhone.
    @ViewBuilder
    private var saveButton: some View {
        let green = SavedGreen.color(on: style.background).color
        let button = model.session.saveButton(lines: model.stream.lines, names: model.speakerNames)
        if model.showingSaveCheck || button != .unavailable {
            let save = !model.showingSaveCheck && button == .save
            RetroWords(word: model.showingSaveCheck ? "✔" : save ? String(localized: "Save") : String(localized: "Saved"),
                       color: save ? style.text.color : green, background: style.background.color,
                       label: save ? String(localized: "Save conversation")
                                   : model.showingSaveCheck ? String(localized: "Saved") : String(localized: "Conversation saved"),
                       action: save ? { withAnimation(Fluid.saveMorph(reduceMotion)) { model.save() } } : nil)
        }
    }

    /// Settings and its pages: the iPhone's own views, shared (#172 parity).
    @ViewBuilder
    private func page(_ screen: AppScreen) -> some View {
        switch screen {
        case .captions:
            EmptyView()
        case .settings:
            SettingsPage(style: $model.style, idleStop: $model.idleStop, store: model.store,
                         onGear: { model.go { $0.gearTapped() } },
                         onOpen: { screen in model.go { $0.open(screen) } },
                         language: .current(),
                         onChooseCaptionLanguage: { model.go { $0.open(.captionLanguage) } },
                         onSerbianScript: { languages.choose($0) })
        case .saved:
            if let store = model.store {
                SavedConversationsPage(backTitle: model.nav.savedOpenedFromCaptions ? String(localized: "Captions") : String(localized: "Settings"),
                                       store: store, style: style, onBack: { model.go { $0.back() } },
                                       onOpen: { id in model.go { $0.open(.savedConversation(id)) } })
                    .padding(.horizontal, 16)
            }
        case .savedConversation(let id):
            if let store = model.store {
                SavedConversationPage(store: store, id: id, style: style, onBack: { model.go { $0.back() } })
                    .padding(.horizontal, 16)
            }
        case .credits:
            CreditsPage(style: style, onBack: { model.go { $0.back() } }, onLicenseText: { model.go { $0.open(.licenseText) } })
                .padding(.horizontal, 16)
        case .licenseText:
            LicenseTextPage(style: style, onBack: { model.go { $0.back() } })
                .padding(.horizontal, 16)
        case .feedbackPreview:
            EmptyView()   // beta feedback is iPhone-only
        case .captionLanguage:
            CaptionLanguagePage(style: style, language: .current(), onBack: { model.go { $0.back() } },
                                onChoose: { locale in Task { await languages.choose(locale) } })
                .padding(.horizontal, 16)
        case .translationTarget:
            EmptyView()   // translation comes to the Mac with #213
        }
    }

    private func keepOnTop() {
        guard let window else { return }
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
    }
}

/// Hands back the NSWindow a SwiftUI view lives in.
private struct WindowFinder: NSViewRepresentable {
    @Binding var window: NSWindow?
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { window = view.window }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
