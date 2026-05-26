import os
from PIL import Image, ImageDraw

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "avatars"), exist_ok=True)

# Color Constants
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)

WHITE_GREY = (225, 225, 225, 255)
# Skin & Hair Colors
SKIN_LIGHT = (250, 218, 191, 255)
SKIN_WARM = (244, 199, 160, 255)
SKIN_OLIVE = (217, 172, 134, 255)

HAIR_BLONDE = (247, 211, 88, 255)
HAIR_GINGER = (211, 84, 0, 255)
HAIR_BLACK = (35, 35, 35, 255)
HAIR_SILVER = (185, 195, 200, 255)
HAIR_BROWN = (93, 64, 55, 255)
HAIR_DARK_BROWN = (54, 38, 32, 255)

# Era Palette Accent Colors
ERA_TINTS = {
    1: (201, 135, 74, 255),   # #C9874A Dawn Amber
    2: (229, 61, 61, 255),    # #E53D3D Red 8-bit
    3: (198, 69, 184, 255),   # #C645B8 Magenta 16-bit
    4: (106, 120, 227, 255),  # #6A78E3 Indigo 3D
    5: (69, 198, 107, 255),   # #45C66B Lime Online
    6: (225, 225, 225, 255)   # White/Minimalist Modern
}

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=6, offset=(6, 6)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(6, 6)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(6, 6)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def get_canvas():
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    return img, draw

# ==================== PROCEDURAL GENERIC CHARACTER GENERATOR ====================

def render_avatar(role, era_idx):
    img, draw = get_canvas()
    
    # 1. Dress torso colors depending on role & era
    jacket_fill = ERA_TINTS[era_idx]
    if role == "designer":
        torso_fill = (42, 111, 219, 255)  # Blue Sweater
        skin_fill = SKIN_LIGHT
        hair_fill = HAIR_BLONDE
    elif role == "coder":
        torso_fill = (50, 50, 50, 255)      # Charcoal Tee
        skin_fill = SKIN_OLIVE
        hair_fill = HAIR_BLACK
    elif role == "artist":
        torso_fill = (229, 169, 59, 255)   # Yellow shirt / apron
        skin_fill = SKIN_WARM
        hair_fill = HAIR_GINGER
    else:  # sound
        torso_fill = (122, 154, 126, 255)  # Sage green hoodie
        skin_fill = SKIN_LIGHT
        hair_fill = HAIR_BROWN
        
    # Torso (Base shoulders)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=torso_fill, width=6)
    
    # Era-specific clothing modifications (e.g. coats, neon straps)
    if era_idx == 1:
        # Era 1: Cozy wool sweater collar
        draw_shadowed_rectangle(draw, [200, 350, 312, 380], fill=HAIR_BROWN, width=4)
    elif era_idx == 2:
        # Era 2: Branded white badge
        draw.rectangle([236, 420, 276, 450], fill=(255, 255, 255, 255), outline=INK_CHARCOAL, width=3)
    elif era_idx == 3:
        # Era 3: Neon jacket open vest (overlay jacket color)
        draw_shadowed_polygon(draw, [(140, 360), (200, 360), (180, 512), (102, 512)], fill=jacket_fill, width=5)
        draw_shadowed_polygon(draw, [(372, 360), (312, 360), (332, 512), (410, 512)], fill=jacket_fill, width=5)
    elif era_idx == 4:
        # Era 4: Tech hoodie pocket
        draw.rectangle([190, 440, 322, 500], fill=(40, 40, 40, 255), outline=INK_CHARCOAL, width=4)
    elif era_idx == 5:
        # Era 5: Dynamic glowing badge (lime green)
        draw.ellipse([240, 410, 272, 442], fill=jacket_fill, outline=INK_CHARCOAL, width=3)
    elif era_idx == 6:
        # Era 6: Ultra minimal v-neck
        draw.polygon([(230, 360), (282, 360), (256, 390)], fill=skin_fill, outline=INK_CHARCOAL, width=2)
        
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=skin_fill, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=skin_fill, width=6)
    
    # Hair
    if role == "designer":
        # Blonde Bob Frame
        draw_shadowed_polygon(draw, [(190, 150), (322, 150), (312, 210), (280, 160), (232, 160), (200, 210)], fill=hair_fill, width=6)
    elif role == "coder":
        # Spiky flat top
        draw_shadowed_ellipse(draw, [192, 130, 320, 180], fill=hair_fill, width=6)
    elif role == "artist":
        # Ginger messy bun top
        draw_shadowed_ellipse(draw, [226, 90, 286, 150], fill=hair_fill, width=6)
        draw_shadowed_ellipse(draw, [188, 140, 324, 200], fill=hair_fill, width=6)
    else:  # sound
        # Shaggy hair
        draw_shadowed_polygon(draw, [(185, 160), (327, 160), (312, 190), (280, 175), (200, 190)], fill=hair_fill, width=6)

    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 230, 272, 252], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Era-specific facial features and gear (Mustache, glasses, headphones, earbuds)
    if era_idx == 1:
        # Era 1: Friendly brown mustache or sideburns
        draw_shadowed_polygon(draw, [(226, 232), (286, 232), (296, 248), (270, 240), (242, 240), (216, 248)], fill=HAIR_DARK_BROWN, width=3)
    elif era_idx == 2:
        # Era 2: Round specs
        draw.ellipse([215, 190, 250, 225], outline=INK_CHARCOAL, width=4)
        draw.ellipse([262, 190, 297, 225], outline=INK_CHARCOAL, width=4)
        draw.line([(250, 207), (262, 207)], fill=INK_CHARCOAL, width=4)
    elif era_idx == 3:
        # Era 3: Cool neon sunglasses
        draw.rectangle([210, 195, 252, 220], fill=jacket_fill, outline=INK_CHARCOAL, width=3)
        draw.rectangle([260, 195, 302, 220], fill=jacket_fill, outline=INK_CHARCOAL, width=3)
        draw.line([(252, 205), (260, 205)], fill=INK_CHARCOAL, width=3)
    elif era_idx == 4:
        # Era 4: Studio headphones around neck
        draw_shadowed_ellipse(draw, [210, 310, 302, 360], fill=None, outline=INK_CHARCOAL, width=8)
    elif era_idx == 5:
        # Era 5: Giant studio headphones over ears
        draw_shadowed_rectangle(draw, [170, 190, 195, 250], fill=(45, 45, 45, 255), width=5)
        draw_shadowed_rectangle(draw, [317, 190, 342, 250], fill=(45, 45, 45, 255), width=5)
        draw_shadowed_ellipse(draw, [180, 120, 332, 270], fill=None, outline=INK_CHARCOAL, width=8) # headband
    elif era_idx == 6:
        # Era 6: Slick white wireless earbuds
        draw.ellipse([190, 218, 198, 230], fill=WHITE_GREY, outline=INK_CHARCOAL, width=2)
        draw.ellipse([314, 218, 322, 230], fill=WHITE_GREY, outline=INK_CHARCOAL, width=2)

    # Downscale (512 -> 256)
    img_final = img.resize((256, 256), resample=Image.Resampling.LANCZOS)
    return img_final

def generate_avatars():
    print("Generating 24 era-aware developer avatars...")
    roles = ["designer", "coder", "artist", "sound"]
    for role in roles:
        for era in range(1, 7):
            img_final = render_avatar(role, era)
            filename = f"avatar_{role}_era{era}.png"
            img_final.save(os.path.join(base_dir, "avatars", filename), "PNG")
            print(f"  Saved avatar_{role}_era{era}.png")

if __name__ == "__main__":
    generate_avatars()
    print("Wave D compilation completed successfully!")
