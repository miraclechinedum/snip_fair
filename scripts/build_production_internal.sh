#!/usr/bin/env bash
# Builds the PRODUCTION Android App Bundle and iOS IPA with the live Veris key,
# for internal physical-device testing. Never uploads or submits anything.
#
#   bash scripts/build_production_internal.sh [android|ios|both]   (default: both)
#
# The key is read only from veris.production.local.json (git-ignored):
#   {"VERIS_LICENSE_KEY": "veris_live_..."}
# It is never printed. The build stops if the file is missing, tracked or not
# ignored by git, readable by other users, or does not hold exactly one live
# (veris_live_) key. A sandbox key can never reach a production build.
set -euo pipefail

cd "$(dirname "$0")/.."
KEY_FILE="veris.production.local.json"
TARGET="${1:-both}"

fail() { echo "STOP: $*" >&2; exit 1; }

case "$TARGET" in android|ios|both) ;; *) fail "usage: $0 [android|ios|both]";; esac

[ -f "$KEY_FILE" ] || fail "$KEY_FILE not found. Create it (see README, 'Face verification key')."
git ls-files --error-unmatch "$KEY_FILE" >/dev/null 2>&1 && fail "$KEY_FILE is tracked by git. Remove it from the index first."
git check-ignore -q "$KEY_FILE" || fail "$KEY_FILE is not git-ignored."

# Owner-only permissions (600 or 400).
mode=$(stat -f '%Lp' "$KEY_FILE" 2>/dev/null || stat -c '%a' "$KEY_FILE")
case "$mode" in 600|400) ;; *) fail "$KEY_FILE has mode $mode; run: chmod 600 $KEY_FILE";; esac

# Exactly one string value VERIS_LICENSE_KEY with the live prefix. Prints no part of the key.
python3 -I - "$KEY_FILE" <<'PY' || fail "$KEY_FILE must be {\"VERIS_LICENSE_KEY\": \"veris_live_...\"} (a live key, nothing else)."
import json, re, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(1)
key = data.get("VERIS_LICENSE_KEY") if isinstance(data, dict) else None
ok = (isinstance(data, dict) and set(data) == {"VERIS_LICENSE_KEY"} and isinstance(key, str)
      and key.startswith("veris_live_") and re.fullmatch(r"[A-Za-z0-9_\-]{20,}", key) is not None)
sys.exit(0 if ok else 1)
PY
echo "OK: $KEY_FILE holds one live Veris key (not shown)."

DEFINES="--dart-define-from-file=$KEY_FILE"
COMMON=(--flavor production -t lib/main_production.dart --release)

# Flutter writes dart-defines (base64) into these git-ignored iOS files during a build;
# regenerate them without the key afterwards, even when the build fails.
scrub_ios_config() {
  if grep -q '^DART_DEFINES=' ios/Flutter/Generated.xcconfig 2>/dev/null; then
    flutter build ios --config-only "${COMMON[@]}" >/dev/null 2>&1 || true
  fi
}
trap scrub_ios_config EXIT

if [ "$TARGET" = android ] || [ "$TARGET" = both ]; then
  flutter build appbundle "${COMMON[@]}" "$DEFINES"
  echo "Android: build/app/outputs/bundle/productionRelease/app-production-release.aab"
fi
if [ "$TARGET" = ios ] || [ "$TARGET" = both ]; then
  flutter build ipa "${COMMON[@]}" "$DEFINES"
  echo "iOS: build/ios/ipa/Snipfair.ipa"
fi
echo "Built for internal testing only. Nothing was uploaded."
