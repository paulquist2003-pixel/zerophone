import SwiftUI
import Charts

/// De tab van Zerophone zelf. Bovenaan wat je dagelijks nodig hebt; cijfers, uitleg en alles voor
/// het testen staan een tik dieper.
struct ZerophoneTab: View {
    @Binding var showSettings: Bool
    /// Er is iets in Instagram geopend: ga naar die tab.
    var showInstagram: () -> Void = {}
    @ObservedObject private var stats = StatsStore.shared
    @ObservedObject private var usage = UsageStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @ObservedObject private var health = HealthStore.shared
    @State private var pasteFailed = false
    @AppStorage(SetupStep.screenTimeKey) private var screenTimeDone = false
    @AppStorage(SetupStep.pinKey) private var pinDone = false
    private let feedbackURL = URL(string: "mailto:zerophoneapp@proton.me?subject=Zerophone%20feedback")!

    var body: some View {
        NavigationStack {
            List {
                if let area = health.warning {
                    Section {
                        Label {
                            Text(area.problem)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .accessibilityHidden(true)
                        }
                        .labelStyle(.adaptive)
                        NavigationLink("Bekijk en deel de controle") { TroubleshootView() }
                        Button("Verberg deze melding") { health.dismissWarnings() }
                    } header: {
                        Text("Het filter mist misschien iets")
                    } footer: {
                        Text(warningFooter(area))
                    }
                }

                if !screenTimeDone || needsPin {
                    Section("Maak het af") {
                        if !screenTimeDone {
                            NavigationLink { ScreenTimeSetupView() } label: {
                                Label("Zet de echte app vast", systemImage: "hourglass")
                                    .labelStyle(.adaptive)
                            }
                        }
                        if needsPin {
                            NavigationLink { PinIntroView() } label: {
                                Label("Pincode op de instellingen", systemImage: "lock")
                                    .labelStyle(.adaptive)
                            }
                        }
                    }
                }

                Section {
                    StatRow(title: String(localized: "Vandaag"), value: Self.duration(usage.todayMinutes()),
                            spoken: Self.spoken(usage.todayMinutes()))
                    StatRow(title: String(localized: "Gemiddeld per dag (7 dagen)"), value: Self.duration(usage.weekAverageMinutes()),
                            spoken: Self.spoken(usage.weekAverageMinutes()))
                    NavigationLink {
                        StoppedView()
                    } label: {
                        StatRow(title: String(localized: "Vandaag tegengehouden"), value: "\(stats.today)")
                    }
                } header: {
                    Text("Tijd in Zerophone")
                } footer: {
                    Text("Vergelijk het met wat Schermtijd voor de Instagram-app liet zien.")
                }

                Section {
                    Button {
                        showSettings = true
                    } label: {
                        Label(settings.hasPin ? String(localized: "Instellingen (met pincode)") : String(localized: "Instellingen"),
                              systemImage: settings.hasPin ? "lock.fill" : "gearshape")
                            .labelStyle(.adaptive)
                    }
                }

                Section {
                    StartPicker()
                        .disabled(settings.isOn(.messagesOnly))
                    if !settings.isOn(.messagesOnly) {
                        Button("Naar de feed") {
                            WebViewStore.instagram.openFeed()
                            showInstagram()
                        }
                    }
                } footer: {
                    Text(settings.isOn(.messagesOnly)
                         ? String(localized: "Alleen berichten staat aan, dus je begint altijd bij je berichten.")
                         : String(localized: "Geldt bij de volgende start. Berichten ook als je een half uur weg was."))
                }

                ReminderSection()

                Section {
                    PasteButton(payloadType: String.self) { texts in
                        let opened = texts.contains { WebViewStore.instagram.openPasted($0) }
                        pasteFailed = !opened
                        if opened { showInstagram() }
                    }
                    if pasteFailed {
                        Text("Dat is geen Instagram-link.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Link openen")
                } footer: {
                    Text("Kopieer een Instagram-link uit een andere app en plak hem hier. Dan opent hij met het filter erop.")
                }

                Section {
                    NavigationLink("Hulp en uitleg") { HelpView() }
                    NavigationLink("Privacy") { PrivacyView(showInstagram: showInstagram) }
                    NavigationLink("Problemen oplossen") { TroubleshootView() }
                    Link("Feedback sturen", destination: feedbackURL)
                }
            }
            .navigationTitle("Zerophone")
            .onAppear { pasteFailed = false }
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsGate()
        }
    }

    private func warningFooter(_ area: HealthArea) -> String {
        if area == .language || settings.isOn(.messagesOnly) {
            return String(localized: "Zerophone heeft dit zelf gemerkt. Er is niets verstuurd.")
        }
        let advice = String(localized: "Zerophone heeft dit zelf gemerkt; waarschijnlijk is Instagram veranderd. Er is niets verstuurd. Wil je tot een update niets tegenkomen, zet dan in de instellingen Alleen berichten aan.")
        let back = settings.delayHours == 0
            ? String(localized: "Terugzetten kan altijd meteen.")
            : String(localized: "Terugzetten kan tien minuten lang meteen, daarna pas na je bedenktijd van \(settings.delayHours) uur.")
        return advice + " " + back
    }

    private var needsPin: Bool { !pinDone && !settings.hasPin }

    private static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes) min") }
        return String(localized: "\(minutes / 60) u \(minutes % 60) min")
    }

    /// Voluit, want VoiceOver leest "2 u 5 min" als losse letters.
    private static func spoken(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }
}

/// Wat er is tegengehouden, per dag en per onderdeel.
private struct StoppedView: View {
    @ObservedObject private var stats = StatsStore.shared

    var body: some View {
        List {
            Section {
                StatRow(title: String(localized: "Vandaag"), value: "\(stats.today)")
                StatRow(title: String(localized: "Laatste 7 dagen"), value: "\(stats.weekTotal)")
                StatRow(title: String(localized: "Totaal"), value: "\(stats.total)")

                if stats.weekTotal > 0 {
                    Chart(stats.lastDays(7)) { day in
                        BarMark(x: .value("Dag", day.label), y: .value("Keer", day.count))
                            .accessibilityLabel(day.name)
                            .accessibilityValue("\(day.count) keer tegengehouden")
                    }
                    .frame(height: 120)
                    .padding(.vertical, 4)
                }

                ForEach(StopKind.allCases, id: \.self) { kind in
                    let count = stats.perKind[kind.rawValue] ?? 0
                    if count > 0 {
                        StatRow(title: kind.label, value: "\(count)")
                    }
                }
            }
        }
        .navigationTitle("Tegengehouden")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Dezelfde uitleg als bij de eerste start, om terug te lezen.
private struct HelpView: View {
    var body: some View {
        List {
            Section("Zerophone") {
                ListBlock(title: "Blijft", items: ZerophoneTexts.keeps, icon: "checkmark.circle.fill", tint: .green)
                ListBlock(title: "Staat uit", items: ZerophoneTexts.removes, icon: "xmark.circle.fill", tint: .red)
            }
            Section("Goed om te weten") {
                ForEach(ZerophoneTexts.honest, id: \.self) { item in
                    Label(item.text, systemImage: item.icon)
                        .labelStyle(.adaptive)
                }
            }
            Section("Inloggen") {
                LoginHelp()
            }
            Section("Zet de echte app vast") {
                ScreenTimeSteps()
            }
            Section {
                Text(ZerophoneTexts.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Hulp en uitleg")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Wat Zerophone bewaart, en hoe je alles van Instagram van dit toestel haalt.
struct PrivacyView: View {
    static let hideKey = "zerophone.hideInSwitcher"
    var showInstagram: () -> Void = {}
    @AppStorage(PrivacyView.hideKey) private var hideInSwitcher = false
    @State private var confirmClear = false
    @State private var clearing = false

    var body: some View {
        List {
            Section {
                Text("Zerophone heeft geen account, geen server en geen advertenties of trackers. Je instellingen en cijfers blijven op je iPhone. Je wachtwoord typ je op de pagina van Instagram zelf; Zerophone bewaart het niet.")
                Text("Je gebruikt wel de website van Instagram. Daarvoor geldt het privacybeleid van Meta.")
            } header: {
                Text("Wat blijft waar")
            }

            Section {
                Toggle("Verberg in de appwisselaar", isOn: $hideInSwitcher)
            } footer: {
                Text("Dan zijn je berichten niet te lezen als je tussen apps wisselt.")
            }

            Section {
                Button("Uitloggen en gegevens wissen", role: .destructive) { confirmClear = true }
                    .disabled(clearing)
            } footer: {
                Text("Haalt je Instagram-login en alles wat de website heeft opgeslagen van dit toestel. Je instellingen in Zerophone blijven staan. Bij Instagram zelf kan deze sessie nog in je lijst met ingelogde apparaten staan.")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Uitloggen bij Instagram en alle gegevens van de website wissen?",
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Uitloggen en wissen", role: .destructive) {
                clearing = true
                Task {
                    await WebViewStore.instagram.clearWebsiteData()
                    clearing = false
                    showInstagram()
                }
            }
        }
    }
}

/// Snelheid en zelfcontrole: voor het testen en voor als er iets niet werkt.
private struct TroubleshootView: View {
    @ObservedObject private var speed = SpeedStore.shared
    @ObservedObject private var health = HealthStore.shared
    @State private var report = ""

    var body: some View {
        List {
            Section {
                ForEach(HealthArea.allCases, id: \.self) { area in
                    StatRow(title: area.label, value: health.isActive(area) ? health.state(area).label : String(localized: "door jou uitgezet"))
                }
                StatRow(title: String(localized: "Laatst gecontroleerd"), value: Self.moment(health.lastChecked))
                ShareLink(item: report) { Label("Deel controle", systemImage: "square.and.arrow.up").labelStyle(.adaptive) }
                    .disabled(report.isEmpty)
            } header: {
                Text("Filtercontrole")
            } footer: {
                Text("Zerophone kijkt tijdens het gebruik zelf of het filter nog werkt. Een onderdeel telt pas als je er bent geweest. In de controle staan alleen aantallen, snelheid en versies: geen namen, berichten of foto's.")
            }

            Section {
                StatRow(title: String(localized: "Instagram klaar na (laatste start)"), value: Self.seconds(speed.lastStartSeconds))
                StatRow(title: String(localized: "Waarvan wachten op het eerste antwoord"), value: Self.seconds(speed.firstCommitSeconds))
                StatRow(title: String(localized: "Mediaan laatste 10 starts"), value: Self.seconds(speed.medianStartSeconds))
                StatRow(title: String(localized: "Hele pagina geladen vandaag"), value: "\(speed.fullLoadsToday())")
                StatRow(title: String(localized: "Herstart na achtergrond vandaag"), value: "\(speed.restartsToday())")
            } header: {
                Text("Snelheid")
            } footer: {
                Text("Voor het testen. Een hele paginalading kost een paar seconden; een herstart betekent dat iOS Instagram uit het geheugen haalde terwijl Zerophone op de achtergrond stond.")
            }
        }
        .navigationTitle("Problemen oplossen")
        .navigationBarTitleDisplayMode(.inline)
        .task { report = health.report(page: await WebViewStore.instagram.diagnosis()) }
    }

    private static func moment(_ date: Date?) -> String {
        date?.formatted(.relative(presentation: .named)) ?? String(localized: "nog niet")
    }

    private static func seconds(_ value: Double?) -> String {
        value.map(SpeedStore.text) ?? String(localized: "nog niet gemeten")
    }
}

private struct StatRow: View {
    let title: String
    let value: String
    var spoken: String?

    var body: some View {
        // Zet de waarde bij grote letters vanzelf onder de titel, en VoiceOver leest ze samen voor.
        LabeledContent(title) { Text(value).monospacedDigit().accessibilityLabel(spoken ?? value) }
    }
}
