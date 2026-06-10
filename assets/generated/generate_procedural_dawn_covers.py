import os
import random
import math
from PIL import Image, ImageDraw, ImageFont

output_dir = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/covers"
os.makedirs(output_dir, exist_ok=True)

# Colors
BG_PAPER = (245, 240, 225, 255)       # Cream
INK_CHARCOAL = (28, 25, 23, 255)      # Sepia/Charcoal
BRICK_RED = (195, 60, 45, 255)       # Brick-red

ACCENTS = {
    8: (45, 180, 150, 255),    # Mint-cyan for СПОРТ
    9: (245, 120, 40, 255),    # Orange for АТАКА
    10: (150, 80, 200, 255),   # Purple for БУНТ
    11: (200, 160, 50, 255),   # Bronze Gold for ИСТОРИЯ
    12: (40, 100, 210, 255),   # Cobalt Blue for КОСМОС
    13: (235, 195, 30, 255),   # Yellow for РЫНОК
    14: (210, 50, 120, 255),   # Magenta for ПОХОД
    15: (255, 60, 60, 255),    # Neon Red for ОРБИТА
    16: (130, 140, 230, 255),  # Soft Lavender for КУБИК
    17: (180, 20, 50, 255),    # Crimson Red for ШТАБ
}

TITLES = {
    8: "СПОРТ",
    9: "АТАКА",
    10: "БУНТ",
    11: "ИСТОРИЯ",
    12: "КОСМОС",
    13: "РЫНОК",
    14: "ПОХОД",
    15: "ОРБИТА",
    16: "КУБИК",
    17: "ШТАБ"
}

GENRES = {
    8: "SPORTS",
    9: "SHOOTER",
    10: "ACTION",
    11: "RPG",
    12: "STRATEGY",
    13: "SIMULATION",
    14: "ADVENTURE",
    15: "ACTION",
    16: "PUZZLE",
    17: "STRATEGY"
}

THEMES = {
    8: "SPORTS",
    9: "MILITARY",
    10: "DYSTOPIA",
    11: "HISTORICAL",
    12: "SCI_FI",
    13: "BUSINESS",
    14: "FANTASY",
    15: "SCI_FI",
    16: "FAIRYTALE",
    17: "MILITARY"
}

FONT_PATH = "/System/Library/Fonts/Helvetica.ttc"

def add_grain_noise(img, strength=18):
    pixels = img.load()
    w, h = img.size
    for x in range(w):
        for y in range(h):
            r, g, b, a = pixels[x, y]
            noise = random.randint(-strength, strength)
            r = max(0, min(255, r + noise))
            g = max(0, min(255, g + noise))
            b = max(0, min(255, b + noise))
            pixels[x, y] = (r, g, b, a)

def get_font(size):
    try:
        return ImageFont.truetype(FONT_PATH, size, index=1) # Bold
    except:
        return ImageFont.load_default()

def draw_hand_lettering(draw, text, cx, cy, char_w, char_h, spacing, color):
    # Draw simple block constructivist characters manually for a true hand-lettered look!
    total_w = len(text) * char_w + (len(text) - 1) * spacing
    start_x = cx - total_w / 2
    
    for i, char in enumerate(text):
        x = start_x + i * (char_w + spacing)
        y = cy - char_h / 2
        
        # Block geometries for each Cyrillic char
        if char == "А":
            draw.polygon([(x, y+char_h), (x+char_w/2, y), (x+char_w, y+char_h), (x+char_w-8, y+char_h), (x+char_w/2, y+12), (x+8, y+char_h)], fill=color)
            draw.rectangle([x+10, y+char_h/2+2, x+char_w-10, y+char_h/2+10], fill=color)
        elif char == "Б":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x, y, x+char_w, y+8], fill=color)
            draw.rectangle([x, y+char_h/2-4, x+char_w, y+char_h/2+4], fill=color)
            draw.rectangle([x+char_w-8, y+char_h/2, x+char_w, y+char_h], fill=color)
            draw.rectangle([x, y+char_h-8, x+char_w, y+char_h], fill=color)
        elif char == "В":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            for dy in [0, char_h/2-4, char_h-8]:
                draw.rectangle([x, y+dy, x+char_w, y+dy+8], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
        elif char == "Г":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x, y, x+char_w, y+8], fill=color)
        elif char == "Д":
            draw.rectangle([x+8, y, x+char_w-8, y+8], fill=color)
            draw.rectangle([x+8, y, x+16, y+char_h-8], fill=color)
            draw.rectangle([x+char_w-16, y, x+char_w-8, y+char_h-8], fill=color)
            draw.rectangle([x, y+char_h-8, x+char_w, y+char_h], fill=color)
            draw.rectangle([x, y+char_h, x+8, y+char_h+8], fill=color)
            draw.rectangle([x+char_w-8, y+char_h, x+char_w, y+char_h+8], fill=color)
        elif char == "И":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
            draw.polygon([(x+8, y+char_h-8), (x+8, y+char_h), (x+char_w-8, y+8), (x+char_w-8, y)], fill=color)
        elif char == "К":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.polygon([(x+8, y+char_h/2-4), (x+char_w, y), (x+char_w, y+8), (x+8, y+char_h/2+4)], fill=color)
            draw.polygon([(x+8, y+char_h/2-4), (x+char_w, y+char_h-8), (x+char_w, y+char_h), (x+8, y+char_h/2+4)], fill=color)
        elif char == "Л":
            draw.polygon([(x, y+char_h), (x+char_w/2, y), (x+char_w/2+8, y), (x+char_w, y+char_h), (x+char_w-8, y+char_h), (x+char_w/2, y+12), (x+8, y+char_h)], fill=color)
        elif char == "М":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
            draw.polygon([(x+8, y), (x+char_w/2, y+char_h/2+4), (x+8, y+8)], fill=color)
            draw.polygon([(x+char_w-8, y), (x+char_w/2, y+char_h/2+4), (x+char_w-8, y+8)], fill=color)
        elif char == "Н":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
            draw.rectangle([x+8, y+char_h/2-4, x+char_w-8, y+char_h/2+4], fill=color)
        elif char == "О":
            draw.rectangle([x, y, x+char_w, y+char_h], outline=color, width=8)
        elif char == "П":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
            draw.rectangle([x+8, y, x+char_w-8, y+8], fill=color)
        elif char == "Р":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+8, y, x+char_w, y+8], fill=color)
            draw.rectangle([x+8, y+char_h/2-4, x+char_w, y+char_h/2+4], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h/2], fill=color)
        elif char == "С":
            draw.rectangle([x, y, x+char_w, y+8], fill=color)
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x, y+char_h-8, x+char_w, y+char_h], fill=color)
        elif char == "Т":
            draw.rectangle([x, y, x+char_w, y+8], fill=color)
            draw.rectangle([x+char_w/2-4, y+8, x+char_w/2+4, y+char_h], fill=color)
        elif char == "У":
            draw.polygon([(x, y), (x+8, y), (x+char_w/2, y+char_h/2+4), (x+char_w/2-8, y+char_h/2)], fill=color)
            draw.polygon([(x+char_w-8, y), (x+char_w, y), (x, y+char_h), (x+8, y+char_h)], fill=color)
        elif char == "Х":
            draw.polygon([(x, y), (x+8, y), (x+char_w, y+char_h), (x+char_w-8, y+char_h)], fill=color)
            draw.polygon([(x+char_w-8, y), (x+char_w, y), (x, y+char_h), (x+8, y+char_h)], fill=color)
        elif char == "Ш":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+char_w/2-4, y, x+char_w/2+4, y+char_h], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
            draw.rectangle([x+8, y+char_h-8, x+char_w-8, y+char_h], fill=color)
        elif char == "Ы":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x+8, y, x+char_w-12, y+8], fill=color)
            draw.rectangle([x+8, y+char_h/2-4, x+char_w-12, y+char_h/2+4], fill=color)
            draw.rectangle([x+char_w-20, y, x+char_w-12, y+char_h/2], fill=color)
            draw.rectangle([x+char_w-8, y, x+char_w, y+char_h], fill=color)
        elif char == "Б":
            draw.rectangle([x, y, x+8, y+char_h], fill=color)
            draw.rectangle([x, y, x+char_w, y+8], fill=color)
            draw.rectangle([x, y+char_h/2-4, x+char_w, y+char_h/2+4], fill=color)
            draw.rectangle([x+char_w-8, y+char_h/2, x+char_w, y+char_h], fill=color)
            draw.rectangle([x, y+char_h-8, x+char_w, y+char_h], fill=color)
        else:
            # Fallback block
            draw.rectangle([x, y, x+char_w, y+char_h], outline=color, width=4)

def draw_poster_frame(draw, w, h, bg_color):
    # Centered poster region
    # Poster is 690 x 920 centered in 1024x1024
    pw, ph = 690, 920
    px = (w - pw) // 2
    py = (h - ph) // 2
    
    # Draw paper background
    draw.rectangle([0, 0, w, h], fill=bg_color)
    # Draw poster outer frame
    draw.rectangle([px, py, px+pw, py+ph], outline=INK_CHARCOAL, width=4)
    # Draw very thin inner line
    draw.rectangle([px+8, py+8, px+pw-8, py+ph-8], outline=INK_CHARCOAL, width=1)
    return px, py, pw, ph

# Generate covers 8 to 17
for idx in range(8, 18):
    filename = f"cover_dawn_{idx:02d}.png"
    filepath = os.path.join(output_dir, filename)
    print(f"Generating procedural cover {filename}...")
    
    img = Image.new("RGBA", (1024, 1024), color=BG_PAPER)
    draw = ImageDraw.Draw(img)
    
    px, py, pw, ph = draw_poster_frame(draw, 1024, 1024, BG_PAPER)
    accent = ACCENTS[idx]
    
    # 1. Draw large diagonal background compositions (Constructivist)
    if idx == 8: # СПОРТ
        # Parallel diagonal track lanes in brick red and charcoal
        for offset in range(-300, 600, 100):
            draw.polygon([(px+50+offset, py+80), (px+120+offset, py+80), (px-200+offset, py+ph-80), (px-270+offset, py+ph-80)], fill=BRICK_RED if offset%200==0 else INK_CHARCOAL)
        # Giant accent circle in center
        draw.ellipse([px+pw//2-180, py+ph//2-180, px+pw//2+180, py+ph//2+180], fill=accent, outline=INK_CHARCOAL, width=4)
        # Runner silhouette made of geometric shapes
        # Torso
        draw.polygon([(px+pw//2-40, py+ph//2-80), (px+pw//2+40, py+ph//2-120), (px+pw//2+80, py+ph//2-40), (px+pw//2, py+ph//2)], fill=INK_CHARCOAL)
        # Head
        draw.ellipse([px+pw//2+60, py+ph//2-160, px+pw//2+110, py+ph//2-110], fill=INK_CHARCOAL)
        # Legs
        draw.polygon([(px+pw//2, py+ph//2), (px+pw//2-80, py+ph//2+60), (px+pw//2-50, py+ph//2+80), (px+pw//2+20, py+ph//2+10)], fill=INK_CHARCOAL)
        draw.polygon([(px+pw//2-80, py+ph//2+60), (px+pw//2-140, py+ph//2+40), (px+pw//2-150, py+ph//2+60), (px+pw//2-90, py+ph//2+80)], fill=INK_CHARCOAL)
        draw.polygon([(px+pw//2+10, py+ph//2-10), (px+pw//2+60, py+ph//2+90), (px+pw//2+90, py+ph//2+80), (px+pw//2+30, py+ph//2-20)], fill=INK_CHARCOAL)
        
    elif idx == 9: # АТАКА
        # Huge red triangle
        draw.polygon([(px+80, py+ph-80), (px+pw-80, py+ph-80), (px+pw-80, py+250)], fill=BRICK_RED, outline=INK_CHARCOAL, width=4)
        # Horizontal tracks
        draw.rectangle([px+100, py+ph-180, px+pw-100, py+ph-140], fill=INK_CHARCOAL)
        # Turret
        draw.rectangle([px+220, py+ph-260, px+380, py+ph-180], fill=INK_CHARCOAL)
        # Barrel pointing diagonally up
        draw.polygon([(px+350, py+ph-240), (px+pw-100, py+200), (px+pw-80, py+210), (px+370, py+ph-220)], fill=accent)
        
    elif idx == 10: # БУНТ
        # Sunburst background in red
        cx, cy = px+pw//2, py+ph//2
        for angle in range(0, 360, 30):
            rad1 = math.radians(angle - 10)
            rad2 = math.radians(angle + 10)
            p1 = (cx + 250*math.cos(rad1), cy + 250*math.sin(rad1))
            p2 = (cx + 250*math.cos(rad2), cy + 250*math.sin(rad2))
            draw.polygon([ (cx, cy), p1, p2 ], fill=BRICK_RED)
        
        # Giant cogwheel in center
        draw.ellipse([cx-120, cy-120, cx+120, cy+120], fill=accent, outline=INK_CHARCOAL, width=4)
        # Giant fist raised vertically
        draw.rectangle([cx-35, cy-40, cx+35, cy+220], fill=INK_CHARCOAL)
        draw.rectangle([cx-45, cy-80, cx+15, cy-40], fill=INK_CHARCOAL) # fingers block
        draw.rectangle([cx-15, cy-90, cx+45, cy-50], fill=INK_CHARCOAL)
        draw.rectangle([cx-35, cy-95, cx+25, cy-55], fill=INK_CHARCOAL)
        
    elif idx == 11: # ИСТОРИЯ
        # Large octagonal shield in gold accent
        points = []
        cx, cy = px+pw//2, py+ph//2+50
        r = 180
        for i in range(8):
            angle = math.radians(i * 45)
            points.append((cx + r*math.cos(angle), cy + r*math.sin(angle)))
        draw.polygon(points, fill=accent, outline=INK_CHARCOAL, width=4)
        
        # Inner shield details in red
        r2 = 120
        points2 = []
        for i in range(8):
            angle = math.radians(i * 45 + 22.5)
            points2.append((cx + r2*math.cos(angle), cy + r2*math.sin(angle)))
        draw.polygon(points2, fill=BRICK_RED, outline=INK_CHARCOAL, width=2)
        
        # Diagonal sword
        draw.polygon([(px+100, py+ph-100), (px+pw-100, py+150), (px+pw-85, py+165), (px+115, py+ph-85)], fill=INK_CHARCOAL)
        
    elif idx == 12: # КОСМОС
        # Orbits (nested ellipses)
        draw.ellipse([px+80, py+200, px+pw-80, py+600], outline=INK_CHARCOAL, width=3)
        draw.ellipse([px+140, py+260, px+pw-140, py+540], outline=BRICK_RED, width=3)
        # Large accent circle representing a planet
        draw.ellipse([px+120, py+180, px+260, py+320], fill=accent, outline=INK_CHARCOAL, width=4)
        # Rocket pointing dynamically to top-right
        rx, ry = px+pw-180, py+300
        draw.polygon([(rx, ry), (rx-80, ry+120), (rx-40, ry+140)], fill=INK_CHARCOAL)
        draw.polygon([(rx, ry), (rx-40, ry+140), (rx+40, ry+80)], fill=BRICK_RED)
        
    elif idx == 13: # РЫНОК
        # Balance scale
        cx, cy = px+pw//2, py+ph//2
        draw.rectangle([cx-180, cy-60, cx+180, cy-48], fill=INK_CHARCOAL) # beam
        draw.polygon([(cx-10, cy-60), (cx+10, cy-60), (cx, cy+250)], fill=INK_CHARCOAL) # central stand
        # Hanging scales pans
        draw.polygon([(cx-150, cy-48), (cx-190, cy+60), (cx-110, cy+60)], fill=BRICK_RED)
        draw.polygon([(cx+150, cy-48), (cx+110, cy+80), (cx+190, cy+80)], fill=accent) # heavier
        
    elif idx == 14: # ПОХОД
        # Intersecting triangles (mountains)
        draw.polygon([(px+50, py+ph-120), (px+350, py+300), (px+500, py+ph-120)], fill=BRICK_RED, outline=INK_CHARCOAL, width=3)
        draw.polygon([(px+250, py+ph-120), (px+500, py+200), (px+pw-50, py+ph-120)], fill=INK_CHARCOAL)
        # Magenta crescent sun/moon
        draw.ellipse([px+100, py+150, px+240, py+290], fill=accent)
        # Curve path
        draw.polygon([(px+pw//2-20, py+ph-120), (px+pw//2+20, py+ph-120), (px+380, py+450), (px+350, py+450)], fill=BG_PAPER)
        
    elif idx == 15: # ОРБИТА
        # Gears and electric energy
        cx, cy = px+pw//2, py+ph//2+30
        draw.ellipse([cx-150, cy-150, cx+150, cy+150], fill=INK_CHARCOAL)
        # Teeth of the gear
        for angle in range(0, 360, 45):
            rad = math.radians(angle)
            tx, ty = cx + 170*math.cos(rad), cy + 170*math.sin(rad)
            draw.rectangle([tx-20, ty-20, tx+20, ty+20], fill=INK_CHARCOAL)
        draw.ellipse([cx-100, cy-100, cx+100, cy+100], fill=BG_PAPER, outline=INK_CHARCOAL, width=4)
        
        # Giant diagonal lightning bolt in accent neon-red
        draw.polygon([(px+100, py+150), (cx+50, cy-50), (cx-50, cy-50), (px+pw-100, py+ph-150), (cx-50, cy+50), (cx+50, cy+50)], fill=accent)
        
    elif idx == 16: # КУБИК
        # Isometric geometric cubes
        cx, cy = px+pw//2, py+ph//2+50
        # Cube 1 (Left)
        draw.polygon([(cx-150, cy), (cx-50, cy-50), (cx-50, cy+50), (cx-150, cy+100)], fill=BRICK_RED, outline=INK_CHARCOAL, width=3) # side
        draw.polygon([(cx-150, cy), (cx-50, cy-50), (cx+50, cy-50), (cx-50, cy)], fill=accent, outline=INK_CHARCOAL, width=3) # top
        # Cube 2 (Right, overlapping)
        draw.polygon([(cx-50, cy+50), (cx+50, cy), (cx+50, cy+100), (cx-50, cy+150)], fill=INK_CHARCOAL) # side
        draw.polygon([(cx-50, cy+50), (cx+50, cy), (cx+150, cy), (cx+50, cy+50)], fill=BRICK_RED, outline=INK_CHARCOAL, width=3) # top
        
    elif idx == 17: # ШТАБ
        # Tactical grid lines
        for offset in range(50, pw, 100):
            draw.line([(px+offset, py+100), (px+offset, py+ph-100)], fill=INK_CHARCOAL, width=1)
        for offset in range(100, ph-100, 100):
            draw.line([(px+50, py+offset), (px+pw-50, py+offset)], fill=INK_CHARCOAL, width=1)
            
        # Large Crimson dynamic arrows
        draw.polygon([(px+150, py+ph-200), (px+pw//2-20, py+ph//2), (px+pw//2-50, py+ph//2+30)], fill=accent)
        draw.polygon([(px+pw-150, py+200), (px+pw//2+20, py+ph//2), (px+pw//2+50, py+ph//2-30)], fill=INK_CHARCOAL)
        # Central objective circle
        draw.ellipse([px+pw//2-40, py+ph//2-40, px+pw//2+40, py+ph//2+40], fill=BRICK_RED, outline=INK_CHARCOAL, width=4)

    # 2. Draw Cyrillic block lettering (Cyrillic title)
    title_text = TITLES[idx]
    # Center text in the top portion of the poster
    draw_hand_lettering(draw, title_text, px+pw//2, py+130, 75, 100, 15, INK_CHARCOAL)
    
    # 3. Draw Subtitles and Meta text
    # Genre & Theme info at the bottom
    font_sub = get_font(24)
    meta_text = f"ВИДЕОИГРА • {GENRES[idx]} • {THEMES[idx]}"
    w_m = draw.textlength(meta_text, font=font_sub)
    draw.text((px+pw//2 - w_m//2, py+ph-80), meta_text, fill=INK_CHARCOAL, font=font_sub)
    
    # Bottom edition text
    font_sub2 = get_font(18)
    sub2_text = "ЗАРЯ 1972-82 • ГОСУДАРСТВЕННОЕ ИЗДАТЕЛЬСТВО"
    w_s = draw.textlength(sub2_text, font=font_sub2)
    draw.text((px+pw//2 - w_s//2, py+ph-45), sub2_text, fill=INK_CHARCOAL, font=font_sub2)
    
    # Add grain noise
    add_grain_noise(img, strength=15)
    
    # Save image
    img.save(filepath, "PNG")
    print(f"Successfully generated and saved procedural cover to {filepath}")

print("Procedural generation of covers 08 to 17 finished successfully!")
