#!/usr/bin/env python3
"""Slice the 3x2 Naives Accountant LINE Sticker sheet into 6 transparent 256x256 WebP stickers.

Usage:
  python3 scripts/slice_line_stickers.py assets/mascot/line_sticker_sheet.jpg assets/mascot/stickers/
"""
import sys
from collections import deque
from pathlib import Path
from PIL import Image

NAMES = [
    ["overview_calm", "cash_alert", "portfolio_grow"],
    ["import_detective", "vault_zen", "quick_log"],
]

def remove_outer_bg(img: Image.Image, tol: int = 34) -> Image.Image:
    rgba = img.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    # Sample corner background color
    br, bg, bb, _ = px[2, 2]
    visited = [[False] * w for _ in range(h)]
    q = deque([(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)])
    for x, y in q:
        visited[y][x] = True

    while q:
        x, y = q.popleft()
        r, g, b, a = px[x, y]
        if abs(r - br) <= tol and abs(g - bg) <= tol and abs(b - bb) <= tol:
            px[x, y] = (0, 0, 0, 0)
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < w and 0 <= ny < h and not visited[ny][nx]:
                    visited[ny][nx] = True
                    q.append((nx, ny))
    return rgba

def main():
    if len(sys.argv) < 3:
        print("Usage: slice_line_stickers.py <sheet_image> <output_dir>")
        sys.exit(1)
    src = Image.open(sys.argv[1]).convert("RGBA")
    out_dir = Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)
    w, h = src.size
    cw, ch = w // 3, h // 2
    for row in range(2):
        for col in range(3):
            cell = src.crop((col * cw, row * ch, (col + 1) * cw, (row + 1) * ch))
            cut = remove_outer_bg(cell)
            bbox = cut.getbbox()
            if bbox:
                cut = cut.crop(bbox)
            # Fit cleanly inside 256x256 square canvas with 8px margin
            cut.thumbnail((240, 240), Image.Resampling.LANCZOS)
            canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
            ox = (256 - cut.width) // 2
            oy = (256 - cut.height) // 2
            canvas.paste(cut, (ox, oy), cut)
            out_path = out_dir / f"{NAMES[row][col]}.webp"
            canvas.save(out_path, format="WEBP", quality=90, method=6)
            print(f"Exported {out_path} ({out_path.stat().st_size / 1024:.1f} KB)")

if __name__ == "__main__":
    main()
