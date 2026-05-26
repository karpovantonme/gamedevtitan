import os
import random
from PIL import Image, ImageDraw, ImageFont

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "texture"), exist_ok=True)
os.makedirs(os.path.join(base_dir, "era_dots"), exist_ok=True)
os.makedirs(os.path.join(base_dir, "era_titles"), exist_ok=True)

# Color Constants
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)

ERA_COLORS = {
    "dawn": (201, 135, 74, 255),      # #C9874A Sepia
    "8bit": (229, 61, 61, 255),       # #E53D3D Red
    "16bit": (198, 69, 184, 255),     # #C645B8 Magenta
    "3d": (106, 120, 227, 255),       # #6A78E3 Indigo
    "online": (69, 198, 107, 255),    # #45C66B Lime Green
    "modern": (27, 20, 16, 255)       # #1B1410 Charcoal
}

FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"
try:
    font_large = ImageFont.truetype(FONT_PATH, 110, index=1)   # Title
    font_small = ImageFont.truetype(FONT_PATH, 34, index=1)    # Tagline
except Exception:
    font_large = ImageFont.load_default()
    font_small = ImageFont.load_default()

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=3, offset=(3, 3)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

# ==================== WAVE A: PROCEDURAL TEXTURES (512x512) ====================

def generate_textures():
    print("Generating 5 tileable paper micro-textures...")
    
    # 1. Dawn Sepia Grain
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Scatter warm amber-sepia dust speckles with very low alpha
    for _ in range(800):
        x = random.randint(0, 511)
        y = random.randint(0, 511)
        size = random.randint(1, 3)
        draw.ellipse([x, y, x+size, y+size], fill=(201, 135, 74, 16))
    img.save(os.path.join(base_dir, "texture", "texture_dawn_sepia_grain.png"), "PNG")
    
    # 2. 8-Bit Print Moire
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Draw faint halftone print moire patterns
    for x in range(0, 512, 6):
        for y in range(0, 512, 6):
            if (x + y) % 12 == 0:
                # Magenta dot
                draw.ellipse([x, y, x+2, y+2], fill=(229, 61, 61, 12))
            else:
                # Cyan dot
                draw.ellipse([x+2, y+2, x+4, y+4], fill=(0, 220, 255, 12))
    img.save(os.path.join(base_dir, "texture", "texture_8bit_print_moire.png"), "PNG")
    
    # 3. 16-Bit Offset CMYK
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Draw shifted vertical/horizontal lines (CMYK misregistration)
    for x in range(0, 512, 24):
        draw.line([(x, 0), (x, 512)], fill=(0, 220, 255, 10), width=2)
        draw.line([(x+4, 0), (x+4, 512)], fill=(198, 69, 184, 10), width=2)
    for y in range(0, 512, 24):
        draw.line([(0, y), (512, y)], fill=(226, 177, 60, 10), width=2)
    img.save(os.path.join(base_dir, "texture", "texture_16bit_offset_cmyk.png"), "PNG")
    
    # 4. 3D Polygon Edges
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Draw faint wireframe triangular meshes
    for step in range(0, 512, 64):
        draw.line([(step, 0), (0, step)], fill=(80, 80, 90, 15), width=2)
        draw.line([(512, step), (step, 512)], fill=(80, 80, 90, 15), width=2)
        draw.line([(step, 0), (512, 512-step)], fill=(80, 80, 90, 10), width=1)
    img.save(os.path.join(base_dir, "texture", "texture_3d_polygon_edges.png"), "PNG")
    
    # 5. Online Scanlines
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Draw alternating horizontal lines representing CRT scanlines
    for y in range(0, 512, 4):
        draw.line([(0, y), (512, y)], fill=(27, 20, 16, 15), width=1)
    img.save(os.path.join(base_dir, "texture", "texture_online_scanline.png"), "PNG")
    
    print("  Textures compiled successfully!")

# ==================== WAVE A: ERA DOTS (24x24) ====================

def generate_dots():
    print("Generating 6 era dot indicators...")
    for name, color in ERA_COLORS.items():
        img = Image.new("RGBA", (24, 24), color=(0, 0, 0, 0))
        draw = ImageDraw.Draw(img)
        # 16x16 circle in 24x24 canvas for shadow room
        draw_shadowed_ellipse(draw, [2, 2, 18, 18], fill=color, outline=INK_CHARCOAL, width=2, offset=(2, 2))
        filename = f"era_dot_{name}.png"
        img.save(os.path.join(base_dir, "era_dots", filename), "PNG")
        print(f"  Saved {filename}")

# ==================== WAVE A: ERA WASH TITLES (1920x400) ====================

def draw_shadowed_text(draw, position, text, font, fill, shadow_color=SHADOW_COLOR, offset=(6, 6)):
    # Draw Shadow
    draw.text((position[0] + offset[0], position[1] + offset[1]), text, fill=shadow_color, font=font)
    # Draw text
    draw.text(position, text, fill=fill, font=font)

def generate_titles():
    print("Generating 6 transparent transition titles (1920x400)...")
    
    titles = [
        ("dawn", "ЗАРЯ", "1972–1982 • Гаражи и обувные коробки"),
        ("8bit", "8-БИТ", "1983–1988 • Крах рынка и его последствия"),
        ("16bit", "16-БИТ", "1989–1995 • Новая Япония и быстрая графика"),
        ("3d", "3D И CD", "1996–2001 • Эра полигонов и объёмного звука"),
        ("online", "ОНЛАЙН", "2002–2013 • Бесконечные миры и патчи первого дня"),
        ("modern", "КАРМАН И ПОТОК", "2014–НАШИ ДНИ • Эпоха стриминга и мобильных платформ")
    ]
    
    for era_id, title, tagline in titles:
        img = Image.new("RGBA", (1920, 400), color=(0, 0, 0, 0))
        draw = ImageDraw.Draw(img)
        
        # Center-align text mathematically
        try:
            w_title = draw.textlength(title, font=font_large)
            w_tag = draw.textlength(tagline, font=font_small)
        except Exception:
            w_title = 500
            w_tag = 700
            
        x_title = 960 - w_title/2
        x_tag = 960 - w_tag/2
        
        # Color specific era highlight
        accent_color = ERA_COLORS.get(era_id)
        
        # Render text with shadows
        draw_shadowed_text(draw, (x_title, 80), title, font_large, fill=accent_color, offset=(8, 8))
        draw_shadowed_text(draw, (x_tag, 230), tagline, font_small, fill=INK_CHARCOAL, offset=(4, 4))
        
        filename = f"era_title_{era_id}.png"
        img.save(os.path.join(base_dir, "era_titles", filename), "PNG")
        print(f"  Saved {filename}")

if __name__ == "__main__":
    generate_textures()
    generate_dots()
    generate_titles()
    print("Wave A compilation completed successfully!")
