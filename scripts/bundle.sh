#!/bin/sh
# Builds the program into a folder that macOS can start.
#   scripts/bundle.sh [OUT_DIR]     (default: .build)
# It is signed for this Mac only (ad hoc), unless SIGN_IDENTITY names a certificate. After each ad hoc build macOS asks
# again for the permissions it was given, because it knows a program by its signature.
set -eu
cd "$(dirname "$0")/.."

# The name stands in one file only.
product() { sed -n "s/.*static let $1 = \"\\(.*\\)\".*/\\1/p" Sources/BrowserCore/Product.swift; }
NAME=$(product name); ID=$(product identifier); COMMAND=$(echo "$NAME" | tr '[:upper:]' '[:lower:]')
[ -n "$NAME" ] && [ -n "$ID" ] || { echo "no name in Product.swift" >&2; exit 1; }

OUT=${1:-.build}
APP="$OUT/$NAME.app"
BIN="$(swift build -c release --show-bin-path)/Browser"
# The helper for items of the administrator goes into the program itself as data. See Sources/Browser/PasswordWindow.swift.
swift build -c release --product AdminHelper
strip -x "$(dirname "$BIN")/AdminHelper" && codesign -f -s - "$(dirname "$BIN")/AdminHelper"
# Linked anew each time, or a changed helper would not get in.
rm -f "$BIN"
swift build -c release --product browser -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __admin -Xlinker "$(dirname "$BIN")/AdminHelper"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$COMMAND"
strip -x "$APP/Contents/MacOS/$COMMAND" 2>/dev/null || true
cp assets/AppIcon.icns LICENSE NOTICE "$APP/Contents/Resources/"
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
why() { echo "<key>NS$1UsageDescription</key><string>$NAME shows the files in this place when you go there.</string>"; }
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>$COMMAND</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.$BUILD</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT licence</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>public.folder</string><string>public.volume</string></array>
    </dict>
  </array>
  $(why DesktopFolder)
  $(why DocumentsFolder)
  $(why DownloadsFolder)
  $(why RemovableVolumes)
  $(why NetworkVolumes)
</dict>
</plist>
EOF
plutil -lint -s "$APP/Contents/Info.plist"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP" 2>/dev/null
codesign --verify "$APP"
echo "$APP"
