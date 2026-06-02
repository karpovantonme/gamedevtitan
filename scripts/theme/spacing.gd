extends Node

# Spacing — autoload. 8 px grid per HANDOFF §2.4.
# Use for margin_*, separation on GridContainer / VBoxContainer / HBoxContainer.

const SPACE_0 := 0
const SPACE_1 := 4
const SPACE_2 := 8
const SPACE_3 := 12
const SPACE_4 := 16
const SPACE_5 := 20
const SPACE_6 := 24
const SPACE_7 := 32
const SPACE_8 := 40
const SPACE_9 := 56
const SPACE_10 := 72

# --- Radii (HANDOFF §3) ---
const R_SM := 6     # progress bar trough
const R_MD := 8     # buttons
const R_LG := 12    # cards
const R_XL := 16    # large modals
const R_PILL := 999 # chips, badges
# Avatar — 50 % — computed from node size

# --- Borders ---
const BORDER_W := 2
const BORDER_W_LG := 3

# Pass 32 era-skin foundation. Per-era construction uses these widths:
#   HAIRLINE (mobile-era/future glass), SM (dawn/cd/online), MD (8bit/3d/16bit).
const BORDER_W_HAIRLINE: int = 1
const BORDER_W_SM: int = 2
const BORDER_W_MD: int = 3

# --- Sticker shadow offsets ---
const SHADOW_OFFSET := Vector2(4, 4)
const SHADOW_OFFSET_LG := Vector2(6, 6)
const SHADOW_OFFSET_SM := Vector2(2, 2)

# --- Type sizes (HANDOFF §2.3) ---
const FS_DISPLAY := 56
const FS_H1 := 36
const FS_H2 := 24
const FS_H3 := 18
const FS_BODY := 15
const FS_SM := 13
const FS_XS := 11
const FS_MONO := 12

# --- Motion durations ---
const MOTION_FAST := 0.12
const MOTION_BASE := 0.22
const MOTION_SLOW := 0.42
const MOTION_ERA := 1.2

# Era-skin alias (Pass 32). MOTION_CROSSFADE = era-theme crossfade target
# from design-system-10-integration-PLAN §3.4 (~420 ms).
const MOTION_CROSSFADE: float = 0.42

# --- Icon sizes ---
const ICON_SM := 16
const ICON := 20
const ICON_LG := 32
