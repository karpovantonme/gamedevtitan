import os
from PIL import Image, ImageDraw

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "chips"), exist_ok=True)
os.makedirs(os.path.join(base_dir, "shelf"), exist_ok=True)

# Color Constants
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)
BG_PAPER = (249, 246, 230, 255)
GOLD = (226, 177, 60, 255)
SAGE = (122, 154, 126, 255)
TERRACOTTA = (200, 92, 66, 255)
DUSTY_BLUE = (93, 131, 158, 255)
VIOLET = (124, 82, 125, 255)
WHITE_GREY = (235, 235, 235, 255)
DARK_GREY = (85, 85, 85, 255)
NEON_BLUE = (0, 220, 255, 255)
NEON_RED = (255, 60, 90, 255)
LIME = (69, 198, 107, 255)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=2, offset=(2, 2)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

# ==================== WAVE E: HUD CHIPS (64x32) ====================

def generate_hud_chips():
    print("Generating 6 HUD chip stickers...")
    
    # 1. Hype
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=VIOLET, width=2)
    # Draw mini energy spike
    draw.line([(10, 14), (20, 8), (30, 20), (45, 6)], fill=WHITE_GREY, width=2)
    img.save(os.path.join(base_dir, "chips", "chip_hype.png"), "PNG")
    
    # 2. Fanbase
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=TERRACOTTA, width=2)
    # Heart icon ♥
    draw.polygon([(15, 12), (20, 7), (25, 12), (20, 18)], fill=WHITE_GREY)
    img.save(os.path.join(base_dir, "chips", "chip_fanbase.png"), "PNG")
    
    # 3. Online Players
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=LIME, width=2)
    # Wifi/online symbol
    draw.arc([10, 8, 30, 28], 180, 270, fill=WHITE_GREY, width=2)
    img.save(os.path.join(base_dir, "chips", "chip_online_players.png"), "PNG")
    
    # 4. Prestige
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=GOLD, width=2)
    # Crown spike
    draw.polygon([(15, 20), (12, 10), (20, 15), (28, 10), (25, 20)], fill=INK_CHARCOAL)
    img.save(os.path.join(base_dir, "chips", "chip_prestige.png"), "PNG")
    
    # 5. Multi Platform
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=DUSTY_BLUE, width=2)
    # Concentric dots
    draw.ellipse([10, 10, 16, 16], fill=WHITE_GREY)
    draw.ellipse([22, 10, 28, 16], fill=WHITE_GREY)
    img.save(os.path.join(base_dir, "chips", "chip_multi_platform.png"), "PNG")
    
    # 6. Live Service
    img = Image.new("RGBA", (64, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [2, 2, 58, 26], fill=INK_CHARCOAL, width=2)
    # Pulsing neon red dot
    draw.ellipse([15, 11, 23, 19], fill=NEON_RED)
    img.save(os.path.join(base_dir, "chips", "chip_live_service.png"), "PNG")
    
    print("  HUD chips compiled successfully!")

# ==================== WAVE E: DRAWER ICONS (32x32) ====================

def generate_drawer_icons():
    print("Generating 3 drawer icons (32x32)...")
    
    # 1. Marketing (Megaphone)
    img = Image.new("RGBA", (32, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_polygon(draw, [(6, 12), (18, 6), (18, 26), (6, 20)], fill=TERRACOTTA, width=2, offset=(1, 1))
    draw.ellipse([18, 11, 26, 21], fill=GOLD, outline=INK_CHARCOAL, width=1)
    img.save(os.path.join(base_dir, "chips", "icon_drawer_marketing.png"), "PNG")
    
    # 2. Research (Beaker)
    img = Image.new("RGBA", (32, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Beaker base
    draw_shadowed_polygon(draw, [(10, 6), (22, 6), (22, 12), (28, 26), (4, 26), (10, 12)], fill=DUSTY_BLUE, width=2, offset=(1, 1))
    # Beaker liquid
    draw.rectangle([8, 18, 24, 24], fill=SAGE)
    img.save(os.path.join(base_dir, "chips", "icon_drawer_research.png"), "PNG")
    
    # 3. Patches (Band-aid)
    img = Image.new("RGBA", (32, 32), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Crossed plaster lines
    draw_shadowed_rectangle(draw, [4, 10, 28, 22], fill=BG_PAPER, width=2, offset=(1, 1))
    draw.rectangle([11, 10, 21, 22], fill=GOLD, outline=INK_CHARCOAL, width=1)
    img.save(os.path.join(base_dir, "chips", "icon_drawer_patches.png"), "PNG")
    
    print("  Drawer icons compiled successfully!")

# ==================== WAVE E: SHELVES (1280/1920x192) ====================

def generate_shelves():
    print("Generating 3 horizontal release shelves...")
    
    # 1. Dawn Wood Shelf (1280x192)
    img = Image.new("RGBA", (1280, 192), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    wood_color = (139, 90, 43, 255) # oak wood
    # Thick main plank
    draw_shadowed_rectangle(draw, [40, 100, 1240, 140], fill=wood_color, outline=INK_CHARCOAL, width=6, offset=(12, 12))
    # Joint grain lines
    for x in range(100, 1200, 200):
        draw.line([(x, 106), (x+10, 134)], fill=(100, 60, 30, 255), width=3)
    # Iron supporting brackets on sides
    draw_shadowed_rectangle(draw, [80, 140, 120, 180], fill=INK_CHARCOAL, width=4, offset=(4, 4))
    draw_shadowed_rectangle(draw, [1160, 140, 1200, 180], fill=INK_CHARCOAL, width=4, offset=(4, 4))
    img.save(os.path.join(base_dir, "shelf", "shelf_dawn_wood.png"), "PNG")
    
    # 2. Online Plastic Shelf (1920x192)
    img = Image.new("RGBA", (1920, 192), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Tech gray plastic deck
    draw_shadowed_rectangle(draw, [60, 100, 1860, 136], fill=DARK_GREY, outline=INK_CHARCOAL, width=6, offset=(15, 12))
    # Lime green led neon strip running on shelf front
    draw.line([(66, 118), (1854, 118)], fill=LIME, width=4)
    img.save(os.path.join(base_dir, "shelf", "shelf_online_plastic.png"), "PNG")
    
    # 3. Modern Glass Shelf (1920x192)
    img = Image.new("RGBA", (1920, 192), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # Frosted glass sheet (semi-transparent white/blue wash)
    glass_color = (240, 248, 255, 180) # transparent aliceblue
    draw_shadowed_rectangle(draw, [60, 95, 1860, 125], fill=glass_color, outline=INK_CHARCOAL, width=5, offset=(15, 15))
    # Fine white shine highlight line
    draw.line([(68, 100), (1852, 100)], fill=(255, 255, 255, 220), width=2)
    # Chrome supports
    draw_shadowed_rectangle(draw, [150, 125, 210, 160], fill=WHITE_GREY, width=4, offset=(4, 4))
    draw_shadowed_rectangle(draw, [1710, 125, 1770, 160], fill=WHITE_GREY, width=4, offset=(4, 4))
    img.save(os.path.join(base_dir, "shelf", "shelf_modern_glass.png"), "PNG")
    
    print("  Shelves compiled successfully!")

if __name__ == "__main__":
    generate_hud_chips()
    generate_drawer_icons()
    generate_shelves()
    print("Wave E compilation completed successfully!")
