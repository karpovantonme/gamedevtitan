class_name StudioSceneRenderer
extends Control

# The ONE draw pass of the studio scene.
#
# Iterates RoomRegistry.ordered() and paints every object in deterministic
# painter's order. An object's shadow is drawn here, immediately before the
# object itself, from the object's own shadow spec — a shadow cannot exist
# without its object being in the frame.
#
# The renderer also owns the iso geometry (grid, scale, origin, wall quads)
# so visuals never invent free pixels: everything anchors through iso_point /
# wall_point / desk seat anchors (tile/seat/wall rule from the repo lessons).
#
# Era cross-fade is done by the scene root with TWO renderer instances
# (modulate fade, the proven double-overlay pattern for draw-based content) —
# this class itself knows nothing about transitions.

# Same grid the etalon frames were composed against ("координаты = реальные
# tile из studio_room.gd" — Artdir footer on every accepted frame).
const BASE_TILE_W: float = 80.0
# 34/200 (legacy used 40/180): measured from the etalon island bounding boxes
# (aspect 1.40) — the Artdir camera is flatter on the floor and taller on the
# walls than the legacy projection. Tile coordinates stay identical.
const BASE_TILE_D: float = 34.0
const BASE_WALL_HEIGHT: float = 200.0
const SCALE_MIN: float = 1.0
const SCALE_MAX: float = 2.2
const FLOOR_TILES_X: int = 11
const FLOOR_TILES_Y: int = 6

var TILE_W: float = BASE_TILE_W
var TILE_D: float = BASE_TILE_D
var WALL_HEIGHT: float = BASE_WALL_HEIGHT

var registry: RoomRegistry = null
# Era palette dict: bg / wall / floor_a / floor_b / seam / glow (+ accents).
var palette: Dictionary = {}
# Era id for visuals that branch on era (night vs day window, accent decor).
var era_id: String = ""
# User zoom multiplier on top of fit-to-panel scale (scene root writes it).
var user_zoom: float = 1.0
# Ambient time in seconds, accumulated by the scene root's single timer.
# Visuals read it (plus their per-object phase) for micro-life sinusoids.
var ambient_time: float = 0.0

var _origin: Vector2 = Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _compute_scale() -> float:
	if size.x <= 0.0 or size.y <= 0.0:
		return SCALE_MIN
	var native_w: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_W * 0.5
	var native_h: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * BASE_TILE_D * 0.5 + BASE_WALL_HEIGHT
	var sx: float = (size.x * 0.98) / native_w
	var sy: float = (size.y * 0.98) / native_h
	return clampf(min(sx, sy), SCALE_MIN, SCALE_MAX)


func refresh_geometry() -> void:
	var s: float = _compute_scale() * user_zoom
	TILE_W = BASE_TILE_W * s
	TILE_D = BASE_TILE_D * s
	WALL_HEIGHT = BASE_WALL_HEIGHT * s
	# Iso-grid X-asymmetry: an 11×6 grid's iso bbox centre sits +1.25·TILE_W
	# right of origin, so origin shifts left to centre the scene (lesson 31).
	var floor_depth: float = float(FLOOR_TILES_X + FLOOR_TILES_Y) * TILE_D * 0.5
	var content_h: float = floor_depth + WALL_HEIGHT
	var top_pad: float = max(12.0, (size.y - content_h) * 0.5)
	var iso_center_offset_x: float = (float(FLOOR_TILES_X) - float(FLOOR_TILES_Y)) * TILE_W * 0.25
	_origin = Vector2(size.x / 2.0 - iso_center_offset_x, WALL_HEIGHT + top_pad)


# --- Anchoring helpers (the only legal ways to position anything) ---

func iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * TILE_W * 0.5, (tx + ty) * TILE_D * 0.5)


func iso_point(tile: Vector2) -> Vector2:
	return _origin + iso(tile.x, tile.y)


# Pixel-scale helper: design-space px → current-scale px.
func s(value: float) -> float:
	return value * (TILE_W / BASE_TILE_W)


# Wall quads, clockwise from top-near corner. "right" runs (0,0)→(11,0)
# (the long wall: window / shelf / board), "left" runs (0,0)→(0,6)
# (the short wall: posters). Wall decor anchors via wall_point(wall, uv):
# u along the wall length, v from the top edge down.
func wall_quad(which: String) -> PackedVector2Array:
	var top0: Vector2 = iso_point(Vector2(0, 0)) - Vector2(0, WALL_HEIGHT)
	if which == "right":
		var far: Vector2 = iso_point(Vector2(FLOOR_TILES_X, 0))
		return PackedVector2Array([top0, far - Vector2(0, WALL_HEIGHT), far, iso_point(Vector2(0, 0))])
	var far_l: Vector2 = iso_point(Vector2(0, FLOOR_TILES_Y))
	return PackedVector2Array([far_l - Vector2(0, WALL_HEIGHT), top0, iso_point(Vector2(0, 0)), far_l])


func wall_point(which: String, uv: Vector2) -> Vector2:
	# Quads share vertex order [top-u0, top-u1, bottom-u1, bottom-u0], so the
	# bilinear interpolation below is wall-agnostic (lesson 41 pattern).
	var q: PackedVector2Array = wall_quad(which)
	var top: Vector2 = q[0].lerp(q[1], uv.x)
	var bottom: Vector2 = q[3].lerp(q[2], uv.x)
	return top.lerp(bottom, uv.y)


# Parallelogram for an axis-aligned rect "пришитый" to a wall plane:
# centre uv, half-extents in uv units. Returns 4 screen points.
func wall_rect(which: String, center_uv: Vector2, half_u: float, half_v: float) -> PackedVector2Array:
	return PackedVector2Array([
		wall_point(which, center_uv + Vector2(-half_u, -half_v)),
		wall_point(which, center_uv + Vector2(half_u, -half_v)),
		wall_point(which, center_uv + Vector2(half_u, half_v)),
		wall_point(which, center_uv + Vector2(-half_u, half_v)),
	])


# Build-cascade veil: 1 = static base fully covered, 0 = revealed. The scene
# root drives it on first build (floor → walls fade in under it while
# furniture pops after — Artdir storyboard cascade).
var intro_veil_alpha: float = 0.0


# --- The single pass ---

func _draw() -> void:
	if registry == null or palette.is_empty():
		return
	refresh_geometry()
	for obj in registry.ordered():
		if obj.hosted != null:
			# Hosted Controls (poster, drop zone) render as real children;
			# the scene root positions them from this same registry record.
			continue
		# Cascade: not-yet-introduced objects are skipped; mid-pop objects
		# scale up around their floor anchor (fade lives in the veil + person
		# reveal — draw callables keep their own colours).
		var pop: float = clampf(float(obj.anim.get("intro_scale", 1.0)), 0.0, 1.0)
		if pop <= 0.01:
			continue
		if pop < 0.99:
			var anchor: Vector2 = iso_point(obj.tile)
			var xf := Transform2D().translated(-anchor).scaled(Vector2(pop, pop)).translated(anchor)
			draw_set_transform_matrix(xf)
			_draw_shadow(obj)
			if obj.draw.is_valid():
				obj.draw.call(self, obj)
			draw_set_transform_matrix(Transform2D())
			continue
		_draw_shadow(obj)
		if obj.draw.is_valid():
			obj.draw.call(self, obj)
	if intro_veil_alpha > 0.01:
		var veil: Color = palette["bg"]
		veil.a = intro_veil_alpha
		draw_rect(Rect2(Vector2.ZERO, size), veil, true)


func _draw_shadow(obj: RoomRegistry.RoomObject) -> void:
	if obj.shadow.is_empty():
		return
	var kind: String = String(obj.shadow.get("kind", "ellipse"))
	var fallback: Color = palette.get("glow", Color(1, 1, 1)) if kind == "seat_glow" else Color(0, 0, 0, 0.18)
	if kind == "seat_glow":
		fallback.a = 0.26
	var color: Color = obj.shadow.get("color", fallback)
	var center: Vector2 = iso_point(obj.tile) + Vector2(obj.shadow.get("offset", Vector2.ZERO)) * (TILE_W / BASE_TILE_W)
	var w: float = s(float(obj.shadow.get("w", 64.0)))
	var h: float = s(float(obj.shadow.get("h", 24.0)))
	match kind:
		"seat_glow":
			# Warm pool of lamp light under a workstation (etalon look) —
			# layered soft diamonds read as glow without a real blur pass.
			for i in 3:
				var f: float = 1.0 - float(i) * 0.28
				var c: Color = color
				c.a = color.a * (0.35 + 0.25 * float(i))
				draw_colored_polygon(PackedVector2Array([
					center + Vector2(0, -h * f * 0.5),
					center + Vector2(w * f * 0.5, 0),
					center + Vector2(0, h * f * 0.5),
					center + Vector2(-w * f * 0.5, 0),
				]), c)
		_:
			_draw_ellipse(center, Vector2(w * 0.5, h * 0.5), color)


func _draw_ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	var steps: int = 24
	for i in steps:
		var a: float = TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, color)
