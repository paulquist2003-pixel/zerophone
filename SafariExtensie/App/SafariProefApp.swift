import SafariServices
import SwiftUI

/// Proefapp: de instellingen van Zerophone (bedenktijd en pincode) zonder eigen browser. Het filter zit
/// in de Safari-extensie.
@main
struct SafariProefApp: App {
    var body: some Scene {
        WindowGroup { StartView() }
    }
}

struct StartView: View {
    static let extensionID = "nl.paulquist.zerophone.safariproef.extensie"

    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var settings = ZerophoneSettings.shared
    @State private var status = "Nog niet bekend"
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Extensie in Safari", value: status)
                    Button("Zet aan in Safari") { openSafariSettings() }
                } footer: {
                    Text("Zet Zerophone aan en kies bij instagram.com voor Sta toe.")
                }
                Section {
                    Button("Open Instagram in Safari") {
                        // Een gewone link zou de Instagram-app openen als die er staat. Dit adres is niet
                        // door Apple beschreven; alleen voor deze proef.
                        UIApplication.shared.open(URL(string: "x-safari-https://www.instagram.com/")!)
                    }
                    Button("Instellingen") { showSettings = true }
                }
            }
            .navigationTitle("Zerophone")
        }
        .sheet(isPresented: $showSettings) { SettingsGate() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            settings.applyDue()
            checkStatus()
        }
    }

    private func checkStatus() {
        guard #available(iOS 26.2, *) else {
            status = "Niet te zien op deze iOS-versie"
            return
        }
        SFSafariExtensionManager.getStateOfExtension(withIdentifier: Self.extensionID) { state, error in
            let text = state.map { $0.isEnabled ? "Aan" : "Uit" } ?? "Onbekend (\(error?.localizedDescription ?? "geen fout"))"
            Task { @MainActor in status = text }
        }
    }

    private func openSafariSettings() {
        if #available(iOS 26.2, *) {
            SFSafariSettings.openExtensionsSettings(forIdentifiers: [Self.extensionID]) { error in
                if let error { status = "Fout: \(error.localizedDescription)" }
            }
        } else if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
