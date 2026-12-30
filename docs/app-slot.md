# De gewone Instagram-app op slot (concept)

Zerophone blokkeert de officiële Instagram-app via Apples Schermtijd-API. Concept van 30 december
2026: niet gemerged, niet in TestFlight, nog nooit op een iPhone gedraaid.

## Opzet
- `project-slot.yml` is een aparte projectvariant bovenop `project.yml`. De gewone build krijgt geen
  extensies, geen entitlement en geen extra code; alleen `lockApp` in `Settings.swift` bestaat er al.
  Maken: `xcodegen generate --spec project-slot.yml`.
- `Slot/App`: toestemming, app kiezen en het slot (`AppLock`), plus het scherm.
- `Slot/Blokkeerscherm`: tekst en knoppen van het blokkeerscherm (Shield Configuration).
- `Slot/Knop`: "Open Zerophone" (`openParentalControlsApp`, iOS 26.5+; SDK 26.5+ nodig). Daaronder "Sluit".
- `Slot/Klok`: sluit na een tijdelijke opening, ook als de app niet draait (Device Activity Monitor).
- `Slot/Shared/LockBox.swift`: gedeelde opslag in App Group `group.nl.paulquist.zerophone`.
- Aan, uit, bedenktijd en pincode lopen via `ZerophoneSettings` (`FilterSection.lockApp`).

## Keuzes
- Alleen de app, nooit het webadres instagram.com: een webblokkade raakt vermoedelijk ook onze WKWebView.
- Staat het slot aan, dan kan kiezen alleen apps toevoegen; anders is de keuze zelf een omweg.
- Opendoen kan alleen als de instellingen zeker gelezen zijn (`isCertain`); dichtdoen altijd.
- De periode voor de klok begint iets in het verleden: iOS weigert minder dan 15 minuten, en een begin
  van "nu" kan een dag opschuiven (ervaring van anderen, zelf niet getest).
- iOS geeft bij de start soms even `notDetermined`; pas na 3 seconden meldt de app dat het slot stuk is.

## Voor een testbuild
1. Paul vraagt Family Controls (Distribution) aan voor de app en de drie extensies
   (`.blokkeerscherm`, `.knop`, `.klok`). Alleen de Account Holder kan dat.
2. App Group registreren en met Family Controls aanzetten op alle vier de App ID's.
3. Vier App Store-profielen maken. `testflight.yml` kent er nu één: `ExportOptions` en de ondertekening
   moeten per target een profiel krijgen.
4. Op een iPhone testen: blijft Zerophone zelf werken, komen meldingen van Instagram nog binnen, opent de
   knop Zerophone, sluit de klok na 15 minuten, wat gebeurt er na intrekken van de toestemming.

## Bekende grenzen
- Toestemming intrekken of Zerophone verwijderen haalt het slot eraf; Apple staat dat bij volwassenen toe.
- Meldingen van de geblokkeerde app: bronnen spreken elkaar tegen. Reken op geen meldingen.
