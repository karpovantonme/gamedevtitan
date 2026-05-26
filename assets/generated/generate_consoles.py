import os
from PIL import Image, ImageDraw, ImageFont

# Ensure target folder exists
output_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/consoles"
os.makedirs(output_dir, exist_ok=True)

# Color Palette (2D-2026 Professional Edition)
INK_CHARCOAL = (27, 20, 16, 255)       # #1B1410 Ink Charcoal
SHADOW_COLOR = (27, 20, 16, 255)       # Solid shadow offset

# Muted Accent Colors
WHITE_GREY = (235, 235, 235, 255)
MID_GREY = (175, 175, 175, 255)
DARK_GREY = (85, 85, 85, 255)
WOOD_BROWN = (141, 93, 59, 255)
GOLD_MUSTARD = (229, 169, 59, 255)
TERRACOTTA = (224, 97, 42, 255)
DUSTY_BLUE = (42, 111, 219, 255)
NEON_BLUE = (0, 220, 255, 255)
NEON_RED = (255, 60, 90, 255)
SAGE_GREEN = (122, 154, 126, 255)
BLACK_PLASTIC = (35, 35, 35, 255)

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=6, offset=(8, 8)):
    # Draw Shadow
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    # Draw Element
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(8, 8)):
    # Draw Shadow
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    # Draw Element
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(8, 8)):
    # Draw Shadow
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    # Draw Element
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def get_canvas():
    # 512x512 canvas for supersampled crispness (will be downscaled to 256x256)
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    return img, draw

# ==================== CONSOLE DRAWING FUNCTIONS ====================

def draw_mayak_tv_sport(draw):
    # Parodic Magnavox Odyssey
    # Main split chassis (white top, dark grey bottom)
    draw_shadowed_rectangle(draw, [100, 180, 412, 340], fill=WHITE_GREY, width=6)
    draw_shadowed_rectangle(draw, [100, 260, 412, 340], fill=DARK_GREY, width=6)
    # Wooden block dials on the left and right
    draw_shadowed_rectangle(draw, [60, 200, 100, 320], fill=WOOD_BROWN, width=6)
    draw_shadowed_rectangle(draw, [412, 200, 452, 320], fill=WOOD_BROWN, width=6)
    # Dial knobs
    draw_shadowed_ellipse(draw, [48, 240, 60, 280], fill=GOLD_MUSTARD, width=4)
    draw_shadowed_ellipse(draw, [452, 240, 464, 280], fill=GOLD_MUSTARD, width=4)
    # Center orange stripe
    draw.rectangle([230, 186, 282, 254], fill=TERRACOTTA, outline=INK_CHARCOAL, width=4)
    draw.line([(256, 186), (256, 254)], fill=INK_CHARCOAL, width=4)

def draw_lesopilka_2600(draw):
    # Parodic Atari 2600
    # Ribbed top body
    draw_shadowed_rectangle(draw, [90, 150, 422, 330], fill=BLACK_PLASTIC, width=6)
    # Draw ribs
    for y in range(160, 240, 12):
        draw.line([(96, y), (416, y)], fill=INK_CHARCOAL, width=4)
    # Wood panel front
    draw_shadowed_rectangle(draw, [90, 260, 422, 330], fill=WOOD_BROWN, width=6)
    # Orange details on wood
    draw.line([(110, 295), (402, 295)], fill=TERRACOTTA, width=6)
    # Silver metal toggle switches
    for x in [140, 200, 260, 320, 380]:
        draw_shadowed_rectangle(draw, [x-8, 210, x+8, 230], fill=WHITE_GREY, width=4)
        draw.line([(x, 210), (x, 190)], fill=WHITE_GREY, width=4)
        draw.ellipse([x-4, 186, x+4, 194], fill=TERRACOTTA)
    # Iconic black joystick on side
    draw_shadowed_rectangle(draw, [210, 340, 300, 430], fill=BLACK_PLASTIC, width=6)
    draw_shadowed_ellipse(draw, [220, 350, 245, 375], fill=TERRACOTTA, width=4)
    draw.line([(255, 385), (255, 300)], fill=INK_CHARCOAL, width=8)
    draw.ellipse([245, 290, 265, 310], fill=TERRACOTTA, outline=INK_CHARCOAL, width=4)

def draw_atar_5200(draw):
    # Parodic Atari 5200
    # Huge chunky deck
    draw_shadowed_rectangle(draw, [80, 160, 432, 340], fill=BLACK_PLASTIC, width=6)
    # Silver strip
    draw_shadowed_rectangle(draw, [80, 280, 432, 315], fill=MID_GREY, width=6)
    # Cartridge insert area
    draw_shadowed_rectangle(draw, [180, 180, 332, 230], fill=DARK_GREY, width=6)
    # Controller beside it
    draw_shadowed_rectangle(draw, [200, 350, 312, 460], fill=BLACK_PLASTIC, width=6)
    # Number pad lines
    for y in [380, 400, 420, 440]:
        draw.line([(220, y), (292, y)], fill=MID_GREY, width=3)
    for x in [220, 244, 268, 292]:
        draw.line([(x, 380), (x, 440)], fill=MID_GREY, width=3)

def draw_rsn(draw):
    # Parodic NES
    # Main grey box split horizontally
    draw_shadowed_rectangle(draw, [90, 150, 422, 320], fill=WHITE_GREY, width=6)
    draw_shadowed_rectangle(draw, [90, 235, 422, 320], fill=MID_GREY, width=6)
    # Dark grey panel on left
    draw.rectangle([96, 156, 230, 235], fill=DARK_GREY, outline=INK_CHARCOAL, width=4)
    # Flap lines
    draw.line([(230, 210), (416, 210)], fill=INK_CHARCOAL, width=4)
    # Red Power and Reset buttons on the right
    draw_shadowed_ellipse(draw, [320, 265, 345, 290], fill=TERRACOTTA, width=4)
    draw_shadowed_ellipse(draw, [365, 265, 390, 290], fill=TERRACOTTA, width=4)
    # Controller ports on left
    draw_shadowed_rectangle(draw, [120, 260, 160, 295], fill=BLACK_PLASTIC, width=4)
    draw_shadowed_rectangle(draw, [180, 260, 220, 295], fill=BLACK_PLASTIC, width=4)
    # Controller beside it
    draw_shadowed_rectangle(draw, [160, 360, 352, 440], fill=MID_GREY, width=6)
    draw.rectangle([170, 370, 342, 430], fill=DARK_GREY, outline=INK_CHARCOAL, width=4)
    # D-pad
    draw.line([(190, 400), (230, 400)], fill=BLACK_PLASTIC, width=8)
    draw.line([(210, 380), (210, 420)], fill=BLACK_PLASTIC, width=8)
    # Two red buttons
    draw.ellipse([270, 388, 295, 413], fill=TERRACOTTA, outline=INK_CHARCOAL, width=4)
    draw.ellipse([305, 388, 330, 413], fill=TERRACOTTA, outline=INK_CHARCOAL, width=4)

def draw_hoz_sistema(draw):
    # Parodic Sega Master System
    # Angular black body
    draw_shadowed_polygon(draw, [(80, 240), (140, 160), (370, 160), (432, 240), (432, 330), (80, 330)], fill=BLACK_PLASTIC, width=6)
    # Red grid decal on the right angled panel
    draw.rectangle([250, 172, 360, 230], fill=DARK_GREY, outline=INK_CHARCOAL, width=4)
    for x in range(260, 360, 20):
        draw.line([(x, 172), (x, 230)], fill=TERRACOTTA, width=2)
    for y in range(180, 230, 10):
        draw.line([(250, y), (360, y)], fill=TERRACOTTA, width=2)
    # Cartridge slot
    draw_shadowed_rectangle(draw, [120, 180, 220, 215], fill=DARK_GREY, width=4)
    # Controller
    draw_shadowed_rectangle(draw, [180, 370, 332, 440], fill=BLACK_PLASTIC, width=6)
    draw_shadowed_ellipse(draw, [210, 390, 235, 415], fill=GOLD_MUSTARD, width=4) # D-pad
    draw_shadowed_ellipse(draw, [270, 395, 290, 415], fill=TERRACOTTA, width=4)
    draw_shadowed_ellipse(draw, [295, 395, 315, 415], fill=TERRACOTTA, width=4)

def draw_super_rsn(draw):
    # Parodic SNES
    # Rounded light grey body
    draw_shadowed_rectangle(draw, [90, 160, 422, 330], fill=WHITE_GREY, width=6)
    # Dark grey cartridge bed in middle
    draw_shadowed_rectangle(draw, [150, 180, 362, 260], fill=MID_GREY, width=6)
    draw_shadowed_rectangle(draw, [180, 200, 332, 220], fill=DARK_GREY, width=4)
    # Purple slider switches
    draw_shadowed_rectangle(draw, [120, 265, 145, 305], fill=DUSTY_BLUE, width=4)
    draw_shadowed_rectangle(draw, [367, 265, 392, 305], fill=DUSTY_BLUE, width=4)
    # Controller beside it
    draw_shadowed_polygon(draw, [(170, 380), (342, 380), (332, 440), (180, 440)], fill=WHITE_GREY, width=6)
    # Purple buttons
    draw_shadowed_ellipse(draw, [270, 395, 292, 417], fill=DUSTY_BLUE, width=4)
    draw_shadowed_ellipse(draw, [297, 395, 319, 417], fill=DUSTY_BLUE, width=4)
    draw_shadowed_ellipse(draw, [283, 412, 305, 434], fill=DUSTY_BLUE, width=4)
    # Grey D-pad
    draw.line([(200, 410), (230, 410)], fill=DARK_GREY, width=6)
    draw.line([(215, 395), (215, 425)], fill=DARK_GREY, width=6)

def draw_genesis_sega(draw):
    # Parodic Sega Genesis
    # Black chassis
    draw_shadowed_rectangle(draw, [80, 160, 432, 330], fill=BLACK_PLASTIC, width=6)
    # Raised circular disc dome
    draw_shadowed_ellipse(draw, [166, 170, 346, 290], fill=BLACK_PLASTIC, width=6)
    # Cartridge slot inside dome
    draw_shadowed_rectangle(draw, [200, 210, 312, 235], fill=DARK_GREY, width=4)
    # Red volume slider
    draw.rectangle([120, 270, 140, 295], fill=DARK_GREY, outline=INK_CHARCOAL, width=3)
    draw.rectangle([125, 275, 135, 283], fill=TERRACOTTA, outline=INK_CHARCOAL, width=2)
    # Rounded black controller
    draw_shadowed_polygon(draw, [(190, 370), (322, 370), (342, 440), (170, 440)], fill=BLACK_PLASTIC, width=6)
    # Three buttons arranged diagonally
    draw_shadowed_ellipse(draw, [260, 410, 276, 426], fill=MID_GREY, width=3)
    draw_shadowed_ellipse(draw, [280, 400, 296, 416], fill=MID_GREY, width=3)
    draw_shadowed_ellipse(draw, [300, 390, 316, 406], fill=MID_GREY, width=3)

def draw_ezheruchka(draw):
    # Parodic Sega Game Gear
    # Wide handheld console
    draw_shadowed_polygon(draw, [(60, 220), (100, 180), (412, 180), (452, 220), (432, 330), (80, 330)], fill=BLACK_PLASTIC, width=6)
    # Central color screen
    draw_shadowed_rectangle(draw, [160, 200, 352, 310], fill=SAGE_GREEN, width=6)
    # Decorative grey stripe on screen
    draw.rectangle([170, 210, 342, 300], fill=DUSTY_BLUE, outline=INK_CHARCOAL, width=4)
    # Controller inputs on sides
    # D-pad left
    draw.line([(100, 255), (130, 255)], fill=DARK_GREY, width=8)
    draw.line([(115, 240), (115, 270)], fill=DARK_GREY, width=8)
    # Buttons right
    draw_shadowed_ellipse(draw, [380, 260, 400, 280], fill=GOLD_MUSTARD, width=4)
    draw_shadowed_ellipse(draw, [405, 245, 425, 265], fill=GOLD_MUSTARD, width=4)

def draw_igrostantsiya(draw):
    # Parodic PlayStation 1
    # Square light grey chassis
    draw_shadowed_rectangle(draw, [100, 150, 412, 330], fill=WHITE_GREY, width=6)
    # Circular CD lid in middle
    draw_shadowed_ellipse(draw, [166, 160, 346, 300], fill=WHITE_GREY, width=6)
    # Power and open circular buttons
    draw_shadowed_ellipse(draw, [125, 180, 155, 210], fill=MID_GREY, width=4)
    draw_shadowed_ellipse(draw, [357, 270, 387, 300], fill=MID_GREY, width=4)
    # DualShock Controller
    draw_shadowed_polygon(draw, [(160, 370), (352, 370), (332, 460), (290, 460), (256, 410), (222, 460), (180, 460)], fill=WHITE_GREY, width=6)
    # Analog sticks
    draw_shadowed_ellipse(draw, [220, 395, 245, 420], fill=DARK_GREY, width=4)
    draw_shadowed_ellipse(draw, [267, 395, 292, 420], fill=DARK_GREY, width=4)

def draw_nintyatko_64(draw):
    # Parodic Nintendo 64
    # Curvy charcoal chassis
    draw_shadowed_polygon(draw, [(90, 200), (150, 160), (362, 160), (422, 200), (402, 320), (110, 320)], fill=BLACK_PLASTIC, width=6)
    # Cartridge slot
    draw_shadowed_rectangle(draw, [180, 175, 332, 210], fill=DARK_GREY, width=4)
    # Round colored buttons (red/blue)
    draw_shadowed_ellipse(draw, [140, 250, 165, 275], fill=NEON_RED, width=4)
    draw_shadowed_ellipse(draw, [347, 250, 372, 275], fill=DUSTY_BLUE, width=4)
    # Trident 3-prong controller
    draw_shadowed_polygon(draw, [(180, 360), (332, 360), (342, 450), (280, 450), (256, 390), (232, 450), (170, 450)], fill=DARK_GREY, width=6)

def draw_mechtalyot(draw):
    # Parodic Sega Dreamcast
    # White compact square
    draw_shadowed_rectangle(draw, [110, 150, 402, 320], fill=WHITE_GREY, width=6)
    # CD lid
    draw_shadowed_ellipse(draw, [170, 160, 342, 290], fill=WHITE_GREY, width=6)
    # Orange triangle LED
    draw_shadowed_polygon(draw, [(246, 305), (266, 305), (256, 290)], fill=TERRACOTTA, width=3)
    # Circular controller
    draw_shadowed_ellipse(draw, [180, 350, 332, 450], fill=WHITE_GREY, width=6)
    # VMU window
    draw_shadowed_rectangle(draw, [236, 365, 276, 395], fill=SAGE_GREEN, width=4)

def draw_igrostantsiya_2(draw):
    # Parodic PlayStation 2
    # Vertical ribbed black block
    draw_shadowed_rectangle(draw, [160, 100, 352, 350], fill=BLACK_PLASTIC, width=6)
    # Horizontal rib lines
    for y in range(120, 340, 15):
        draw.line([(166, y), (346, y)], fill=INK_CHARCOAL, width=3)
    # Blue vertical parodic logo
    draw_shadowed_rectangle(draw, [240, 200, 272, 290], fill=DUSTY_BLUE, width=4)
    # Controller beside it
    draw_shadowed_polygon(draw, [(180, 380), (332, 380), (322, 450), (290, 450), (256, 410), (222, 450), (190, 450)], fill=BLACK_PLASTIC, width=6)

def draw_ikyaschik(draw):
    # Parodic Xbox
    # Bulky black chassis with "X" grooves
    draw_shadowed_rectangle(draw, [90, 150, 422, 330], fill=BLACK_PLASTIC, width=6)
    # Large "X" groove lines
    draw.line([(110, 170), (402, 310)], fill=INK_CHARCOAL, width=8)
    draw.line([(402, 170), (110, 310)], fill=INK_CHARCOAL, width=8)
    # Huge green circular jewel in center
    draw_shadowed_ellipse(draw, [216, 200, 296, 280], fill=SAGE_GREEN, width=6)
    # Big black controller
    draw_shadowed_ellipse(draw, [170, 360, 342, 460], fill=BLACK_PLASTIC, width=6)
    # Green logo on controller
    draw.ellipse([241, 395, 271, 425], fill=SAGE_GREEN, outline=INK_CHARCOAL, width=4)

def draw_chudo_dryn(draw):
    # Parodic Nintendo Wii
    # Sleek white vertical console resting on a slanted grey stand
    draw_shadowed_polygon(draw, [(160, 80), (260, 80), (280, 340), (180, 340)], fill=WHITE_GREY, width=6)
    # Slanted stand bottom
    draw_shadowed_polygon(draw, [(140, 340), (320, 340), (340, 390), (120, 390)], fill=DARK_GREY, width=6)
    # Glowing neon-blue disc slot
    draw_shadowed_rectangle(draw, [210, 120, 222, 280], fill=NEON_BLUE, width=3)
    # Wii Remote
    draw_shadowed_rectangle(draw, [320, 150, 360, 330], fill=WHITE_GREY, width=5)
    # D-pad and blue lights on remote
    draw.line([(335, 175), (345, 175)], fill=DARK_GREY, width=4)
    draw.line([(340, 170), (340, 180)], fill=DARK_GREY, width=4)
    draw.ellipse([335, 305, 345, 315], fill=NEON_BLUE)

def draw_dva_ekrana(draw):
    # Parodic Nintendo DS
    # Clamshell half-open
    # Top lid
    draw_shadowed_polygon(draw, [(100, 200), (412, 200), (392, 80), (120, 80)], fill=MID_GREY, width=6)
    # Top Screen showing retro image
    draw.rectangle([150, 100, 362, 180], fill=NEON_BLUE, outline=INK_CHARCOAL, width=4)
    # Lower base
    draw_shadowed_polygon(draw, [(100, 200), (412, 200), (432, 310), (80, 310)], fill=MID_GREY, width=6)
    # Bottom touch screen
    draw_shadowed_rectangle(draw, [150, 220, 362, 290], fill=WHITE_GREY, width=4)
    # Stylus trace on screen
    draw.line([(180, 240), (220, 270), (260, 230)], fill=TERRACOTTA, width=4)
    # Stylus pen lying diagonally
    draw.line([(280, 290), (390, 200)], fill=BLACK_PLASTIC, width=6)
    draw.ellipse([385, 195, 395, 205], fill=WHITE_GREY)

def draw_karman_platforma(draw):
    # Parodic Smartphone
    # Horizontal sleek phone
    draw_shadowed_rectangle(draw, [60, 160, 452, 350], fill=BLACK_PLASTIC, width=6)
    # Bright landscape screen
    draw_shadowed_rectangle(draw, [100, 175, 412, 335], fill=DUSTY_BLUE, width=6)
    # Retro game items on screen
    # Green ground
    draw.rectangle([104, 290, 408, 331], fill=SAGE_GREEN, outline=INK_CHARCOAL, width=3)
    # Gold coin
    draw_shadowed_ellipse(draw, [236, 210, 276, 250], fill=GOLD_MUSTARD, width=4)
    # Cute red player block
    draw_shadowed_rectangle(draw, [140, 250, 180, 290], fill=TERRACOTTA, width=4)

def draw_slitok(draw):
    # Parodic Nintendo Switch
    # Central screen tablet
    draw_shadowed_rectangle(draw, [130, 160, 382, 340], fill=BLACK_PLASTIC, width=6)
    # Left neon-blue Joy-Con
    draw_shadowed_polygon(draw, [(60, 200), (130, 160), (130, 340), (60, 300)], fill=NEON_BLUE, width=6)
    # Right neon-red Joy-Con
    draw_shadowed_polygon(draw, [(382, 160), (452, 200), (452, 300), (382, 340)], fill=NEON_RED, width=6)
    # Sticks and buttons on Joy-Cons
    draw_shadowed_ellipse(draw, [80, 200, 105, 225], fill=BLACK_PLASTIC, width=3)
    draw_shadowed_ellipse(draw, [407, 275, 432, 300], fill=BLACK_PLASTIC, width=3)

def draw_igrostantsiya_5_ikyaschik_x(draw):
    # PS5 & Xbox Series X side-by-side!
    # Xbox Series X (Right): Black vertical monolith block
    draw_shadowed_rectangle(draw, [280, 150, 412, 380], fill=BLACK_PLASTIC, width=6)
    # Green glowing vent on top
    draw.ellipse([290, 140, 402, 160], fill=SAGE_GREEN, outline=INK_CHARCOAL, width=4)
    
    # PS5 (Left): Curved white collar shell, dark core
    # Dark core first
    draw_shadowed_polygon(draw, [(120, 110), (190, 110), (180, 390), (130, 390)], fill=BLACK_PLASTIC, width=6)
    # White collar sheets wrapping it
    draw_shadowed_polygon(draw, [(90, 90), (140, 120), (120, 410), (80, 380)], fill=WHITE_GREY, width=6)
    draw_shadowed_polygon(draw, [(170, 120), (220, 90), (190, 380), (150, 410)], fill=WHITE_GREY, width=6)

def draw_oblakopotok(draw):
    # Parodic Cloud Sphere
    # Golden base plate
    draw_shadowed_ellipse(draw, [140, 330, 372, 410], fill=GOLD_MUSTARD, width=6)
    # Floating blue data sphere
    draw_shadowed_ellipse(draw, [186, 120, 326, 260], fill=NEON_BLUE, width=6)
    # Floating wavy ring particles
    draw.arc([130, 170, 382, 310], 0, 360, fill=WHITE_GREY, width=4)
    draw.arc([150, 150, 362, 290], 45, 225, fill=TERRACOTTA, width=4)


# Map of drawing functions
CONSOLES = {
    "console_mayak_tv_sport.png": draw_mayak_tv_sport,
    "console_lesopilka_2600.png": draw_lesopilka_2600,
    "console_atar_5200.png": draw_atar_5200,
    "console_rsn.png": draw_rsn,
    "console_hoz_sistema.png": draw_hoz_sistema,
    "console_super_rsn.png": draw_super_rsn,
    "console_genesis_sega.png": draw_genesis_sega,
    "console_ezheruchka.png": draw_ezheruchka,
    "console_igrostantsiya.png": draw_igrostantsiya,
    "console_nintyatko_64.png": draw_nintyatko_64,
    "console_mechtalyot.png": draw_mechtalyot,
    "console_igrostantsiya_2.png": draw_igrostantsiya_2,
    "console_ikyaschik.png": draw_ikyaschik,
    "console_chudo_dryn.png": draw_chudo_dryn,
    "console_dva_ekrana.png": draw_dva_ekrana,
    "console_karman_platforma.png": draw_karman_platforma,
    "console_slitok.png": draw_slitok,
    "console_igrostantsiya_5_ikyaschik_x.png": draw_igrostantsiya_5_ikyaschik_x,
    "console_oblakopotok.png": draw_oblakopotok
}

print("Generating 19 realism polished consoles via PIL...")

for filename, draw_func in CONSOLES.items():
    filepath = os.path.join(output_dir, filename)
    img, draw = get_canvas()
    
    # Execute drawing function
    draw_func(draw)
    
    # Downscale for professional anti-aliased Retina output (512 -> 256)
    img_final = img.resize((256, 256), resample=Image.Resampling.LANCZOS if hasattr(Image, "Resampling") else Image.LANCZOS)
    
    # Save as beautifully clean transparent RGBA PNG
    img_final.save(filepath, "PNG")
    print(f"  Saved {filename}")

print("Consoles rendering completed successfully!")
