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
    @State private var leftAt: Date?
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "zerophone.onboardingDone")

    var body: some View {
        TabView(selection: tabSelection) {
            PlatformScreen(store: instagram)
                .tabItem { Label(Platform.instagram.displayName, systemImage: Platform.instagram.systemImage) }
                .tag(AppTab.instagram)
            ZerophoneTab(showSettings: $showSettings, showInstagram: { tab = .instagram })
                .tabItem { Label("Zerophone", systemImage: "circle.slash") }
                .badge(health.anyBroken ? Text("!") : nil)
                .tag(AppTab.zerophone)
        }
        .onReceive(rulesStore.$rules.dropFirst()) { rules in   // de eerste keer doet de store het zelf
            instagram.installScripts(rules)
        }
        .onChange(of: settings.revision) { _, _ in
            instagram.settingsChanged(byClock: settings.lastChangeByClock)
            if settings.lastChangeByClock { instagram.showBanner("De tijd is om. Het staat weer dicht.") }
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
                checkClock()
                if let left = leftAt { instagram.returned(afterSeconds: Date().timeIntervalSince(left)) }
                leftAt = nil
                UsageStore.shared.begin()
            } else {
                if phase == .inactive { instagram.captureSnapshot() }
                if phase == .background { leftAt = Date() }
                UsageStore.shared.end()
            }
        }
        .sheet(item: $question) { section in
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
        question = settings.question()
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

    var body: some View {
        ZStack {
            WebViewContainer(webView: store.webView)
            if let error = store.loadErrorText {
                LoadErrorView(text: error) { store.retry() }
            } else if !store.isReady {
                StartupView(snapshot: store.resumeSnapshot)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.isReady)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                if store.isLoading && store.isReady && store.loadErrorText == nil {
                    ProgressView(value: min(max(store.progress, 0), 1))
                        .progressViewStyle(.linear)
                }
                if let text = store.bannerText {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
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

    var body: some View {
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
    let text: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(text)
                .multilineTextAlignment(.center)
            Button("Opnieuw", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}

/// De WKWebView leeft in de store, zodat hij niet opnieuw laadt als je van tab wisselt.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
