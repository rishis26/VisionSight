#!/bin/bash
set -euo pipefail

PRODUCT="${1:-VisionSight}"
APP_BUNDLE="${2:-VisionSight.app}"
DMG_FILE="${3:-VisionSight.dmg}"
SIGN_ID="${4:-}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STAGE_DIR="$ROOT_DIR/.build/dmg-stage"
RW_DMG="$ROOT_DIR/.build/${PRODUCT}-rw.dmg"
BG_DIR="$ROOT_DIR/.build/dmg-bg"

rm -rf "$STAGE_DIR" "$BG_DIR" "$RW_DMG" "$ROOT_DIR/$DMG_FILE"
mkdir -p "$STAGE_DIR" "$BG_DIR"

echo "Rendering Retina DMG background..."
cat > "$BG_DIR/render_bg.swift" << 'SWIFT'
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count >= 4 else { exit(1) }
let outDir = args[1]
let iconPath = args[2]
let titleText = args[3]

func renderBackground(scale: CGFloat, outPath: String) {
    let width: CGFloat = 660
    let height: CGFloat = 400
    let pxW = Int(width * scale)
    let pxH = Int(height * scale)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { exit(1) }
    rep.size = NSSize(width: width, height: height)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Light pearlescent gradient canvas
    let cs = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.975, green: 0.985, blue: 1.0, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.935, green: 0.960, blue: 0.992, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.955, green: 0.970, blue: 0.995, alpha: 1.0).cgColor,
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: 0, y: height),
            end: CGPoint(x: width, y: 0),
            options: []
        )
    }

    // Subtle soft atmospheric glow
    let orb1 = [
        NSColor(calibratedRed: 0.72, green: 0.87, blue: 1.0, alpha: 0.24).cgColor,
        NSColor(calibratedRed: 0.72, green: 0.87, blue: 1.0, alpha: 0.0).cgColor,
    ] as CFArray
    if let rg1 = CGGradient(colorsSpace: cs, colors: orb1, locations: [0, 1]) {
        ctx.drawRadialGradient(
            rg1,
            startCenter: CGPoint(x: 90, y: height - 40),
            startRadius: 0,
            endCenter: CGPoint(x: 90, y: height - 40),
            endRadius: 300,
            options: []
        )
    }

    // Top branding centered cleanly
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 20, weight: .bold),
        .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1.0),
    ]
    let titleAttrStr = NSAttributedString(string: titleText, attributes: titleAttrs)
    let badgeSize: CGFloat = 34
    let spacing: CGFloat = 10
    let totalHeaderWidth = badgeSize + spacing + titleAttrStr.size().width
    let badgeX: CGFloat = (width - totalHeaderWidth) / 2.0
    let badgeY: CGFloat = height - 66
    let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeSize, height: badgeSize)
    let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: 9.5, cornerHeight: 9.5, transform: nil)
    ctx.saveGState()
    ctx.addPath(badgePath)
    ctx.clip()
    let tileColors = [
        NSColor(calibratedRed: 0.17, green: 0.20, blue: 0.29, alpha: 0.96).cgColor,
        NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.20, alpha: 1.0).cgColor,
    ] as CFArray
    if let tileGrad = CGGradient(colorsSpace: cs, colors: tileColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            tileGrad,
            start: CGPoint(x: badgeX, y: badgeY + badgeSize),
            end: CGPoint(x: badgeX + badgeSize, y: badgeY),
            options: []
        )
    }
    ctx.restoreGState()

    if let logoImg = NSImage(contentsOfFile: iconPath) {
        let inset: CGFloat = 6.5
        logoImg.draw(
            in: badgeRect.insetBy(dx: inset, dy: inset),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
    }

    titleAttrStr.draw(at: NSPoint(x: badgeX + badgeSize + spacing, y: badgeY + 5))

    let subPara = NSMutableParagraphStyle()
    subPara.alignment = .center
    let subAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: NSColor(calibratedWhite: 0.42, alpha: 1.0),
        .paragraphStyle: subPara,
    ]
    NSAttributedString(
        string: "Drag VisionSight to the Applications folder to install",
        attributes: subAttrs
    ).draw(in: NSRect(x: 40, y: height - 98, width: width - 80, height: 22))

    // Subtle glass drop-zone plates behind left & right icons
    for centerX in [185.0, 475.0] {
        let plateRect = CGRect(x: centerX - 70, y: 98, width: 140, height: 154)
        let platePath = CGPath(roundedRect: plateRect, cornerWidth: 22, cornerHeight: 22, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.55).cgColor)
        ctx.addPath(platePath)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(platePath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Minimal directional arrow between VisionSight.app (185) and Applications (475)
    let arrowY: CGFloat = 186
    let arrowStartX: CGFloat = 285
    let arrowEndX: CGFloat = 375
    ctx.saveGState()
    ctx.setStrokeColor(NSColor(calibratedRed: 0.25, green: 0.45, blue: 0.85, alpha: 0.65).cgColor)
    ctx.setLineWidth(2.4)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: arrowStartX, y: arrowY))
    ctx.addLine(to: CGPoint(x: arrowEndX, y: arrowY))
    ctx.move(to: CGPoint(x: arrowEndX - 10, y: arrowY + 8))
    ctx.addLine(to: CGPoint(x: arrowEndX, y: arrowY))
    ctx.addLine(to: CGPoint(x: arrowEndX - 10, y: arrowY - 8))
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    if let pngData = rep.representation(using: .png, properties: [:]) {
        try? pngData.write(to: URL(fileURLWithPath: outPath))
    }
}

renderBackground(scale: 1.0, outPath: "\(outDir)/bg_1x.png")
renderBackground(scale: 2.0, outPath: "\(outDir)/bg_2x.png")
SWIFT

CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift "$BG_DIR/render_bg.swift" \
    "$BG_DIR" \
    "$ROOT_DIR/Sources/VisionSightApp/Resources/icon.png" \
    "$PRODUCT"

tiffutil -cathidpicheck "$BG_DIR/bg_1x.png" "$BG_DIR/bg_2x.png" -out "$BG_DIR/dmg-bg.tiff"

# Detach any previously mounted volume with the same name
if [ -d "/Volumes/$PRODUCT" ]; then
    hdiutil detach "/Volumes/$PRODUCT" -force -quiet || true
fi

# Stage DMG contents
ditto "$ROOT_DIR/$APP_BUNDLE" "$STAGE_DIR/$APP_BUNDLE"
ln -s /Applications "$STAGE_DIR/Applications"
mkdir -p "$STAGE_DIR/.background"
cp "$BG_DIR/dmg-bg.tiff" "$STAGE_DIR/.background/dmg-bg.tiff"
if [ -f "$ROOT_DIR/assets/icon.icns" ]; then
    cp "$ROOT_DIR/assets/icon.icns" "$STAGE_DIR/.VolumeIcon.icns"
fi

echo "Creating writable HFS+ DMG image..."
hdiutil create -volname "$PRODUCT" -srcfolder "$STAGE_DIR" -ov -format UDRW -fs HFS+ "$RW_DMG" >/dev/null

echo "Customizing Finder DMG layout and volume icon..."
ATTACH_OUT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")
DEVICE=$(echo "$ATTACH_OUT" | awk '/Apple_HFS|Apple_APFS/ {print $1; exit}')
MOUNT_DIR=$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')
DISK_NAME=$(basename "$MOUNT_DIR")

if [ -f "$ROOT_DIR/assets/icon.icns" ]; then
    cp "$ROOT_DIR/assets/icon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
    CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift -e '
    import AppKit
    let args = CommandLine.arguments
    if let img = NSImage(contentsOfFile: args[1]) {
        NSWorkspace.shared.setIcon(img, forFile: args[2], options: [])
    }
    ' "$ROOT_DIR/assets/icon.icns" "$MOUNT_DIR"
    SetFile -a C "$MOUNT_DIR"
    SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns"
fi
SetFile -a V "$MOUNT_DIR/.background"

osascript << APPLESCRIPT
tell application "Finder"
    tell disk "$DISK_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set pathbar visible of container window to false
        set sidebar width of container window to 0
        set the bounds of container window to {240, 180, 900, 580}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:dmg-bg.tiff"
        set position of item "$APP_BUNDLE" of container window to {185, 212}
        set position of item "Applications" of container window to {475, 212}
        delay 1
        set the bounds of container window to {240, 180, 900, 580}
        close
        open
        set the bounds of container window to {240, 180, 900, 580}
        update without registering applications
        delay 2
    end tell
end tell
APPLESCRIPT

sync
hdiutil detach "$DEVICE" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet

echo "Compressing final $DMG_FILE..."
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$ROOT_DIR/$DMG_FILE" >/dev/null

if [ -f "$ROOT_DIR/assets/icon.icns" ]; then
    CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift -e '
    import AppKit
    let args = CommandLine.arguments
    if let img = NSImage(contentsOfFile: args[1]) {
        NSWorkspace.shared.setIcon(img, forFile: args[2], options: [])
    }
    ' "$ROOT_DIR/assets/icon.icns" "$ROOT_DIR/$DMG_FILE"
fi

if [ -n "$SIGN_ID" ]; then
    echo "Signing $DMG_FILE with $SIGN_ID..."
    codesign --force --sign "$SIGN_ID" "$ROOT_DIR/$DMG_FILE"
fi

rm -rf "$STAGE_DIR" "$BG_DIR" "$RW_DMG"
echo "Created $DMG_FILE successfully."
