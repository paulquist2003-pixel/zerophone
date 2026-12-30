import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Het scherm dat iOS over de gewone Instagram-app zet. iOS tekent het; alleen tekst, kleur,
/// plaatje en twee knoppen zijn te kiezen.
final class Blokkeerscherm: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        Self.make(name: application.localizedDisplayName)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        Self.make(name: application.localizedDisplayName)
    }

    private static func make(name: String?) -> ShieldConfiguration {
        // Pas vanaf iOS 26.5 mag een blokkeerscherm de eigen app openen.
        var opensApp = false
        if #available(iOS 26.5, *) { opensApp = true }
        return ShieldConfiguration(
            backgroundBlurStyle: .systemThickMaterial,
            backgroundColor: .systemBackground,
            icon: UIImage(systemName: "circle.slash"),
            title: .init(text: "\(name ?? "Deze app") staat op slot", color: .label),
            subtitle: .init(text: opensApp
                            ? "Dat heb je zelf gekozen. Je berichten en je vrienden vind je in Zerophone."
                            : "Dat heb je zelf gekozen. Open Zerophone op je beginscherm voor je berichten en je vrienden.",
                            color: .secondaryLabel),
            primaryButtonLabel: .init(text: opensApp ? "Open Zerophone" : "Sluit", color: .white),
            primaryButtonBackgroundColor: .systemBlue,
            secondaryButtonLabel: opensApp ? .init(text: "Niet nu", color: .systemBlue) : nil)
    }
}
