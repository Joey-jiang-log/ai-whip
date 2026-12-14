#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NATIVE_ONLY=0
OUT_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --native)
      NATIVE_ONLY=1
      shift
      ;;
    *)
      OUT_DIR="$1"
      shift
      ;;
  esac
done

OUT_DIR="${OUT_DIR:-$ROOT/dist}"
APP_NAME="催AI"
APP="$OUT_DIR/${APP_NAME}.app"
MIN_MACOS="13.0"

if [[ "$NATIVE_ONLY" -eq 1 ]]; then
  if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" -eq 1 ]]; then
    ARCHS=(arm64)
  else
    ARCHS=("$(uname -m)")
  fi
else
  ARCHS=(arm64 x86_64)
fi

WORK_DIR="$(mktemp -d /tmp/ai-whip-build.XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p /tmp/swift-module-cache "$OUT_DIR"

echo "==> Generating AppIcon.icns..."
swiftc -O \
  -module-cache-path /tmp/swift-module-cache \
  -framework AppKit -framework CoreGraphics \
  "$ROOT/Resources/generate_icon.swift" \
  -o "$WORK_DIR/generate_icon"

"$WORK_DIR/generate_icon" "$WORK_DIR/AppIcon.iconset"
/usr/bin/iconutil -c icns "$WORK_DIR/AppIcon.iconset" -o "$WORK_DIR/AppIcon.icns"

echo "==> Compiling Swift binary (${ARCHS[*]}) for macOS ${MIN_MACOS}+..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

SLICES=()
for arch in "${ARCHS[@]}"; do
  swiftc -O -parse-as-library \
    -target "${arch}-apple-macos${MIN_MACOS}" \
    -module-cache-path /tmp/swift-module-cache \
    -framework AppKit \
    -framework SwiftUI \
    -framework Carbon \
    -framework CoreGraphics \
    -framework QuartzCore \
    -framework ApplicationServices \
    -framework ServiceManagement \
    "$ROOT/Sources/Models.swift" \
    "$ROOT/Sources/RewriteEngine.swift" \
    "$ROOT/Sources/LLMRewriter.swift" \
    "$ROOT/Sources/HotkeyManager.swift" \
    "$ROOT/Sources/TextBridge.swift" \
    "$ROOT/Sources/HudOverlay.swift" \
    "$ROOT/Sources/DynamicIslandOverlay.swift" \
    "$ROOT/Sources/ImpactOverlay.swift" \
    "$ROOT/Sources/SoundFX.swift" \
    "$ROOT/Sources/PopoverView.swift" \
    "$ROOT/Sources/AppDelegate.swift" \
    -o "$WORK_DIR/${APP_NAME}-${arch}"
  SLICES+=("$WORK_DIR/${APP_NAME}-${arch}")
done

BIN="$APP/Contents/MacOS/${APP_NAME}"
if [[ "${#SLICES[@]}" -eq 1 ]]; then
  cp "${SLICES[0]}" "$BIN"
  chmod +x "$BIN"
else
  lipo -create "${SLICES[@]}" -output "$BIN"
fi
cp "$WORK_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

for arch in "${ARCHS[@]}"; do
  MINOS="$(vtool -arch "$arch" -show-build "$BIN" | awk '$1 == "minos" { print $2 }')"
  if [[ -z "$MINOS" || "$(printf '%s\n' "$MINOS" "$MIN_MACOS" | sort -V | tail -1)" != "$MIN_MACOS" ]]; then
    echo "error: ${APP_NAME} ($arch) needs macOS ${MINOS:-unknown}, expected <= ${MIN_MACOS}" >&2
    exit 1
  fi
done

cat > "$APP/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleExecutable</key><string>${APP_NAME}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>com.aiwhip.desktop</string>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Built standalone app:"
lipo -info "$BIN"
du -sh "$APP"
echo "    $APP"
