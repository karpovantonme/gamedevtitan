import os
from PIL import Image, ImageDraw, ImageFont

# Ensure target folder exists
output_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/covers"
os.makedirs(output_dir, exist_ok=True)

# Color Palette (2D-2026 Professional Edition)
BG_PAPER = (242, 231, 211, 255)        # #F2E7D3 Warm Paper
INK_CHARCOAL = (27, 20, 16, 255)       # #1B1410 Ink Charcoal
SHADOW_COLOR = (27, 20, 16, 255)       # Solid shadow offset

# Muted Pastel Accent Colors
GOLD = (226, 177, 60, 255)             # #E2B13C Warm Gold
SAGE = (122, 154, 126, 255)            # #7A9A7E Muted Sage
TERRACOTTA = (200, 92, 66, 255)        # #C85C42 Terracotta Red
DUSTY_BLUE = (93, 131, 158, 255)       # #5D839E Dusty Blue
VIOLET = (124, 82, 125, 255)           # #7C527D Vintage Violet
NAVY = (43, 62, 80, 255)               # #2B3E50 Deep Navy
SOFT_CREAM = (239, 232, 216, 255)      # #EFE8D8 Cream Accent
NEON_BLUE = (0, 220, 255, 255)         # Neon Blue for Era 5
NEON_RED = (255, 60, 90, 255)          # Neon Red for Era 5
BLACK_PLASTIC = (35, 35, 35, 255)      # Dark grey for borders
WHITE_GREY = (225, 225, 225, 255)      # Light grey

# Load Fonts
FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"
try:
    font_title = ImageFont.truetype(FONT_PATH, 28, index=1)  # Helvetica Bold
    font_subtitle = ImageFont.truetype(FONT_PATH, 16, index=1)
    font_genre = ImageFont.truetype(FONT_PATH, 20, index=1)
except Exception:
    font_title = ImageFont.load_default()
    font_subtitle = ImageFont.load_default()
    font_genre = ImageFont.load_default()

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=3, offset=(4, 4)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=3, offset=(4, 4)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=3, offset=(4, 4)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def create_base_cover(genre_name, theme_name):
    img = Image.new("RGBA", (450, 600), color=BG_PAPER)
    draw = ImageDraw.Draw(img)
    
    # Outer Border (Precise Vector Line)
    draw.rectangle([20, 20, 430, 580], outline=INK_CHARCOAL, width=4)
    draw.rectangle([26, 26, 424, 574], outline=INK_CHARCOAL, width=1)
    
    # Draw Header Box
    header_text = genre_name.upper()
    header_spaced = " • ".join(list(header_text))
    draw_shadowed_rectangle(draw, [50, 45, 400, 95], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=(3, 3))
    
    w = draw.textlength(header_spaced, font=font_genre)
    draw.text((225 - w/2, 57), header_spaced, fill=INK_CHARCOAL, font=font_genre)
    
    # Draw Footer Pill Label
    footer_text = f"THEME: {theme_name.upper()}"
    w_f = draw.textlength(footer_text, font=font_subtitle)
    draw_shadowed_rectangle(draw, [225 - w_f/2 - 20, 515, 225 + w_f/2 + 20, 550], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=(3, 3))
    draw.text((225 - w_f/2, 523), footer_text, fill=INK_CHARCOAL, font=font_subtitle)
    
    return img, draw

# ==================== DRAWING LIBRARY FOR THEMES ====================

def draw_scifi_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(225, 180), (190, 320), (260, 320)], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(190, 300), (160, 340), (190, 340)], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(260, 300), (290, 340), (260, 340)], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(210, 320), (225, 380), (240, 320)], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [210, 240, 240, 270], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_scifi_shooter(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(190, 260), (170, 340), (200, 340), (210, 280)], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [180, 220, 310, 260], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [310, 225, 320, 255], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [325, 230, 332, 250], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [150, 210, 190, 250], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw.line([(335, 240), (400, 240)], fill=TERRACOTTA, width=6)
    draw.line([(335, 240), (400, 240)], fill=GOLD, width=2)

def draw_fantasy_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(140, 330), (310, 330), (290, 420), (160, 420)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [215, 170, 235, 340], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [185, 170, 265, 185], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [218, 120, 232, 170], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [215, 105, 235, 125], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_fantasy_shooter(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(215, 150), (235, 150), (235, 410), (215, 410)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [205, 140, 245, 180], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(225, 80), (200, 130), (225, 160), (250, 130)], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_war_action(draw):
    offset = (4, 4)
    draw_shadowed_polygon(draw, [(140, 150), (150, 140), (310, 390), (300, 400)], fill=GOLD, outline=INK_CHARCOAL, width=2, offset=offset)
    draw_shadowed_polygon(draw, [(300, 140), (310, 150), (150, 400), (140, 390)], fill=GOLD, outline=INK_CHARCOAL, width=2, offset=offset)
    draw_shadowed_polygon(draw, [(145, 145), (100, 110), (90, 180), (145, 160)], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(305, 145), (350, 110), (360, 180), (305, 160)], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [195, 220, 255, 280], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_war_shooter(draw):
    offset = (5, 5)
    draw.line([(100, 390), (350, 390)], fill=INK_CHARCOAL, width=4)
    draw_shadowed_ellipse(draw, [170, 290, 270, 390], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [205, 325, 235, 355], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(130, 320), (280, 190), (300, 215), (150, 345)], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [120, 320, 140, 340], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw.line([(140, 310), (120, 280)], fill=INK_CHARCOAL, width=3)

def draw_sport_action(draw):
    offset = (5, 5)
    draw_shadowed_ellipse(draw, [180, 160, 320, 300], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw.arc([180, 160, 320, 300], 45, 135, fill=INK_CHARCOAL, width=3)
    draw.arc([180, 160, 320, 300], 225, 315, fill=INK_CHARCOAL, width=3)
    draw.line([(180, 230), (320, 230)], fill=INK_CHARCOAL, width=3)

def draw_sport_shooter(draw):
    offset = (5, 5)
    draw_shadowed_ellipse(draw, [140, 140, 310, 310], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [170, 170, 280, 280], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [200, 200, 250, 250], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(210, 235), (200, 245), (212, 247)], fill=NAVY, outline=INK_CHARCOAL, width=2, offset=offset)

def draw_horror_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(140, 380), (310, 380), (270, 420), (180, 420)], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(210, 280), (240, 280), (235, 380), (215, 380)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(200, 210), (210, 200), (225, 210), (225, 279), (200, 279)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_horror_shooter(draw):
    offset = (5, 5)
    draw_shadowed_ellipse(draw, [160, 160, 290, 290], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [195, 260, 255, 310], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw.ellipse([185, 200, 215, 230], fill=INK_CHARCOAL)
    draw.ellipse([235, 200, 265, 230], fill=INK_CHARCOAL)
    draw.arc([140, 140, 310, 310], 0, 360, fill=TERRACOTTA, width=3)

def draw_abstract_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(140, 340), (225, 140), (310, 340)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [180, 200, 280, 300], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(130, 220), (320, 310), (310, 330), (120, 240)], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_abstract_shooter(draw):
    offset = (5, 5)
    draw_shadowed_ellipse(draw, [130, 130, 320, 320], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [165, 165, 285, 285], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [200, 200, 250, 250], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(225, 225), (320, 100), (350, 150)], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_speed_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(130, 310), (170, 260), (300, 260), (350, 310)], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(120, 260), (110, 240), (140, 240), (135, 260)], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [150, 290, 200, 340], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [270, 290, 320, 340], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_speed_shooter(draw):
    offset = (5, 5)
    draw_shadowed_rectangle(draw, [140, 220, 240, 280], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(240, 220), (330, 250), (240, 280)], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw.arc([80, 200, 160, 300], 90, 270, fill=TERRACOTTA, width=4)

def draw_cartoon_action(draw):
    offset = (5, 5)
    draw_shadowed_ellipse(draw, [150, 180, 300, 330], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [205, 155, 245, 180], fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(270, 80), (280, 60), (275, 85), (295, 80)], fill=GOLD, outline=INK_CHARCOAL, width=2, offset=(2, 2))

def draw_cartoon_shooter(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(190, 270), (170, 350), (205, 350), (215, 290)], fill=VIOLET, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_ellipse(draw, [130, 190, 195, 265], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [195, 210, 295, 255], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_military_action(draw):
    offset = (5, 5)
    draw_shadowed_polygon(draw, [(160, 160), (290, 160), (290, 290), (225, 360), (160, 290)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    star_points = [(225, 195), (236, 225), (267, 225), (242, 245), (252, 277), (225, 258), (198, 277), (208, 245), (183, 225), (214, 225)]
    draw_shadowed_polygon(draw, star_points, fill=GOLD, outline=INK_CHARCOAL, width=3, offset=offset)

def draw_military_shooter(draw):
    offset = (5, 5)
    draw.line([(100, 360), (350, 360)], fill=INK_CHARCOAL, width=4)
    draw_shadowed_polygon(draw, [(130, 310), (320, 310), (340, 345), (110, 345)], fill=NAVY, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_polygon(draw, [(160, 270), (270, 270), (290, 310), (140, 310)], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)
    draw_shadowed_rectangle(draw, [270, 280, 370, 292], fill=SAGE, outline=INK_CHARCOAL, width=3, offset=offset)

DRAWING_FUNCTIONS = {
    ("action", "scifi"): draw_scifi_action, ("shooter", "scifi"): draw_scifi_shooter,
    ("action", "fantasy"): draw_fantasy_action, ("shooter", "fantasy"): draw_fantasy_shooter,
    ("action", "war"): draw_war_action, ("shooter", "war"): draw_war_shooter,
    ("action", "sport"): draw_sport_action, ("shooter", "sport"): draw_sport_shooter,
    ("action", "horror"): draw_horror_action, ("shooter", "horror"): draw_horror_shooter,
    ("action", "abstract"): draw_abstract_action, ("shooter", "abstract"): draw_abstract_shooter,
    ("action", "speed"): draw_speed_action, ("shooter", "speed"): draw_speed_shooter,
    ("action", "cartoon"): draw_cartoon_action, ("shooter", "cartoon"): draw_cartoon_shooter,
    ("action", "military"): draw_military_action, ("shooter", "military"): draw_military_shooter
}

# Fallbacks for other genre/theme combinatorics
def draw_fallback_geometry(draw):
    draw_shadowed_ellipse(draw, [150, 180, 300, 330], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=3)
    draw_shadowed_rectangle(draw, [200, 230, 250, 280], fill=GOLD, outline=INK_CHARCOAL, width=3)

# ==================== 25 HISTORICAL ERA-SPECIFIC COVERS ====================

def create_era_canvas(era_index, game_title):
    # Base canvas size 450x600
    img = Image.new("RGBA", (450, 600), color=BG_PAPER)
    draw = ImageDraw.Draw(img)
    
    if era_index == 1:
        # Era 1 (80s Retro - Atari style)
        # Heavy outer border, wooden panel bottom
        draw.rectangle([20, 20, 430, 580], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
        draw.rectangle([35, 35, 415, 480], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=6)
        wood_desk = (110, 70, 45, 255)
        draw.rectangle([35, 490, 415, 565], fill=wood_desk, outline=INK_CHARCOAL, width=4)
        
        # Red lines texture on wood
        for y in range(500, 560, 15):
            draw.line([(45, y), (405, y)], fill=(80, 45, 25, 255), width=3)
            
        # Draw blocky title
        try:
            draw.text((60, 510), game_title.upper(), fill=GOLD, font=font_title)
        except:
            draw.text((60, 510), game_title.upper(), fill=GOLD)
            
    elif era_index == 2:
        # Era 2 (90s - CD Jewel Case)
        # CD ribbed spine on left edge, grid on cover
        draw.rectangle([20, 20, 430, 580], fill=BG_PAPER, outline=INK_CHARCOAL, width=6)
        # Grey ribbed tray
        draw.rectangle([20, 20, 65, 580], fill=(85, 85, 85, 255), outline=INK_CHARCOAL, width=4)
        for y in range(30, 570, 15):
            draw.rectangle([25, y, 60, y+8], fill=(65, 65, 65, 255))
        # Cyan grid on right area
        for x in range(100, 420, 40):
            draw.line([(x, 30), (x, 500)], fill=(200, 230, 220, 255), width=1)
        for y in range(40, 510, 40):
            draw.line([(100, y), (420, y)], fill=(200, 230, 220, 255), width=1)
            
        draw.rectangle([80, 510, 410, 565], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=4)
        draw.text((95, 522), game_title, fill=SOFT_CREAM, font=font_subtitle)
        
    elif era_index == 3:
        # Era 3 (2000s - DVD Box Case)
        # Black border all around, console logo banner
        draw.rectangle([20, 20, 430, 580], fill=SOFT_CREAM, outline=BLACK_PLASTIC, width=12)
        # Console banner "IGROSTANTSIYA 2" or "IKYASCHIK"
        draw.rectangle([32, 32, 418, 90], fill=BLACK_PLASTIC, outline=INK_CHARCOAL, width=3)
        draw.text((50, 45), "IGROSTANTSIYA 2", fill=SOFT_CREAM, font=font_genre)
        
        # Rating 18+ blurb
        draw.rectangle([45, 510, 95, 560], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
        draw.text((55, 520), "18+", fill=SOFT_CREAM, font=font_subtitle)
        
        # Barcode
        draw.rectangle([320, 510, 400, 560], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=3)
        for bx in range(330, 390, 6):
            draw.line([(bx, 515), (bx, 555)], fill=INK_CHARCOAL, width=2 if bx%4==0 else 4)
            
        draw.text((110, 520), game_title, fill=INK_CHARCOAL, font=font_subtitle)
        
    elif era_index == 4:
        # Era 4 (2010s - Slim Modern Cover)
        # Minimalist thin border, bold modern title, desaturated palette
        draw.rectangle([20, 20, 430, 580], fill=BG_PAPER, outline=INK_CHARCOAL, width=4)
        draw.rectangle([35, 450, 415, 565], fill=NAVY, outline=INK_CHARCOAL, width=4)
        draw.text((50, 470), game_title.upper(), fill=GOLD, font=font_title)
        
        # Corporate logo stamp
        draw_shadowed_ellipse(draw, [360, 490, 400, 530], fill=TERRACOTTA, outline=INK_CHARCOAL, width=2)
        
    elif era_index == 5:
        # Era 5 (2020s - Neon Hologram Cover)
        # Neon glowing frame, tech glitched grids
        draw.rectangle([20, 20, 430, 580], fill=(20, 16, 25, 255), outline=NEON_BLUE, width=8)
        # Inner glitched neon lines
        draw.line([(30, 40), (420, 40)], fill=NEON_RED, width=3)
        draw.line([(420, 40), (420, 560)], fill=NEON_RED, width=3)
        
        # Glowing text
        draw.text((45, 480), game_title, fill=NEON_BLUE, font=font_title)
        draw.text((47, 482), game_title, fill=NEON_RED, font=font_title) # offset glitch effect
        
    return img, draw

# --- Era 1 parodies (80s Atari) ---
def draw_era1_digger(draw):
    # Digger / Dig Dug
    draw.rectangle([80, 100, 370, 360], fill=(70, 45, 30, 255), outline=INK_CHARCOAL, width=4) # underground dirt
    # Tunnels
    for cx, cy in [(140, 160), (220, 160), (220, 240), (300, 240), (300, 320)]:
        draw.rectangle([cx-35, cy-25, cx+35, cy+25], fill=BG_PAPER, outline=INK_CHARCOAL, width=3)
    # Smiley Digger character
    draw_shadowed_ellipse(draw, [120, 140, 160, 180], fill=GOLD, width=4)
    draw.ellipse([130, 150, 136, 156], fill=INK_CHARCOAL)
    draw.ellipse([144, 150, 150, 156], fill=INK_CHARCOAL)
    draw.arc([130, 158, 150, 172], 0, 180, fill=INK_CHARCOAL, width=3)

def draw_era1_mayak_pong(draw):
    # Mayak Pong / Pong
    draw.rectangle([80, 100, 370, 360], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
    # Dashed center line
    for y in range(110, 350, 30):
        draw.rectangle([220, y, 230, y+15], fill=SOFT_CREAM)
    # Paddles
    draw.rectangle([100, 180, 115, 260], fill=GOLD)
    draw.rectangle([335, 210, 350, 290], fill=GOLD)
    # Ball
    draw.rectangle([200, 210, 216, 226], fill=TERRACOTTA)

def draw_era1_taiga_invaders(draw):
    # Space Invaders
    draw.rectangle([80, 100, 370, 360], fill=INK_CHARCOAL)
    # Pixel invaders (green blocks)
    for x in [130, 220, 310]:
        for y in [140, 210]:
            draw.rectangle([x-20, y-15, x+20, y+15], fill=SAGE, outline=SOFT_CREAM, width=2)
            # Invader feet
            draw.rectangle([x-25, y+15, x-15, y+25], fill=SAGE)
            draw.rectangle([x+15, y+15, x+25, y+25], fill=SAGE)
    # Player tank at bottom
    draw.rectangle([200, 310, 250, 340], fill=TERRACOTTA)
    draw.rectangle([218, 295, 232, 310], fill=TERRACOTTA)

def draw_era1_pitfall_anton(draw):
    # Pitfall!
    draw.rectangle([80, 100, 370, 360], fill=SAGE)
    # Ground swamp
    draw.rectangle([80, 280, 370, 360], fill=(60, 80, 110, 255))
    # Vine string
    draw.line([(225, 100), (170, 250)], fill=INK_CHARCOAL, width=4)
    # Swinging stick figure
    draw.ellipse([160, 240, 175, 255], fill=GOLD)
    draw.line([(167, 255), (160, 280)], fill=INK_CHARCOAL, width=3)
    # Alligators
    for ax in [110, 260]:
        draw.rectangle([ax, 300, ax+50, 330], fill=(40, 60, 45, 255))
        draw.polygon([(ax+50, 300), (ax+65, 315), (ax+50, 330)], fill=(40, 60, 45, 255))

def draw_era1_tankist_1980(draw):
    # Combat / Tanks
    draw.rectangle([80, 100, 370, 360], fill=SOFT_CREAM, outline=INK_CHARCOAL, width=4)
    # Maze blocks
    draw.rectangle([130, 150, 170, 310], fill=INK_CHARCOAL)
    draw.rectangle([280, 150, 320, 310], fill=INK_CHARCOAL)
    # Player tank 1
    draw.rectangle([95, 220, 120, 250], fill=TERRACOTTA)
    draw.rectangle([105, 210, 110, 220], fill=TERRACOTTA)
    # Player tank 2
    draw.rectangle([330, 210, 355, 240], fill=DUSTY_BLUE)
    draw.rectangle([340, 240, 345, 250], fill=DUSTY_BLUE)

# --- Era 2 parodies (90s NES/Genesis) ---
def draw_era2_super_ilya_jump(draw):
    # Super Mario
    draw.rectangle([90, 80, 390, 420], fill=(130, 180, 240, 255), outline=INK_CHARCOAL, width=4)
    # Green Pipe
    draw.rectangle([290, 280, 370, 420], fill=(40, 160, 60, 255), outline=INK_CHARCOAL, width=3)
    draw.rectangle([280, 250, 380, 280], fill=(40, 160, 60, 255), outline=INK_CHARCOAL, width=3)
    # Red Brick
    draw.rectangle([110, 280, 220, 310], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
    # Jumping red block hero
    draw_shadowed_ellipse(draw, [150, 180, 200, 230], fill=TERRACOTTA, width=4)
    # Cap visor
    draw.rectangle([170, 180, 210, 195], fill=TERRACOTTA)

def draw_era2_bullet_borzoi(draw):
    # Sonic the Hedgehog
    draw.rectangle([90, 80, 390, 420], fill=BG_PAPER, outline=INK_CHARCOAL, width=4)
    # Green loop-the-loop track
    draw.ellipse([140, 180, 340, 380], outline=SAGE, width=15)
    # Gold rings
    for rx, ry in [(240, 140), (290, 180), (310, 240)]:
        draw.ellipse([rx-15, ry-15, rx+15, ry+15], outline=GOLD, width=4)
    # Blue spiky sphere in loop
    draw_shadowed_ellipse(draw, [170, 260, 225, 315], fill=DUSTY_BLUE, width=4)

def draw_era2_kupola_1993(draw):
    # Doom
    draw.rectangle([90, 80, 390, 420], fill=(45, 20, 20, 255), outline=INK_CHARCOAL, width=4)
    # Burning flame background
    for x in range(100, 380, 40):
        draw.polygon([(x, 420), (x+20, 280), (x+40, 420)], fill=TERRACOTTA)
    # Green marine shooting
    draw_shadowed_rectangle(draw, [120, 290, 180, 380], fill=SAGE, width=4)
    draw.line([(180, 320), (250, 320)], fill=NEON_BLUE, width=6) # plasma bullet
    # Red cyber demon
    draw_shadowed_ellipse(draw, [280, 220, 360, 320], fill=TERRACOTTA, width=4)
    draw.polygon([(290, 220), (300, 190), (315, 220)], fill=GOLD) # horns
    draw.polygon([(325, 220), (340, 190), (350, 220)], fill=GOLD)

def draw_era2_dvor_kombat(draw):
    # Mortal Kombat
    draw.rectangle([90, 80, 390, 420], fill=INK_CHARCOAL)
    # Big yellow sun/moon background
    draw.ellipse([150, 120, 330, 300], fill=GOLD)
    # Fighting martial artists silhouette
    draw_shadowed_polygon(draw, [(110, 380), (130, 280), (160, 300), (140, 380)], fill=NEON_RED, width=3)
    draw_shadowed_polygon(draw, [(370, 380), (350, 280), (320, 300), (340, 380)], fill=NEON_BLUE, width=3)

def draw_era2_bratva_blocks(draw):
    # Tetris
    draw.rectangle([90, 80, 390, 420], fill=INK_CHARCOAL, outline=INK_CHARCOAL)
    # falling block shapes (tetrominoes)
    # L shape
    draw_shadowed_rectangle(draw, [140, 120, 180, 200], fill=GOLD, width=3)
    draw_shadowed_rectangle(draw, [180, 160, 220, 200], fill=GOLD, width=3)
    # Square shape
    draw_shadowed_rectangle(draw, [250, 150, 330, 230], fill=DUSTY_BLUE, width=3)
    # Base lined up blocks
    draw.rectangle([94, 360, 386, 416], fill=TERRACOTTA, outline=SOFT_CREAM, width=2)
    draw.rectangle([200, 320, 300, 360], fill=SAGE, outline=SOFT_CREAM, width=2)

# --- Era 3 parodies (2000s DVDs) ---
def draw_era3_grand_theft_kupchino(draw):
    # GTA
    # 4 grid division
    draw.rectangle([50, 110, 400, 490], fill=INK_CHARCOAL, outline=INK_CHARCOAL, width=8)
    # Quad dividers
    draw.line([(225, 110), (225, 490)], fill=INK_CHARCOAL, width=8)
    draw.line([(50, 300), (400, 300)], fill=INK_CHARCOAL, width=8)
    
    # Panel 1: Helicopter (grey polygon)
    draw.ellipse([70, 130, 200, 280], fill=SOFT_CREAM)
    draw.line([(90, 160), (180, 160)], fill=INK_CHARCOAL, width=6) # rotor
    draw.polygon([(110, 170), (170, 170), (190, 220), (100, 220)], fill=NAVY)
    
    # Panel 2: Guy in sunglasses
    draw.ellipse([250, 130, 370, 280], fill=GOLD)
    draw.rectangle([270, 160, 310, 190], fill=INK_CHARCOAL) # glasses
    draw.rectangle([315, 160, 355, 190], fill=INK_CHARCOAL)
    draw.line([(310, 175), (315, 175)], fill=INK_CHARCOAL, width=3)
    
    # Panel 3: Red sports car
    draw.ellipse([70, 320, 200, 470], fill=SAGE)
    draw.rectangle([90, 370, 180, 430], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
    
    # Panel 4: City towers
    draw.ellipse([250, 320, 370, 470], fill=DUSTY_BLUE)
    draw.rectangle([280, 330, 320, 480], fill=INK_CHARCOAL)
    draw.rectangle([330, 360, 365, 480], fill=INK_CHARCOAL)

def draw_era3_gman_anton(draw):
    # Half-Life
    draw.rectangle([50, 110, 400, 490], fill=(40, 30, 20, 255), outline=INK_CHARCOAL, width=6)
    # Giant lambda symbol in neon orange
    draw.arc([130, 150, 320, 340], 0, 360, fill=TERRACOTTA, width=15)
    draw.line([(180, 260), (225, 180)], fill=TERRACOTTA, width=15)
    draw.line([(225, 180), (270, 320)], fill=TERRACOTTA, width=15)
    # Silhouetted businessman at bottom center
    draw_shadowed_polygon(draw, [(200, 490), (225, 380), (250, 490)], fill=INK_CHARCOAL, width=3)

def draw_era3_dachacraft(draw):
    # Warcraft III
    draw.rectangle([50, 110, 400, 490], fill=(25, 40, 30, 255), outline=INK_CHARCOAL, width=6)
    # Crossed axes
    draw.line([(110, 180), (340, 410)], fill=GOLD, width=10)
    draw.line([(340, 180), (110, 410)], fill=GOLD, width=10)
    # Green shield on top
    draw_shadowed_polygon(draw, [(170, 210), (280, 210), (280, 320), (225, 380), (170, 320)], fill=SAGE, width=4)
    # Golden star crest in shield
    draw.ellipse([210, 250, 240, 280], fill=GOLD, outline=INK_CHARCOAL, width=3)

def draw_era3_max_pain(draw):
    # Max Payne
    draw.rectangle([50, 110, 400, 490], fill=(30, 30, 35, 255), outline=INK_CHARCOAL, width=6)
    # Gritty rain diagonal lines
    for r in range(60, 450, 35):
        draw.line([(r, 110), (r-40, 490)], fill=(90, 110, 130, 255), width=2)
    # Silhouette of diving detective with guns
    draw_shadowed_polygon(draw, [(100, 350), (200, 260), (350, 280), (300, 420), (140, 400)], fill=INK_CHARCOAL, width=4)
    # Flash muzzle fire
    draw.ellipse([75, 335, 105, 365], fill=GOLD)
    draw.ellipse([345, 265, 375, 295], fill=GOLD)

def draw_era3_noch_speed(draw):
    # Need For Speed Underground
    draw.rectangle([50, 110, 400, 490], fill=(20, 20, 30, 255), outline=INK_CHARCOAL, width=6)
    # Neon city skyline reflections
    for bx in range(80, 380, 60):
        draw.rectangle([bx, 200, bx+45, 350], fill=(30, 35, 55, 255))
    # Red tuning sports car profile
    draw_shadowed_polygon(draw, [(100, 430), (150, 370), (310, 370), (360, 430)], fill=TERRACOTTA, width=4)
    # Neon green/blue light trails under car
    draw.line([(80, 440), (380, 440)], fill=NEON_BLUE, width=8)

# --- Era 4 parodies (2010s Flat) ---
def draw_era4_kvadraty(draw):
    # Minecraft
    draw.rectangle([35, 40, 415, 430], fill=(135, 206, 235, 255), outline=INK_CHARCOAL, width=4)
    # Isometric grass blocks
    # Block 1
    draw_shadowed_polygon(draw, [(225, 260), (295, 220), (225, 180), (155, 220)], fill=SAGE, width=3) # top
    draw_shadowed_polygon(draw, [(155, 220), (225, 260), (225, 340), (155, 300)], fill=(120, 85, 55, 255), width=3) # left
    draw_shadowed_polygon(draw, [(225, 260), (295, 220), (295, 300), (225, 340)], fill=(100, 70, 45, 255), width=3) # right
    # Pixelated sun in sky
    draw.rectangle([90, 80, 140, 130], fill=GOLD, outline=INK_CHARCOAL, width=3)

def draw_era4_drakon_born(draw):
    # Skyrim
    draw.rectangle([35, 40, 415, 430], fill=(45, 45, 45, 255), outline=INK_CHARCOAL, width=4)
    # Dragon shield crest
    draw_shadowed_polygon(draw, [(150, 130), (300, 130), (320, 280), (225, 370), (130, 280)], fill=(90, 95, 100, 255), width=4)
    # Golden stylized dragon wings inside
    draw_shadowed_polygon(draw, [(200, 160), (225, 140), (250, 160), (225, 340)], fill=GOLD, width=3)
    draw.line([(180, 200), (270, 200)], fill=GOLD, width=4)

def draw_era4_vedyak(draw):
    # The Witcher 3
    draw.rectangle([35, 40, 415, 430], fill=(30, 35, 40, 255), outline=INK_CHARCOAL, width=4)
    # Dark forest tree pillars
    for tx in [100, 200, 320]:
        draw.line([(tx, 40), (tx, 430)], fill=(50, 55, 60, 255), width=15)
    # Wolf head medallion silhouette (geometric spiky layout)
    draw_shadowed_polygon(draw, [(225, 160), (180, 230), (210, 250), (225, 310), (240, 250), (270, 230)], fill=WHITE_GREY, width=4)
    # Red glowing eyes
    draw.ellipse([210, 210, 218, 218], fill=NEON_RED)
    draw.ellipse([232, 210, 240, 218], fill=NEON_RED)

def draw_era4_dacha_souls(draw):
    # Dark Souls
    draw.rectangle([35, 40, 415, 430], fill=(25, 25, 25, 255), outline=INK_CHARCOAL, width=4)
    # Stone arch backdrop
    draw.ellipse([140, 120, 310, 380], outline=(60, 60, 60, 255), width=12)
    # Campfire embers
    draw.ellipse([190, 310, 260, 350], fill=TERRACOTTA)
    draw.polygon([(205, 320), (225, 260), (245, 320)], fill=GOLD)
    # Sword vertical stuck in embers
    draw.line([(225, 170), (225, 325)], fill=WHITE_GREY, width=4)
    draw.line([(210, 185), (240, 185)], fill=INK_CHARCOAL, width=4) # guard

def draw_era4_kupchino_offensive(draw):
    # CS:GO
    draw.rectangle([35, 40, 415, 430], fill=(240, 170, 40, 255), outline=INK_CHARCOAL, width=4)
    # Diagonal divider
    draw.polygon([(35, 430), (415, 160), (415, 430)], fill=NAVY)
    # Silhouette of soldier
    draw_shadowed_polygon(draw, [(150, 430), (180, 230), (240, 200), (270, 280), (320, 430)], fill=INK_CHARCOAL, width=4)
    # Gun barrel sticking left
    draw.line([(200, 260), (140, 260)], fill=INK_CHARCOAL, width=8)

# --- Era 5 parodies (2020s Hologram) ---
def draw_era5_kupchinopunk_2088(draw):
    # Cyberpunk 2077
    draw.rectangle([30, 50, 420, 460], fill=(245, 215, 20, 255), outline=INK_CHARCOAL, width=4)
    # Cyber tech details (black diagonal slats)
    draw.polygon([(180, 50), (240, 50), (200, 180), (140, 180)], fill=INK_CHARCOAL)
    # Glitched grid
    for gx in range(50, 400, 50):
        draw.line([(gx, 320), (gx, 440)], fill=INK_CHARCOAL, width=2)
    # Neon cyan abstract line
    draw.line([(50, 360), (400, 300)], fill=NEON_BLUE, width=5)

def draw_era5_zoloto_ring(draw):
    # Elden Ring
    draw.rectangle([30, 50, 420, 460], fill=(15, 15, 20, 255), outline=NEON_BLUE, width=4)
    # Concentric intersecting golden rings
    draw_shadowed_ellipse(draw, [180, 140, 270, 230], fill=None, outline=GOLD, width=5)
    draw_shadowed_ellipse(draw, [150, 200, 250, 300], fill=None, outline=GOLD, width=5)
    draw_shadowed_ellipse(draw, [200, 200, 300, 300], fill=None, outline=GOLD, width=5)
    # Vertical golden spine line
    draw.line([(225, 90), (225, 420)], fill=GOLD, width=6)
    # Horizontal grid lines
    draw.line([(120, 200), (330, 200)], fill=GOLD, width=4)

def draw_era5_zames_2(draw):
    # Dota 2
    draw.rectangle([30, 50, 420, 460], fill=(30, 20, 20, 255), outline=NEON_RED, width=4)
    # Red diagonal canal divided emblem
    draw_shadowed_rectangle(draw, [140, 160, 310, 330], fill=(45, 15, 15, 255), outline=INK_CHARCOAL, width=4)
    # The split canal
    draw.polygon([(140, 330), (310, 160), (320, 170), (150, 340)], fill=NEON_RED)
    # Two nodes
    draw.ellipse([170, 190, 195, 215], fill=NEON_RED)
    draw.ellipse([255, 275, 280, 300], fill=NEON_RED)

def draw_era5_kuryer(draw):
    # Death Stranding
    draw.rectangle([30, 50, 420, 460], fill=(20, 25, 30, 255), outline=INK_CHARCOAL, width=4)
    # Rocky black ground
    draw.rectangle([30, 380, 420, 460], fill=INK_CHARCOAL)
    # Silhouette of heavy loaded courier walking right
    draw_shadowed_polygon(draw, [(160, 380), (180, 280), (230, 280), (250, 380)], fill=(50, 50, 55, 255), width=3)
    # Massive tall box pile on back
    draw_shadowed_rectangle(draw, [140, 170, 205, 280], fill=GOLD, width=3)
    draw_shadowed_rectangle(draw, [150, 100, 195, 170], fill=DUSTY_BLUE, width=3)
    # Black tears lines down background
    draw.line([(280, 80), (280, 260)], fill=INK_CHARCOAL, width=4)
    draw.line([(320, 100), (320, 220)], fill=INK_CHARCOAL, width=3)

def draw_era5_ad(draw):
    # Hades
    draw.rectangle([30, 50, 420, 460], fill=(50, 15, 15, 255), outline=GOLD, width=4)
    # Red flame columns on sides
    draw.rectangle([50, 80, 90, 440], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
    draw.rectangle([360, 80, 400, 440], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
    # Golden laurel wreath in center
    draw_shadowed_ellipse(draw, [170, 180, 280, 290], fill=None, outline=GOLD, width=6)
    # Flame sparks
    draw.polygon([(215, 220), (225, 160), (235, 220)], fill=NEON_RED)


# Map of Era Parody functions
ERA_PARODIES = {
    # Era 1 (80s)
    (1, 1): ("Диггер Дэн", draw_era1_digger),
    (1, 2): ("Маяк Понг", draw_era1_mayak_pong),
    (1, 3): ("Таёжные Захватчики", draw_era1_taiga_invaders),
    (1, 4): ("Засада Антона", draw_era1_pitfall_anton),
    (1, 5): ("Танкист 1980", draw_era1_tankist_1980),
    
    # Era 2 (90s)
    (2, 1): ("Супер Илья Джамп", draw_era2_super_ilya_jump),
    (2, 2): ("Борзая Пуля", draw_era2_bullet_borzoi),
    (2, 3): ("Купола 1993", draw_era2_kupola_1993),
    (2, 4): ("Двор Комбат", draw_era2_dvor_kombat),
    (2, 5): ("Братва Блокс", draw_era2_bratva_blocks),
    
    # Era 3 (2000s)
    (3, 1): ("Угонщик из Купчино", draw_era3_grand_theft_kupchino),
    (3, 2): ("Г-Мэн Антон", draw_era3_gman_anton),
    (3, 3): ("Дачакрафт III", draw_era3_dachacraft),
    (3, 4): ("Макс Пейн", draw_era3_max_pain),
    (3, 5): ("Ночная Скорость", draw_era3_noch_speed),
    
    # Era 4 (2010s)
    (4, 1): ("Квадраты", draw_era4_kvadraty),
    (4, 2): ("Драконорождённый", draw_era4_drakon_born),
    (4, 3): ("Ведьмак 3", draw_era4_vedyak),
    (4, 4): ("Дачные Души", draw_era4_dacha_souls),
    (4, 5): ("Купчино Оффенсив", draw_era4_kupchino_offensive),
    
    # Era 5 (2020s)
    (5, 1): ("Купчинопанк 2088", draw_era5_kupchinopunk_2088),
    (5, 2): ("Кольцо Золота", draw_era5_zoloto_ring),
    (5, 3): ("Замес 2", draw_era5_zames_2),
    (5, 4): ("Симулятор Курьера", draw_era5_kuryer),
    (5, 5): ("Ад", draw_era5_ad)
}

# ==================== MAIN GENERATION LOOP ====================

genres = ["action", "adventure", "arcade", "puzzle", "racing", "rpg", "shooter", "simulator", "strategy"]
themes = ["abstract", "cartoon", "fantasy", "horror", "military", "scifi", "speed", "sport", "war"]

print("Starting procedural game cover art generation...")

# 1. Generate standard 81 combinatoric gameplay covers
for genre in genres:
    for theme in themes:
        filename = f"cover_{genre}_{theme}.png"
        filepath = os.path.join(output_dir, filename)
        
        img, draw = create_base_cover(genre, theme)
        
        # Draw dynamic illustration if mapped, otherwise draw fallback
        draw_func = DRAWING_FUNCTIONS.get((genre if genre in ["action", "shooter"] else "action", theme))
        if draw_func:
            draw_func(draw)
        else:
            draw_fallback_geometry(draw)
            
        img.save(filepath, "PNG")
        print(f"  Saved basic cover {filename}")

# 2. Generate 25 historical parodic premium covers (5 eras x 5 templates)
print("\nGenerating 25 Premium Historical Parodic Covers...")
for era in range(1, 6):
    for temp in range(1, 6):
        title_str, draw_func = ERA_PARODIES[(era, temp)]
        filename = f"cover_era{era}_template{temp}.png"
        filepath = os.path.join(output_dir, filename)
        
        # Create era specific frame and title layout
        img, draw = create_era_canvas(era, title_str)
        
        # Draw custom parody illustration
        draw_func(draw)
        
        # Save as transparent PNG
        img.save(filepath, "PNG")
        print(f"  Saved premium cover {filename} ({title_str})")

print("All covers procedurally generated successfully!")
