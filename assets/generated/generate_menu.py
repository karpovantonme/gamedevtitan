import os
from PIL import Image, ImageDraw

# Ensure target folder exists
output_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/menu"
os.makedirs(output_dir, exist_ok=True)

# Color Palette (2D-2026 Professional Edition)
INK_CHARCOAL = (27, 20, 16, 255)       # #1B1410 Ink Charcoal
SHADOW_COLOR = (27, 20, 16, 255)       # Solid shadow offset
BG_PAPER = (249, 246, 230, 255)        # Warm cozy paper
CRT_GLOW_GREEN = (45, 200, 110, 255)   # Amber/Green phosphor glow
CRT_BEZEL = (85, 85, 85, 255)          # Dark grey plastic
GOLD_MUSTARD = (229, 169, 59, 255)     # #E5A93B Gold Accent
TERRACOTTA = (200, 92, 66, 255)        # Terracotta
DUSTY_BLUE = (42, 111, 219, 255)       # Dusty blue
WOOD_DESK = (160, 110, 80, 255)        # Warm brown wood
WHITE_GREY = (225, 225, 225, 255)      # Light grey

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=6, offset=(12, 12)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(12, 12)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=6, offset=(12, 12)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

def generate_menu_background():
    print("Generating cozy workshop menu background (1920x1080)...")
    img = Image.new("RGBA", (1920, 1080), color=BG_PAPER)
    draw = ImageDraw.Draw(img)
    
    # 1. Desk Surface (bottom of the screen)
    # Warm wooden plank desk
    draw_shadowed_polygon(draw, [(0, 780), (1920, 780), (1920, 1080), (0, 1080)], fill=WOOD_DESK, offset=(0, 0))
    # Desk bevel line
    draw.line([(0, 780), (1920, 780)], fill=INK_CHARCOAL, width=10)
    
    # 2. Cozy CRT Monitors (two monitors side by side in background)
    # Large CRT Bezel (Center-Left)
    draw_shadowed_rectangle(draw, [450, 200, 1050, 700], fill=CRT_BEZEL, width=12, offset=(20, 20))
    # Glowing green screen
    draw_shadowed_rectangle(draw, [490, 230, 1010, 640], fill=(20, 45, 30, 255), width=8, offset=(0, 0))
    # Draw screen graphics (scanlines and glowing matrix code)
    for y in range(240, 630, 8):
        draw.line([(498, y), (1002, y)], fill=(25, 60, 40, 255), width=2)
    # Matrix codes & Pixel art Titan
    for x in range(540, 960, 80):
        draw.line([(x, 260), (x, 500)], fill=CRT_GLOW_GREEN, width=4)
    # Cozy title "GAMEDEV TITAN" in retro green lines
    draw.rectangle([600, 520, 900, 600], fill=INK_CHARCOAL, outline=CRT_GLOW_GREEN, width=4)
    
    # Small CRT Bezel (Right side)
    draw_shadowed_rectangle(draw, [1150, 320, 1550, 700], fill=CRT_BEZEL, width=12, offset=(20, 20))
    # Glowing orange screen
    draw_shadowed_rectangle(draw, [1180, 350, 1520, 650], fill=(50, 35, 20, 255), width=8, offset=(0, 0))
    for y in range(360, 640, 10):
        draw.line([(1188, y), (1512, y)], fill=(65, 45, 25, 255), width=2)
    # Orange vector lines (game development UI charts)
    draw.line([(1200, 600), (1260, 520), (1320, 550), (1400, 420), (1500, 460)], fill=GOLD_MUSTARD, width=6)
    draw.ellipse([1394, 414, 1406, 426], fill=TERRACOTTA, outline=INK_CHARCOAL, width=3)
    
    # 3. Desk Props (Keyboard, Coffee Mug, Floppy Disks)
    # Retro keyboard
    draw_shadowed_rectangle(draw, [550, 740, 1000, 840], fill=BG_PAPER, width=8, offset=(10, 15))
    for k in range(570, 980, 40):
        draw.rectangle([k, 755, k+25, 785], fill=CRT_BEZEL, outline=INK_CHARCOAL, width=3)
        draw.rectangle([k, 795, k+25, 825], fill=CRT_BEZEL, outline=INK_CHARCOAL, width=3)
        
    # Coffee Mug (Red, steaming)
    draw_shadowed_rectangle(draw, [1100, 700, 1200, 820], fill=TERRACOTTA, width=8, offset=(12, 12))
    # Mug handle
    draw_shadowed_ellipse(draw, [1180, 720, 1230, 800], fill=None, outline=INK_CHARCOAL, width=8, offset=(12, 12))
    draw_shadowed_rectangle(draw, [1100, 700, 1200, 820], fill=TERRACOTTA, width=8, offset=(0, 0)) # Redraw front body to mask handle overlap
    # Coffee steam
    draw.arc([1120, 640, 1150, 680], 0, 180, fill=INK_CHARCOAL, width=4)
    draw.arc([1140, 620, 1170, 660], 180, 360, fill=INK_CHARCOAL, width=4)
    
    # Pile of floppy disks (floppies)
    for idx, f_color in enumerate([DUSTY_BLUE, TERRACOTTA, GOLD_MUSTARD]):
        dx = 1350 + idx*15
        dy = 720 + idx*12
        draw_shadowed_rectangle(draw, [dx, dy, dx+160, dy+150], fill=f_color, width=8, offset=(10, 10))
        # White paper labels
        draw.rectangle([dx+20, dy+10, dx+140, dy+90], fill=BG_PAPER, outline=INK_CHARCOAL, width=4)
        # Metal slider at bottom
        draw.rectangle([dx+50, dy+110, dx+110, dy+146], fill=BG_PAPER, outline=INK_CHARCOAL, width=4)
        
    # Save the background image
    filepath = os.path.join(output_dir, "menu_background.png")
    img.save(filepath, "PNG")
    print(f"Saved {filepath}")

def generate_app_icon():
    print("Generating premium isometric floppy disk app icon (512x512)...")
    img = Image.new("RGBA", (512, 512), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    
    # Draw huge isometric/angled floppy disk
    # Base silhouette with a cut-off top-right corner
    points = [
        (100, 160),
        (350, 160),
        (400, 210), # Cut-corner
        (400, 420),
        (100, 420)
    ]
    draw_shadowed_polygon(draw, points, fill=DUSTY_BLUE, width=10, offset=(15, 15))
    
    # White write-protect label
    draw_shadowed_rectangle(draw, [140, 180, 360, 320], fill=BG_PAPER, width=8, offset=(0, 0))
    # Lines on label representing retro writing
    draw.line([(170, 220), (330, 220)], fill=TERRACOTTA, width=6)
    draw.line([(170, 250), (330, 250)], fill=INK_CHARCOAL, width=6)
    draw.line([(170, 280), (280, 280)], fill=INK_CHARCOAL, width=6)
    
    # Metal sliding shutter at bottom
    draw_shadowed_rectangle(draw, [190, 340, 310, 415], fill=WHITE_GREY, width=8, offset=(0, 0))
    draw.rectangle([210, 355, 235, 395], fill=INK_CHARCOAL, outline=INK_CHARCOAL, width=2)
    
    # Beautiful shining golden star in top-right corner to indicate "Titan / Premium"
    # Star coordinates center around (370, 140)
    star_points = [
        (370, 90),   # Top
        (385, 125),
        (420, 125),  # Right
        (390, 145),
        (405, 180),  # Bottom-Right
        (370, 160),  # Center-Bottom
        (335, 180),  # Bottom-Left
        (350, 145),
        (320, 125),  # Left
        (355, 125)
    ]
    draw_shadowed_polygon(draw, star_points, fill=GOLD_MUSTARD, width=6, offset=(6, 6))
    
    # Save 512x512 app icon
    filepath = os.path.join(output_dir, "app_icon.png")
    img.save(filepath, "PNG")
    print(f"Saved {filepath}")

if __name__ == "__main__":
    generate_menu_background()
    generate_app_icon()
    print("Menu and App Icon assets completed successfully!")
