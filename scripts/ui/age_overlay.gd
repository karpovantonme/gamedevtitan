class_name AgeOverlay
extends Control

# Veteran aging marks — drawn as ink lines + grey temple streaks over a 96×96
# face geometry. Scales to any avatar size via _size_px and proportional paths.
# Ported from DS13 AgeOverlay.jsx (ageOverlaySvg).
#
# Stage thresholds (compute_level):
#   diff <= 0 → 0 (none)
#   1-2 eras → 1 (опытный): temple streaks, forehead line, crow's feet
#   3-4 eras → 2 (ветеран): + extra streaks, second forehead line, nasolabial folds
#   5+ eras  → 3 (легенда): + brow sag

# Reference geometry from the JSX: 96×96 viewBox. All point coordinates are in
# that reference space and scaled by (_size_px / REF_SIZE) at draw time.
const REF_SIZE: float = 96.0

const LABELS: Array[String] = ["", "опытный", "ветеран", "легенда"]

# Canonical era order — kept in sync with data/eras.json. Used to compute
# tenure (current era index − hired era index). Local copy avoids a runtime
# dependency on ContentLoader from a pure UI helper.
const ERA_ORDER: Array[String] = [
	"era_dawn",
	"era_8bit",
	"era_16bit",
	"era_cd",
	"era_online",
	"era_modern",
	"era_future",
]

var _level: int = 0
var _size_px: int = 96
var _grey: Color = Color8(0xE8, 0xE2, 0xD2)


# Derives the aging stage for a team member. Accepts either an Employee instance
# or a plain Dictionary (so non-Employee sources — e.g. critic data — can opt in
# later by providing a "hired_era_id" key). Returns 0 on missing data so the
# overlay is a no-op for legacy saves and rosters without tenure info.
static func compute_level(member, current_era_id: String) -> int:
	if member == null:
		return 0
	var hired: String = ""
	if member is Employee:
		hired = (member as Employee).hired_era_id
	elif member is Dictionary:
		hired = String((member as Dictionary).get("hired_era_id", ""))
	# No tenure record → treat as just-hired in the current era (no aging).
	if hired.is_empty():
		hired = current_era_id
	var cur_idx: int = ERA_ORDER.find(current_era_id)
	var hire_idx: int = ERA_ORDER.find(hired)
	if cur_idx < 0 or hire_idx < 0:
		return 0
	var diff: int = cur_idx - hire_idx
	if diff <= 0:
		return 0
	if diff <= 2:
		return 1
	if diff <= 4:
		return 2
	return 3


func _init() -> void:
	# Pure decorative layer — never intercept input from the avatar beneath.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# Updates level + display size. Call once after attaching, or again on era
# transitions; queue_redraw schedules the next draw without forcing a frame.
func set_aging(level: int, size_px: int) -> void:
	_level = clampi(level, 0, 3)
	_size_px = max(8, size_px)
	custom_minimum_size = Vector2(_size_px, _size_px)
	size = Vector2(_size_px, _size_px)
	queue_redraw()


func _draw() -> void:
	if _level <= 0:
		return
	var s: float = float(_size_px) / REF_SIZE
	# Ink helper — same dark brown as the source SVG, varying opacity per layer.
	var ink := func(o: float) -> Color: return Color(27.0 / 255.0, 20.0 / 255.0, 16.0 / 255.0, o)

	# Temple grey — soft streaks along the hairline sides. Opacity rises with
	# level so the greying intensifies as the veteran clocks more eras.
	var temple_alpha: float = 0.30 + 0.22 * float(_level)
	var grey: Color = _grey
	grey.a = temple_alpha
	_stroke_segments(grey, 2.2 * s, [
		Vector2(30, 30) * s, Vector2(31, 23) * s,
		Vector2(33, 31) * s, Vector2(34, 24) * s,
		Vector2(66, 30) * s, Vector2(65, 23) * s,
		Vector2(63, 31) * s, Vector2(62, 24) * s,
	])
	if _level >= 2:
		_stroke_segments(grey, 2.0 * s, [
			Vector2(36, 32) * s, Vector2(37, 25) * s,
			Vector2(60, 32) * s, Vector2(59, 25) * s,
		])

	# Forehead line — single curve at level 1, doubled at level 2+.
	_draw_quadratic(
		ink.call(0.22 + 0.05 * float(_level)),
		Vector2(38, 31) * s,
		Vector2(48, 29) * s,
		Vector2(58, 31) * s,
		1.0 * s
	)
	if _level >= 2:
		_draw_quadratic(
			ink.call(0.20),
			Vector2(39, 34) * s,
			Vector2(48, 32.5) * s,
			Vector2(57, 34) * s,
			1.0 * s
		)

	# Crow's feet — short ticks at the outer eye corners.
	if _level >= 1:
		var cf: Color = ink.call(0.24)
		draw_line(Vector2(35, 41) * s, Vector2(32, 40) * s, cf, 0.8 * s)
		draw_line(Vector2(35, 43) * s, Vector2(32, 43.5) * s, cf, 0.8 * s)
		draw_line(Vector2(61, 41) * s, Vector2(64, 40) * s, cf, 0.8 * s)
		draw_line(Vector2(61, 43) * s, Vector2(64, 43.5) * s, cf, 0.8 * s)

	# Nasolabial folds — ветеран and up.
	if _level >= 2:
		var nf: Color = ink.call(0.20)
		_draw_quadratic(nf, Vector2(44, 50) * s, Vector2(42, 53) * s, Vector2(41.5, 55.5) * s, 0.9 * s)
		_draw_quadratic(nf, Vector2(52, 50) * s, Vector2(54, 53) * s, Vector2(54.5, 55.5) * s, 0.9 * s)

	# Elder brow sag — легенда only.
	if _level >= 3:
		var br: Color = ink.call(0.22)
		_draw_quadratic(br, Vector2(37, 45) * s, Vector2(41, 46.5) * s, Vector2(45, 45.5) * s, 0.9 * s)
		_draw_quadratic(br, Vector2(51, 45.5) * s, Vector2(55, 46.5) * s, Vector2(59, 45) * s, 0.9 * s)


# Draws a sequence of independent line segments from a flat point array.
# Points are consumed pairwise (from, to, from, to, …). Odd trailing point is
# ignored — caller is expected to pass an even-length array.
func _stroke_segments(c: Color, w: float, pts: Array) -> void:
	var i: int = 0
	while i + 1 < pts.size():
		draw_line(pts[i], pts[i + 1], c, w)
		i += 2


# Approximates a quadratic Bezier curve (start p0, control p1, end p2) with
# STEPS straight segments. 6 steps is enough for the short facial arcs from
# the source SVG without visible polygon edges at the avatar sizes we use.
func _draw_quadratic(c: Color, p0: Vector2, p1: Vector2, p2: Vector2, w: float) -> void:
	const STEPS: int = 6
	var prev: Vector2 = p0
	for n in range(1, STEPS + 1):
		var t: float = float(n) / float(STEPS)
		var omt: float = 1.0 - t
		var pt: Vector2 = omt * omt * p0 + 2.0 * omt * t * p1 + t * t * p2
		draw_line(prev, pt, c, w)
		prev = pt
