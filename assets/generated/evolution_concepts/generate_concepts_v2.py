import os
import sys
from PIL import Image, ImageDraw, ImageFont

# Define output folder
OUTPUT_DIR = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution_concepts"
os.makedirs(OUTPUT_DIR, exist_ok=True)

# ----------------- CONSTANT COLOR SCHEMES & ASSETS -----------------
INK_CHARCOAL = (27, 20, 16, 255)
BG_CREAM_PAPER = (249, 246, 230, 255)
SHADOW_COLOR = (27, 20, 16, 60)       # Translucent shadow for stickers
SOLID_SHADOW = (27, 20, 16, 255)       # Solid black/dark shadow for retro/sticker offsets

# Load System Fonts
FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"
try:
    font_bold_lg = ImageFont.truetype(FONT_PATH, 28, index=1)
    font_bold_md = ImageFont.truetype(FONT_PATH, 20, index=1)
    font_regular_sm = ImageFont.truetype(FONT_PATH, 14, index=0)
    font_regular_xs = ImageFont.truetype(FONT_PATH, 11, index=0)
except Exception:
    font_bold_lg = ImageFont.load_default()
    font_bold_md = ImageFont.load_default()
    font_regular_sm = ImageFont.load_default()
    font_regular_xs = ImageFont.load_default()

# ----------------- GENERAL DRAWING HELPERS -----------------
def draw_paper_sticker_shadow(draw, points, offset=(8, 8)):
    """Draws a beautiful solid warm-paper shadow for the 5% modern elements."""
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SOLID_SHADOW)

def draw_beveled_rect(draw, bounds, fill, light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3):
    """Draws a classic Windows 98 3D beveled rectangle."""
    x0, y0, x1, y1 = bounds
    draw.rectangle(bounds, fill=fill)
    # Light top and left edges
    for i in range(width):
        draw.line([(x0 + i, y0 + i), (x1 - i, y0 + i)], fill=light_color)
        draw.line([(x0 + i, y0 + i), (x0 + i, y1 - i)], fill=light_color)
    # Dark bottom and right edges
    for i in range(width):
        draw.line([(x0 + i, y1 - i), (x1 - i, y1 - i)], fill=dark_color)
        draw.line([(x1 - i, y0 + i), (x1 - i, y1 - i)], fill=dark_color)

def draw_rounded_rect_with_glow(draw, bounds, fill, border_color, border_width=2, radius=12, glow_color=None, glow_width=4):
    """Draws a rounded card with optional soft outer glow for Era 5 and 6."""
    x0, y0, x1, y1 = bounds
    if glow_color and glow_width > 0:
        for offset in range(glow_width, 0, -1):
            alpha = int(100 * (1.0 - (offset / glow_width)))
            g_col = (glow_color[0], glow_color[1], glow_color[2], alpha)
            draw.rounded_rectangle([x0 - offset, y0 - offset, x1 + offset, y1 + offset], radius=radius + offset, fill=None, outline=g_col, width=1)
    
    draw.rounded_rectangle(bounds, radius=radius, fill=fill, outline=border_color, width=border_width)

def draw_dotted_rect(draw, bounds, fill, dot_color, step=4):
    """Draws a pixel grid/dotted pattern background inside bounds for retro eras."""
    x0, y0, x1, y1 = bounds
    draw.rectangle(bounds, fill=fill)
    for x in range(int(x0), int(x1), step):
        for y in range(int(y0), int(y1), step):
            if (x // step + y // step) % 2 == 0:
                draw.rectangle([x, y, x + 1, y + 1], fill=dot_color)

def draw_wood_grain(draw, bounds, base_color, grain_color):
    """Draws warm rustic wood grain stripes."""
    x0, y0, x1, y1 = bounds
    draw.rectangle(bounds, fill=base_color)
    import random
    random.seed(42)
    for y in range(int(y0) + 4, int(y1) - 4, 12):
        wave_y = y
        points = []
        for x in range(int(x0), int(x1), 40):
            wave_y += random.randint(-3, 3)
            points.append((x, max(y0, min(y1, wave_y))))
        draw.line(points, fill=grain_color, width=2)

# ----------------- THE 12 INDIVIDUAL ERA DESIGNERS -----------------
def generate_concept(era_id, variant_id, filename):
    print(f"Drawing Concept: {filename} ({era_id} - {variant_id})...")
    img = Image.new("RGBA", (1920, 1080), color=(0,0,0,0))
    draw = ImageDraw.Draw(img)

    # 1. BASE BACKGROUND & PALETTE SETUP
    if era_id == "era_dawn":
        bg_color = BG_CREAM_PAPER if variant_id == "v2" else (242, 231, 211, 255)
        draw.rectangle([0, 0, 1920, 1080], fill=bg_color)
        # Texture lines to simulate real paper edges/scratches
        for x in range(0, 1920, 250):
            draw.line([(x, 0), (x+50, 1080)], fill=(27, 20, 16, 8), width=1)
    elif era_id == "era_8bit":
        bg_color = (15, 10, 25, 255) if variant_id == "v1" else (40, 20, 15, 255)
        draw.rectangle([0, 0, 1920, 1080], fill=bg_color)
        # Pixel patterns
        draw_dotted_rect(draw, [0, 0, 1920, 1080], bg_color, (255, 255, 255, 6), step=8)
    elif era_id == "era_16bit":
        bg_color = (220, 210, 190, 255) if variant_id == "v1" else (24, 28, 30, 255)
        draw.rectangle([0, 0, 1920, 1080], fill=bg_color)
    elif era_id == "era_cd":
        if variant_id == "v1":
            draw.rectangle([0, 0, 1920, 1080], fill=(128, 128, 128, 255))
            # Desktop wallpaper texture (win98 default teal)
            draw.rectangle([0, 80, 1920, 860], fill=(58, 110, 165, 255))
        else: # AoE Stone Theme
            draw.rectangle([0, 0, 1920, 1080], fill=(50, 45, 40, 255))
            draw_dotted_rect(draw, [0, 0, 1920, 1080], (50, 45, 40, 255), (20, 18, 15, 255), step=4)
    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 light teal gradient
            for y in range(1080):
                ratio = y / 1080.0
                r = int(220 * (1 - ratio) + 240 * ratio)
                g = int(235 * (1 - ratio) + 245 * ratio)
                b = int(245 * (1 - ratio) + 250 * ratio)
                draw.line([(0, y), (1920, y)], fill=(r, g, b, 255))
        else: # Splinter Cell Dark HUD
            draw.rectangle([0, 0, 1920, 1080], fill=(20, 25, 28, 255))
    elif era_id == "era_modern":
        if variant_id == "v1": # iOS light glass gradient
            for y in range(1080):
                ratio = y / 1080.0
                r = int(245 * (1 - ratio) + 235 * ratio)
                g = int(248 * (1 - ratio) + 240 * ratio)
                b = int(250 * (1 - ratio) + 245 * ratio)
                draw.line([(0, y), (1920, y)], fill=(r, g, b, 255))
        else: # Cyberpunk Neon Dark
            draw.rectangle([0, 0, 1920, 1080], fill=(10, 12, 15, 255))

    # 2. RENDER STABLE LAYOUT STATIONS

    # A. TOP HUD STRIP (0, 0 to 1920, 80)
    hud_bounds = [10, 10, 1910, 70]
    if era_id == "era_dawn":
        # Raw Paper Bookmark Header
        draw_paper_sticker_shadow(draw, [(10, 10), (1910, 10), (1900, 70), (20, 70)], offset=(6, 6))
        draw.polygon([(10, 10), (1910, 10), (1900, 70), (20, 70)], fill=(255, 250, 240, 255), outline=INK_CHARCOAL, width=4)
        draw.text((80, 25), "БЮДЖЕТ: $15,200   |   ДАТА: 1977-05-25   |   РЕП: 2★   |   ХАЙП: 0   |   ФАНЫ: 12", fill=INK_CHARCOAL, font=font_bold_md)
        draw.text((1500, 25), "СКОРОСТЬ: ⏸  ▶  ▶▶", fill=INK_CHARCOAL, font=font_bold_md)
        
    elif era_id == "era_8bit":
        if variant_id == "v1": # NES Blue
            draw.rectangle(hud_bounds, fill=(0, 0, 0, 255), outline=(0, 128, 255, 255), width=4)
            # Add mini corners to feel retro NES
            draw.rectangle([6, 6, 14, 14], fill=(0, 128, 255, 255))
            draw.rectangle([1906, 6, 1914, 14], fill=(0, 128, 255, 255))
            draw.text((50, 25), "МОНЕТЫ: 014500    ДАТА: 1985-05-25    РЕП: 03★    ХАЙП: [|||||   ]    ФАНЫ: 000210", fill=(255, 255, 255, 255), font=font_bold_md)
            draw.text((1520, 25), "СКОРОСТЬ: [II] [>] [>>]", fill=(255, 255, 255, 255), font=font_bold_md)
        else: # Famicom maroon/gold Checkered
            draw.rectangle(hud_bounds, fill=(128, 0, 32, 255), outline=(220, 180, 60, 255), width=4)
            draw.text((50, 25), "БЮДЖЕТ: $45,800  *  ДАТА: 1987-10-12  *  РЕП: 04  *  ХАЙП: 12%  *  ФАНЫ: 1,200", fill=(255, 240, 200, 255), font=font_bold_md)
            draw.text((1520, 25), "СКОРОСТЬ: ||  >  >>  >>>", fill=(255, 240, 200, 255), font=font_bold_md)
            
    elif era_id == "era_16bit":
        if variant_id == "v1": # Bullfrog Beige metal
            draw_beveled_rect(draw, hud_bounds, fill=(215, 200, 175, 255), light_color=(255, 255, 255, 255), dark_color=(100, 90, 80, 255), width=4)
            # Add steel rivets in 4 corners
            for rx, ry in [(20, 20), (1900, 20), (20, 60), (1900, 60)]:
                draw.ellipse([rx-4, ry-4, rx+4, ry+4], fill=(100, 100, 100, 255), outline=(50, 50, 50, 255), width=2)
            draw.text((70, 22), "КАПИТАЛ: $182,400  |  ДАТА: 1993-08-01  |  РЕП: 14%  |  ХАЙП: 22  |  ФАНЫ: 12,400", fill=(40, 30, 20, 255), font=font_bold_md)
            draw.text((1500, 22), "СКОРОСТЬ: [ || ] [ > ] [ >> ] [ >>> ]", fill=(40, 30, 20, 255), font=font_bold_md)
        else: # X-COM graphite military
            draw.rectangle(hud_bounds, fill=(15, 20, 25, 255), outline=(0, 255, 100, 255), width=2)
            draw.text((50, 25), "БАЛАНС: $340,900   //   ДАТА: 1994-11-20   //   СТАТУС: АКТИВЕН   //   ХАЙП: 68   //   ПЕРСОНАЛ: 04", fill=(0, 255, 100, 255), font=font_bold_md)
            draw.text((1500, 25), "ОПЕРАЦИЯ:  [X] STOP   [>] PLAY   [>>] FAST", fill=(0, 255, 100, 255), font=font_bold_md)

    elif era_id == "era_cd":
        if variant_id == "v1": # Win98 standard gray bar
            draw_beveled_rect(draw, hud_bounds, fill=(192, 192, 192, 255), light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3)
            # Draw blue "System Stats" title strip
            draw.rectangle([20, 18, 400, 62], fill=(0, 0, 128, 255))
            draw.text((30, 25), "Бюджет игры & Календарь", fill=(255, 255, 255, 255), font=font_bold_md)
            draw.text((430, 25), "Счет: $890,500   Дата: 1999-06-15   Репутация: 45   Хайп: 41   Фаны: 89,000", fill=(0, 0, 0, 255), font=font_bold_md)
            # Speed buttons beveled
            draw_beveled_rect(draw, [1550, 18, 1600, 62], fill=(192, 192, 192, 255))
            draw.text((1565, 25), "||", fill=(0, 0, 0, 255), font=font_bold_md)
            draw_beveled_rect(draw, [1610, 18, 1660, 62], fill=(192, 192, 192, 255))
            draw.text((1628, 25), ">", fill=(0, 0, 0, 255), font=font_bold_md)
        else: # AoE stone layout
            draw.rectangle(hud_bounds, fill=(35, 30, 25, 255), outline=(200, 160, 80, 255), width=3)
            draw.text((60, 25), "ЗОЛОТО: 1,230,000  *  ДАТА: ВЕК III (2001-04-18)  *  СЛАВА: 72%  *  ХАЙП: 89  *  ПОДПИСЧИКИ: 240К", fill=(230, 210, 180, 255), font=font_bold_md)
            draw.text((1520, 25), "ХРОНОС: ⏸  ▶  ▶▶  ▶▶▶", fill=(230, 210, 180, 255), font=font_bold_md)

    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 glowing capsules
            draw_rounded_rect_with_glow(draw, hud_bounds, fill=(240, 248, 255, 200), border_color=(90, 143, 191, 255), border_width=2, radius=16, glow_color=(125, 184, 232), glow_width=6)
            draw.text((60, 25), "Баланс: 4,500,200 руб.  •  Дата: 2009-06-02  •  Репутация: 85★  •  Хайп: 92%  •  Фанаты: 1.2M", fill=(40, 80, 120, 255), font=font_bold_md)
            draw.text((1520, 25), "СКОРОСТЬ:  [ || ]  [ > ]  [ >> ]  [ >>> ]", fill=(40, 80, 120, 255), font=font_bold_md)
        else: # Splinter cell dark tech
            draw.rectangle(hud_bounds, fill=(10, 15, 18, 240), outline=(212, 150, 26, 255), width=2)
            draw.text((50, 25), "FUNDS: $6,780,000 // DATE: 2005-03-22 // REP: 90/100 // HYPE: HIGH // FANS: 2.1M", fill=(212, 150, 26, 255), font=font_bold_md)
            draw.text((1550, 25), "SYSTEM FLOW:  ||  >  >>", fill=(212, 150, 26, 255), font=font_bold_md)

    elif era_id == "era_modern":
        if variant_id == "v1": # iOS modern thin glass
            draw_rounded_rect_with_glow(draw, hud_bounds, fill=(255, 255, 255, 180), border_color=(255, 255, 255, 255), border_width=1, radius=20, glow_color=(0, 0, 0), glow_width=2)
            # Beautiful thin clean text
            draw.text((60, 22), "Баланс: $12,450,000    Дата: 2024-05-25    Репутация: 98/100    Хайп: 95%    Фаны: 8.9M", fill=(50, 50, 50, 255), font=font_bold_md)
            draw.text((1520, 22), "Скорость: ⏸  ▶  ▶▶  ▶▶▶", fill=(50, 50, 50, 255), font=font_bold_md)
        else: # Cyberpunk matte flat panel with glowing cyan
            draw.rectangle(hud_bounds, fill=(15, 18, 22, 255), outline=(0, 240, 255, 255), width=2)
            draw.line([(10, 70), (200, 70)], fill=(255, 0, 85, 255), width=4)
            draw.text((50, 22), "CREDITS: 98,450,200.00 // CALENDAR: 2077.05.25 // CORE STATUS: EXCELLENT // FANS: 54.2M", fill=(0, 240, 255, 255), font=font_bold_md)
            draw.text((1520, 22), "SPEED:: [ PAUSED ] [ PLAY_X1 ] [ PLAY_X3 ]", fill=(0, 240, 255, 255), font=font_bold_md)

    # 5% MODERNITY EASTER EGG INJECTOR (STREET KEY ELEMENT WITH STICKER SHADOW)
    # Each era (except Era 1 which is 100% paper) has EXACTLY ONE element with sticker shadow.
    # Era 2: sticker shadow on era-bar (top HUD) or specific button.
    # Let's specify and draw this "signature" on a specific station based on the era.
    
    # B. LEFT SIDEBAR DRAWER BUTTONS (20, 100 to 300, 820)
    sidebar_bounds = [20, 100, 300, 820]
    btn_labels = ["НОВЫЙ ПРОЕКТ", "КОМАНДА", "СТУДИЯ"]
    
    # Check if this era has signature modernity inside the sidebar
    sig_sidebar = (era_id == "era_8bit" and variant_id == "v1") or (era_id == "era_cd" and variant_id == "v2")

    if era_id == "era_dawn":
        # Draw paper container
        draw_paper_sticker_shadow(draw, [(20, 100), (300, 100), (290, 820), (30, 820)], offset=(8, 8))
        draw.polygon([(20, 100), (300, 100), (290, 820), (30, 820)], fill=(255, 250, 240, 255), outline=INK_CHARCOAL, width=4)
        # Drawer buttons
        for idx, lbl in enumerate(btn_labels):
            y_pos = 140 + idx * 100
            draw_paper_sticker_shadow(draw, [(40, y_pos), (280, y_pos), (275, y_pos+70), (45, y_pos+70)], offset=(4, 4))
            draw.polygon([(40, y_pos), (280, y_pos), (275, y_pos+70), (45, y_pos+70)], fill=(245, 222, 179, 255), outline=INK_CHARCOAL, width=3)
            draw.text((70, y_pos+20), lbl, fill=INK_CHARCOAL, font=font_bold_md)
            
    elif era_id == "era_8bit":
        # Pixel boxes JRPG drawer
        bg_col = (0, 0, 0, 255) if variant_id == "v1" else (80, 0, 20, 255)
        border_col = (255, 255, 255, 255) if variant_id == "v1" else (220, 180, 60, 255)
        
        # 5% MODERNITY EXPLANATION: Era 2 v1 has signature warm paper sticker button "ВЫПУСТИТЬ ИГРУ" inside sidebar!
        draw.rectangle(sidebar_bounds, fill=bg_col, outline=border_col, width=4)
        for idx, lbl in enumerate(btn_labels):
            y_pos = 140 + idx * 100
            draw.rectangle([40, y_pos, 280, y_pos+70], fill=bg_col, outline=border_col, width=3)
            draw.text((90, y_pos+20), f"▶ {lbl}", fill=(255, 255, 255, 255), font=font_bold_md)
            
        if variant_id == "v1": # 5% Modernity Easter Egg: A warm cozy paper "ВЫПУСТИТЬ ИГРУ" button with sticker shadow!
            draw_paper_sticker_shadow(draw, [(40, 700), (280, 700), (280, 770), (40, 770)], offset=(6, 6))
            draw.polygon([(40, 700), (280, 700), (280, 770), (40, 770)], fill=BG_CREAM_PAPER, outline=INK_CHARCOAL, width=4)
            draw.text((58, 722), "ВЫПУСТИТЬ ИГРУ", fill=INK_CHARCOAL, font=font_bold_md)

    elif era_id == "era_16bit":
        if variant_id == "v1": # Bullfrog beige panels
            draw_beveled_rect(draw, sidebar_bounds, fill=(215, 200, 175, 255), light_color=(255, 255, 255, 255), dark_color=(100, 90, 80, 255), width=4)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw_beveled_rect(draw, [40, y_pos, 280, y_pos+70], fill=(190, 175, 150, 255), light_color=(240, 230, 210, 255), dark_color=(100, 90, 80, 255), width=3)
                draw.text((70, y_pos+20), lbl, fill=(40, 30, 20, 255), font=font_bold_md)
            
            # 5% MODERNITY EASTER EGG: A cute warm post-it paper "СХЕМА ПРОЕКТА" sticker in upper-left corner!
            draw_paper_sticker_shadow(draw, [(30, 660), (250, 640), (240, 790), (40, 780)], offset=(6, 6))
            draw.polygon([(30, 660), (250, 640), (240, 790), (40, 780)], fill=(255, 255, 180, 255), outline=INK_CHARCOAL, width=3)
            draw.text((55, 690), "ТЕКУЩИЙ ПРОЕКТ:", fill=INK_CHARCOAL, font=font_regular_sm)
            draw.text((55, 715), "Угонщик v3.0", fill=(200, 50, 50, 255), font=font_bold_md)
        else: # X-COM military graphite
            draw.rectangle(sidebar_bounds, fill=(15, 20, 25, 255), outline=(0, 255, 100, 255), width=2)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw.rectangle([40, y_pos, 280, y_pos+70], fill=(20, 30, 35, 255), outline=(0, 255, 100, 255), width=2)
                draw.text((70, y_pos+20), f"[ {lbl} ]", fill=(0, 255, 100, 255), font=font_bold_md)

    elif era_id == "era_cd":
        if variant_id == "v1": # Win98 look
            draw_beveled_rect(draw, sidebar_bounds, fill=(192, 192, 192, 255), light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3)
            # Add Win98 windows title
            draw.rectangle([25, 105, 295, 135], fill=(0, 0, 128, 255))
            draw.text((35, 110), "Меню студии", fill=(255, 255, 255, 255), font=font_bold_md)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 160 + idx * 100
                draw_beveled_rect(draw, [40, y_pos, 280, y_pos+70], fill=(192, 192, 192, 255), light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3)
                draw.text((70, y_pos+20), lbl, fill=(0, 0, 0, 255), font=font_bold_md)
        else: # AoE stone style
            draw.rectangle(sidebar_bounds, fill=(35, 30, 25, 255), outline=(200, 160, 80, 255), width=3)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw.rectangle([40, y_pos, 280, y_pos+70], fill=(55, 45, 35, 255), outline=(200, 160, 80, 255), width=2)
                draw.text((70, y_pos+20), lbl, fill=(230, 210, 180, 255), font=font_bold_md)

    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 light teal rounded
            draw_rounded_rect_with_glow(draw, sidebar_bounds, fill=(240, 248, 255, 220), border_color=(90, 143, 191, 255), border_width=2, radius=16, glow_color=(125, 184, 232), glow_width=4)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw_rounded_rect_with_glow(draw, [40, y_pos, 280, y_pos+70], fill=(215, 230, 245, 255), border_color=(90, 143, 191, 255), border_width=1, radius=12)
                draw.text((70, y_pos+20), lbl, fill=(40, 80, 120, 255), font=font_bold_md)
        else: # Splinter cell graphite
            draw.rectangle(sidebar_bounds, fill=(10, 15, 18, 240), outline=(212, 150, 26, 255), width=2)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw.rectangle([40, y_pos, 280, y_pos+70], fill=(20, 25, 30, 255), outline=(212, 150, 26, 255), width=1)
                draw.text((70, y_pos+20), lbl, fill=(212, 150, 26, 255), font=font_bold_md)

    elif era_id == "era_modern":
        if variant_id == "v1": # iOS frosted glassmorphism
            draw_rounded_rect_with_glow(draw, sidebar_bounds, fill=(255, 255, 255, 160), border_color=(255, 255, 255, 255), border_width=1, radius=20)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw_rounded_rect_with_glow(draw, [40, y_pos, 280, y_pos+70], fill=(255, 255, 255, 200), border_color=(240, 240, 240, 255), border_width=1, radius=12)
                draw.text((70, y_pos+20), lbl, fill=(50, 50, 50, 255), font=font_bold_md)
                
            # 5% MODERNITY EASTER EGG: A subtle sticker shadow profile badge on the top of the Modern iOS panel!
            draw_paper_sticker_shadow(draw, [(40, 680), (280, 680), (280, 770), (40, 770)], offset=(4, 4))
            draw.polygon([(40, 680), (280, 680), (280, 770), (40, 770)], fill=BG_CREAM_PAPER, outline=INK_CHARCOAL, width=3)
            draw.text((80, 700), "Антон Карпов", fill=INK_CHARCOAL, font=font_bold_md)
            draw.text((80, 735), "Директор Студии", fill=(100, 100, 100, 255), font=font_regular_sm)
            
        else: # Cyberpunk black flat with cyan glowing
            draw.rectangle(sidebar_bounds, fill=(15, 18, 22, 255), outline=(0, 240, 255, 255), width=2)
            for idx, lbl in enumerate(btn_labels):
                y_pos = 140 + idx * 100
                draw.rectangle([40, y_pos, 280, y_pos+70], fill=(20, 25, 30, 255), outline=(255, 0, 85, 255), width=1)
                draw.text((70, y_pos+20), lbl, fill=(0, 240, 255, 255), font=font_bold_md)

    # C. CENTRAL ISOMETRIC ROOM (340, 100 to 1480, 820)
    room_bounds = [340, 100, 1480, 820]
    rx0, ry0, rx1, ry1 = room_bounds
    
    # Draw central workspace frame
    if era_id == "era_dawn":
        draw_paper_sticker_shadow(draw, [(rx0, ry0), (rx1, ry0), (rx1-15, ry1), (rx0+15, ry1)], offset=(10, 10))
        draw.polygon([(rx0, ry0), (rx1, ry0), (rx1-15, ry1), (rx0+15, ry1)], fill=(255, 250, 242, 255), outline=INK_CHARCOAL, width=4)
        # Draw wooden desk and amber monitor (1977 tech)
        draw.rectangle([500, 300, 1300, 700], fill=(210, 180, 140, 255), outline=INK_CHARCOAL, width=3) # Isometric desk placeholder
        draw.rectangle([600, 220, 800, 380], fill=(60, 50, 45, 255), outline=INK_CHARCOAL, width=3) # Bezel
        draw.rectangle([620, 240, 780, 360], fill=(45, 30, 15, 255), outline=(201, 135, 74, 255), width=2) # Amber phosphors screen
        draw.text((640, 280), "ZORK I", fill=(201, 135, 74, 255), font=font_bold_md)
        # Characters: 2 simple retro devs
        draw.ellipse([880, 340, 920, 380], fill=(230, 200, 180, 255), outline=INK_CHARCOAL, width=3)
        draw.rectangle([860, 380, 940, 480], fill=(93, 131, 158, 255), outline=INK_CHARCOAL, width=3) # Coder with sweater
        draw.ellipse([1080, 340, 1120, 380], fill=(230, 200, 180, 255), outline=INK_CHARCOAL, width=3)
        draw.rectangle([1060, 380, 1140, 480], fill=(200, 92, 66, 255), outline=INK_CHARCOAL, width=3) # Designer with sweater
        # View from window (rustic trees)
        draw.rectangle([800, 120, 1020, 220], fill=(135, 206, 235, 255), outline=INK_CHARCOAL, width=3)
        draw.ellipse([850, 160, 900, 210], fill=(34, 139, 34, 255))
        
    elif era_id == "era_8bit":
        bg_col = (0, 0, 10, 255) if variant_id == "v1" else (60, 30, 10, 255)
        border_col = (0, 128, 255, 255) if variant_id == "v1" else (220, 180, 60, 255)
        draw.rectangle(room_bounds, fill=bg_col, outline=border_col, width=4)
        # Pixel grid lines simulating isometric retro ground
        for g in range(rx0 + 50, rx1, 100):
            draw.line([(g, ry0), (g - 150, ry1)], fill=(255, 255, 255, 10), width=2)
        # Pixel Desk
        draw.rectangle([550, 350, 1250, 650], fill=(120, 60, 20, 255) if variant_id == "v2" else (30, 30, 30, 255), outline=border_col, width=3)
        # Pixel-art computers (NES era CRT with pixel graphics)
        draw.rectangle([650, 260, 780, 360], fill=(80, 80, 80, 255), outline=border_col, width=3)
        draw.rectangle([670, 275, 760, 345], fill=(0, 20, 0, 255), outline=(0, 255, 0, 255), width=2)
        draw.rectangle([685, 290, 745, 330], fill=(0, 255, 0, 255)) # Green vector box
        # Characters (NES sprites)
        draw.rectangle([860, 360, 940, 480], fill=(180, 50, 40, 255), outline=border_col, width=3)
        draw.rectangle([1060, 360, 1140, 480], fill=(40, 50, 180, 255), outline=border_col, width=3)
        # Posters (Pixel Mario / Zelda)
        draw.rectangle([450, 130, 520, 220], fill=(255, 60, 60, 255), outline=border_col, width=3)
        draw.rectangle([470, 150, 500, 200], fill=(255, 255, 255, 255)) # Pixel figure on poster
        
    elif era_id == "era_16bit":
        if variant_id == "v1": # Bullfrog wood parquet
            draw.rectangle(room_bounds, fill=(139, 115, 85, 255), outline=INK_CHARCOAL, width=4)
            draw_wood_grain(draw, room_bounds, (139, 115, 85, 255), (100, 80, 60, 255))
            # Desktop and beige computers
            draw.rectangle([550, 350, 1250, 650], fill=(200, 160, 120, 255), outline=INK_CHARCOAL, width=3)
            # Detailed beige CRT monitors
            for cx in [680, 1080]:
                draw.rectangle([cx-60, 240, cx+60, 350], fill=(225, 215, 195, 255), outline=INK_CHARCOAL, width=3)
                draw.rectangle([cx-50, 250, cx+50, 320], fill=(15, 20, 15, 255), outline=(0, 220, 100, 255), width=2)
                draw.text((cx-30, 275), "ThemePC", fill=(0, 220, 100, 255), font=font_bold_md)
        else: # X-COM military command deck
            draw.rectangle(room_bounds, fill=(18, 22, 25, 255), outline=(0, 255, 100, 255), width=2)
            # Holographic terminal grid in the center
            draw.ellipse([750, 380, 1050, 520], fill=(0, 255, 100, 20), outline=(0, 255, 100, 255), width=2)
            draw.line([(900, 280), (900, 480)], fill=(0, 255, 100, 255), width=2)
            draw.text((850, 300), "HOLOSYSTEM 3D", fill=(0, 255, 100, 255), font=font_bold_md)

    elif era_id == "era_cd":
        if variant_id == "v1": # Win98 RCT/Sims 1 stone-wood room
            draw.rectangle(room_bounds, fill=(160, 120, 90, 255), outline=INK_CHARCOAL, width=4)
            # Tileable wooden planks
            for y in range(ry0 + 80, ry1, 80):
                draw.line([(rx0, y), (rx1, y)], fill=(120, 90, 60, 255), width=2)
            # Modern desk and dark grey PC towers
            draw.rectangle([550, 350, 1250, 650], fill=(192, 192, 192, 255), outline=INK_CHARCOAL, width=3)
            # CRT monitors + computer chassis
            draw.rectangle([680-50, 250, 680+50, 350], fill=(220, 220, 220, 255), outline=INK_CHARCOAL, width=3)
            draw.rectangle([680-40, 260, 680+40, 320], fill=(30, 30, 30, 255), outline=INK_CHARCOAL, width=2)
            draw.text((660, 280), "SIMS", fill=(255, 255, 255, 255), font=font_bold_md)
        else: # AoE stone theme
            draw.rectangle(room_bounds, fill=(80, 75, 70, 255), outline=(200, 160, 80, 255), width=4)
            draw_dotted_rect(draw, room_bounds, (80, 75, 70, 255), (55, 50, 45, 255), step=8)
            # Medieval decorations, flags and shields on the walls
            draw.polygon([(900, 120), (950, 150), (900, 220), (850, 150)], fill=(200, 50, 50, 255), outline=(200, 160, 80, 255), width=2) # Shield

    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 bright LCD/HD space
            draw.rectangle(room_bounds, fill=(235, 242, 250, 255), outline=(90, 143, 191, 255), width=4)
            # Glossy double LCD screen monitors
            draw.rectangle([550, 350, 1250, 650], fill=(255, 255, 255, 255), outline=(150, 180, 210, 255), width=2)
            for cx in [680, 1080]:
                draw.rectangle([cx-80, 220, cx+80, 330], fill=(40, 40, 40, 255), outline=(90, 143, 191, 255), width=3) # Flat Screen
                draw.rectangle([cx-75, 225, cx+75, 310], fill=(20, 50, 80, 255))
                # Glowing Sims diamond on screen
                draw.polygon([(cx, 240), (cx+15, 260), (cx, 280), (cx-15, 260)], fill=(125, 232, 140, 255))
        else: # Splinter Cell Dark HUD Mature Room
            draw.rectangle(room_bounds, fill=(15, 18, 20, 255), outline=(212, 150, 26, 255), width=2)
            # Cool neon green matrix lines or server racks in background
            draw.rectangle([1150, 150, 1350, 550], fill=(25, 30, 35, 255), outline=(0, 255, 100, 255), width=2) # Server rack

    elif era_id == "era_modern":
        if variant_id == "v1": # iOS stream room setup
            draw.rectangle(room_bounds, fill=(245, 245, 247, 255), outline=(255, 255, 255, 255), width=4)
            # Smooth desk
            draw.rounded_rectangle([520, 360, 1280, 640], radius=16, fill=(255, 255, 255, 255), outline=(230, 230, 230, 255), width=2)
            # Streaming Ring Light
            draw.ellipse([640, 180, 720, 260], fill=(255, 255, 255, 200), outline=(255, 255, 255, 255), width=6)
            # Dual 4K display monitors
            for cx in [780, 1080]:
                draw.rectangle([cx-90, 200, cx+90, 310], fill=(15, 15, 15, 255), outline=(220, 220, 220, 255), width=2)
                draw.rectangle([cx-87, 203, cx+87, 295], fill=(30, 30, 30, 255))
                draw.text((cx-40, 240), "PREMIUM v2", fill=(150, 150, 150, 255), font=font_bold_md)
        else: # Cyberpunk Glitched Dark Room
            draw.rectangle(room_bounds, fill=(12, 14, 18, 255), outline=(255, 0, 85, 255), width=2)
            # VR immersion set, camera wireframe
            draw.rectangle([1150, 150, 1350, 450], fill=(18, 22, 28, 255), outline=(0, 240, 255, 255), width=2)
            draw.text((1180, 280), "[ VR CORNER ]", fill=(0, 240, 255, 255), font=font_bold_md)

    # D. RIGHT SIDEBAR EVENT FEED (1500, 100 to 1900, 820)
    feed_bounds = [1500, 100, 1900, 820]
    fx0, fy0, fx1, fy1 = feed_bounds
    
    card_text_1 = "ИГРА ВЫПУЩЕНА"
    card_desc_1 = "Ваша игра Маяк Понг успешно поступила в продажу!"
    card_text_2 = "НАЙДЕН КАДИДАТ"
    card_desc_2 = "Младший геймдизайнер Илья готов присоединиться к студии."
    
    # Check if this era has signature modernity inside the Event Feed
    sig_feed = (era_id == "era_online" and variant_id == "v1")

    if era_id == "era_dawn":
        draw_paper_sticker_shadow(draw, [(fx0, fy0), (fx1, fy0), (fx1-10, fy1), (fx0+10, fy1)], offset=(8, 8))
        draw.polygon([(fx0, fy0), (fx1, fy0), (fx1-10, fy1), (fx0+10, fy1)], fill=(255, 250, 240, 255), outline=INK_CHARCOAL, width=4)
        # Event card 1
        draw_paper_sticker_shadow(draw, [(1520, 140), (1880, 140), (1875, 320), (1525, 320)], offset=(4, 4))
        draw.polygon([(1520, 140), (1880, 140), (1875, 320), (1525, 320)], fill=(245, 222, 179, 255), outline=INK_CHARCOAL, width=3)
        draw.text((1540, 160), card_text_1, fill=INK_CHARCOAL, font=font_bold_md)
        draw.text((1540, 200), card_desc_1[:30] + "...", fill=INK_CHARCOAL, font=font_regular_sm)
        # Event card 2
        draw_paper_sticker_shadow(draw, [(1520, 360), (1880, 360), (1875, 540), (1525, 540)], offset=(4, 4))
        draw.polygon([(1520, 360), (1880, 360), (1875, 540), (1525, 540)], fill=(245, 222, 179, 255), outline=INK_CHARCOAL, width=3)
        draw.text((1540, 380), card_text_2, fill=INK_CHARCOAL, font=font_bold_md)
        draw.text((1540, 420), card_desc_2[:30] + "...", fill=INK_CHARCOAL, font=font_regular_sm)
        
    elif era_id == "era_8bit":
        bg_col = (0, 0, 0, 255) if variant_id == "v1" else (80, 0, 20, 255)
        border_col = (0, 128, 255, 255) if variant_id == "v1" else (220, 180, 60, 255)
        draw.rectangle(feed_bounds, fill=bg_col, outline=border_col, width=4)
        # Stacks of pixel event cards
        for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
            y_pos = 140 + idx * 220
            draw.rectangle([1520, y_pos, 1880, y_pos+180], fill=bg_col, outline=border_col, width=3)
            draw.text((1540, y_pos+20), f"* {lbl}", fill=(255, 255, 255, 255), font=font_bold_md)
            draw.text((1540, y_pos+60), desc[:25] + "...", fill=(255, 255, 255, 255), font=font_regular_sm)

    elif era_id == "era_16bit":
        if variant_id == "v1": # Bullfrog Beige metal style
            draw_beveled_rect(draw, feed_bounds, fill=(215, 200, 175, 255), light_color=(255, 255, 255, 255), dark_color=(100, 90, 80, 255), width=4)
            # Double cards with beveled frames
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw_beveled_rect(draw, [1520, y_pos, 1880, y_pos+180], fill=(190, 175, 150, 255), light_color=(240, 230, 210, 255), dark_color=(100, 90, 80, 255), width=3)
                draw.text((1540, y_pos+20), lbl, fill=(40, 30, 20, 255), font=font_bold_md)
                draw.text((1540, y_pos+60), desc[:28] + "...", fill=(40, 30, 20, 255), font=font_regular_sm)
        else: # X-COM graphite military style
            draw.rectangle(feed_bounds, fill=(15, 20, 25, 255), outline=(0, 255, 100, 255), width=2)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw.rectangle([1520, y_pos, 1880, y_pos+180], fill=(20, 30, 35, 255), outline=(0, 255, 100, 255), width=2)
                draw.text((1540, y_pos+20), f">> {lbl}", fill=(0, 255, 100, 255), font=font_bold_md)
                draw.text((1540, y_pos+60), desc[:28] + "...", fill=(0, 255, 100, 255), font=font_regular_sm)

    elif era_id == "era_cd":
        if variant_id == "v1": # Win98 standard look
            draw_beveled_rect(draw, feed_bounds, fill=(192, 192, 192, 255), light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3)
            # Add blue Windows title strip
            draw.rectangle([1505, 105, 1895, 135], fill=(0, 0, 128, 255))
            draw.text((1515, 110), "Уведомления", fill=(255, 255, 255, 255), font=font_bold_md)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 160 + idx * 220
                draw_beveled_rect(draw, [1520, y_pos, 1880, y_pos+180], fill=(192, 192, 192, 255), light_color=(255, 255, 255, 255), dark_color=(128, 128, 128, 255), width=3)
                draw.text((1540, y_pos+20), lbl, fill=(0, 0, 0, 255), font=font_bold_md)
                draw.text((1540, y_pos+60), desc[:28] + "...", fill=(50, 50, 50, 255), font=font_regular_sm)
        else: # AoE stone theme
            draw.rectangle(feed_bounds, fill=(35, 30, 25, 255), outline=(200, 160, 80, 255), width=3)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw.rectangle([1520, y_pos, 1880, y_pos+180], fill=(55, 45, 35, 255), outline=(200, 160, 80, 255), width=2)
                draw.text((1540, y_pos+20), lbl, fill=(230, 210, 180, 255), font=font_bold_md)

    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 glowing capsules
            # 5% MODERNITY EASTER EGG: A warm cream paper "Уведомления о новых играх" sticker card with soft sticker shadow!
            draw_rounded_rect_with_glow(draw, feed_bounds, fill=(240, 248, 255, 220), border_color=(90, 143, 191, 255), border_width=2, radius=16)
            
            # Draw one cozy paper sticker event card
            draw_paper_sticker_shadow(draw, [(1520, 140), (1880, 140), (1880, 320), (1520, 320)], offset=(6, 6))
            draw.polygon([(1520, 140), (1880, 140), (1880, 320), (1520, 320)], fill=BG_CREAM_PAPER, outline=INK_CHARCOAL, width=3)
            draw.text((1540, 160), card_text_1, fill=INK_CHARCOAL, font=font_bold_md)
            draw.text((1540, 200), card_desc_1[:30] + "...", fill=INK_CHARCOAL, font=font_regular_sm)
            
            # Draw standard Sims 3 glassy card for card 2
            draw_rounded_rect_with_glow(draw, [1520, 360, 1880, 540], fill=(215, 230, 245, 255), border_color=(90, 143, 191, 255), border_width=1, radius=12)
            draw.text((1540, 380), card_text_2, fill=(40, 80, 120, 255), font=font_bold_md)
            draw.text((1540, 420), card_desc_2[:30] + "...", fill=(60, 90, 120, 255), font=font_regular_sm)
        else: # Splinter cell dark tech
            draw.rectangle(feed_bounds, fill=(10, 15, 18, 240), outline=(212, 150, 26, 255), width=2)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw.rectangle([1520, y_pos, 1880, y_pos+180], fill=(20, 25, 30, 255), outline=(212, 150, 26, 255), width=1)
                draw.text((1540, y_pos+20), lbl, fill=(212, 150, 26, 255), font=font_bold_md)

    elif era_id == "era_modern":
        if variant_id == "v1": # iOS frosted glass cards
            draw_rounded_rect_with_glow(draw, feed_bounds, fill=(255, 255, 255, 160), border_color=(255, 255, 255, 255), border_width=1, radius=20)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw_rounded_rect_with_glow(draw, [1520, y_pos, 1880, y_pos+180], fill=(255, 255, 255, 200), border_color=(240, 240, 240, 255), border_width=1, radius=12)
                draw.text((1540, y_pos+20), lbl, fill=(50, 50, 50, 255), font=font_bold_md)
                draw.text((1540, y_pos+60), desc[:30] + "...", fill=(100, 100, 100, 255), font=font_regular_sm)
        else: # Cyberpunk glitched neon cards
            draw.rectangle(feed_bounds, fill=(15, 18, 22, 255), outline=(0, 240, 255, 255), width=2)
            for idx, (lbl, desc) in enumerate([(card_text_1, card_desc_1), (card_text_2, card_desc_2)]):
                y_pos = 140 + idx * 220
                draw.rectangle([1520, y_pos, 1880, y_pos+180], fill=(20, 25, 30, 255), outline=(255, 0, 85, 255), width=1)
                draw.text((1540, y_pos+20), lbl, fill=(0, 240, 255, 255), font=font_bold_md)

    # E. BOTTOM GAME RELEASE SHELF (20, 840 to 1900, 1060)
    shelf_bounds = [20, 840, 1900, 1060]
    shx0, shy0, shx1, shy1 = shelf_bounds

    if era_id == "era_dawn":
        draw_paper_sticker_shadow(draw, [(shx0, shy0), (shx1, shy0), (shx1-5, shy1), (shx0+5, shy1)], offset=(8, 8))
        draw.polygon([(shx0, shy0), (shx1, shy0), (shx1-5, shy1), (shx0+5, shy1)], fill=(255, 250, 240, 255), outline=INK_CHARCOAL, width=4)
        
        # Shelf line (rustic wood planks)
        draw.line([(50, 980), (1870, 980)], fill=INK_CHARCOAL, width=6)
        draw.text((80, 855), "АРХИВ ВЫПУЩЕННЫХ ИГР", fill=INK_CHARCOAL, font=font_bold_md)
        # Release Box 1: Atari manual shape
        draw_paper_sticker_shadow(draw, [(200, 875), (320, 875), (320, 975), (200, 975)], offset=(4, 4))
        draw.polygon([(200, 875), (320, 875), (320, 975), (200, 975)], fill=(200, 92, 66, 255), outline=INK_CHARCOAL, width=3)
        draw.text((215, 915), "ПОНГ", fill=INK_CHARCOAL, font=font_bold_md)
        # Release Box 2
        draw_paper_sticker_shadow(draw, [(360, 875), (480, 875), (480, 975), (360, 975)], offset=(4, 4))
        draw.polygon([(360, 875), (480, 875), (480, 975), (360, 975)], fill=(229, 169, 59, 255), outline=INK_CHARCOAL, width=3)
        draw.text((375, 915), "ЗОРК", fill=INK_CHARCOAL, font=font_bold_md)
        
    elif era_id == "era_8bit":
        bg_col = (0, 0, 0, 255) if variant_id == "v1" else (80, 0, 20, 255)
        border_col = (0, 128, 255, 255) if variant_id == "v1" else (220, 180, 60, 255)
        draw.rectangle(shelf_bounds, fill=bg_col, outline=border_col, width=4)
        draw.text((80, 855), "АРХИВ ВЫПУЩЕННЫХ КАРТРИДЖЕЙ", fill=(255, 255, 255, 255) if variant_id == "v1" else (255, 240, 200, 255), font=font_bold_md)
        draw.line([(50, 980), (1870, 980)], fill=border_col, width=4)
        # Pixel cartridges shapes
        for cx in [200, 360, 520]:
            draw.rectangle([cx, 880, cx+110, 975], fill=(50, 50, 50, 255), outline=border_col, width=2)
            draw.rectangle([cx+15, 890, cx+95, 950], fill=(180, 30, 30, 255)) # Label
            draw.text((cx+20, 910), "NES", fill=(255, 255, 255, 255), font=font_regular_sm)

    elif era_id == "era_16bit":
        if variant_id == "v1": # Bullfrog wood design shelf
            draw_beveled_rect(draw, shelf_bounds, fill=(215, 200, 175, 255), light_color=(255, 255, 255, 255), dark_color=(100, 90, 80, 255), width=4)
            draw.text((80, 852), "ПОЛКА УСПЕШНЫХ ИЗДАНИЙ (16-БИТ CD)", fill=(40, 30, 20, 255), font=font_bold_md)
            # CD cases
            draw.line([(50, 980), (1870, 980)], fill=(100, 80, 60, 255), width=6)
            for cx in [200, 360, 520]:
                draw_beveled_rect(draw, [cx, 880, cx+120, 975], fill=(225, 225, 225, 255), light_color=(255, 255, 255, 255), dark_color=(150, 150, 150, 255), width=2)
                draw.rectangle([cx+10, 890, cx+110, 965], fill=(42, 111, 219, 255), outline=INK_CHARCOAL, width=2) # CD insert label
                draw.text((cx+15, 915), "THEME", fill=(255, 255, 255, 255), font=font_regular_sm)
        else: # X-COM military command deck shelf
            draw.rectangle(shelf_bounds, fill=(15, 20, 25, 255), outline=(0, 255, 100, 255), width=2)
            draw.text((80, 852), "ТАКТИЧЕСКИЙ АРХИВ ПРОЕКТОВ // СТАТУС: ЗАВЕРШЕНЫ", fill=(0, 255, 100, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(0, 255, 100, 255), width=2)

    elif era_id == "era_cd":
        # 5% MODERNITY EASTER EGG: In Era 4 v1 (Win98 Gray), the bottom game release shelf is the cozy warm paper shelf!
        if variant_id == "v1": 
            draw_paper_sticker_shadow(draw, [(shx0, shy0), (shx1, shy0), (shx1-5, shy1), (shx0+5, shy1)], offset=(8, 8))
            draw.polygon([(shx0, shy0), (shx1, shy0), (shx1-5, shy1), (shx0+5, shy1)], fill=(255, 250, 240, 255), outline=INK_CHARCOAL, width=4)
            draw.text((80, 852), "АРХИВ ДЕВЕЛОПЕРА (Cozy 2026 Archive)", fill=INK_CHARCOAL, font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=INK_CHARCOAL, width=4)
            # Beautiful paper style covers on the Win98 shelf!
            for cx in [200, 360, 520]:
                draw_paper_sticker_shadow(draw, [(cx, 880), (cx+120, 880), (cx+120, 975), (cx, 975)], offset=(4, 4))
                draw.polygon([(cx, 880), (cx+120, 880), (cx+120, 975), (cx, 975)], fill=(245, 222, 179, 255), outline=INK_CHARCOAL, width=3)
                draw.text((cx+15, 920), "WIN98", fill=INK_CHARCOAL, font=font_bold_md)
        else: # AoE stone theme shelf
            draw.rectangle(shelf_bounds, fill=(35, 30, 25, 255), outline=(200, 160, 80, 255), width=3)
            draw.text((80, 852), "СОКРОВИЩНИЦА ИМПЕРИИ (DVD-ИЗДАНИЯ)", fill=(230, 210, 180, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(200, 160, 80, 255), width=3)

    elif era_id == "era_online":
        if variant_id == "v1": # Sims 3 glassy rounded shelf
            draw_rounded_rect_with_glow(draw, shelf_bounds, fill=(240, 248, 255, 220), border_color=(90, 143, 191, 255), border_width=2, radius=16)
            draw.text((80, 852), "Цифровая полка релизов (Blu-ray / DVD)", fill=(40, 80, 120, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(90, 143, 191, 255), width=3)
            for cx in [200, 360, 520]:
                draw_rounded_rect_with_glow(draw, [cx, 880, cx+110, 975], fill=(255, 255, 255, 255), border_color=(90, 143, 191, 255), border_width=1, radius=8)
                draw.rectangle([cx+10, 890, cx+100, 965], fill=(0, 162, 232, 255)) # DVD sleeve cover mockup
                draw.text((cx+20, 915), "SIMS", fill=(255, 255, 255, 255), font=font_bold_md)
        else: # Splinter cell dark tech shelf
            draw.rectangle(shelf_bounds, fill=(10, 15, 18, 240), outline=(212, 150, 26, 255), width=2)
            draw.text((80, 852), "COMPLETED MISSION ARCHIVES (HD DVD)", fill=(212, 150, 26, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(212, 150, 26, 255), width=2)

    elif era_id == "era_modern":
        if variant_id == "v1": # iOS glass shelf layout
            draw_rounded_rect_with_glow(draw, shelf_bounds, fill=(255, 255, 255, 160), border_color=(255, 255, 255, 255), border_width=1, radius=20)
            draw.text((80, 852), "Портфолио приложений (App Store / Steam)", fill=(50, 50, 50, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(220, 220, 220, 255), width=2)
            for cx in [200, 360, 520]:
                draw_rounded_rect_with_glow(draw, [cx, 885, cx+100, 970], fill=(255, 255, 255, 200), border_color=(230, 230, 230, 255), border_width=1, radius=12)
                draw.text((cx+15, 915), "MOBILE", fill=(100, 100, 100, 255), font=font_regular_sm)
        else: # Cyberpunk glitched digital shelf
            draw.rectangle(shelf_bounds, fill=(15, 18, 22, 255), outline=(0, 240, 255, 255), width=2)
            draw.text((80, 852), "PROJECT HISTORY STACK (DECENTRALIZED ARCHIVE)", fill=(0, 240, 255, 255), font=font_bold_md)
            draw.line([(50, 980), (1870, 980)], fill=(255, 0, 85, 255), width=2)

    # 3. EXTRA DECORATIVE OVERLAYS (LABEL INDICATING THE MOCKUP MODE & STYLE)
    # A handsome banner showing the specific era and variant name
    draw_paper_sticker_shadow(draw, [(1250, 20), (1450, 20), (1440, 60), (1260, 60)], offset=(4, 4))
    draw.polygon([(1250, 20), (1450, 20), (1440, 60), (1260, 60)], fill=BG_CREAM_PAPER, outline=INK_CHARCOAL, width=2)
    # Let's map names nicely on Russian
    labels = {
        "era_dawn": "Эра 1 — Заря",
        "era_8bit": "Эра 2 — 8-Бит",
        "era_16bit": "Эра 3 — 16-Бит",
        "era_cd": "Эра 4 — CD/3D",
        "era_online": "Эра 5 — Онлайн/HD",
        "era_modern": "Эра 6 — Современность"
    }
    era_txt = f"{labels[era_id]} ({variant_id.upper()})"
    draw.text((1275, 28), era_txt, fill=INK_CHARCOAL, font=font_regular_sm)

    # 4. SAVE MOCKUP FILE
    filepath = os.path.join(OUTPUT_DIR, filename)
    img.save(filepath, "PNG")
    print(f"Saved concept mockup to {filepath}")

# ----------------- PIPELINE COMPILER -----------------
concepts_manifest = [
    {"filename": "concept_era1_v1_paper_dawn.png", "era": "era_dawn", "variant": "v1"},
    {"filename": "concept_era1_v2_paper_warmer.png", "era": "era_dawn", "variant": "v2"},
    {"filename": "concept_era2_v1_nes.png", "era": "era_8bit", "variant": "v1"},
    {"filename": "concept_era2_v2_8bit_warmer.png", "era": "era_8bit", "variant": "v2"},
    {"filename": "concept_era3_v1_bullfrog.png", "era": "era_16bit", "variant": "v1"},
    {"filename": "concept_era3_v2_xcom.png", "era": "era_16bit", "variant": "v2"},
    {"filename": "concept_era4_v1_win98.png", "era": "era_cd", "variant": "v1"},
    {"filename": "concept_era4_v2_aoe.png", "era": "era_cd", "variant": "v2"},
    {"filename": "concept_era5_v1_sims3.png", "era": "era_online", "variant": "v1"},
    {"filename": "concept_era5_v2_witcher.png", "era": "era_online", "variant": "v2"},
    {"filename": "concept_era6_v1_ios.png", "era": "era_modern", "variant": "v1"},
    {"filename": "concept_era6_v2_gta5.png", "era": "era_modern", "variant": "v2"}
]

def compile_dashboard():
    print("Compiling responsive 6x2 grid dashboard HTML: concepts_grid.html...")
    
    html_content = """<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>GameDevTitan — Дашборд Концептов UI Эволюции v2</title>
    <style>
        @import url('https://fonts.googleapis.com/css2?family=Outfit:wght@300;400;600;800&family=Onest:wght@300;400;600;700&display=swap');
        
        body {
            font-family: 'Onest', sans-serif;
            background-color: #161512;
            color: #E6DFD3;
            margin: 0;
            padding: 40px 20px;
        }

        header {
            max-width: 1400px;
            margin: 0 auto 40px auto;
            text-align: center;
            border-bottom: 2px solid #332E27;
            padding-bottom: 30px;
        }

        h1 {
            font-family: 'Outfit', sans-serif;
            font-size: 3rem;
            font-weight: 800;
            color: #F9F6E6;
            margin: 0 0 10px 0;
            letter-spacing: -0.02em;
            text-transform: uppercase;
            background: linear-gradient(135deg, #F4D068, #E27B58);
            -webkit-background-clip: text;
            -webkit-text-fill-color: transparent;
        }

        p.subtitle {
            font-size: 1.2rem;
            color: #C1B8A5;
            max-width: 800px;
            margin: 0 auto;
            line-height: 1.6;
        }

        .stable-legend {
            display: flex;
            justify-content: center;
            gap: 20px;
            margin-top: 25px;
            flex-wrap: wrap;
        }

        .legend-item {
            font-size: 0.9rem;
            background-color: #26241F;
            padding: 8px 16px;
            border-radius: 20px;
            border: 1px dashed #5C5548;
            color: #F9F6E6;
            font-weight: 600;
        }

        .era-section {
            max-width: 1400px;
            margin: 0 auto 60px auto;
            background-color: #1F1D18;
            border: 2px solid #2B2822;
            border-radius: 24px;
            padding: 30px;
            box-shadow: 0 20px 40px rgba(0,0,0,0.4);
        }

        .era-header {
            border-left: 6px solid #F4D068;
            padding-left: 15px;
            margin-bottom: 35px;
        }

        .era-title {
            font-family: 'Outfit', sans-serif;
            font-size: 1.8rem;
            font-weight: 800;
            color: #F9F6E6;
            margin: 0 0 5px 0;
        }

        .era-desc {
            font-size: 1rem;
            color: #C1B8A5;
            margin: 0;
        }

        .grid-6x2 {
            display: grid;
            grid-template-columns: 1fr 1fr;
            gap: 40px;
        }

        .concept-card {
            background-color: #2D2922;
            border: 2px solid #3F392F;
            border-radius: 16px;
            overflow: hidden;
            box-shadow: 0 10px 20px rgba(0,0,0,0.3);
            transition: all 0.3s cubic-bezier(0.25, 0.8, 0.25, 1);
            position: relative;
        }

        .concept-card:hover {
            transform: scale(1.02);
            border-color: #F4D068;
            box-shadow: 0 20px 45px rgba(244, 208, 104, 0.15);
        }

        .card-img-wrapper {
            position: relative;
            aspect-ratio: 16 / 9;
            width: 100%;
            background-color: #000;
        }

        .concept-img {
            width: 100%;
            height: 100%;
            object-fit: cover;
            display: block;
        }

        .card-meta {
            padding: 20px;
            border-top: 2px solid #3F392F;
        }

        .card-title-bar {
            display: flex;
            justify-content: space-between;
            align-items: center;
            margin-bottom: 12px;
        }

        .card-variant {
            font-family: 'Outfit', sans-serif;
            font-size: 1.2rem;
            font-weight: 800;
            color: #F9F6E6;
        }

        .badge-ref {
            font-size: 0.8rem;
            background-color: #E27B58;
            color: #161512;
            padding: 4px 10px;
            border-radius: 8px;
            font-weight: 800;
            text-transform: uppercase;
        }

        .card-description {
            font-size: 0.95rem;
            color: #C1B8A5;
            line-height: 1.5;
            margin: 0 0 15px 0;
        }

        .modern-explanation {
            font-size: 0.85rem;
            background-color: rgba(244, 208, 104, 0.05);
            border-left: 3px solid #F4D068;
            padding: 8px 12px;
            margin: 0;
            color: #D6CCA9;
            border-radius: 0 6px 6px 0;
        }

        .concept-badge {
            position: absolute;
            top: 15px;
            left: 15px;
            background-color: #F9F6E6;
            color: #161512;
            padding: 6px 12px;
            border-radius: 12px;
            font-weight: 800;
            font-size: 0.8rem;
            box-shadow: 0 4px 8px rgba(0,0,0,0.3);
            text-transform: uppercase;
            border: 2px solid #1B1410;
        }
    </style>
</head>
<body>

    <header>
        <h1>GameDevTitan — Дашборд Эволюции UI v2</h1>
        <p class="subtitle">
            Радикальная смена эстетики интерфейса по эпохам на основе реальных игр прошлых десятилетий. 
            Ниже представлены 12 полноэкранных концепт-артов (размер 1920x1080), сгенерированных субагентами Antigravity. Выберите предпочтительный вариант (V1 или V2) для каждой эпохи.
        </p>
        
        <div class="stable-legend">
            <div class="legend-item">✓ Top HUD Сверху (Фиксирован)</div>
            <div class="legend-item">✓ Левый Слайдер Кнопок (Фиксирован)</div>
            <div class="legend-item">✓ Центральная Изометрия (Фиксирован)</div>
            <div class="legend-item">✓ Правая Лента Новостей (Фиксирован)</div>
            <div class="legend-item">✓ Нижняя Полка Релизов (Фиксирован)</div>
        </div>
    </header>

    <main>
"""
    
    # Render eras one by one
    eras = [
        {"id": "era_dawn", "title": "Эпоха 1 — Заря (1972–1982)", "desc": "Cozy теплый бумажный стиль, CRT-пейзажи, амбер-фосфор ЭЛТ."},
        {"id": "era_8bit", "title": "Эпоха 2 — 8-Бит (1983–1988)", "desc": "Пиксельные рамки 8x8, NES/Famicom эстетика JRPG диалоговых боксов."},
        {"id": "era_16bit", "title": "Эпоха 3 — 16-Бит / Bullfrog (1989–1995)", "desc": "Клепаный бежевый skeuomorphism, выпуклые beveled кнопки, изометрический паркет."},
        {"id": "era_cd", "title": "Эпоха 4 — CD/3D (1996–2002)", "desc": "Windows 98 game-chrome или каменный/золотой стиль Age of Empires II."},
        {"id": "era_online", "title": "Эпоха 5 — Онлайн/HD (2003–2013)", "desc": "Translucent сине-стеклянные Sims 3-капсулы с мягким glow или тактический Splinter Cell."},
        {"id": "era_modern", "title": "Эпоха 6 — Карман и Поток (2013–наши дни)", "desc": "iOS-flat glassmorphism с размытием заднего плана или неоновый киберпанк."}
    ]

    for era in eras:
        era_concepts = [c for c in concepts_manifest if c["era"] == era["id"]]
        
        html_content += f"""
        <section class="era-section">
            <div class="era-header">
                <h2 class="era-title">{era["title"]}</h2>
                <p class="era-desc">{era["desc"]}</p>
            </div>
            <div class="grid-6x2">
        """
        
        for c in era_concepts:
            is_v1 = c["variant"] == "v1"
            
            # Form detailed descriptions based on our style guide
            desc_map = {
                "era_dawn": {
                    "v1": "Текущий paper+ink+sticker стиль. Гараж 1977 с амбер CRT-монитором, постеры-рукоделие, узкий бумажный HUD сверху.",
                    "v2": "Альтернативный вариант: более сочная бумага, больше теплых деталей быта (table lamp glow, terracotta mug со стилизованным паром)."
                },
                "era_8bit": {
                    "v1": "NES-эстетика: пиксельные рамки синие на черном, JRPG J-Box со стрелочкой. 5% современности: бумажный стикер выпуска игры.",
                    "v2": "Famicom Disk System: оранжево-кремовые теплые рамки, пиксельный паркет и деревянная мебель, чекерборд текстуры."
                },
                "era_16bit": {
                    "v1": "Theme Park / SimCity 2000: бежевые панели с заклёпками, деревянный пол, всплывающий жёлтый стикер в качестве 5% современности.",
                    "v2": "X-COM военный штаб: темно-графитовый командный пункт с ярко-зелёными CRT сетками и голографической системой в центре."
                },
                "era_cd": {
                    "v1": "Windows 98 game-chrome: серый металл, beveled кнопки, синяя строка заголовка. 5% современности: деревянная полка релизов.",
                    "v2": "Age of Empires II / Diablo II: массивный каменный срез с золотой окантовкой, ALL CAPS шрифты, фэнтезийное литье."
                },
                "era_online": {
                    "v1": "The Sims 3: сине-стеклянные скругленные капсулы с мягким glow, LCD-экраны. 5% современности: бумажное стикер-уведомление.",
                    "v2": "Splinter Cell Mature Mode: темно-угольные капсулы с неоновой оранжевой HUD-подсветкой и серьезными тонкими шрифтами."
                },
                "era_modern": {
                    "v1": "iOS-flat Glassmorphism: frosted glass HUD с backdrop-blur, стрим-комната с VR, 5% современности: стикер-бейдж Антона сверху.",
                    "v2": "Cyberpunk Neon: матовый темный углепластик с пронзительным неоновым голубым (cyan) и розовым (magenta) свечением."
                }
            }
            
            ref_map = {
                "era_dawn": {"v1": "Atari 2600", "v2": "Zork manuals"},
                "era_8bit": {"v1": "NES final fantasy", "v2": "Famicom UI"},
                "era_16bit": {"v1": "SimCity 2000", "v2": "X-COM (1994)"},
                "era_cd": {"v1": "Win98 / RCT", "v2": "Age of Empires II"},
                "era_online": {"v1": "The Sims 3", "v2": "Splinter Cell"},
                "era_modern": {"v1": "iOS Flat Glass", "v2": "Cyberpunk HUD"}
            }
            
            c_desc = desc_map[c["era"]][c["variant"]]
            c_ref = ref_map[c["era"]][c["variant"]]
            variant_name = "Вариант V1" if is_v1 else "Вариант V2"
            
            # Modernity tag highlight
            modernity_desc = {
                "era_dawn": "Базовый стиль 2026: 100% современный бумажный трибьют.",
                "era_8bit": "Пасхалка 5%: бумажный стикер 'ВЫПУСТИТЬ ИГРУ' с мягкой тенью среди NES-пикселей.",
                "era_16bit": "Пасхалка 5%: бумажная наклейка-стикер текущего проекта в левом углу.",
                "era_cd": "Пасхалка 5%: теплая бумажная полка релизов (сохраняется как архив девелопера).",
                "era_online": "Пасхалка 5%: теплое бумажное уведомление с тенью в ленте событий.",
                "era_modern": "Пасхалка 5%: warm-paper стикер-бейдж с профилем игрока сверху."
            }[c["era"]]

            html_content += f"""
                <div class="concept-card">
                    <div class="concept-badge">{variant_name}</div>
                    <div class="card-img-wrapper">
                        <img src="{c["filename"]}" alt="{c_desc}" class="concept-img" loading="lazy">
                    </div>
                    <div class="card-meta">
                        <div class="card-title-bar">
                            <span class="card-variant">{variant_name}</span>
                            <span class="badge-ref">{c_ref}</span>
                        </div>
                        <p class="card-description">{c_desc}</p>
                        <p class="modern-explanation">🐣 <strong>Пасхалка (5%):</strong> {modernity_desc}</p>
                    </div>
                </div>
            """
            
        html_content += """
            </div>
        </section>
        """

    html_content += """
    </main>
</body>
</html>
"""
    
    grid_path = os.path.join(OUTPUT_DIR, "concepts_grid.html")
    with open(grid_path, "w", encoding="utf-8") as f:
        f.write(html_content)
    print(f"Saved gallery grid dashboard to {grid_path}")

# ----------------- MAIN PIPELINE RUNNER -----------------
if __name__ == "__main__":
    print("Initializing UI Evolution v2 Concept Generator...")
    for c in concepts_manifest:
        generate_concept(c["era"], c["variant"], c["filename"])
    
    compile_dashboard()
    print("--------------------------------------------------")
    print("ALL 12 RETINA CONCEPT MOCKUPS & GRID COMPLED SUCCESSFULLY!")
    print("--------------------------------------------------")
