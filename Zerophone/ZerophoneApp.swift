import SwiftUI

@main
struct ZerophoneApp: App {
    @State private var windowReady = false

    init() {
        // Wat in de wacht stond toepassen, zodat de pagina niet direct na de start nog eens laadt.
        ZerophoneSettings.shared.applyDue()
        ReminderStore.shared.start()   // vóór het einde van de start, anders mist een tik op een herinnering
        // Hier NOOIT de webview maken (WebViewStore.instagram): dit draait voordat UIApplication
        // bestaat. De aanraakverwerking van zo'n te vroeg gemaakte webview is dan niet bij UIKit
        // bekend en de app crasht bij de eerste tik (-[UIGestureRecognizer _delayTouch:forEvent:],
        // build 10 op iOS 27).
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if windowReady {
                    ContentView()
                        .task { await RulesStore.shared.refresh() }
                } else {
                    Color(.systemBackground)   // één beeldje, tot het venster er staat
                }
            }
            .onAppear {
                guard !windowReady else { return }
                SpeedStore.launchedAt = Date()   // niet in init: iOS start de app soms ruim van tevoren
                WebViewStore.instagram.loadIfNeeded()   // nu pas maken, en meteen laden
                windowReady = true
            }
        }
    }
}
