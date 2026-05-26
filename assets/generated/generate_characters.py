import os
from PIL import Image, ImageDraw, ImageFont

# Ensure target folder exists
output_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/characters"
os.makedirs(output_dir, exist_ok=True)

# Color Palette (2D-2026 Professional Edition)
INK_CHARCOAL = (27, 20, 16, 255)       # #1B1410 Ink Charcoal
SHADOW_COLOR = (27, 20, 16, 255)       # Solid shadow offset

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

# Clothes Colors
BLUE_SWEATER = (42, 111, 219, 255)
DUSTY_BLUE = (42, 111, 219, 255)
YELLOW_SHIRT = (229, 169, 59, 255)
GOLD_MUSTARD = (229, 169, 59, 255)
APRON_TAUPE = (112, 93, 73, 255)
CHARCOAL_TEE = (50, 50, 50, 255)
PURPLE_LOGO = (123, 79, 229, 255)
SAGE_VEST = (122, 154, 126, 255)
LIGHT_SHIRT = (235, 235, 235, 255)
CREAM_SWEATER = (249, 246, 230, 255)
TERRACOTTA = (200, 92, 66, 255)
WHITE_GREY = (235, 235, 235, 255)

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

# ==================== CHARACTER GENERATION FUNCTIONS ====================

def draw_designer_f_01(draw):
    # Designer F: Blonde bob, round glasses, blue sweater
    # Hair Back
    draw_shadowed_ellipse(draw, [170, 120, 342, 280], fill=HAIR_BLONDE, width=6)
    
    # Torso (Blue sweater)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=BLUE_SWEATER, width=6)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_LIGHT, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_LIGHT, width=6)
    
    # Bangs / Bob Frame
    draw_shadowed_polygon(draw, [(190, 150), (322, 150), (312, 210), (280, 160), (232, 160), (200, 210)], fill=HAIR_BLONDE, width=6)
    
    # Eyes & Mouth
    draw.ellipse([228, 200, 240, 212], fill=INK_CHARCOAL)
    draw.ellipse([272, 200, 284, 212], fill=INK_CHARCOAL)
    draw.arc([240, 220, 272, 245], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Glasses
    draw.ellipse([215, 185, 250, 220], outline=INK_CHARCOAL, width=5)
    draw.ellipse([262, 185, 297, 220], outline=INK_CHARCOAL, width=5)
    draw.line([(250, 202), (262, 202)], fill=INK_CHARCOAL, width=5)

def draw_artist_f_01(draw):
    # Artist F: Curly ginger ponytail, canvas apron over yellow shirt
    # Ponytail behind
    draw_shadowed_ellipse(draw, [280, 100, 380, 200], fill=HAIR_GINGER, width=6)
    
    # Torso (Yellow shirt)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=YELLOW_SHIRT, width=6)
    
    # Apron
    draw_shadowed_rectangle(draw, [190, 390, 322, 512], fill=APRON_TAUPE, width=6)
    # Apron straps
    draw.line([(190, 390), (160, 360)], fill=INK_CHARCOAL, width=6)
    draw.line([(322, 390), (352, 360)], fill=INK_CHARCOAL, width=6)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_WARM, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_WARM, width=6)
    
    # Hair front bangs
    draw_shadowed_polygon(draw, [(190, 160), (322, 160), (300, 180), (256, 170), (212, 180)], fill=HAIR_GINGER, width=6)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 225, 272, 250], 0, 180, fill=INK_CHARCOAL, width=4)

def draw_coder_f_01(draw):
    # Coder F: High black ponytail, charcoal t-shirt with purple code logo
    # Ponytail behind
    draw_shadowed_polygon(draw, [(280, 130), (360, 80), (390, 120), (290, 170)], fill=HAIR_BLACK, width=6)
    
    # Torso (Charcoal shirt)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=CHARCOAL_TEE, width=6)
    
    # Purple logo "<>"
    draw.line([(240, 420), (225, 435), (240, 450)], fill=PURPLE_LOGO, width=5)
    draw.line([(272, 420), (287, 435), (272, 450)], fill=PURPLE_LOGO, width=5)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_OLIVE, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_OLIVE, width=6)
    
    # Hair framing
    draw_shadowed_ellipse(draw, [192, 135, 320, 180], fill=HAIR_BLACK, width=6)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 225, 272, 250], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Silver stud earrings
    draw.ellipse([192, 225, 202, 235], fill=WHITE_GREY, outline=INK_CHARCOAL, width=2)
    draw.ellipse([310, 225, 320, 235], fill=WHITE_GREY, outline=INK_CHARCOAL, width=2)

def draw_staff_designer_f_02(draw):
    # Senior Designer F: Silver-gray pixie cut, green vest over light-gray shirt
    # Torso (Light gray shirt)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=LIGHT_SHIRT, width=6)
    
    # Green Vest
    draw_shadowed_polygon(draw, [(140, 360), (220, 360), (200, 512), (102, 512)], fill=SAGE_VEST, width=6)
    draw_shadowed_polygon(draw, [(372, 360), (292, 360), (312, 512), (410, 512)], fill=SAGE_VEST, width=6)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_LIGHT, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_LIGHT, width=6)
    
    # Pixie Hair Cut
    draw_shadowed_polygon(draw, [(190, 150), (322, 150), (322, 210), (280, 160), (220, 160), (190, 200)], fill=HAIR_SILVER, width=6)
    draw_shadowed_polygon(draw, [(185, 170), (200, 140), (175, 190)], fill=HAIR_SILVER, width=4)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 230, 272, 250], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Elegant blue round earrings
    draw.ellipse([190, 230, 204, 244], fill=BLUE_SWEATER, outline=INK_CHARCOAL, width=3)
    draw.ellipse([308, 230, 322, 244], fill=BLUE_SWEATER, outline=INK_CHARCOAL, width=3)

def draw_staff_artist_f_02(draw):
    # Artist F 2: Brown messy bun, striped cream-brown vintage sweater
    # Messy bun top
    draw_shadowed_ellipse(draw, [226, 80, 286, 140], fill=HAIR_BROWN, width=6)
    
    # Torso (Cream sweater)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=CREAM_SWEATER, width=6)
    # Brown stripes
    draw.line([(140, 400), (372, 400)], fill=HAIR_BROWN, width=10)
    draw.line([(120, 440), (392, 440)], fill=HAIR_BROWN, width=10)
    draw.line([(105, 480), (407, 480)], fill=HAIR_BROWN, width=10)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_WARM, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_WARM, width=6)
    
    # Hair sides
    draw_shadowed_ellipse(draw, [188, 140, 324, 200], fill=HAIR_BROWN, width=6)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 225, 272, 250], 0, 180, fill=INK_CHARCOAL, width=4)

def draw_staff_writer_f_01(draw):
    # Writer F: Curly dark hair, glasses, holding a small notepad
    # Fluffy hair surrounding
    for x, y in [(180, 130), (220, 110), (260, 110), (300, 130), (315, 170), (315, 210), (180, 170), (180, 210)]:
        draw_shadowed_ellipse(draw, [x, y, x+60, y+60], fill=HAIR_DARK_BROWN, width=4)
        
    # Torso (Terracotta)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=TERRACOTTA, width=6)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_OLIVE, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_OLIVE, width=6)
    
    # Hair top bang curly locks
    draw_shadowed_ellipse(draw, [226, 135, 286, 175], fill=HAIR_DARK_BROWN, width=4)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 225, 272, 250], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Glasses
    draw.ellipse([215, 190, 250, 225], outline=INK_CHARCOAL, width=5)
    draw.ellipse([262, 190, 297, 225], outline=INK_CHARCOAL, width=5)
    draw.line([(250, 207), (262, 207)], fill=INK_CHARCOAL, width=5)
    
    # Small brown notepad in front of chest
    draw_shadowed_rectangle(draw, [216, 400, 296, 490], fill=CREAM_SWEATER, width=6)
    draw_shadowed_rectangle(draw, [216, 390, 296, 410], fill=HAIR_BROWN, width=4) # notepad binding
    # Page lines
    for ly in [425, 445, 465]:
        draw.line([(230, ly), (282, ly)], fill=INK_CHARCOAL, width=2)

def draw_sound_m_01(draw):
    # Retro sound engineer: moustache, brown hair, retro teal/blue sweater, giant headphones
    # Headband behind hair
    draw_shadowed_ellipse(draw, [170, 110, 342, 280], fill=None, outline=INK_CHARCOAL, width=12) # headband ring
    
    # Hair back
    draw_shadowed_ellipse(draw, [180, 130, 332, 270], fill=HAIR_BROWN, width=6)
    
    # Torso (Dusty blue jacket)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=DUSTY_BLUE, width=6)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_LIGHT, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_LIGHT, width=6)
    
    # Hair bangs/front
    draw_shadowed_polygon(draw, [(185, 160), (327, 160), (312, 190), (280, 175), (232, 175), (200, 190)], fill=HAIR_BROWN, width=6)
    
    # Eyes & Mouth
    draw.ellipse([228, 205, 240, 217], fill=INK_CHARCOAL)
    draw.ellipse([272, 205, 284, 217], fill=INK_CHARCOAL)
    draw.arc([240, 235, 272, 255], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Friendly brown mustache!
    draw_shadowed_polygon(draw, [(226, 222), (286, 222), (296, 240), (270, 232), (242, 232), (216, 240)], fill=HAIR_DARK_BROWN, width=4)
    
    # Giant retro headphones earcups (covering ears)
    draw_shadowed_rectangle(draw, [165, 180, 195, 250], fill=GOLD_MUSTARD, width=6)
    draw_shadowed_rectangle(draw, [317, 180, 347, 250], fill=GOLD_MUSTARD, width=6)

def draw_staff_sound_m_02(draw):
    # Modern sound designer: neat beard, green hoodie, white wireless buds
    # Torso (Green hoodie)
    draw_shadowed_polygon(draw, [(140, 360), (372, 360), (410, 512), (102, 512)], fill=SAGE_VEST, width=6)
    # Hoodie strings
    draw.line([(240, 380), (240, 440)], fill=WHITE_GREY, width=4)
    draw.line([(272, 380), (272, 440)], fill=WHITE_GREY, width=4)
    draw.ellipse([236, 440, 244, 448], fill=INK_CHARCOAL)
    draw.ellipse([268, 440, 276, 448], fill=INK_CHARCOAL)
    
    # Neck
    draw_shadowed_rectangle(draw, [236, 260, 276, 368], fill=SKIN_WARM, width=6)
    
    # Head
    draw_shadowed_ellipse(draw, [200, 150, 312, 280], fill=SKIN_WARM, width=6)
    
    # Hair (Black, neat fade)
    draw_shadowed_ellipse(draw, [192, 130, 320, 180], fill=HAIR_BLACK, width=6)
    
    # Neat black beard outlining the chin/cheeks
    draw_shadowed_polygon(draw, [(194, 210), (318, 210), (300, 285), (212, 285)], fill=HAIR_DARK_BROWN, width=4)
    
    # Re-draw mouth on top of beard
    draw_shadowed_rectangle(draw, [238, 245, 274, 270], fill=SKIN_WARM, width=3)
    
    # Eyes & Mouth
    draw.ellipse([228, 202, 240, 214], fill=INK_CHARCOAL)
    draw.ellipse([272, 202, 284, 214], fill=INK_CHARCOAL)
    draw.arc([242, 222, 270, 242], 0, 180, fill=INK_CHARCOAL, width=4)
    
    # Tiny white wireless earbuds in ears
    draw_shadowed_ellipse(draw, [188, 215, 198, 230], fill=WHITE_GREY, width=2)
    draw_shadowed_ellipse(draw, [314, 215, 324, 230], fill=WHITE_GREY, width=2)


# Map of drawing functions
CHARACTERS = {
    "avatar_designer_f_01.png": draw_designer_f_01,
    "avatar_artist_f_01.png": draw_artist_f_01,
    "avatar_coder_f_01.png": draw_coder_f_01,
    "avatar_staff_designer_f_02.png": draw_staff_designer_f_02,
    "avatar_staff_artist_f_02.png": draw_staff_artist_f_02,
    "avatar_staff_writer_f_01.png": draw_staff_writer_f_01,
    "avatar_sound_m_01.png": draw_sound_m_01,
    "avatar_staff_sound_m_02.png": draw_staff_sound_m_02
}

print("Generating 8 unique character avatars via PIL...")

for filename, draw_func in CHARACTERS.items():
    filepath = os.path.join(output_dir, filename)
    img, draw = get_canvas()
    
    # Execute drawing function
    draw_func(draw)
    
    # Downscale for professional anti-aliased Retina output (512 -> 256)
    img_final = img.resize((256, 256), resample=Image.Resampling.LANCZOS if hasattr(Image, "Resampling") else Image.LANCZOS)
    
    # Save as beautifully clean transparent RGBA PNG
    img_final.save(filepath, "PNG")
    print(f"  Saved {filename}")

print("Characters rendering completed successfully!")

