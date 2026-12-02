#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/apps/android"
DIST_DIR="$ROOT_DIR/dist"
KEYSTORE_DIR="${HOME}/.cofdeck"
KEYSTORE_PATH="$KEYSTORE_DIR/android-local.keystore"

mkdir -p "$DIST_DIR"

echo "==> Running Android unit tests and building debug + release APKs..."
cd "$ANDROID_DIR"
./gradlew testDebugUnitTest assembleDebug assembleRelease

DEBUG_APK="$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk"
UNSIGNED_RELEASE_APK="$ANDROID_DIR/app/build/outputs/apk/release/app-release-unsigned.apk"

if [[ ! -f "$DEBUG_APK" ]]; then
  echo "ERROR: Debug APK not found at $DEBUG_APK" >&2
  exit 1
fi

cp "$DEBUG_APK" "$DIST_DIR/CofDeck-debug.apk"

# Find apksigner from Android SDK build-tools
SDK_DIR="${ANDROID_HOME:-${HOME}/Library/Android/sdk}"
APKSIGNER="$(find "$SDK_DIR/build-tools" -maxdepth 2 -name apksigner -type f 2>/dev/null | sort -V | tail -n 1 || true)"

if [[ -f "$UNSIGNED_RELEASE_APK" && -n "$APKSIGNER" ]]; then
  mkdir -p "$KEYSTORE_DIR"
  chmod 700 "$KEYSTORE_DIR"
  if [[ ! -f "$KEYSTORE_PATH" ]]; then
    echo "==> Creating local Android signing keystore at $KEYSTORE_PATH..."
    keytool -genkeypair -v \
      -keystore "$KEYSTORE_PATH" \
      -storepass cofdeck-local \
      -keypass cofdeck-local \
      -alias cofdeck \
      -keyalg RSA -keysize 2048 -validity 3650 \
      -dname "CN=CofDeck Local, O=CofDeck, L=Local, C=VN" >/dev/null 2>&1
    chmod 600 "$KEYSTORE_PATH"
  fi
  echo "==> Signing release APK with apksigner..."
  "$APKSIGNER" sign \
    --ks "$KEYSTORE_PATH" \
    --ks-key-alias cofdeck \
    --ks-pass pass:cofdeck-local \
    --key-pass pass:cofdeck-local \
    --out "$DIST_DIR/CofDeck.apk" \
    "$UNSIGNED_RELEASE_APK"
  "$APKSIGNER" verify --print-certs "$DIST_DIR/CofDeck.apk" >/dev/null
else
  echo "==> Copying debug-signed APK as $DIST_DIR/CofDeck.apk..."
  cp "$DEBUG_APK" "$DIST_DIR/CofDeck.apk"
fi

echo "==> Updating $DIST_DIR/SHA256SUMS.txt..."
cd "$DIST_DIR"
: > "$DIST_DIR/SHA256SUMS.txt"
for f in CofDeck.apk CofDeck-debug.apk CofDeck-macOS.zip; do
  if [[ -f "$f" ]]; then
    shasum -a 256 "$f" >> "$DIST_DIR/SHA256SUMS.txt"
  fi
done

echo "==> Done: $DIST_DIR/CofDeck.apk"
