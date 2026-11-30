#!/bin/bash
set -euo pipefail

DEMO=/tmp/QingpianDemo
DEMO14=/tmp/QingpianDemo14
TMP_SWIFT=/tmp/qingpian-fixtures.swift
PORTRAIT=/tmp/qingpian-portrait.png
WIDE=/tmp/qingpian-wide.png

rm -rf "$DEMO" "$DEMO14"
mkdir -p "$DEMO" "$DEMO14"

cat > "$TMP_SWIFT" <<'SWIFT'
import AppKit

func writePNG(size: NSSize, to path: String, draw: () -> Void) {
    let image = NSImage(size: size)
    image.lockFocus()
    draw()
    image.unlockFocus()
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: path))
}

writePNG(
    size: NSSize(width: 1179, height: 2556),
    to: "/tmp/qingpian-portrait.png"
) {
    NSColor(calibratedRed: 0.05, green: 0.03, blue: 0.12, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1179, height: 2556)).fill()
    NSColor(calibratedRed: 0.6, green: 0.2, blue: 0.8, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 300, y: 800, width: 600, height: 900)).fill()
}

writePNG(
    size: NSSize(width: 1600, height: 600),
    to: "/tmp/qingpian-wide.png"
) {
    NSColor(calibratedRed: 0.2, green: 0.45, blue: 0.85, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1600, height: 600)).fill()
    NSColor(calibratedRed: 0.95, green: 0.75, blue: 0.2, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 500, y: 120, width: 600, height: 360)).fill()
}
SWIFT

swift "$TMP_SWIFT"

sips -s format heic "$PORTRAIT" --out "$DEMO/海滩.heic" >/dev/null
cp "$DEMO/海滩.heic" "$DEMO/山谷.heic"
cp "$DEMO/海滩.heic" "$DEMO/树林.heic"
cp "$WIDE" "$DEMO/超宽照片.png"

for i in $(seq -w 1 14); do
    cp "$PORTRAIT" "$DEMO14/img_0$i.png"
done

FFMPEG=${FFMPEG:-}
if [[ -z "$FFMPEG" ]]; then
    if command -v ffmpeg >/dev/null 2>&1; then
        FFMPEG=$(command -v ffmpeg)
    elif [[ -x /Applications/BlueStacks.app/Contents/MacOS/ffmpeg ]]; then
        FFMPEG=/Applications/BlueStacks.app/Contents/MacOS/ffmpeg
    else
        echo "ffmpeg not found; set FFMPEG=/path/to/ffmpeg" >&2
        exit 1
    fi
fi

"$FFMPEG" -hide_banner -loglevel error \
    -f lavfi -i "testsrc2=size=720x1280:rate=30:duration=3" \
    -f lavfi -i "anullsrc=r=44100:cl=stereo" \
    -shortest -c:v libx264 -pix_fmt yuv420p -c:a aac -y \
    "$DEMO/功能演示.mov"

echo "fixtures ready: $DEMO, $DEMO14"
