#!/usr/bin/env python3
"""Zet de kern van crashlogs en verkleinde schermafdrukken van de App-tests in het log.

De simulator is niet ingelogd; er staan geen persoonlijke gegevens in. Nodig omdat een
Claude-sessie de artifacts van GitHub niet kan downloaden, maar het log wel kan lezen.
"""
import base64, glob, json, os, subprocess, sys

folder = sys.argv[1]


def frames(images, items):
    for f in (items or [])[:30]:
        i = f.get("imageIndex", -1)
        name = images[i].get("name", "?") if 0 <= i < len(images) else "?"
        print(f"    {name}  {f.get('symbol', hex(f.get('imageOffset', 0)))}")


crashes = glob.glob(folder + "/*.ips") + glob.glob(
    os.path.expanduser("~/Library/Logs/DiagnosticReports/Zerophone*.ips"))
for path in crashes:
    print("CRASHLOG", os.path.basename(path))
    try:
        d = json.loads(open(path).read().split("\n", 1)[1])
    except (ValueError, IndexError) as e:
        print("  niet leesbaar:", e)
        continue
    images = d.get("usedImages", [])
    for key in ("exception", "termination", "asi", "exceptionReason"):
        if d.get(key):
            print(" ", key, json.dumps(d[key])[:1500])
    print("  lastExceptionBacktrace")
    frames(images, d.get("lastExceptionBacktrace"))
    for t in d.get("threads", []):
        if t.get("triggered"):
            print("  gecrashte thread", t.get("queue") or t.get("name"))
            frames(images, t.get("frames"))

# Een test die over de tijd gaat, krijgt van Xcode een spindump: waar hing de hoofdthread?
for path in glob.glob(folder + "/*"):
    if path.endswith((".ips", ".png", ".jpg", ".jpeg", ".heic", ".json")):
        continue
    text = open(path, errors="replace").read()
    print("BIJLAGE", os.path.basename(path), len(text), "tekens")
    start = text.find("Zerophone [")
    main = text.find("com.apple.main-thread", start)
    if start >= 0 and main >= 0:
        for line in text[main - 60:].splitlines()[:110]:
            print("    " + line[:200])

try:
    manifest = json.load(open(folder + "/manifest.json"))
except OSError:
    manifest = []
for test in manifest:
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "")
        src = os.path.join(folder, a.get("exportedFileName", ""))
        if not name[:1].isdigit() or not src.lower().endswith((".png", ".jpg", ".jpeg", ".heic")):
            continue
        out = src + ".klein.jpg"
        subprocess.run(["sips", "-Z", "900", "-s", "format", "jpeg", "-s", "formatOptions", "50",
                        src, "--out", out], capture_output=True, check=False)
        if os.path.exists(out):
            print(f"SCHERM {name.split('_')[0]} " + base64.b64encode(open(out, "rb").read()).decode())
            os.remove(out)
