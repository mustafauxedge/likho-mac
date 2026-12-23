#!/bin/bash
# Likho — build + package as a macOS .app (personal use, ad-hoc signed).
# Usage:
#   ./build.sh            build Likho.app in this folder
#   ./build.sh --install  build, then copy Likho.app to /Applications
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Likho"
BUNDLE_ID="com.mustafa.likho"
VERSION="1.7"

if ! command -v swift >/dev/null 2>&1; then
  echo "Swift পাওয়া যাচ্ছে না। আগে Xcode Command Line Tools install করুন:"
  echo "  xcode-select --install"
  exit 1
fi

echo "Building $APP_NAME (release)…"
swift build -c release

BIN=".build/release/$APP_NAME"
if [ ! -f "$BIN" ]; then
  echo "Build output পাওয়া যায়নি: $BIN"
  exit 1
fi

APP_DIR="$APP_NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN" "$APP_DIR/Contents/MacOS/$APP_NAME"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>লিখো — Likho</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Personal use</string>
</dict>
</plist>
PLIST

# App icon: build .icns from the iconset. Never fail the install over the icon.
if [ -d "AppIcon.iconset" ] && command -v iconutil >/dev/null 2>&1; then
  if iconutil -c icns AppIcon.iconset -o "$APP_DIR/Contents/Resources/AppIcon.icns" 2>/dev/null; then
    echo "✓ App icon তৈরি"
  else
    echo "Icon বানানো যায়নি — icon ছাড়াই চলবে।"
  fi
fi

# Sign with a real identity if this Mac has one — a stable signature means
# macOS keeps the Accessibility permission across rebuilds. Without one,
# fall back to ad-hoc (permission may need re-granting after each rebuild).
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | grep -oE '"[^"]+"' | head -n 1 | tr -d '"' || true)
if [ -n "$IDENTITY" ]; then
  echo "Signing with: $IDENTITY"
  codesign --force --deep --sign "$IDENTITY" "$APP_DIR"
else
  echo "No signing identity found — ad-hoc signing (Accessibility permission may need re-granting after rebuilds)."
  codesign --force --deep --sign - "$APP_DIR"
fi

echo ""
echo "✓ তৈরি: $(pwd)/$APP_DIR"

if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_DIR" /Applications/
  echo "✓ Install হয়েছে: /Applications/$APP_NAME.app"
  echo ""
  echo "এবার:"
  echo "  1. Finder → Applications → Likho-তে right-click → Open (প্রথমবারই)"
  echo "  2. Accessibility permission চাইলে allow করুন"
  echo "  3. Settings-এ free Gemini key paste করে Save করুন"
else
  echo ""
  echo "Install করতে:"
  echo "  ./build.sh --install"
  echo "অথবা Likho.app টেনে Applications folder-এ রাখুন, তারপর right-click → Open"
fi
