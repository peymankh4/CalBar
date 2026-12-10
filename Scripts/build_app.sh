#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CalBar"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
INSTALL=false
UNIVERSAL=false
APP_VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install)
      INSTALL=true
      shift
      ;;
    --universal)
      UNIVERSAL=true
      shift
      ;;
    --version)
      APP_VERSION="${2#v}"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

echo "Building $APP_NAME (release)..."
cd "$ROOT_DIR"
if [[ "$UNIVERSAL" == "true" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Built binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -n "$APP_VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_BUNDLE/Contents/Info.plist"
fi
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

# Generate crisp AppIcon.icns
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let pad = s * 0.08
    let rect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.22
    let clip = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    clip.addClip()

    // Background card
    NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1.0).setFill()
    rect.fill()

    // Red Notion-style top bar
    let headerHeight = rect.height * 0.28
    let headerRect = NSRect(x: rect.minX, y: rect.maxY - headerHeight, width: rect.width, height: headerHeight)
    NSColor(srgbRed: 0.92, green: 0.32, blue: 0.30, alpha: 1.0).setFill()
    headerRect.fill()

    // Subtle border
    NSColor(white: 1.0, alpha: 0.14).setStroke()
    clip.lineWidth = max(1, s * 0.015)
    clip.stroke()

    // Clean agenda bars in the lower area
    let barColors: [NSColor] = [
        NSColor(srgbRed: 0.25, green: 0.55, blue: 0.98, alpha: 1.0),
        NSColor(srgbRed: 0.16, green: 0.72, blue: 0.48, alpha: 1.0),
        NSColor(srgbRed: 0.62, green: 0.44, blue: 0.96, alpha: 1.0)
    ]
    let contentTop = rect.maxY - headerHeight - rect.height * 0.10
    let rowH = rect.height * 0.14
    let gap = rect.height * 0.065
    let leftX = rect.minX + rect.width * 0.14
    let barW = rect.width * 0.06
    let widths: [CGFloat] = [0.62, 0.48, 0.55]

    for i in 0..<3 {
        let y = contentTop - CGFloat(i + 1) * rowH - CGFloat(i) * gap
        let dotRect = NSRect(x: leftX, y: y, width: barW, height: rowH)
        barColors[i].setFill()
        NSBezierPath(roundedRect: dotRect, xRadius: barW * 0.45, yRadius: barW * 0.45).fill()

        let lineRect = NSRect(x: leftX + barW + rect.width * 0.06, y: y + rowH * 0.15, width: rect.width * widths[i], height: rowH * 0.7)
        NSColor(white: 1.0, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: lineRect, xRadius: lineRect.height * 0.4, yRadius: lineRect.height * 0.4).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
    }
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ENTITLEMENTS_PATH="$ROOT_DIR/Resources/CalBar.entitlements"
echo "Signing $APP_BUNDLE (Hardened Runtime, identity: $SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --options runtime --entitlements "$ENTITLEMENTS_PATH" --sign - "$APP_BUNDLE"
else
  codesign --force --deep --timestamp --options runtime --entitlements "$ENTITLEMENTS_PATH" --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

if [[ "$INSTALL" == "true" ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "$HOME/Applications/$APP_NAME.app"
  echo "Installed to $HOME/Applications/$APP_NAME.app"
fi

echo "Done: $APP_BUNDLE"
