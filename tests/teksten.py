#!/usr/bin/env python3
"""Controleert of elke tekst in de app een Nederlandse en een Engelse versie heeft.
Gebruik: python3 tests/teksten.py     Geeft 1 terug als er iets niet klopt.

De Nederlandse tekst in de Swift-code (en in rules.json) is de sleutel in Zerophone/Localizable.xcstrings.
De controle leest de code als platte tekst: liever een melding te veel dan een vergeten vertaling."""
import json, pathlib, re, sys

REPO = pathlib.Path(__file__).resolve().parent.parent
APP = REPO / 'Zerophone'
PLEK = re.compile(r'%(?:\d+\$)?(@|lld)')
# Hierin zoekt SwiftUI of Foundation een letterlijke tekst zelf op in de catalogus.
VERTAALT = re.compile(r'(?:String\(localized: |localizedUserNotificationString\( ?forKey: |\b(?:Text|Button|Label|Section|Toggle|Picker|Link|NavigationLink|DatePicker|SmallAction|choice|PageTitle|ListBlock)\((?:title: |text: )?'
                      r'|\.(?:navigationTitle|confirmationDialog|accessibilityLabel|accessibilityValue|accessibilityHint|value)\()$')
# Namen, techniek, en tekst van Snapchat dat niet geladen wordt.
NEGEER = {'Zerophone', 'Instagram', 'Snapchat', 'Facebook', 'Spotlight en Discover staan uit', 'camera', 'null'}
TECHNIEK = re.compile(r'Mozilla|Mobile/15E148|hasPrefix|hasSuffix|fatalError|assertionFailure|print\(|NSLog|window\.|document\.|UserDefaults|forInfoDictionaryKey')


def literals(src):
    """Letterlijke teksten met \\(...) als %; commentaar en teksten over meer regels tellen niet mee."""
    uit, i = [], 0
    while i < len(src):
        if src.startswith('"""', i): i = src.index('"""', i + 3) + 3; continue
        if src.startswith('//', i): i = (src + '\n').index('\n', i); continue
        if src.startswith('/*', i): i = src.index('*/', i) + 2; continue
        if src[i] != '"': i += 1; continue
        begin, i, s, binnen = i, i + 1, '', []
        while src[i] != '"':
            if src.startswith('\\(', i):
                diep, j = 1, i + 2
                while diep: diep += {'(': 1, ')': -1}.get(src[j], 0); j += 1
                binnen.append((src[i + 2:j - 1], i + 2)); s += '%'; i = j
            elif src[i] == '\\': s += {'n': '\n'}.get(src[i + 1], src[i + 1]); i += 2
            else: s += src[i]; i += 1
        i += 1
        uit.append((s, begin))
        for stuk, plek in binnen: uit += [(t, plek + p) for t, p in literals(stuk)]
    return uit


def waarden(vertaling):
    if 'stringUnit' in vertaling: return [vertaling['stringUnit']['value']]
    return [v['stringUnit']['value'] for v in vertaling['variations']['plural'].values()]


fouten = []
catalogus = json.loads((APP / 'Localizable.xcstrings').read_text('utf-8'))['strings']
for bestand in ('Localizable.xcstrings', 'InfoPlist.xcstrings'):
    for sleutel, rij in json.loads((APP / bestand).read_text('utf-8'))['strings'].items():
        for taal in ('nl', 'en'):
            teksten = waarden(rij['localizations'][taal]) if taal in rij.get('localizations', {}) else []
            if not teksten or not all(teksten): fouten.append(f'{bestand}: geen {taal} bij {sleutel!r}')
            for t in teksten:
                if bestand[0] == 'L' and sorted(PLEK.findall(t)) != sorted(PLEK.findall(sleutel)):
                    fouten.append(f'{bestand}: andere invulplekken in {taal} bij {sleutel!r}')

bekend = {PLEK.sub('%', k): k for k in catalogus}
gebruikt = set()
for pad in sorted(APP.glob('*.swift')):
    src = pad.read_text('utf-8')
    for s, pos in literals(src):
        if s in NEGEER or not re.search(r'[A-Za-zÀ-ÿ]{2}', s) and s not in bekend: continue
        regel = src[src.rfind('\n', 0, pos) + 1:src.find('\n', pos)]
        waar = f'{pad.relative_to(REPO)}:{src.count(chr(10), 0, pos) + 1}'
        ervoor = re.sub(r'\s+', ' ', src[max(0, pos - 160):pos])
        vertaald = bool(VERTAALT.search(ervoor))
        if s in bekend and vertaald: gebruikt.add(s); continue
        if vertaald and s != '%': fouten.append(f'{waar}: geen vertaling voor {s!r}'); continue
        if s in bekend: gebruikt.add(s); fouten.append(f'{waar}: wordt niet vertaald, gebruik String(localized:): {s!r}'); continue
        if ' ' in s and not TECHNIEK.search(regel): fouten.append(f'{waar}: geen vertaling voor {s!r}')

regels = json.loads((APP / 'Resources/rules.json').read_text('utf-8'))['platforms']['instagram']
for s in (regels['feedFilter']['endText'], regels['followGate']['message']):
    gebruikt.add(s)
    if s not in bekend: fouten.append(f'rules.json: geen vertaling voor {s!r}')
fouten += [f'Localizable.xcstrings: niet meer in de code: {bekend[s]!r}' for s in sorted(set(bekend) - gebruikt)]

print('\n'.join(fouten) or f'{len(catalogus)} teksten, allemaal in het Nederlands en het Engels')
sys.exit(bool(fouten))
