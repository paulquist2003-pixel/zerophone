# Zerophone als Safari-extensie (concept)

Proef van 30 december 2026: hetzelfde filter als in de app, maar dan in Safari. Niet gemerged, niet in
TestFlight, nog nooit op een iPhone gedraaid. De gewone app verandert niet.

## Opzet
- `SafariExtensie/bouw.py` verpakt `Zerophone/Resources/filter.js` en `rules.json`, ongewijzigd, voor de extensie.
- `SafariExtensie/Extensie/start.js` doet wat in de app `WebViewStore.swift` doet: pagina's tegenhouden,
  melding tonen, tellen en instellingen ophalen.
- `SafariExtensie/App` is een kleine app met de bestaande instellingen, bedenktijd en pincode.
- `SafariExtensie/Handler` geeft de geldende regels aan de extensie. App en extensie delen de sleutelhanger.
- `project-safari.yml` is een los project met een eigen bundle-ID.

## Testen
- In Chromium: `python3 SafariExtensie/bouw.py && NODE_PATH=$(npm root -g) node SafariExtensie/proef/chromium.js`
- Op een iPhone-simulator, met de echte Safari: workflow Safari-tests, alleen op deze branch.

## Verschil met de app
- Het verzoek voor een geblokkeerde pagina gaat wel naar de site; de pagina blijft onzichtbaar.
- Safari meldt een paginawissel binnen de site niet; `start.js` kijkt bij elke wijziging en vier keer per seconde.
- Video's in de feed kunnen vanzelf afspelen: een extensie kan die instelling van Safari niet zetten.
- Apple laat extensies niet werken in een website op het beginscherm, en standaard niet in een privévenster.
- "Alleen berichten" kijkt niet of je bent ingelogd; de app doet dat wel.
