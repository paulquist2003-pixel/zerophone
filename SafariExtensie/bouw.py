#!/usr/bin/env python3
"""Zet de extensie klaar in SafariExtensie/gemaakt.

filter.js en rules.json blijven op één plek staan (Zerophone/Resources) en worden hier niet aangepast,
alleen verpakt: filter.js in een functie, zodat start.js bepaalt wanneer het begint.
"""
import json
import pathlib
import shutil

hier = pathlib.Path(__file__).resolve().parent
bron = hier.parent / "Zerophone" / "Resources"
uit = hier / "gemaakt"
shutil.rmtree(uit, ignore_errors=True)
shutil.copytree(hier / "Extensie", uit)
regels = json.loads((bron / "rules.json").read_text())["platforms"]["instagram"]
(uit / "regels.js").write_text("globalThis.__ZP_RULES = " + json.dumps(regels, ensure_ascii=False) + ";\n")
(uit / "filter-los.js").write_text(
    "globalThis.__ZP_FILTER = function () {\n" + (bron / "filter.js").read_text() + "\n};\n")
print("Klaar:", ", ".join(sorted(p.name for p in uit.iterdir())))
