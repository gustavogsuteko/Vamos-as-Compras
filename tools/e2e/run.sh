#!/usr/bin/env bash
# Compila o harness numa cópia fora do projeto e roda os cenários com os
# emuladores. Uso: tools/e2e/run.sh [pasta-de-trabalho]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
work="${1:-${TMPDIR:-/tmp}/vamos-e2e}"

mkdir -p "$work/app/lib" "$work/tools/e2e"
for d in lib/core lib/data web assets; do
  rm -rf "${work:?}/app/$d"
  cp -r "$repo/$d" "$work/app/$d"
done
cp "$repo"/pubspec.yaml "$repo"/pubspec.lock "$work/app/"
cp "$here/harness_main.dart" "$work/app/lib/main.dart"
cp "$repo"/firebase.json "$repo"/firestore.rules "$repo"/firestore.indexes.json "$work/"
cp "$here"/package.json "$here"/e2e.mjs "$work/tools/e2e/"
if [ -f "$here/package-lock.json" ]; then cp "$here/package-lock.json" "$work/tools/e2e/"; fi

cd "$work/app"
flutter build web --no-web-resources-cdn --no-tree-shake-icons \
  --dart-define=FIREBASE_API_KEY=demo \
  --dart-define=FIREBASE_PROJECT_ID=demo-vamos-as-compras \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=1 \
  --dart-define=FIREBASE_APP_ID_WEB=1:1:web:1 \
  --dart-define=FIREBASE_EMULATOR_HOST=127.0.0.1

cd "$work/tools/e2e"
npm install --no-audit --no-fund
APP_DIR="$work/app/build/web" npm test
