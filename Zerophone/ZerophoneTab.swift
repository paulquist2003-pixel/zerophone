import SwiftUI
import Charts

/// De tab van Zerophone zelf: wat er is tegengehouden, de instellingen (achter de pincode)
/// en de uitleg om terug te lezen.
struct ZerophoneTab: View {
    /// Een geplakte link is geopend: ga naar de tab Instagram.
    var showInstagram: () -> Void = {}
    @ObservedObject private var stats = StatsStore.shared
    @ObservedObject private var usage = UsageStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @ObservedObject private var speed = SpeedStore.shared
    @ObservedObject private var health = HealthStore.shared
    @State private var showSettings = false
    @State private var pasteFailed = false
    @State private var report = ""
    private let feedbackURL = URL(string: "mailto:paulquist2003@gmail.com?subject=Zerophone%20feedback")!

    var body: some View {
        NavigationStack {
            List {
                if health.anyBroken {
                    Section {
                        Label("Het filter herkent Instagram niet goed meer. Waarschijnlijk is de site veranderd en komen er dingen door. Deel de controle onderaan bij Filtercontrole.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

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
                    Text("Kreeg je een Instagram-link in een andere app? Kopieer hem en plak hem hier. Dan opent hij met het filter erop, niet in Safari.")
                }

                Section("Tegengehouden") {
                    StatRow(title: "Vandaag", value: "\(stats.today)")
                    StatRow(title: "Laatste 7 dagen", value: "\(stats.weekTotal)")
                    StatRow(title: "Totaal", value: "\(stats.total)")

                    if stats.weekTotal > 0 {
                        Chart(stats.lastDays(7)) { day in
                            BarMark(x: .value("Dag", day.label), y: .value("Keer", day.count))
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

                Section {
                    StatRow(title: "Vandaag", value: Self.duration(usage.todayMinutes()))
                    StatRow(title: "Gemiddeld per dag (7 dagen)", value: Self.duration(usage.weekAverageMinutes()))
                } header: {
                    Text("Tijd in Zerophone")
                } footer: {
                    Text("Gemeten op dit toestel, terwijl Zerophone open staat. Vergelijk het met wat Schermtijd voor de Instagram-app liet zien.")
                }

                Section {
                    StatRow(title: "Instagram klaar na (laatste start)", value: Self.seconds(speed.lastStartSeconds))
                    StatRow(title: "Waarvan wachten op het eerste antwoord", value: Self.seconds(speed.firstCommitSeconds))
                    StatRow(title: "Mediaan laatste 10 starts", value: Self.seconds(speed.medianStartSeconds))
                    StatRow(title: "Hele pagina geladen vandaag", value: "\(speed.fullLoadsToday())")
                    StatRow(title: "Herstart na achtergrond vandaag", value: "\(speed.restartsToday())")
                } header: {
                    Text("Snelheid")
                } footer: {
                    Text("Voor het testen. Een hele paginalading kost een paar seconden; een herstart betekent dat iOS Instagram uit het geheugen haalde terwijl Zerophone op de achtergrond stond.")
                }

                Section {
                    ForEach(HealthArea.allCases, id: \.self) { area in
                        StatRow(title: area.label, value: health.state(area).label)
                    }
                    ShareLink(item: report) { Label("Deel controle", systemImage: "square.and.arrow.up") }
                        .disabled(report.isEmpty)
                } header: {
                    Text("Filtercontrole")
                } footer: {
                    Text("Zerophone kijkt zelf of het Instagram nog herkent. In de controle staan alleen aantallen, snelheid en versies: geen namen, berichten of foto's.")
                }

                Section {
                    Button {
                        showSettings = true
                    } label: {
                        Label(settings.hasPin ? "Instellingen (met pincode)" : "Instellingen",
                              systemImage: settings.hasPin ? "lock.fill" : "gearshape")
                    }
                }

                Section("Zerophone") {
                    ListBlock(title: "Blijft", items: ZerophoneTexts.keeps, icon: "checkmark.circle.fill", tint: .green)
                    ListBlock(title: "Staat uit", items: ZerophoneTexts.removes, icon: "xmark.circle.fill", tint: .red)
                }
                Section("Eerlijk vooraf") {
                    ForEach(ZerophoneTexts.honest, id: \.self) { item in
                        Label(item.text, systemImage: item.icon)
                    }
                }
                Section("Zet de echte app vast") {
                    ScreenTimeSteps()
                }
                Section {
                    Link("Feedback sturen", destination: feedbackURL)
                }
                Section {
                    Text(ZerophoneTexts.disclaimer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Zerophone")
            .onAppear {
                pasteFailed = false
                Task { report = health.report(page: await WebViewStore.instagram.diagnosis()) }
            }
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsGate()
        }
    }

    private static func seconds(_ value: Double?) -> String {
        guard let value else { return "nog niet gemeten" }
        return String(format: "%.1f s", value).replacingOccurrences(of: ".", with: ",")
    }

    private static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) u \(minutes % 60) min"
    }
}

private struct StatRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}
