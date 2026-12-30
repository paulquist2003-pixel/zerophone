import ManagedSettings

/// Wat de knoppen op het blokkeerscherm doen. Er is met opzet geen knop om het slot te openen:
/// dat gaat via de bedenktijd in Zerophone.
final class Knop: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        answer(action, completionHandler)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        answer(action, completionHandler)
    }

    private func answer(_ action: ShieldAction, _ done: (ShieldActionResponse) -> Void) {
        if action == .primaryButtonPressed, #available(iOS 26.5, *) {
            LockBox.requestOpen()
            done(.openParentalControlsApp)
        } else {
            done(.close)
        }
    }
}
