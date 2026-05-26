import os
from PIL import Image, ImageDraw, ImageFont

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "covers"), exist_ok=True)

# Color Constants
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)
BG_PAPER = (242, 231, 211, 255)        # #F2E7D3 Warm Paper
GOLD = (226, 177, 60, 255)             # #E2B13C Warm Gold
SAGE = (122, 154, 126, 255)            # #7A9A7E Muted Sage
TERRACOTTA = (200, 92, 66, 255)        # #C85C42 Terracotta Red
DUSTY_BLUE = (93, 131, 158, 255)       # #5D839E Dusty Blue
VIOLET = (124, 82, 125, 255)           # #7C527D Vintage Violet
NAVY = (43, 62, 80, 255)               # #2B3E50 Deep Navy
SOFT_CREAM = (239, 232, 216, 255)      # #EFE8D8 Cream Accent
WHITE_GREY = (225, 225, 225, 255)
DARK_GREY = (85, 85, 85, 255)
NEON_BLUE = (0, 220, 255, 255)
NEON_RED = (255, 60, 90, 255)

FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"
try:
    font_title = ImageFont.truetype(FONT_PATH, 14, index=1)
    font_subtitle = ImageFont.truetype(FONT_PATH, 10, index=1)
except Exception:
    font_title = ImageFont.load_default()
    font_subtitle = ImageFont.load_default()

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def create_era_canvas(era_index, game_title):
    img = Image.new("RGBA", (192, 256), color=BG_PAPER)
    draw = ImageDraw.Draw(img)
    
    if era_index == 1:
        # Era 1 (Dawn)
        draw.rectangle([8, 8, 184, 248], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
        draw.rectangle([14, 14, 178, 200], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3)
        wood_desk = (110, 70, 45, 255)
        draw.rectangle([14, 206, 178, 242], fill=wood_desk, outline=INK_CHARCOAL, width=2)
        draw.text((25, 215), game_title.upper()[:16], fill=GOLD, font=font_title)
        
    elif era_index == 2:
        # Era 2 (8-bit)
        draw.rectangle([8, 8, 184, 248], fill=BG_PAPER, outline=INK_CHARCOAL, width=3)
        # Gold seal top banner
        draw.rectangle([8, 8, 184, 35], fill=GOLD, outline=INK_CHARCOAL, width=2)
        # Red title tag at bottom
        draw.rectangle([20, 215, 172, 240], fill=TERRACOTTA, outline=INK_CHARCOAL, width=2)
        draw.text((28, 220), game_title[:16], fill=SOFT_CREAM, font=font_subtitle)
        
    elif era_index == 3:
        # Era 3 (16-bit)
        draw.rectangle([8, 8, 184, 248], fill=BG_PAPER, outline=INK_CHARCOAL, width=3)
        # Grey ribbed tray left edge
        draw.rectangle([8, 8, 24, 248], fill=DARK_GREY, outline=INK_CHARCOAL, width=2)
        for y in range(12, 244, 8):
            draw.line([(10, y), (22, y)], fill=INK_CHARCOAL, width=1)
        # Bottom label
        draw.rectangle([30, 215, 178, 240], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=2)
        draw.text((36, 220), game_title[:16], fill=SOFT_CREAM, font=font_subtitle)
        
    elif era_index == 4:
        # Era 4 (3D DVD)
        draw.rectangle([8, 8, 184, 248], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=4)
        draw.rectangle([12, 12, 180, 45], fill=INK_CHARCOAL, outline=INK_CHARCOAL, width=1)
        draw.text((20, 20), "IGROSTANTSIYA 2", fill=WHITE_GREY, font=font_subtitle)
        # Barcode bottom right
        draw.rectangle([140, 215, 175, 240], fill=WHITE_GREY, outline=INK_CHARCOAL, width=1)
        for bx in range(144, 172, 3):
            draw.line([(bx, 218), (bx, 237)], fill=INK_CHARCOAL, width=1 if bx%2==0 else 2)
        draw.text((20, 220), game_title[:14], fill=INK_CHARCOAL, font=font_subtitle)
        
    elif era_index == 5:
        # Era 5 (Online HD)
        draw.rectangle([8, 8, 184, 248], fill=BG_PAPER, outline=INK_CHARCOAL, width=2)
        draw.rectangle([15, 195, 177, 242], fill=NAVY, outline=INK_CHARCOAL, width=2)
        draw.text((22, 205), game_title.upper()[:16], fill=GOLD, font=font_title)
        
    elif era_index == 6:
        # Era 6 (Modern)
        draw.rectangle([8, 8, 184, 248], fill=(20, 16, 25, 255), outline=NEON_BLUE, width=4)
        draw.text((18, 210), game_title[:16], fill=NEON_BLUE, font=font_title)
        draw.text((19, 211), game_title[:16], fill=NEON_RED, font=font_title) # Glitch offset
        
    return img, draw

# ==================== DRAWING LIBRARY FOR COVERS ====================

def draw_era1_digger(draw):
    draw.rectangle([30, 40, 162, 160], fill=(70, 45, 30, 255), outline=INK_CHARCOAL, width=2)
    draw.rectangle([50, 60, 140, 100], fill=BG_PAPER, outline=INK_CHARCOAL, width=1)
    draw_shadowed_ellipse(draw, [60, 70, 80, 90], fill=GOLD, width=2)

def draw_era1_mayak_pong(draw):
    draw.rectangle([30, 40, 162, 160], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
    for y in range(45, 155, 15):
        draw.rectangle([94, y, 98, y+6], fill=SOFT_CREAM)
    draw.rectangle([40, 80, 46, 120], fill=GOLD)
    draw.rectangle([146, 90, 152, 130], fill=GOLD)
    draw.rectangle([85, 95, 91, 101], fill=TERRACOTTA)

def draw_era1_taiga_invaders(draw):
    draw.rectangle([30, 40, 162, 160], fill=INK_CHARCOAL)
    draw.rectangle([70, 70, 90, 90], fill=SAGE, outline=SOFT_CREAM, width=1)
    draw.rectangle([100, 70, 120, 90], fill=SAGE, outline=SOFT_CREAM, width=1)
    draw.rectangle([85, 120, 105, 135], fill=TERRACOTTA)

def draw_era1_pitfall_anton(draw):
    draw.rectangle([30, 40, 162, 160], fill=SAGE)
    draw.rectangle([30, 120, 162, 160], fill=(60, 80, 110, 255))
    draw.line([(96, 40), (70, 110)], fill=INK_CHARCOAL, width=2)
    draw.ellipse([64, 104, 76, 116], fill=GOLD)

def draw_era1_tankist_1980(draw):
    draw.rectangle([30, 40, 162, 160], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=2)
    draw.rectangle([50, 60, 70, 140], fill=INK_CHARCOAL)
    draw.rectangle([120, 60, 140, 140], fill=INK_CHARCOAL)
    draw.rectangle([35, 95, 45, 105], fill=TERRACOTTA)
    draw.rectangle([145, 95, 155, 105], fill=DUSTY_BLUE)

def draw_era2_super_ilya_jump(draw):
    draw.rectangle([40, 50, 152, 180], fill=(130, 180, 240, 255), outline=INK_CHARCOAL, width=2)
    draw.rectangle([110, 130, 140, 180], fill=(40, 160, 60, 255), outline=INK_CHARCOAL, width=2)
    draw.rectangle([50, 130, 90, 145], fill=TERRACOTTA, outline=INK_CHARCOAL, width=2)
    draw_shadowed_ellipse(draw, [70, 90, 90, 110], fill=TERRACOTTA, width=2)

def draw_era2_bullet_borzoi(draw):
    draw.rectangle([40, 50, 152, 180], fill=BG_PAPER, outline=INK_CHARCOAL, width=2)
    draw.ellipse([60, 80, 130, 150], outline=SAGE, width=6)
    draw_shadowed_ellipse(draw, [75, 110, 95, 130], fill=DUSTY_BLUE, width=2)

def draw_era2_kupola_1993(draw):
    draw.rectangle([40, 50, 152, 180], fill=(45, 20, 20, 255), outline=INK_CHARCOAL, width=2)
    for x in range(50, 140, 25):
        draw.polygon([(x, 180), (x+10, 130), (x+20, 180)], fill=TERRACOTTA)
    draw_shadowed_rectangle(draw, [55, 130, 80, 165], fill=SAGE, width=2)
    draw_shadowed_ellipse(draw, [110, 105, 140, 145], fill=TERRACOTTA, width=2)

def draw_era2_dvor_kombat(draw):
    draw.rectangle([40, 50, 152, 180], fill=INK_CHARCOAL)
    draw.ellipse([65, 75, 125, 135], fill=GOLD)
    draw_shadowed_polygon(draw, [ (50, 160), (60, 120), (70, 160) ], fill=NEON_RED, width=2)
    draw_shadowed_polygon(draw, [ (140, 160), (130, 120), (120, 160) ], fill=NEON_BLUE, width=2)

def draw_era2_bratva_blocks(draw):
    draw.rectangle([40, 50, 152, 180], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
    draw_shadowed_rectangle(draw, [60, 70, 80, 110], fill=GOLD, width=2)
    draw_shadowed_rectangle(draw, [80, 90, 100, 110], fill=GOLD, width=2)
    draw_shadowed_rectangle(draw, [110, 80, 140, 110], fill=DUSTY_BLUE, width=2)

def draw_era3_grand_theft_kupchino(draw):
    draw.rectangle([40, 50, 152, 180], fill=INK_CHARCOAL, outline=INK_CHARCOAL, width=3)
    draw.line([(96, 50), (96, 180)], fill=INK_CHARCOAL, width=3)
    draw.line([(40, 115), (152, 115)], fill=INK_CHARCOAL, width=3)
    draw.ellipse([50, 60, 85, 105], fill=SOFT_CREAM)
    draw.ellipse([105, 60, 140, 105], fill=GOLD)
    draw.ellipse([50, 125, 85, 170], fill=SAGE)
    draw.ellipse([105, 125, 140, 170], fill=DUSTY_BLUE)

def draw_era3_gman_anton(draw):
    draw.rectangle([40, 50, 152, 180], fill=(40, 30, 20, 255), outline=INK_CHARCOAL, width=3)
    draw.arc([60, 70, 130, 140], 0, 360, fill=TERRACOTTA, width=6)
    draw_shadowed_polygon(draw, [(90, 180), (100, 130), (110, 180)], fill=INK_CHARCOAL, width=2)

def draw_era3_dachacraft(draw):
    draw.rectangle([40, 50, 152, 180], fill=(25, 40, 30, 255), outline=INK_CHARCOAL, width=3)
    draw.line([(60, 80), (130, 150)], fill=GOLD, width=4)
    draw.line([(130, 80), (60, 150)], fill=GOLD, width=4)
    draw_shadowed_polygon(draw, [(75, 95), (115, 95), (115, 135), (95, 155), (75, 135)], fill=SAGE, width=2)

def draw_era3_max_pain(draw):
    draw.rectangle([40, 50, 152, 180], fill=(30, 30, 35, 255), outline=INK_CHARCOAL, width=3)
    for r in range(45, 150, 15):
        draw.line([(r, 50), (r-15, 180)], fill=(90, 110, 130, 255), width=1)
    draw_shadowed_polygon(draw, [(60, 140), (96, 100), (130, 110), (115, 160), (75, 150)], fill=INK_CHARCOAL, width=2)

def draw_era3_noch_speed(draw):
    draw.rectangle([40, 50, 152, 180], fill=(20, 20, 30, 255), outline=INK_CHARCOAL, width=3)
    draw_shadowed_polygon(draw, [(60, 150), (80, 120), (120, 120), (140, 150)], fill=TERRACOTTA, width=2)
    draw.line([(50, 155), (145, 155)], fill=NEON_BLUE, width=4)

def draw_era4_kvadraty(draw):
    draw.rectangle([25, 55, 167, 195], fill=(135, 206, 235, 255), outline=INK_CHARCOAL, width=2)
    # Isometric grass block
    draw_shadowed_polygon(draw, [(96, 120), (125, 100), (96, 80), (67, 100)], fill=SAGE, width=2)
    draw_shadowed_polygon(draw, [(67, 100), (96, 120), (96, 160), (67, 140)], fill=(120, 85, 55, 255), width=2)
    draw_shadowed_polygon(draw, [(96, 120), (125, 100), (125, 140), (96, 160)], fill=(100, 70, 45, 255), width=2)

def draw_era4_drakon_born(draw):
    draw.rectangle([25, 55, 167, 195], fill=(45, 45, 45, 255), outline=INK_CHARCOAL, width=2)
    draw_shadowed_polygon(draw, [(70, 90), (122, 90), (130, 150), (96, 180), (62, 150)], fill=(90, 95, 100, 255), width=2)
    draw.line([(80, 120), (112, 120)], fill=GOLD, width=2)

def draw_era4_vedyak(draw):
    draw.rectangle([25, 55, 167, 195], fill=(30, 35, 40, 255), outline=INK_CHARCOAL, width=2)
    draw_shadowed_polygon(draw, [(96, 90), (75, 125), (88, 135), (96, 160), (104, 135), (117, 125)], fill=WHITE_GREY, width=2)
    draw.ellipse([88, 115, 92, 119], fill=NEON_RED)
    draw.ellipse([100, 115, 104, 119], fill=NEON_RED)

def draw_era4_dacha_souls(draw):
    draw.rectangle([25, 55, 167, 195], fill=(25, 25, 25, 255), outline=INK_CHARCOAL, width=2)
    draw.ellipse([70, 80, 122, 160], outline=(60, 60, 60, 255), width=4)
    draw.ellipse([88, 140, 104, 155], fill=TERRACOTTA)
    draw.line([(96, 100), (96, 148)], fill=WHITE_GREY, width=2)

def draw_era4_kupchino_offensive(draw):
    draw.rectangle([25, 55, 167, 195], fill=(240, 170, 40, 255), outline=INK_CHARCOAL, width=2)
    draw.polygon([(25, 195), (167, 110), (167, 195)], fill=NAVY)
    draw_shadowed_polygon(draw, [(70, 195), (85, 120), (110, 110), (120, 140), (140, 195)], fill=INK_CHARCOAL, width=2)

def draw_era5_kvadraty(draw):
    draw.rectangle([20, 20, 172, 180], fill=(135, 206, 235, 255), outline=INK_CHARCOAL, width=2)
    draw_shadowed_polygon(draw, [(96, 100), (120, 85), (96, 70), (72, 85)], fill=SAGE, width=2)
    draw_shadowed_polygon(draw, [(72, 85), (96, 100), (96, 130), (72, 115)], fill=(120, 85, 55, 255), width=2)

def draw_era5_drakon_born(draw):
    draw.rectangle([20, 20, 172, 180], fill=(45, 45, 45, 255), outline=INK_CHARCOAL, width=2)
    draw_shadowed_polygon(draw, [(75, 50), (117, 50), (125, 120), (96, 150), (67, 120)], fill=(90, 95, 100, 255), width=2)

def draw_era5_vedyak(draw):
    draw.rectangle([20, 20, 172, 180], fill=(30, 35, 40, 255), outline=INK_CHARCOAL, width=2)
    draw_shadowed_polygon(draw, [(96, 60), (75, 95), (88, 105), (96, 130), (104, 105), (117, 95)], fill=WHITE_GREY, width=2)

def draw_era5_dacha_souls(draw):
    draw.rectangle([20, 20, 172, 180], fill=(25, 25, 25, 255), outline=INK_CHARCOAL, width=2)
    draw.ellipse([88, 110, 104, 125], fill=TERRACOTTA)
    draw.line([(96, 60), (96, 118)], fill=WHITE_GREY, width=2)

def draw_era5_kupchino_offensive(draw):
    draw.rectangle([20, 20, 172, 180], fill=(240, 170, 40, 255), outline=INK_CHARCOAL, width=2)
    draw.polygon([(20, 180), (172, 100), (172, 180)], fill=NAVY)
    draw_shadowed_polygon(draw, [(70, 180), (85, 100), (110, 90), (120, 120), (140, 180)], fill=INK_CHARCOAL, width=2)

# --- Era 6 parodies (Modern Neon) ---
def draw_era6_zelda(draw):
    # Дыхание Огорода (Zelda BotW)
    draw.rectangle([20, 20, 172, 190], fill=(135, 206, 235, 255))
    # Grassy hill
    draw_shadowed_polygon(draw, [(20, 190), (96, 100), (172, 190)], fill=SAGE, width=2)
    # Glowing circle
    draw.ellipse([80, 50, 112, 82], fill=None, outline=GOLD, width=3)

def draw_era6_goose(draw):
    # Untitled Goose Game
    draw.rectangle([20, 20, 172, 190], fill=BG_PAPER)
    # White goose silhouette
    draw_shadowed_ellipse(draw, [80, 90, 112, 130], fill=WHITE_GREY, width=2)
    draw.line([(96, 90), (96, 60)], fill=WHITE_GREY, width=6) # neck
    # Golden key in beak
    draw.rectangle([96, 56, 110, 64], fill=GOLD, outline=INK_CHARCOAL, width=1)

def draw_era6_disco(draw):
    # Disco Elysium
    draw.rectangle([20, 20, 172, 190], fill=(30, 25, 40, 255))
    # Abstract sketchy face splatters
    draw.ellipse([66, 60, 126, 130], fill=(160, 60, 120, 255), outline=NEON_BLUE, width=2)
    draw.line([(80, 80), (110, 110)], fill=NEON_RED, width=4)

def draw_era6_kaban(draw):
    # Vampire Survivors / Hotline Miami
    draw.rectangle([20, 20, 172, 190], fill=INK_CHARCOAL)
    # Golden skull in center
    draw_shadowed_ellipse(draw, [80, 80, 112, 120], fill=GOLD, width=2)
    # Tiny red spots (bats) circling it
    for bx, by in [(50, 60), (140, 60), (40, 120), (150, 120), (96, 150)]:
        draw.ellipse([bx-4, by-4, bx+4, by+4], fill=TERRACOTTA)

def draw_era6_smuta(draw):
    # Smuta / Cyberpunk next-gen
    draw.rectangle([20, 20, 172, 190], fill=(25, 25, 25, 255))
    # Sleek line-art emblem
    draw.ellipse([60, 60, 132, 132], fill=None, outline=WHITE_GREY, width=2)
    draw.line([(60, 96), (132, 96)], fill=WHITE_GREY, width=2)
    draw.line([(96, 60), (96, 132)], fill=WHITE_GREY, width=2)

# Era Mappings
ERA_COVERS = {
    # Era 1 (Dawn)
    (1, 1): draw_era1_digger, (1, 2): draw_era1_mayak_pong, (1, 3): draw_era1_taiga_invaders, (1, 4): draw_era1_pitfall_anton, (1, 5): draw_era1_tankist_1980,
    # Era 2 (8-bit)
    (2, 1): draw_era2_super_ilya_jump, (2, 2): draw_era2_bullet_borzoi, (2, 3): draw_era2_kupola_1993, (2, 4): draw_era2_dvor_kombat, (2, 5): draw_era2_bratva_blocks,
    # Era 3 (16-bit)
    (3, 1): draw_era3_grand_theft_kupchino, (3, 2): draw_era3_gman_anton, (3, 3): draw_era3_dachacraft, (3, 4): draw_era3_max_pain, (3, 5): draw_era3_noch_speed,
    # Era 4 (3D)
    (4, 1): draw_era4_kvadraty, (4, 2): draw_era4_drakon_born, (4, 3): draw_era4_vedyak, (4, 4): draw_era4_dacha_souls, (4, 5): draw_era4_kupchino_offensive,
    # Era 5 (Online)
    (5, 1): draw_era5_kvadraty, (5, 2): draw_era5_drakon_born, (5, 3): draw_era5_vedyak, (5, 4): draw_era5_dacha_souls, (5, 5): draw_era5_kupchino_offensive,
    # Era 6 (Modern)
    (6, 1): draw_era6_zelda, (6, 2): draw_era6_goose, (6, 3): draw_era6_disco, (6, 4): draw_era6_kaban, (6, 5): draw_era6_smuta
}

GAME_TITLES = {
    (1, 1): "Диггер Дэн", (1, 2): "Маяк Понг", (1, 3): "Таёжные Захватчики", (1, 4): "Засада Антона", (1, 5): "Танкист 1980",
    (2, 1): "Супер Илья Джамп", (2, 2): "Борзая Пуля", (2, 3): "Купола 1993", (2, 4): "Двор Комбат", (2, 5): "Братва Блокс",
    (3, 1): "Угонщик из Купчино", (3, 2): "Г-Мэн Антон", (3, 3): "Дачакрафт III", (3, 4): "Макс Пейн", (3, 5): "Ночная Скорость",
    (4, 1): "Квадраты", (4, 2): "Драконорождённый", (4, 3): "Ведьмак 3", (4, 4): "Дачные Души", (4, 5): "Купчино Оффенсив",
    (5, 1): "Квадраты HD", (5, 2): "Скайрим", (5, 3): "Ведьмак: Дикая Охота", (5, 4): "Души", (5, 5): "Кейс Симулятор",
    (6, 1): "Дыхание Огорода", (6, 2): "Гусь", (6, 3): "Диско Купчино", (6, 4): "Кабан Замес", (6, 5): "Смута Лорд"
}

def generate_covers():
    print("Generating 30 distinct era parodic covers (192x256)...")
    for era in range(1, 7):
        for temp in range(1, 6):
            title = GAME_TITLES[(era, temp)]
            draw_func = ERA_COVERS[(era, temp)]
            
            img, draw = create_era_canvas(era, title)
            draw_func(draw)
            
            filename = f"cover_era{era}_template{temp}.png"
            img.save(os.path.join(base_dir, "covers", filename), "PNG")
            print(f"  Saved premium cover {filename} ({title})")

if __name__ == "__main__":
    generate_covers()
    print("Wave C compilation completed successfully!")
