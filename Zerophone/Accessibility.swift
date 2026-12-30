import SwiftUI

// Hulpstukken voor grote letters en VoiceOver. "Grote letters" zijn de vijf extra grote maten uit
// Instellingen > Toegankelijkheid > Weergave en tekstgrootte.

/// Bij grote letters alleen de tekst: naast een meegegroeid icoon blijft te weinig breedte over, en
/// de tekst zou onder het icoon doorlopen. De iconen zijn versiering; de tekst zegt alles.
struct AdaptiveLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        if size.isAccessibilitySize {
            configuration.title
        } else {
            Label(configuration)
        }
    }
}

extension LabelStyle where Self == AdaptiveLabelStyle {
    static var adaptive: AdaptiveLabelStyle { AdaptiveLabelStyle() }
}

/// Naast elkaar, en bij grote letters onder elkaar.
struct AdaptiveRow<Content: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat?
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

/// Inhoud in het midden van het scherm; past hij niet (grote letters), dan kun je scrollen.
struct CenteredScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

enum VoiceOver {
    /// Voorlezen wat er verandert zonder dat de gebruiker erop staat. Zonder VoiceOver gebeurt er niets.
    static func say(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
