import SwiftUI

/// Toont de instellingen, achter de pincode als die is ingesteld. Sluit zodra de app naar
/// de achtergrond gaat, zodat de volgende keer weer om de pincode wordt gevraagd.
struct SettingsGate: View {
    @ObservedObject private var pin = PinStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var unlocked = !ZerophoneSettings.shared.hasPin

    var body: some View {
        Group {
            if unlocked || !settings.hasPin {
                SettingsView()
            } else {
                NavigationStack {
                    PinGateView {
                        unlocked = true
                        // Het scherm wisselt: VoiceOver begint weer bovenaan.
                        UIAccessibility.post(notification: .screenChanged, argument: nil)
                    }
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Sluit") { dismiss() }
                            }
                        }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { dismiss() }
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = ZerophoneSettings.shared
    @ObservedObject private var pin = PinStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showPinSetup = false
    @State private var confirmRemovePin = false
    @State private var confirmResetStats = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(FilterSection.allCases) { section in
                        SectionToggleRow(section: section)
                    }
                } header: {
                    Text("Instagram")
                } footer: {
                    Text("Aan is streng. Met Alleen berichten zie je alleen je inbox, geen feed.")
                }

                Section {
                    Picker("Bedenktijd", selection: Binding(get: { settings.delayHours },
                                                            set: { settings.setDelay($0) })) {
                        ForEach(ZerophoneSettings.delayChoices, id: \.self) { hours in
                            Text(SettingsView.delayLabel(hours)).tag(hours)
                        }
                    }
                    if let pending = settings.pendingDelay {
                        AdaptiveRow {
                            Text(SettingsView.delayStatus(pending.hours, pending.date))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button { settings.cancelPendingDelay() } label: { SmallAction("Annuleer") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Annuleer kortere bedenktijd")
                                .accessibilityInputLabels([Text("Annuleer")])
                        }
                    }
                } header: {
                    Text("Bedenktijd")
                } footer: {
                    Text("Strenger zetten gaat direct. Iets openzetten of je bedenktijd verkorten gaat pas na deze tijd. Net iets strenger gezet? Dan kun je tien minuten lang nog terug.")
                }

                Section {
                    if pin.hasPin {
                        Button("Pincode wijzigen") { showPinSetup = true }
                        Button("Pincode verwijderen", role: .destructive) { confirmRemovePin = true }
                    } else {
                        Button("Pincode instellen") { showPinSetup = true }
                    }
                } header: {
                    Text("Pincode")
                } footer: {
                    Text("Laat de pincode het liefst door iemand anders kiezen. Vergeten? Op het pincodescherm kun je een reset aanvragen. Die duurt minstens 24 uur.")
                }

                Section("Statistieken") {
                    Button("Statistieken wissen", role: .destructive) { confirmResetStats = true }
                }
            }
            // De keuze springt terug tot de bedenktijd om is; VoiceOver hoort anders niet waarom.
            .onChange(of: settings.pendingDelay?.date) { _, date in
                if let date, let pending = settings.pendingDelay {
                    VoiceOver.say(SettingsView.delayStatus(pending.hours, date))
                }
            }
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klaar") { dismiss() }
                }
            }
            .sheet(isPresented: $showPinSetup) {
                PinSetupView { _ in showPinSetup = false }
            }
            .confirmationDialog("Pincode verwijderen?", isPresented: $confirmRemovePin, titleVisibility: .visible) {
                Button("Verwijderen", role: .destructive) { pin.remove() }
            }
            .confirmationDialog("Alle statistieken wissen?", isPresented: $confirmResetStats, titleVisibility: .visible) {
                Button("Wissen", role: .destructive) {
                    StatsStore.shared.reset()
                    UsageStore.shared.reset()
                }
            }
        }
    }
}

extension SettingsView {
    static func delayLabel(_ hours: Int) -> String {
        hours == 0 ? String(localized: "Geen") : String(localized: "\(hours) uur")
    }

    static func delayStatus(_ hours: Int, _ date: Date) -> String {
        String(localized: "Wordt \(delayLabel(hours)) op \(date.formatted(date: .abbreviated, time: .shortened))")
    }
}

/// Kleine tekstknop met een raakvlak van 44 punten hoog, zoals Apple aanraadt.
private struct SmallAction: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.footnote)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Eén schakelaar. Openzetten kan in de wacht staan; dan staat erbij wanneer het ingaat.
private struct SectionToggleRow: View {
    @ObservedObject private var settings = ZerophoneSettings.shared
    let section: FilterSection
    @State private var asking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(section.title, isOn: Binding(get: { settings.isOn(section) },
                                                set: { settings.set(section, $0) }))
            if let until = settings.openUntil(section) {
                Text("Open tot \(until.formatted(date: .omitted, time: .shortened)), daarna vanzelf dicht")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if settings.awaitsAnswer(section) {
                AdaptiveRow {
                    Text("Je bedenktijd is om")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { asking = true } label: { SmallAction("Kies") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Kies of \(section.openName) opengaat")
                        .accessibilityInputLabels([Text("Kies")])
                }
            } else if let date = settings.pendingDate(section) {
                AdaptiveRow {
                    Text(Self.waiting(until: date))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { settings.cancelPending(section) } label: { SmallAction("Annuleer") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Annuleer openzetten van \(section.openName)")
                        .accessibilityInputLabels([Text("Annuleer")])
                }
            }
        }
        // De schakelaar springt terug naar aan; VoiceOver hoort anders niet waarom.
        .onChange(of: settings.pendingDate(section)) { _, date in
            if let date { VoiceOver.say(Self.waiting(until: date)) }
        }
        .sheet(isPresented: $asking) {
            OpenQuestionView(section: section) { asking = false }
        }
    }

    private static func waiting(until date: Date) -> String {
        String(localized: "Nog dicht. Je kunt kiezen vanaf \(date.formatted(date: .abbreviated, time: .shortened))")
    }
}

/// De vraag na de bedenktijd. Dicht houden is de grote knop; tijdelijk openen gaat vanzelf weer dicht.
struct OpenQuestionView: View {
    let section: FilterSection
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("Wil je \(section.openName) nog steeds openzetten?")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Je bedenktijd is om. Kies je nu niets, dan blijft het dicht.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)
                Button { choose(.keepClosed) } label: { Text("Nee, laat dicht").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                Button { choose(.quarter) } label: { Text("15 minuten open").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { choose(.today) } label: { Text("Vandaag open").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { choose(.keepOpen) } label: { SmallAction("Open tot ik het zelf dichtzet") }
                    .controlSize(.regular)
            }
            .controlSize(.large)
            .padding(24)
        }
        .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private func choose(_ choice: OpenChoice) {
        ZerophoneSettings.shared.answer(section, choice)
        onDone()
    }
}
