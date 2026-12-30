import FamilyControls
import SwiftUI

/// De gewone Instagram-app op slot zetten: toestemming, app kiezen, dichtdoen.
struct AppLockView: View {
    @ObservedObject private var lock = AppLock.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @AppStorage(SetupStep.screenTimeKey) private var setupDone = false
    @State private var picking = false
    @State private var selection = FamilyActivitySelection()

    private var isOn: Bool { settings.isOn(.lockApp) }

    var body: some View {
        List {
            if isOn && !lock.needsRepair {
                Section {
                    Label("De gewone Instagram-app staat op slot", systemImage: "lock.fill")
                    chosenApps
                    Button("App toevoegen") { pick() }
                        .disabled(!lock.allowed)
                } footer: {
                    Text("Openzetten doe je in de instellingen van Zerophone. Dat kan pas na je bedenktijd. Gaat Instagram toch open? Voeg de app dan opnieuw toe.")
                }
            } else {
                steps
            }
            if let problem = lock.problem {
                Section { Label(problem, systemImage: "exclamationmark.triangle") }
            }
            Section("Goed om te weten") {
                Label("Je krijgt dan waarschijnlijk geen meldingen meer van de Instagram-app.", systemImage: "bell.slash")
                Label("Instagram blijft gewoon op je iPhone staan. Je foto's en concepten raak je niet kwijt.", systemImage: "iphone")
                Label("In Safari kun je instagram.com nog wel openen.", systemImage: "safari")
                Label("Zerophone ziet niet welke app je kiest. iOS geeft alleen een code door.", systemImage: "hand.raised")
                Label("Je kunt de toestemming altijd intrekken in de Instellingen van je iPhone. Dan is het slot er meteen af.", systemImage: "gearshape")
            }
        }
        .navigationTitle("Instagram op slot")
        .navigationBarTitleDisplayMode(.inline)
        .familyActivityPicker(headerText: "Kies alleen de app Instagram", isPresented: $picking, selection: $selection)
        .onChange(of: picking) { _, open in
            if !open { lock.choose(selection) }
        }
    }

    @ViewBuilder private var steps: some View {
        Section {
            if lock.needsRepair {
                Label("Het slot werkt niet meer. iOS geeft Zerophone geen toestemming, of kent je keuze niet meer. Loop de stappen opnieuw door.",
                      systemImage: "exclamationmark.triangle.fill")
            } else {
                Text("Tik je straks uit gewoonte op Instagram, dan zie je een blokkeerscherm met een knop naar Zerophone.")
            }
        }
        Section("1. Toestemming") {
            if lock.allowed {
                Label("Zerophone mag Schermtijd gebruiken", systemImage: "checkmark.circle.fill")
            } else {
                Button("Geef toestemming") { Task { await lock.requestAccess() } }
            }
        }
        Section("2. Kies Instagram") {
            chosenApps
            Button(lock.hasChoice ? "Kies opnieuw" : "Kies de app") { pick() }
                .disabled(!lock.allowed)
        }
        if !isOn {
            Section {
                Button("Zet op slot") {
                    settings.set(.lockApp, true)
                    setupDone = true
                }
                .disabled(!lock.allowed || !lock.hasChoice)
            } header: {
                Text("3. Op slot")
            } footer: {
                Text("Log eerst in Zerophone in bij Instagram. Bevalt het niet, dan kun je tien minuten lang direct terug. Daarna geldt je bedenktijd.")
            }
        }
    }

    private func pick() {
        selection = FamilyActivitySelection()
        picking = true
    }

    @ViewBuilder private var chosenApps: some View {
        // iOS tekent zelf de naam en het icoon; Zerophone krijgt die niet te zien.
        ForEach(Array(lock.tokens), id: \.self) { Label($0) }
    }
}

/// Waarschuwing bovenaan de tab Zerophone als het slot niet meer werkt.
struct AppLockWarning: View {
    @ObservedObject private var lock = AppLock.shared
    @ObservedObject private var settings = ZerophoneSettings.shared

    var body: some View {
        if settings.isOn(.lockApp) && lock.needsRepair {
            Section {
                NavigationLink { AppLockView() } label: {
                    Label("Het slot op de Instagram-app werkt niet meer", systemImage: "lock.open")
                }
            }
        }
    }
}
