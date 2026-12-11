#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

OUT_IPA="${1:-$ROOT_DIR/WQSummary-unsigned.ipa}"

if command -v xcodegen >/dev/null 2>&1; then
  echo "[1/3] Regenerating WQSummary.xcodeproj via XcodeGen..."
  xcodegen generate
elif [ -x /opt/homebrew/bin/xcodegen ]; then
  echo "[1/3] Regenerating WQSummary.xcodeproj via /opt/homebrew/bin/xcodegen..."
  /opt/homebrew/bin/xcodegen generate
else
  echo "[1/3] xcodegen not found, using committed WQSummary.xcodeproj"
fi

echo "[2/3] Building Release iOS app (unsigned)..."
xcodebuild \
  -project "$ROOT_DIR/WQSummary.xcodeproj" \
  -scheme WQSummary \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$ROOT_DIR/build" \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$ROOT_DIR/build/Build/Products/Release-iphoneos/WQSummary.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Error: built app not found at $APP_PATH" >&2
  exit 1
fi

echo "[3/3] Packaging IPA -> $OUT_IPA"
rm -rf "$ROOT_DIR/ipa"
mkdir -p "$ROOT_DIR/ipa/Payload"
cp -R "$APP_PATH" "$ROOT_DIR/ipa/Payload/WQSummary.app"
rm -f "$OUT_IPA"
(cd "$ROOT_DIR/ipa" && zip -qry "$OUT_IPA" Payload)

echo "Done! Built IPA:"
ls -lh "$OUT_IPA"
