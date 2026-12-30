import Combine
import SwiftUI
import WebKit

/// Op dit moment alleen Instagram; Snapchat staat klaar in Platform.swift en de regels
/// (zie docs/snapchat-later.md), maar wordt niet getoond of geladen.
struct ContentView: View {
    /// Bewust niet geobserveerd: PlatformScreen doet dat al. Anders wordt bij elk stapje van de
    /// laadbalk ook het hele tabblad Zerophone opnieuw opgebouwd.
    private let instagram = WebViewStore.instagram
    @ObservedObject private var rulesStore = RulesStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @ObservedObject private var health = HealthStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = AppTab.instagram
    @ObservedObject private var reminders = ReminderStore.shared
    @State private var showSettings = false
    /// Het onderdeel waarvan de bedenktijd om is; de app vraagt of je het nog steeds wilt.
    @State private var question: FilterSection?
    /// Het onderdeel in de vraag die nu open staat of net is weggeveegd.
    @State private var asked: FilterSection?
    @State private var leftAt: Date?
    /// Keuze in Privacy: niets van Instagram tonen in de appwisselaar.
    @AppStorage(PrivacyView.hideKey) private var hideInSwitcher = false
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "zerophone.onboardingDone")

    var body: some View {
        TabView(selection: tabSelection) {
            PlatformScreen(store: instagram)
                .tabItem { Label(Platform.instagram.displayName, systemImage: Platform.instagram.systemImage) }
                .tag(AppTab.instagram)
            ZerophoneTab(showSettings: $showSettings, showInstagram: { tab = .instagram })
                .tabItem { Label("Zerophone", systemImage: "circle.slash") }
                .badge(health.warning != nil ? Text("!") : nil)
                .tag(AppTab.zerophone)
        }
        .onReceive(rulesStore.$rules.dropFirst()) { rules in   // de eerste keer doet de store het zelf
            instagram.installScripts(rules)
        }
        .onChange(of: settings.revision) { _, _ in
            instagram.settingsChanged(byClock: settings.lastChangeByClock)
            if settings.lastChangeByClock { instagram.showBanner(String(localized: "De tijd is om. Het staat weer dicht.")) }
        }
        // Loopt een bedenktijd of tijdelijke opening af terwijl de app open staat, dan geldt dat meteen.
        .task(id: settings.state) {
            while !Task.isCancelled, let due = settings.nextDue() {
                try? await Task.sleep(nanoseconds: UInt64(max(0.1, due.timeIntervalSinceNow) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                checkClock()
            }
        }
        .onChange(of: reminders.openMessages, initial: true) { _, open in
            guard open else { return }
            reminders.handled()
            leftAt = nil
            showSettings = false
            tab = .instagram
            instagram.openMessages()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                reminders.reload()
                if showOnboarding, UserDefaults.standard.bool(forKey: "zerophone.onboardingDone") { showOnboarding = false }
                checkClock()
                instagram.retryIfFailed()
                if let left = leftAt { instagram.returned(afterSeconds: Date().timeIntervalSince(left)) }
                leftAt = nil
                UsageStore.shared.begin()
            } else {
                if phase == .inactive { instagram.captureSnapshot() }
                if phase == .background { leftAt = Date() }
                UsageStore.shared.end()
            }
        }
        .overlay {
            if hideInSwitcher && scenePhase != .active { StartupView.cover }
        }
        .sheet(item: $question, onDismiss: {
            // Weggeveegd is "nu niet": niet bij elke terugkeer opnieuw aandringen.
            if let asked { settings.postponeQuestion(asked) }
            asked = nil
        }) { section in
            OpenQuestionView(section: section) { question = nil }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                UserDefaults.standard.set(true, forKey: "zerophone.onboardingDone")
                showOnboarding = false
            }
        }
    }
}

enum AppTab: Hashable { case instagram, zerophone }

extension ContentView {
    /// Toepassen wat aan de beurt is, en vragen als er een bedenktijd om is. Niet over de eerste
    /// start of de instellingen heen; in de instellingen staat de vraag bij de schakelaar.
    private func checkClock() {
        settings.applyDue()
        guard !showOnboarding, !showSettings else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "zerophone.testQuestion") {   // schermafdruk in de UI-test
            question = .blockReels
            return
        }
        #endif
        question = settings.questionToAsk()
        asked = question
    }

    /// Nog eens op de open tab tikken roept de setter aan met dezelfde waarde: dan naar boven.
    private var tabSelection: Binding<AppTab> {
        Binding(get: { tab }, set: { new in
            if new == tab && new == .instagram { instagram.scrollToTop() }
            tab = new
        })
    }
}

struct PlatformScreen: View {
    @ObservedObject var store: WebViewStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            WebViewContainer(webView: store.webView)
                // Zolang er een eigen scherm overheen ligt, moet VoiceOver niet bij de site eronder komen.
                .accessibilityHidden(!store.isReady || store.loadProblem != nil)
            if let problem = store.loadProblem {
                LoadErrorView(problem: problem) { store.retry() }
            } else if !store.isReady {
                StartupView(snapshot: store.resumeSnapshot) { store.retry() }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.isReady)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                if store.isLoading && store.isReady && store.loadProblem == nil {
                    ProgressView(value: min(max(store.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Pagina laden")
                }
                if let text = store.bannerText {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        .onTapGesture { store.dismissBanner() }
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityHint("Dubbeltik om te sluiten")
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.bannerText)
        .onAppear { store.loadIfNeeded() }   // een tab laadt pas als je hem opent
    }
}

/// Eigen laadscherm tot de site echt iets toont. Na een herstart van het webproces staat de
/// laatste schermafdruk erin, zodat je niet naar een leeg scherm kijkt.
struct StartupView: View {
    let snapshot: UIImage?
    let retry: () -> Void
    /// Na een paar seconden zonder beeld: zeggen dat het lang duurt en een uitweg geven.
    @State private var slow = false
    static let slowAfterSeconds: Double = 8

    /// Effen vlak met het merkteken, voor in de appwisselaar.
    static var cover: some View {
        ZStack {
            Color(.systemBackground)
            Image(systemName: "circle.slash")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    var body: some View {
        content
            .overlay(alignment: .bottom) {
                if slow {
                    VStack(spacing: 12) {
                        Text("Instagram laden duurt langer dan normaal.")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                        Button("Opnieuw proberen") {
                            slow = false
                            retry()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.bottom, 32)
                    .padding(.horizontal, 24)
                }
            }
            .task(id: slow) {
                guard !slow else { return }
                try? await Task.sleep(nanoseconds: UInt64(Self.slowAfterSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                slow = true
                VoiceOver.say(String(localized: "Instagram laden duurt langer dan normaal."))
            }
    }

    private var content: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            if let snapshot {
                Image(uiImage: snapshot)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
                ProgressView()
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .padding(.top, 12)
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "circle.slash")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.secondary)
                    ProgressView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Instagram laden")
    }
}

/// De eerste pagina laadt niet: uitleg en een knop om het opnieuw te proberen.
struct LoadErrorView: View {
    let problem: LoadProblem
    let retry: () -> Void

    var body: some View {
        CenteredScroll {
            ContentUnavailableView {
                Label(problem.title, systemImage: problem.icon)
            } description: {
                Text(problem.text)
            } actions: {
                Button("Opnieuw", action: retry)
                    .buttonStyle(.borderedProminent)
            }
        }
        .background(Color(.systemBackground))
        .onAppear { VoiceOver.say(problem.title) }
    }
}

/// De WKWebView leeft in de store, zodat hij niet opnieuw laadt als je van tab wisselt.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
