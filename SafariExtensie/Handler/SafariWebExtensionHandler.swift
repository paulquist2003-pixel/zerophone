import Foundation
import SafariServices

/// Beantwoordt achtergrond.js. Safari start dit los van de app; die hoeft niet open te zijn.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let response = NSExtensionItem()
        if let config = SafariRegels.configJSON() {
            response.userInfo = [SFExtensionMessageKey: ["config": config]]
        }
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
