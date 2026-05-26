import os
from PIL import Image, ImageDraw

# Base Directory
base_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/evolution"
os.makedirs(os.path.join(base_dir, "era6_scene"), exist_ok=True)

# Color Constants
INK_CHARCOAL = (27, 20, 16, 255)
SHADOW_COLOR = (27, 20, 16, 255)
WHITE_GREY = (235, 235, 235, 255)
DARK_GREY = (85, 85, 85, 255)
NEON_BLUE = (0, 220, 255, 255)
NEON_RED = (255, 60, 90, 255)
GOLD = (226, 177, 60, 255)
SAGE = (122, 154, 126, 255)
TERRACOTTA = (200, 92, 66, 255)
BG_PAPER = (249, 246, 230, 255)

def draw_shadowed_polygon(draw, points, fill, outline=INK_CHARCOAL, width=4, offset=(8, 8)):
    shadow_points = [(p[0] + offset[0], p[1] + offset[1]) for p in points]
    draw.polygon(shadow_points, fill=SHADOW_COLOR)
    draw.polygon(points, fill=fill, outline=outline, width=width)

def draw_shadowed_ellipse(draw, bounds, fill, outline=INK_CHARCOAL, width=4, offset=(8, 8)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.ellipse(shadow_bounds, fill=SHADOW_COLOR)
    draw.ellipse(bounds, fill=fill, outline=outline, width=width)

def draw_shadowed_rectangle(draw, bounds, fill, outline=INK_CHARCOAL, width=4, offset=(8, 8)):
    shadow_bounds = [bounds[0] + offset[0], bounds[1] + offset[1], bounds[2] + offset[0], bounds[3] + offset[1]]
    draw.rectangle(shadow_bounds, fill=SHADOW_COLOR)
    draw.rectangle(bounds, fill=fill, outline=outline, width=width)

# ==================== WAVE B: SCENE ELEMENTS ====================

def generate_streaming_setup():
    print("Rendering desk_modern_streaming_setup.png (256x256)...")
    img = Image.new("RGBA", (256, 256), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    
    # 2:1 Isometric desk surface
    # Desk top plank
    draw_shadowed_polygon(draw, [(20, 180), (128, 126), (236, 180), (128, 234)], fill=(45, 45, 45, 255), width=5, offset=(8, 12))
    
    # Yellow glowing Ring Light in center background
    draw_shadowed_ellipse(draw, [96, 40, 160, 104], fill=None, outline=GOLD, width=12, offset=(4, 4))
    
    # Monitor 1 (Left panel)
    draw_shadowed_polygon(draw, [(50, 110), (120, 85), (120, 145), (50, 170)], fill=(30, 30, 30, 255), width=4, offset=(4, 4))
    draw.rectangle([65, 120, 105, 140], fill=NEON_BLUE) # screen content
    
    # Monitor 2 (Right panel)
    draw_shadowed_polygon(draw, [(136, 85), (206, 110), (206, 170), (136, 145)], fill=(30, 30, 30, 255), width=4, offset=(4, 4))
    draw.rectangle([150, 120, 190, 140], fill=NEON_RED)
    
    # Monitor stands
    draw.line([(128, 145), (128, 185)], fill=INK_CHARCOAL, width=6)
    
    # Mechanical Keyboard in front
    draw_shadowed_polygon(draw, [(90, 190), (128, 175), (166, 190), (128, 205)], fill=WHITE_GREY, width=3, offset=(2, 4))
    
    img.save(os.path.join(base_dir, "era6_scene", "desk_modern_streaming_setup.png"), "PNG")

def generate_vr_corner():
    print("Rendering desk_modern_vr_corner.png (192x192)...")
    img = Image.new("RGBA", (192, 192), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    
    # Headset stand base
    draw_shadowed_ellipse(draw, [50, 140, 142, 175], fill=DARK_GREY, width=5, offset=(4, 6))
    # Vertical stand pole
    draw.line([(96, 70), (96, 150)], fill=INK_CHARCOAL, width=8)
    
    # VR Goggles resting on top
    # White futuristic shell
    draw_shadowed_rectangle(draw, [60, 50, 132, 100], fill=WHITE_GREY, width=5, offset=(4, 4))
    # Dark front visor
    draw.rectangle([68, 58, 124, 80], fill=INK_CHARCOAL, outline=NEON_BLUE, width=2)
    # Strap wrap
    draw.arc([68, 48, 124, 102], 180, 360, fill=INK_CHARCOAL, width=4)
    
    # Two controllers on table
    draw_shadowed_ellipse(draw, [40, 120, 65, 145], fill=WHITE_GREY, width=3, offset=(2, 2))
    draw_shadowed_ellipse(draw, [127, 120, 152, 145], fill=WHITE_GREY, width=3, offset=(2, 2))
    
    img.save(os.path.join(base_dir, "era6_scene", "desk_modern_vr_corner.png"), "PNG")

def generate_window_billboard():
    print("Rendering window_modern_billboard.png (256x192)...")
    img = Image.new("RGBA", (256, 192), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    
    # Window Frame outer
    draw_shadowed_rectangle(draw, [20, 20, 236, 172], fill=None, outline=INK_CHARCOAL, width=8, offset=(8, 8))
    # Sky backdrop inside window
    draw.rectangle([24, 24, 232, 168], fill=(15, 20, 35, 255))
    
    # City silhouettes in background
    draw.rectangle([40, 80, 80, 168], fill=(25, 30, 45, 255))
    draw.rectangle([160, 90, 210, 168], fill=(25, 30, 45, 255))
    
    # Glowing yellow/green billboard frame
    draw_shadowed_rectangle(draw, [90, 50, 170, 110], fill=INK_CHARCOAL, outline=NEON_BLUE, width=4, offset=(4, 4))
    # Blank inner region for text overlays in Godot
    draw.rectangle([96, 56, 164, 104], fill=(40, 40, 40, 255))
    
    # Window pane grid divider
    draw.line([(128, 24), (128, 168)], fill=INK_CHARCOAL, width=4)
    draw.line([(24, 96), (232, 96)], fill=INK_CHARCOAL, width=4)
    
    img.save(os.path.join(base_dir, "era6_scene", "window_modern_billboard.png"), "PNG")

def generate_posters():
    print("Rendering Wave B posters (96x128)...")
    
    # Poster 1: Streaming
    img = Image.new("RGBA", (96, 128), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [5, 5, 91, 123], fill=INK_CHARCOAL, width=3, offset=(4, 4))
    # Abstract camera glyph
    draw.ellipse([30, 40, 66, 76], fill=NEON_BLUE)
    draw.polygon([(40, 50), (48, 42), (56, 50)], fill=NEON_RED)
    img.save(os.path.join(base_dir, "era6_scene", "poster_modern_streaming_01.png"), "PNG")
    
    # Poster 2: Indie Revival
    img = Image.new("RGBA", (96, 128), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [5, 5, 91, 123], fill=BG_PAPER, width=3, offset=(4, 4))
    # Pixel heart in center
    draw.rectangle([35, 45, 61, 71], fill=TERRACOTTA, outline=INK_CHARCOAL, width=2)
    img.save(os.path.join(base_dir, "era6_scene", "poster_modern_indie_01.png"), "PNG")
    
    # Poster 3: Mobile phone silhouette
    img = Image.new("RGBA", (96, 128), color=(0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw_shadowed_rectangle(draw, [5, 5, 91, 123], fill=SAGE, width=3, offset=(4, 4))
    # Mobile phone frame
    draw_shadowed_rectangle(draw, [32, 30, 64, 98], fill=WHITE_GREY, outline=INK_CHARCOAL, width=2, offset=(2, 2))
    img.save(os.path.join(base_dir, "era6_scene", "poster_modern_mobile_01.png"), "PNG")

if __name__ == "__main__":
    generate_streaming_setup()
    generate_vr_corner()
    generate_window_billboard()
    generate_posters()
    print("Wave B compilation completed successfully!")
