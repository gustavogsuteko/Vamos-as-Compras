#!/bin/sh
# Puts the ML Kit Latin OCR model inside the app. Swift Package Manager cannot
# carry it, and without it the app builds but reading a receipt fails.
# Called by the "ML Kit OCR Models" build phase; downloads once, then reuses.
# Keep VERSION equal to the google-mlkit-swiftpm version pinned by
# google_mlkit_text_recognition, and update SHA256 with it.
set -eu

VERSION=9.0.3
SHA256=c790283599f67708c06fd93de61d96823ce2ad984ad00bfda5922afda0861758
NAME=LatinOCRResources.bundle

CACHE="$SRCROOT/mlkit_models/$VERSION"
DEST="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"

if [ ! -d "$CACHE/$NAME" ]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  curl -fsSL --retry 3 -o "$TMP/model.zip" \
    "https://github.com/d-date/google-mlkit-swiftpm/releases/download/$VERSION/$NAME.zip"
  if ! echo "$SHA256  $TMP/model.zip" | shasum -a 256 -c - >/dev/null; then
    echo "error: o modelo de OCR baixado não confere com o esperado" >&2
    exit 1
  fi
  unzip -q "$TMP/model.zip" -d "$TMP"
  mkdir -p "$CACHE"
  mv "$TMP/$NAME" "$CACHE/$NAME"
fi

mkdir -p "$DEST"
rm -rf "$DEST/$NAME"
cp -R "$CACHE/$NAME" "$DEST/$NAME"
