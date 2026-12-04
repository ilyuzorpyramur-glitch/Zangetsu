#!/bin/sh
# Release build of Hataru, with the API keys compiled in at build time.
#
# The keys never live in this repository: they come from
# ~/.hataru/app-keys.env (mode 600) and reach the binary as --dart-define
# values. The release build is obfuscated and its symbols are kept outside the
# APK so a crash can still be decoded.
#
#   tools/build-hataru.sh            # phone (arm64) build
#   tools/build-hataru.sh tv         # Android TV build (armeabi-v7a, leanback)
#   tools/build-hataru.sh both       # both, one after the other
#
# The TV build is the same app: TV mode is detected at runtime from the
# device (UI_MODE_TYPE_TELEVISION + leanback) and the manifest already
# carries the LEANBACK_LAUNCHER entry and banner. Only the ABI differs —
# most Android TV boxes are 32-bit ARM.
set -eu

HERE="$(cd "$(dirname "$0")/.." && pwd)"
KEYS="${HATARU_APP_KEYS:-$HOME/.hataru/app-keys.env}"
if [ -f "$KEYS" ]; then
  . "$KEYS"
fi

VER="$(sed -n 's/^version: *//p' "$HERE/pubspec.yaml" | cut -d+ -f1)"
cd "$HERE"

COMMIT="$(git -C "$HERE" rev-parse --short=7 HEAD 2>/dev/null || true)"
DEFINES="--dart-define=HATARU_COMMIT=$COMMIT"
if [ -n "${HATARU_TMDB_KEY:-}" ]; then
  DEFINES="$DEFINES --dart-define=HATARU_TMDB_KEY=$HATARU_TMDB_KEY"
fi

build_phone() {
  # shellcheck disable=SC2086
  flutter build apk --release --target-platform android-arm64 -PnoDiscord \
    --obfuscate --split-debug-info="build/symbols/$VER-phone" \
    --dart-define=HATARU_CHANNEL=phone $DEFINES
  cp build/app/outputs/flutter-apk/app-release.apk "build/Hataru-$VER-phone.apk"
  echo "phone: build/Hataru-$VER-phone.apk"
}

build_tv() {
  # shellcheck disable=SC2086
  flutter build apk --release --target-platform android-arm -PnoDiscord \
    --obfuscate --split-debug-info="build/symbols/$VER-tv" \
    --dart-define=HATARU_CHANNEL=tv $DEFINES
  cp build/app/outputs/flutter-apk/app-release.apk "build/Hataru-$VER-tv.apk"
  echo "tv: build/Hataru-$VER-tv.apk"
}

case "${1:-phone}" in
  phone) build_phone ;;
  tv) build_tv ;;
  both) build_phone; build_tv ;;
  *) echo "usage: $0 [phone|tv|both]" >&2; exit 2 ;;
esac
