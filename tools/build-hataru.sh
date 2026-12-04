#!/bin/sh
# Release build of Hataru, with the API keys compiled in at build time.
#
# The keys never live in this repository: they come from
# ~/.hataru/app-keys.env (mode 600) and reach the binary as --dart-define
# values. The release build is obfuscated and its symbols are kept outside the
# APK so a crash can still be decoded.
#
#   tools/build-hataru.sh            # build the current version from pubspec
#
# Expected keys in the env file (each optional):
#   HATARU_TMDB_KEY=...             TMDB v3 key (falls back to the bundled one)
set -eu

HERE="$(cd "$(dirname "$0")/.." && pwd)"
KEYS="${HATARU_APP_KEYS:-$HOME/.hataru/app-keys.env}"
if [ -f "$KEYS" ]; then
  . "$KEYS"
fi

VER="$(sed -n 's/^version: *//p' "$HERE/pubspec.yaml" | cut -d+ -f1)"
cd "$HERE"

set -- --release --target-platform android-arm64 -PnoDiscord \
  --obfuscate --split-debug-info="build/symbols/$VER"
if [ -n "${HATARU_TMDB_KEY:-}" ]; then
  set -- "$@" --dart-define=HATARU_TMDB_KEY="$HATARU_TMDB_KEY"
fi

flutter build apk "$@"
