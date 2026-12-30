#!/bin/bash
# Installeert een vaste, gecontroleerde versie van XcodeGen en maakt het Xcode-project.
# Vast, omdat dezelfde job daarna het certificaat en de API-sleutel gebruikt.
# Bijwerken: versie en SHA-256 van xcodegen.zip (GitHub-release) hieronder aanpassen.
set -euo pipefail
VERSION=2.49.1
SHA=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
DIR="$RUNNER_TEMP/xcodegen-$VERSION"
mkdir -p "$DIR"
curl -fsSL --retry 5 --retry-all-errors -o "$DIR/xcodegen.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA  $DIR/xcodegen.zip" | shasum -a 256 -c -
unzip -oq "$DIR/xcodegen.zip" -d "$DIR"
"$DIR/xcodegen/bin/xcodegen" generate "$@"   # bijvoorbeeld --spec project-slot.yml
