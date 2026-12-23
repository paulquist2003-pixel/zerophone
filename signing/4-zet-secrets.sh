#!/bin/bash
# Stap 4: zet de zeven Apple-secrets in een beveiligde omgeving ("apple") in GitHub.
# Workflows kunnen er daarna alleen bij vanaf main, en pas nadat jij de run hebt goedgekeurd.
# Opnieuw draaien mag. Vereist de GitHub CLI (brew install gh); de eerste keer log je in via je browser.
set -euo pipefail

REPO="paulquist2003-pixel/zerophone"
OUT="$HOME/Zerophone-signing"
NAMES="APPLE_TEAM_ID CERT_P12_BASE64 CERT_PASSWORD PROFILE_BASE64 ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8"

stop() { echo "$1"; exit 1; }

command -v gh >/dev/null || stop "Installeer eerst de GitHub CLI: brew install gh"
gh auth status >/dev/null 2>&1 || gh auth login --web --git-protocol https

for f in CERT_P12_BASE64.txt CERT_PASSWORD.txt PROFILE_BASE64.txt distribution.pem; do
  [ -f "$OUT/$f" ] || stop "Ontbreekt: $OUT/$f. Doe eerst de stappen voor certificaat en profiel."
done

# De workflows op main moeten de omgeving al gebruiken, anders vinden ze de secrets straks niet.
for w in testflight status tester extern-tester; do
  gh api "repos/$REPO/contents/.github/workflows/$w.yml?ref=main" -H "Accept: application/vnd.github.raw" \
    | grep "environment: apple" >/dev/null \
    || stop "$w.yml op main gebruikt de omgeving 'apple' nog niet. Merge eerst de pull request."
done

# Team ID staat in het certificaat (OU). Sleutel: de nieuwste .p8 in Zerophone-signing of Downloads.
TEAM="$(/usr/bin/openssl x509 -in "$OUT/distribution.pem" -noout -subject | sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p')"
[ -n "$TEAM" ] || read -r -p "Team ID (10 tekens): " TEAM
DEFAULT_P8="$(ls -t "$OUT"/AuthKey_*.p8 "$HOME"/Downloads/AuthKey_*.p8 2>/dev/null | head -1 || true)"
read -r -p "Pad naar het .p8-bestand [$DEFAULT_P8]: " P8
P8="${P8:-$DEFAULT_P8}"
P8="${P8/#\~/$HOME}"
[ -f "$P8" ] || stop "Bestand niet gevonden: $P8"
KEYID="$(basename "$P8" .p8)"
KEYID="${KEYID#AuthKey_}"
echo "Issuer ID: App Store Connect > Gebruikers en toegang > Integraties > App Store Connect API."
read -r -p "Issuer ID: " ISSUER
[[ "$ISSUER" =~ ^[0-9a-fA-F-]{36}$ ]] || stop "Dat is geen Issuer ID (36 tekens, met streepjes)."

echo "1/4 Omgeving 'apple' maken: goedkeuring door jou, alleen vanaf main"
MY_ID="$(gh api user --jq .id)"
gh api -X PUT "repos/$REPO/environments/apple" --input - >/dev/null <<JSON
{"prevent_self_review": false,
 "reviewers": [{"type": "User", "id": $MY_ID}],
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
POLICIES="repos/$REPO/environments/apple/deployment-branch-policies"
if ! gh api "$POLICIES" --jq '.branch_policies[].name' | grep -x main >/dev/null; then
  gh api -X POST "$POLICIES" -f name=main >/dev/null
fi

echo "2/4 Secrets in de omgeving zetten"
put() { gh secret set "$1" -R "$REPO" --env apple; }
printf '%s' "$TEAM"   | put APPLE_TEAM_ID
printf '%s' "$KEYID"  | put ASC_KEY_ID
printf '%s' "$ISSUER" | put ASC_ISSUER_ID
put CERT_P12_BASE64 < "$OUT/CERT_P12_BASE64.txt"
put CERT_PASSWORD   < "$OUT/CERT_PASSWORD.txt"
put PROFILE_BASE64  < "$OUT/PROFILE_BASE64.txt"
put ASC_KEY_P8      < "$P8"

echo "3/4 Losse secrets verwijderen die elke branch kon lezen"
IN_ENV="$(gh secret list -R "$REPO" --env apple --json name --jq '.[].name')"
for n in $NAMES; do
  echo "$IN_ENV" | grep -x "$n" >/dev/null || stop "$n staat niet in de omgeving. Er is niets verwijderd."
done
IN_REPO="$(gh secret list -R "$REPO" --json name --jq '.[].name')"
for n in $NAMES; do
  if echo "$IN_REPO" | grep -x "$n" >/dev/null; then gh secret delete "$n" -R "$REPO"; fi
done

echo "4/4 main beschermen: alleen via een pull request, niet overschrijven of verwijderen"
if ! gh api "repos/$REPO/rulesets" --jq '.[].name' | grep -x "main beschermen" >/dev/null; then
  gh api -X POST "repos/$REPO/rulesets" --input - >/dev/null <<'JSON'
{"name": "main beschermen", "target": "branch", "enforcement": "active",
 "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
 "rules": [{"type": "deletion"}, {"type": "non_fast_forward"},
   {"type": "pull_request", "parameters": {"required_approving_review_count": 0,
     "dismiss_stale_reviews_on_push": false, "require_code_owner_review": false,
     "require_last_push_approval": false, "required_review_thread_resolution": false}}]}
JSON
fi

# De API-sleutel uit Downloads halen en bij de andere sleutels bewaren.
if [ "$(dirname "$P8")" != "$OUT" ]; then
  mv "$P8" "$OUT/"
  chmod 600 "$OUT/$(basename "$P8")"
fi

echo
echo "Klaar. Nog één vinkje: zet 'Allow administrators to bypass' uit op"
echo "  https://github.com/$REPO/settings/environments (kies 'apple')"
