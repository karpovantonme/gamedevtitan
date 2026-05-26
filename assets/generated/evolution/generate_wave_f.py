import os
from PIL import Image, ImageDraw, ImageFont

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "stingers"), exist_ok=True)

# Color Constants & Era Tints
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)
WHITE_GREY = (235, 235, 235, 255)

ERA_COLORS = {
    "dawn": (201, 135, 74, 255),      # #C9874A Amber/Sepia
    "8bit": (229, 61, 61, 255),       # #E53D3D Red
    "16bit": (198, 69, 184, 255),     # #C645B8 Magenta
    "3d": (106, 120, 227, 255),       # #6A78E3 Indigo
    "online": (69, 198, 107, 255),    # #45C66B Lime
    "modern": (27, 20, 16, 255)       # #1B1410 Charcoal
}

FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"
try:
    font_title = ImageFont.truetype(FONT_PATH, 110, index=1)
    font_tagline = ImageFont.truetype(FONT_PATH, 34, index=1)
except Exception:
    font_title = ImageFont.load_default()
    font_tagline = ImageFont.load_default()

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=8, offset=(15, 15)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_text(draw, position, text, font, fill, shadow_color=SHADOW_COLOR, offset=(8, 8)):
    draw.text((position[0] + offset[0], position[1] + offset[1]), text, fill=shadow_color, font=font)
    draw.text(position, text, fill=fill, font=font)

# ==================== WAVE F: TRANSITION STINGERS (1920x1080) ====================

def generate_stingers():
    print("Generating 6 transition stinger slides (1920x1080)...")
    
    stingers = [
        ("dawn", "ЗАРЯ", "1972–1982 • Эпоха гаражей и обувных коробок"),
        ("8bit", "8-БИТ", "1983–1988 • Крах рынка и возрождение картриджей"),
        ("16bit", "16-БИТ", "1989–1995 • Дворовые войны и новая Япония"),
        ("3d", "3D И CD", "1996–2001 • Головокружение от полигонов и звука"),
        ("online", "ОНЛАЙН И HD", "2002–2013 • Великие ММО и патчи первого дня"),
        ("modern", "КАРМАН И ПОТОК", "2014–НАШИ ДНИ • Эра стриминга и Live-сервисов")
    ]
    
    for era_id, title, tagline in stingers:
        img = Image.new("RGBA", (1920, 1080), color=(0, 0, 0, 0))
        draw = ImageDraw.Draw(img)
        
        # Draw a beautiful diagonal paper-wipe bookmark ribbon crossing from top-left to bottom-right
        # Ribbon width is 450px
        points = [
            (0, 100),
            (1920, 800),
            (1920, 1080),
            (0, 380)
        ]
        
        accent_color = ERA_COLORS.get(era_id)
        # Ribbon fill (low opacity ambient mix or full solid sticker wash)
        draw_shadowed_polygon(draw, points, fill=accent_color, outline=INK_CHARCOAL, width=8, offset=(20, 25))
        
        # Center-align text mathematically inside the ribbon
        try:
            w_title = draw.textlength(title, font=font_title)
            w_tag = draw.textlength(tagline, font=font_tagline)
        except Exception:
            w_title = 500
            w_tag = 700
            
        x_title = 960 - w_title/2
        x_tag = 960 - w_tag/2
        
        # Draw text centered, floating on the ribbon (tilted offset or plain center)
        # Title y=520, Tagline y=670
        title_pos = (x_title, 480)
        tag_pos = (x_tag, 610)
        
        text_color = WHITE_GREY if era_id in ["modern", "3d", "16bit", "8bit"] else INK_CHARCOAL
        
        draw_shadowed_text(draw, title_pos, title, font_title, fill=text_color, offset=(10, 10))
        draw_shadowed_text(draw, tag_pos, tagline, font_tagline, fill=text_color, offset=(4, 4))
        
        filename = f"era_stinger_{era_id}.png"
        img.save(os.path.join(base_dir, "stingers", filename), "PNG")
        print(f"  Saved {filename}")

if __name__ == "__main__":
    generate_stingers()
    print("Wave F compilation completed successfully!")
