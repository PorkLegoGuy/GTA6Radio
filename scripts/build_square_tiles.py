#!/usr/bin/env python3
"""
Builds 26 full-bleed 512x512 1:1 square GTA VI station tiles:
- Crops 6 official Rockstar square tiles directly from /tmp/gta6_official_logos.jpg
- Composites Rockstar's CircoLoco mobile backdrop + transparent CircoLoco wordmark
- Composites the remaining 16 official transparent logos from gtamusic.fun onto
  authentic in-game full-bleed gradient/solid square tile backgrounds
- Renders 3 crisp full-bleed 512x512 square cover tiles for the 3 extra channels
  (The Sniper of La Perle, Drunk Kings, Fuck, Marry, Murder)
"""

import os
import subprocess
from pathlib import Path
from typing import Tuple
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = Path("/Users/m/.gemini/antigravity/scratch/GTA6Radio/GTA6Radio/Resources/StationLogos")
SRC_LOGOS = Path("/tmp/gta-radio-player/public/logos/vi")
OFFICIAL_SHEET = Path("/tmp/gta6_official_logos.jpg")
CIRCOLOCO_BG = Path("/tmp/circoloco_bg.jpg")


def hex_to_rgb(h: str) -> Tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def make_gradient_square(c1: str, c2: str, size: int = 512, diagonal: bool = True) -> Image.Image:
    r1, g1, b1 = hex_to_rgb(c1)
    r2, g2, b2 = hex_to_rgb(c2)
    img = Image.new("RGB", (size, size))
    px = img.load()
    denom = float((size - 1) * (2 if diagonal else 1))
    for y in range(size):
        for x in range(size):
            t = ((x + y) / denom) if diagonal else (y / denom)
            px[x, y] = (
                int(r1 + (r2 - r1) * t),
                int(g1 + (g2 - g1) * t),
                int(b1 + (b2 - b1) * t),
            )
    return img


def composite_logo_on_square(logo_path: Path, bg: Image.Image, max_ratio: float = 0.84) -> Image.Image:
    size = bg.width
    canvas = bg.convert("RGBA")
    logo = Image.open(logo_path).convert("RGBA")
    # Trim transparent margins so scaling is tight and consistent
    bbox = logo.getbbox()
    if bbox:
        logo = logo.crop(bbox)

    target = int(size * max_ratio)
    scale = min(target / max(1, logo.width), target / max(1, logo.height))
    nw = max(1, int(round(logo.width * scale)))
    nh = max(1, int(round(logo.height * scale)))
    logo_resized = logo.resize((nw, nh), Image.Resampling.LANCZOS)

    x = (size - nw) // 2
    y = (size - nh) // 2

    # Subtle shadow for contrast
    alpha = logo_resized.split()[3]
    shadow = Image.new("RGBA", (nw, nh), (0, 0, 0, 110))
    shadow.putalpha(alpha.point(lambda a: int(a * 0.45)))
    shadow_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow_layer.paste(shadow, (x, y + 6))
    shadow_layer = shadow_layer.filter(ImageFilter.GaussianBlur(radius=6))

    canvas = Image.alpha_composite(canvas, shadow_layer)
    canvas.paste(logo_resized, (x, y), logo_resized)
    return canvas.convert("RGB")


def crop_official_grid() -> None:
    if not OFFICIAL_SHEET.exists():
        raise FileNotFoundError(f"Missing {OFFICIAL_SHEET}")

    sheet = Image.open(OFFICIAL_SHEET).convert("RGB")
    w, h = sheet.size
    px = sheet.load()

    def is_gutter_rgb(rgb: Tuple[int, int, int]) -> bool:
        return rgb[0] < 24 and rgb[1] < 22 and rgb[2] < 28

    # Find horizontal & vertical content bands across the 3x2 grid
    col_active = []
    for x in range(w):
        non_g = sum(1 for y in range(0, h, 4) if not is_gutter_rgb(px[x, y]))
        col_active.append(non_g > (h // 4) * 0.20)

    row_active = []
    for y in range(h):
        non_g = sum(1 for x in range(0, w, 4) if not is_gutter_rgb(px[x, y]))
        row_active.append(non_g > (w // 4) * 0.20)

    def intervals(flags):
        res = []
        start = None
        for i, v in enumerate(flags):
            if v and start is None:
                start = i
            elif not v and start is not None:
                if i - start > 80:
                    res.append((start, i))
                start = None
        if start is not None and len(flags) - start > 80:
            res.append((start, len(flags)))
        return res

    xs = intervals(col_active)
    ys = intervals(row_active)
    print("Detected grid X intervals:", xs)
    print("Detected grid Y intervals:", ys)
    assert len(xs) == 3 and len(ys) == 2, f"Expected 3x2 grid, got {len(xs)}x{len(ys)}"

    mapping = [
        [(0, 0, "flash-fm.png"), (1, 0, "cocoteo-fm.png"), (2, 0, "dirty-south-classics.png")],
        [(0, 1, "the-chamber-106-6.png"), (1, 1, "back-country-radio.png"), (2, 1, "afrobank-fm.png")],
    ]
    for row in mapping:
        for cx, cy, out_name in row:
            x0, x1 = xs[cx]
            y0, y1 = ys[cy]
            # Shave 2px anti-aliased edge on all sides for crisp edge-to-edge full-bleed
            tile = sheet.crop((x0 + 2, y0 + 2, x1 - 2, y1 - 2))
            # Force exact 1:1 center square
            side = min(tile.width, tile.height)
            dx = (tile.width - side) // 2
            dy = (tile.height - side) // 2
            tile = tile.crop((dx, dy, dx + side, dy + side)).resize((512, 512), Image.Resampling.LANCZOS)
            tile.save(OUT_DIR / out_name, "PNG")
            print(f"Cropped official tile -> {out_name} (from {x1-x0}x{y1-y0})")


def build_circoloco() -> None:
    logo_path = SRC_LOGOS / "circoloco-records-radio.png"
    if CIRCOLOCO_BG.exists():
        bg = Image.open(CIRCOLOCO_BG).convert("RGB")
        side = min(bg.width, bg.height)
        dx = (bg.width - side) // 2
        dy = (bg.height - side) // 2
        bg = bg.crop((dx, dy, dx + side, dy + side)).resize((512, 512), Image.Resampling.LANCZOS)
    else:
        bg = make_gradient_square("#8A0032", "#1A0510")
    out = composite_logo_on_square(logo_path, bg, max_ratio=0.84)
    out.save(OUT_DIR / "circoloco-records-radio.png", "PNG")
    print("Built square tile -> circoloco-records-radio.png")


def build_remaining_16() -> None:
    tiles = {
        "emotion-98-3": ("#D92344", "#F27127", 0.84),
        "gloriana-blues-radio": ("#E0A324", "#C78816", 0.86),
        "honey-fm": ("#231F1B", "#181512", 0.82),
        "kaleidoscope-fm": ("#6D11FF", "#4A08BA", 0.86),
        "vice-city-fm": ("#0D223A", "#38134A", 0.84),
        "v-rock": ("#1C1618", "#3B1018", 0.84),
        "vcrr": ("#1B1530", "#31205C", 0.84),
        "stockyard-fm": ("#162E38", "#0E1D24", 0.84),
        "worldwide-fm": ("#102238", "#1B3B5C", 0.86),
        "radio-la-ola": ("#008B99", "#005A66", 0.84),
        "radio-on-u": ("#192B1E", "#0F1A12", 0.88),
        "leonida-jazz-radio": ("#14243D", "#0B1526", 0.84),
        "symphony-fm": ("#4A1026", "#260713", 0.86),
        "the-vault-radio": ("#161922", "#252C3B", 0.84),
        "wktt": ("#162447", "#3B1424", 0.84),
        "the-wipe": ("#142E38", "#0C1C24", 0.84),
    }

    for sid, (c1, c2, ratio) in tiles.items():
        logo_path = SRC_LOGOS / f"{sid}.png"
        # Special case: if radio-on-u is already an opaque square artwork, keep it full-bleed!
        raw = Image.open(logo_path).convert("RGBA")
        corner_alpha = raw.getpixel((4, 4))[3]
        if corner_alpha > 240 and abs(raw.width - raw.height) <= 4:
            out = raw.convert("RGB").resize((512, 512), Image.Resampling.LANCZOS)
        else:
            bg = make_gradient_square(c1, c2, 512, diagonal=True)
            out = composite_logo_on_square(logo_path, bg, max_ratio=ratio)
        out.save(OUT_DIR / f"{sid}.png", "PNG")
        print(f"Built square tile -> {sid}.png")


def build_extra_3_squares() -> None:
    swift_code = r'''
import AppKit
import Foundation

struct SquareCover {
    let filename: String
    let bgTop: String
    let bgBottom: String
    let accentHex: String
    let stripeHex: String
    let symbol: String
    let line1: String
    let line2: String
    let line3: String
}

func nsColor(_ hex: String) -> NSColor {
    let c = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var v: UInt64 = 0
    Scanner(string: c).scanHexInt64(&v)
    return NSColor(
        srgbRed: CGFloat((v >> 16) & 0xFF) / 255.0,
        green: CGFloat((v >> 8) & 0xFF) / 255.0,
        blue: CGFloat(v & 0xFF) / 255.0,
        alpha: 1.0
    )
}

let specs = [
    SquareCover(
        filename: "the-sniper-of-la-perle.png",
        bgTop: "#0D2F4F",
        bgBottom: "#C91C32",
        accentHex: "#FFD166",
        stripeHex: "#06D6A0",
        symbol: "scope",
        line1: "THE SNIPER OF",
        line2: "LA PERLE",
        line3: "105.1 FM • KOMPA"
    ),
    SquareCover(
        filename: "drunk-kings.png",
        bgTop: "#2A1C08",
        bgBottom: "#110B03",
        accentHex: "#FF9F1C",
        stripeHex: "#E71D36",
        symbol: "crown.fill",
        line1: "DRUNK",
        line2: "KINGS",
        line3: "PODCAST • LEONIDA"
    ),
    SquareCover(
        filename: "fuck-marry-murder.png",
        bgTop: "#6A041D",
        bgBottom: "#18040A",
        accentHex: "#FF4F7A",
        stripeHex: "#F4F1EA",
        symbol: "flame.fill",
        line1: "FUCK, MARRY,",
        line2: "MURDER",
        line3: "TRUE CRIME PODCAST"
    )
]

let outDir = URL(fileURLWithPath: "/Users/m/.gemini/antigravity/scratch/GTA6Radio/GTA6Radio/Resources/StationLogos")

for s in specs {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 512,
        pixelsHigh: 512,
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

    let rect = NSRect(x: 0, y: 0, width: 512, height: 512)
    let grad = NSGradient(colors: [nsColor(s.bgTop), nsColor(s.bgBottom)])!
    grad.draw(in: rect, angle: -45)

    // Bold diagonal editorial bar
    let bar = NSBezierPath()
    bar.move(to: NSPoint(x: 0, y: 40))
    bar.line(to: NSPoint(x: 512, y: 120))
    bar.line(to: NSPoint(x: 512, y: 146))
    bar.line(to: NSPoint(x: 0, y: 66))
    bar.close()
    nsColor(s.stripeHex).withAlphaComponent(0.85).setFill()
    bar.fill()

    // Subtle top accent bar
    nsColor(s.accentHex).setFill()
    NSRect(x: 0, y: 492, width: 512, height: 20).fill()

    let accent = nsColor(s.accentHex)
    if let sym = NSImage(systemSymbolName: s.symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 130, weight: .black)) {
        let tinted = NSImage(size: sym.size)
        tinted.lockFocus()
        accent.set()
        let r = NSRect(origin: .zero, size: sym.size)
        sym.draw(in: r)
        r.fill(using: .sourceAtop)
        tinted.unlockFocus()
        tinted.draw(in: NSRect(x: (512 - 148) / 2, y: 312, width: 148, height: 148))
    }

    let p = NSMutableParagraphStyle()
    p.alignment = .center

    let a1: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 44, weight: .black),
        .foregroundColor: NSColor(srgbRed: 0.97, green: 0.96, blue: 0.93, alpha: 1.0),
        .paragraphStyle: p
    ]
    let a2: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 66, weight: .black),
        .foregroundColor: accent,
        .paragraphStyle: p
    ]
    let a3: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .bold),
        .foregroundColor: NSColor(srgbRed: 0.97, green: 0.96, blue: 0.93, alpha: 0.92),
        .paragraphStyle: p
    ]

    (s.line1 as NSString).draw(in: NSRect(x: 24, y: 228, width: 464, height: 56), withAttributes: a1)
    (s.line2 as NSString).draw(in: NSRect(x: 20, y: 152, width: 472, height: 78), withAttributes: a2)
    (s.line3 as NSString).draw(in: NSRect(x: 24, y: 42, width: 464, height: 32), withAttributes: a3)

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: outDir.appendingPathComponent(s.filename))
    print("Built extra square tile -> \(s.filename)")
}
'''
    subprocess.run(["swift", "-"], input=swift_code, text=True, check=True)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    crop_official_grid()
    build_circoloco()
    build_remaining_16()
    build_extra_3_squares()

    # Verify all 26 stations are 512x512
    station_pngs = [p for p in sorted(OUT_DIR.glob("*.png")) if p.name != "gta-vi-badge.png"]
    assert len(station_pngs) == 26, f"Expected 26 station PNGs, got {len(station_pngs)}"
    for p in station_pngs:
        im = Image.open(p)
        assert im.size == (512, 512), f"{p.name} size is {im.size}, expected (512, 512)"
    print(f"Verified all {len(station_pngs)} station tiles are 512x512 full-bleed squares!")


if __name__ == "__main__":
    main()
