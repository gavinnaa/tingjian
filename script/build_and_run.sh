#!/usr/bin/env bash
set -euo pipefail
MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
APP_NAME="TingJian"
APP_BUNDLE="$ROOT_DIR/dist/听笺.app"
pkill -x "$APP_NAME" >/dev/null 2>&1 || true
swift build
BUILD_DIR="$(swift build --show-bin-path)"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources/Engine"
cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
ENGINE_DIR="$APP_BUNDLE/Contents/Resources/Engine"
clang++ -O2 -std=c++17 -framework Foundation Engine/recognize.mm -o "$ENGINE_DIR/recognize" -Wl,-rpath,@loader_path/Frameworks
clang++ -O2 -std=c++17 -Wno-deprecated-declarations -framework Foundation Engine/setup.mm -o "$ENGINE_DIR/setup"
clang -dynamiclib Engine/helper.c -o "$ENGINE_DIR/helper.dylib"
cp Engine/THIRD-PARTY-LICENSE.txt "$APP_BUNDLE/Contents/Resources/THIRD-PARTY-LICENSE.txt"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"; fi
cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TingJian</string>
<key>CFBundleIdentifier</key><string>local.tingjian.transcriber</string>
<key>CFBundleName</key><string>听笺</string>
<key>CFBundleDisplayName</key><string>听笺</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>听笺使用麦克风录制会议并在本机实时生成字幕，录音不会上传。</string>
<key>NSScreenCaptureUsageDescription</key><string>听笺仅采集电脑播放的会议声音，用于本地字幕和录音，不保存屏幕画面。</string>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Audio Recording</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.audio</string><string>public.movie</string></array>
</dict></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP_BUNDLE"
case "$MODE" in
  run) /usr/bin/open -n "$APP_BUNDLE" ;;
  --build-only) ;;
  --verify|verify) /usr/bin/open -n "$APP_BUNDLE"; sleep 1; pgrep -x "$APP_NAME" >/dev/null ;;
  --debug|debug) lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ;;
  --logs|logs) /usr/bin/open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'process == "TingJian"' ;;
  --telemetry|telemetry) /usr/bin/open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "local.tingjian.transcriber"' ;;
  *) echo 'usage: build_and_run.sh [--build-only|--verify|--debug|--logs|--telemetry]' >&2; exit 2 ;;
esac
