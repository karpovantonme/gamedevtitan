#!/usr/bin/env python3
"""Generate the 4x4 tileable scanline overlay for the `dawn` era CRT skin.

Output: dawn_scanline.png next to this script.

Pattern: one horizontal ink line on row 0, transparent elsewhere. When the
texture is tiled with TEXTURE_REPEAT_ENABLED + TEXTURE_FILTER_NEAREST the
result is a horizontal scanline every 4 pixels at alpha ~0.06.

Ink colour: #1B1410 (Colors.INK) with alpha 16/255 ≈ 0.063. The value is
intentionally low — a CRT scanline is felt, not read.

Reproducibility: re-run `python3 generate_dawn_scanline.py` to rebuild.
"""

from pathlib import Path

from PIL import Image

OUT = Path(__file__).with_name("dawn_scanline.png")

SIZE = (4, 4)
INK_RGBA = (27, 20, 16, 16)  # #1B1410 at alpha 0.063


def main() -> None:
    img = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    for x in range(SIZE[0]):
        img.putpixel((x, 0), INK_RGBA)
    img.save(OUT, "PNG")
    print(f"wrote {OUT} ({SIZE[0]}x{SIZE[1]}, ink line on row 0)")


if __name__ == "__main__":
    main()
