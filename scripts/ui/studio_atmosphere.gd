class_name StudioAtmosphere
extends Control

# Atmospheric overlay driven by data/art/atmo_spec.json.
#
# Renders four post-processing-style passes on top of the procedural studio:
#   1. Key light  — radial gradient at light.pos with light.tint colour.
#   2. Tone wash  — semi-transparent fill in spec.tone (era mood colour).
#   3. Vignette   — corner falloff at spec.vignette intensity.
#   4. Grain      — subtle deterministic noise at spec.grain intensity (optional).
#
# Mouse pass-through (MOUSE_FILTER_IGNORE) — all input still hits the studio
# below. Switches per-era via apply_era(era_id), with graceful fallback when the
# game era is outside the three live eras (Phase 2 placeholders).
#
# screenGlow is exposed via current_screen_glow() so the props layer can read
# it without re-parsing the spec.

const ATMO_SPEC_PATH: String = "res://data/art/atmo_spec.json"

# Game-era id (eras.json) -> art-pack era id (atmo_spec.json).
# Late-game eras (e4_cd ... e89_future) live here so future era ids resolve
# cleanly without touching the loader.
const ERA_ID_TO_ARTDIR: Dictionary = {
	"era_dawn":   "e1_dawn",
	"era_8bit":   "e2_8bit",
	"era_16bit":  "e3_16bit",
	"era_cd":     "e4_cd",
	"era_online": "e5_online",
	"era_hd":     "e6_hd",
	"era_modern": "e7_modern",
	"era_future": "e89_future",
}

# Fallback chain: when an era is missing, walk this list and pick the first
# entry that has spec data. Keeps placeholder eras visually quiet without
# crashing.
const FALLBACK_ART_ERAS: Array[String] = ["e1_dawn", "e2_8bit", "e3_16bit"]

# Grain noise grid resolution. 32x32 is enough to read as grain at 1280-wide
# viewports without being a screen-wide flat colour.
const GRAIN_GRID: int = 32

var _spec: Dictionary = {}
var _current_era_artdir: String = "e1_dawn"
var _current_data: Dictionary = {}
var _grain_seed: int = 0xA73E
var _has_logged_missing: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anchors are set by the mounting code (studio_room._ready). We just make
	# sure resize triggers a redraw — radial light + vignette depend on size.
	resized.connect(queue_redraw)
	_load_spec()


# -----------------------------------------------------------------------------
# Public API
# -----------------------------------------------------------------------------

func apply_era(era_id: String) -> void:
	var artdir_id: String = String(ERA_ID_TO_ARTDIR.get(era_id, ""))
	if artdir_id == "" or not _spec.has(artdir_id):
		# Graceful fallback: walk the fallback chain until something matches.
		var picked: String = ""
		for candidate in FALLBACK_ART_ERAS:
			if _spec.has(candidate):
				picked = candidate
				break
		if picked == "":
			# Nothing to apply — keep last data, just skip the redraw.
			if not _has_logged_missing.get(era_id, false):
				push_warning("StudioAtmosphere: no spec for era %s and no fallback available" % era_id)
				_has_logged_missing[era_id] = true
			return
		if not _has_logged_missing.get(era_id, false):
			# One-shot info: future Phase-2 eras land here until atmo data ships.
			print("StudioAtmosphere: era %s has no spec, falling back to %s" % [era_id, picked])
			_has_logged_missing[era_id] = true
		artdir_id = picked
	_current_era_artdir = artdir_id
	_current_data = _spec.get(artdir_id, {})
	queue_redraw()


func current_screen_glow() -> Color:
	# Used by the props layer for additive glow. Returns white when the spec
	# is missing the field so callers can multiply safely.
	var hex: String = String(_current_data.get("screenGlow", "#FFFFFF"))
	return _hex_to_color(hex, Color.WHITE)


func current_tone() -> Color:
	var hex: String = String(_current_data.get("tone", "#FFFFFF"))
	return _hex_to_color(hex, Color.WHITE)


func current_floor_palette() -> Array:
	# Returns [Color, Color] gradient or empty array when spec missing.
	var raw = _current_data.get("floor", [])
	return _palette_from_hex_array(raw)


func current_wall_palette() -> Array:
	var raw = _current_data.get("wall", [])
	return _palette_from_hex_array(raw)


# -----------------------------------------------------------------------------
# Render
# -----------------------------------------------------------------------------

func _draw() -> void:
	if _current_data.is_empty() or size.x <= 0.0 or size.y <= 0.0:
		return
	_draw_key_light()
	_draw_tone_overlay()
	_draw_vignette()
	_draw_grain()


func _draw_key_light() -> void:
	# Radial gradient implemented as 14 concentric ellipses with falling alpha.
	# Simple, dependency-free, and reads as a warm light wash. The shader path
	# would be cheaper at runtime but we are nowhere near pixel budget on this
	# overlay and ColorRect+shader has its own setup cost.
	var light: Dictionary = _current_data.get("light", {})
	var pos_arr = light.get("pos", [0.5, 0.2])
	var px: float = float(pos_arr[0]) * size.x if pos_arr is Array and pos_arr.size() >= 1 else size.x * 0.5
	var py: float = float(pos_arr[1]) * size.y if pos_arr is Array and pos_arr.size() >= 2 else size.y * 0.2
	var center := Vector2(px, py)
	var tint: Color = _hex_to_color(String(light.get("tint", "#FFFFFF")), Color.WHITE)
	# Per-era ring alpha. The original hardcoded 0.10 stacked to ~0.75 at the
	# centre — discovered only when the layer was first mounted with a real
	# size (it had been 0×0 since P32). Spec value is calibrated against the
	# etalon frames via the room-diff gate, awaiting Artdir confirm.
	var ring_alpha: float = float(light.get("alpha", 0.10))
	# Radius covers viewport diagonal so the brightest ring sits at center and
	# the dimmest ring still spans most of the screen.
	var max_radius: float = size.length() * 0.85
	var rings: int = 14
	for i in rings:
		# t in (0..1], starting from the outer-most ring.
		var t: float = 1.0 - float(i) / float(rings)
		var r: float = max_radius * (0.15 + 0.85 * (1.0 - t))
		var col: Color = tint
		col.a = ring_alpha * t
		_draw_filled_circle(center, r, col, 24)


func _draw_tone_overlay() -> void:
	var tone: Color = current_tone()
	# Mood wash — low alpha so it does not flatten the paper studio. Spec key
	# allows per-era calibration against the etalon frames.
	tone.a = float(_current_data.get("tone_alpha", 0.18))
	draw_rect(Rect2(Vector2.ZERO, size), tone, true)


func _draw_vignette() -> void:
	# Vignette intensity from spec (0..1). Implemented as 8 concentric inverted
	# rings at the corners — each ring darkens a thin band. Keeps the centre
	# clean and the corners crushed without a shader.
	var intensity: float = float(_current_data.get("vignette", 0.4))
	if intensity <= 0.01:
		return
	var ink := Color(0.05, 0.04, 0.06)
	var rings: int = 10
	var max_radius: float = size.length() * 0.65
	var center: Vector2 = size * 0.5
	for i in rings:
		# Outer rings are darker; inner rings transparent.
		var t: float = float(i) / float(rings - 1)
		var r: float = max_radius * (0.55 + 0.45 * t)
		var col: Color = ink
		col.a = intensity * 0.06 * t  # accumulates only at the edges
		# We draw an outline ring as a thick stroke — gives a soft corner fade.
		_draw_ring_outline(center, r, col, max(2.0, 8.0), 32)


func _draw_grain() -> void:
	var grain: float = float(_current_data.get("grain", 0.0))
	if grain <= 0.02:
		return
	# Deterministic per-era noise field. The grain is static — a seeded RNG
	# is enough. Alpha capped at ~5% so the grain reads as texture rather
	# than a separate visible layer.
	var rng := RandomNumberGenerator.new()
	rng.seed = _grain_seed + hash(_current_era_artdir)
	var cell_w: float = size.x / float(GRAIN_GRID)
	var cell_h: float = size.y / float(GRAIN_GRID)
	for gy in GRAIN_GRID:
		for gx in GRAIN_GRID:
			var v: float = rng.randf()
			if v < 0.65:
				continue
			var alpha: float = grain * 0.05 * (v - 0.65) / 0.35
			var col: Color
			if rng.randf() < 0.5:
				col = Color(0.0, 0.0, 0.0, alpha)
			else:
				col = Color(1.0, 1.0, 1.0, alpha)
			draw_rect(Rect2(gx * cell_w, gy * cell_h, cell_w, cell_h), col, true)


# -----------------------------------------------------------------------------
# Loader
# -----------------------------------------------------------------------------

func _load_spec() -> void:
	if not FileAccess.file_exists(ATMO_SPEC_PATH):
		push_warning("StudioAtmosphere: %s not found" % ATMO_SPEC_PATH)
		return
	var f := FileAccess.open(ATMO_SPEC_PATH, FileAccess.READ)
	if f == null:
		push_warning("StudioAtmosphere: cannot open %s" % ATMO_SPEC_PATH)
		return
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_warning("StudioAtmosphere: malformed spec, expected Dictionary at root")
		return
	var eras_block = parsed.get("eras", null)
	if not (eras_block is Dictionary):
		push_warning("StudioAtmosphere: spec has no eras block")
		return
	_spec = eras_block


# -----------------------------------------------------------------------------
# Geometry helpers
# -----------------------------------------------------------------------------

func _draw_filled_circle(center: Vector2, radius: float, col: Color, segments: int) -> void:
	if radius <= 0.0:
		return
	var pts := PackedVector2Array()
	pts.resize(segments)
	for i in segments:
		var a: float = (float(i) / float(segments)) * TAU
		pts[i] = center + Vector2(cos(a), sin(a)) * radius
	draw_colored_polygon(pts, col)


func _draw_ring_outline(center: Vector2, radius: float, col: Color, thickness: float, segments: int) -> void:
	if radius <= 0.0:
		return
	var pts := PackedVector2Array()
	pts.resize(segments + 1)
	for i in segments + 1:
		var a: float = (float(i) / float(segments)) * TAU
		pts[i] = center + Vector2(cos(a), sin(a)) * radius
	draw_polyline(pts, col, thickness)


# -----------------------------------------------------------------------------
# Colour helpers
# -----------------------------------------------------------------------------

func _hex_to_color(hex: String, fallback: Color) -> Color:
	if hex == null or hex == "":
		return fallback
	# Godot Color() accepts "#RRGGBB" natively in 4.x — guard with try/parse.
	var s: String = hex
	if not s.begins_with("#"):
		s = "#" + s
	if s.length() != 7 and s.length() != 9:
		return fallback
	return Color(s)


func _palette_from_hex_array(raw: Variant) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for entry in raw:
		var col: Color = _hex_to_color(String(entry), Color.WHITE)
		out.append(col)
	return out
