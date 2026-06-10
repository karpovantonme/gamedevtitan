class_name StudioProps
extends Control

# Prop placement driven by data/art/props_manifest.json.
#
# Reads the manifest, picks the entries for the current art-era and lays them
# out by anchor type (floor / on-desk / wall). Each prop is either rendered as
# an auto-loaded PNG (res://art/props/<file>) or as a deterministic placeholder
# rectangle labelled with the prop name when the PNG is not in the repo yet.
#
# Placement uses simple zone allocation per anchor — we do not solve a packing
# problem. The Artdir manifest already groups eras with sane prop counts that
# fit the studio footprint; the zones below are tuned per anchor type so the
# corner reservation rule from the canon holds (>=1 tile buffer to any seat).
#
# glow:true entries get an additive halo child node spawned inline (see
# _attach_glow_halo). The halo colour is sourced from the atmosphere layer's
# current_screen_glow() so each era's screen tint applies uniformly.
#
# ONE OWNER PER ITEM (scene inventory rule, 2026-06-10): every visible item
# belongs to exactly one layer — drawn décor (studio_room._draw), this PNG
# props layer, or atmosphere. A prop present in the manifest with a PNG on
# disk SUPERSEDES its drawn counterpart: the drawn version must be removed in
# the same commit that lands the PNG. Known pending dub: "cat" (drawn in the
# finale layer-0 scene vs prop_cat.png in the manifest).

const PROPS_MANIFEST_PATH: String = "res://data/art/props_manifest.json"
const PROPS_PNG_DIR: String = "res://art/props/"

# Glow halo geometry — tuned so a 60x60 prop placeholder still reads as "screen
# is lit" without bleeding past the prop silhouette by more than ~30%.
const GLOW_HALO_PADDING: float = 0.30   # halo extends 30% beyond prop bounds
const GLOW_ALPHA_MIN: float = 0.50
const GLOW_ALPHA_MAX: float = 0.70
const GLOW_PULSE_PERIOD: float = 2.0    # seconds for a full min→max→min cycle

# Same mapping shape as the atmosphere layer. Later-era art ids resolve
# cleanly even when the matching game era is dormant.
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

# Zone catalogue per anchor. Tiles given in studio space (FLOOR_TILES_X=11,
# FLOOR_TILES_Y=6). Tuples that are "free" for placement — the placer walks
# the list in order and skips zones occupied by the current era's seats.
# Floor zones intentionally avoid the SEAT row band y=1 and y=4 to satisfy
# the "1-tile buffer to any seat" canon rule.
const FLOOR_ZONES: Array = [
	Vector2(0, 5),
	Vector2(3, 5),
	Vector2(7, 5),
	Vector2(10, 5),
	Vector2(0, 2),
	Vector2(10, 2),
	Vector2(3, 2),
	Vector2(7, 2),
]
# Wall anchors expressed in u,v coordinates against the back-left/back-right
# quads (computed live in _resolve_wall_anchor). u=0 left edge, u=1 right.
const WALL_ZONES: Array = [
	Vector2(0.20, 0.30),
	Vector2(0.55, 0.30),
	Vector2(0.85, 0.30),
	Vector2(0.35, 0.65),
	Vector2(0.70, 0.65),
]
# On-desk anchors are seat-relative — we pick the first N empty seats and put
# the prop on the desk surface.
const ON_DESK_OFFSET := Vector2(0.0, -10.0)

var _manifest: Dictionary = {}
var _glow_props: Array = []     # array of dicts {name, file, era_artdir}
var _current_era_artdir: String = "e1_dawn"
var _sprites: Array = []        # nodes spawned for current era — recycled on apply
var _glow_halos: Array = []     # halo controls spawned for glow:true props (debug only)

# Set by the studio room after construction so we can ask for iso_point() and
# the per-era seat layout. Kept loose-typed to avoid a cyclic class reference.
var parent_room: Node = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_manifest()


# -----------------------------------------------------------------------------
# Public API
# -----------------------------------------------------------------------------

func populate_for_era(era_id: String) -> void:
	var artdir_id: String = String(ERA_ID_TO_ARTDIR.get(era_id, ""))
	if artdir_id == "" or not _manifest.has(artdir_id):
		# Unknown or placeholder era — clear the slate, no crash.
		_clear_sprites()
		_glow_props.clear()
		_current_era_artdir = artdir_id if artdir_id != "" else "e1_dawn"
		return
	_current_era_artdir = artdir_id
	_clear_sprites()
	_glow_props.clear()
	var entries: Array = _manifest.get(artdir_id, [])
	var floor_idx: int = 0
	var wall_idx: int = 0
	var seat_idx: int = 0
	var seats: Array = _seat_positions()
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var data: Dictionary = entry
		var anchor: String = String(data.get("anchor", "floor"))
		var name_s: String = String(data.get("name", "?"))
		var file_s: String = String(data.get("file", ""))
		var footprint = data.get("footprint", [1, 1])
		var fw: int = 1
		var fd: int = 1
		if footprint is Array and footprint.size() >= 2:
			fw = int(footprint[0])
			fd = int(footprint[1])
		var has_glow: bool = bool(data.get("glow", false))
		if has_glow:
			_glow_props.append({"name": name_s, "file": file_s, "era": artdir_id})
		# Decide the screen-space anchor and tile size for the placeholder.
		match anchor:
			"floor":
				if floor_idx >= FLOOR_ZONES.size():
					push_warning("StudioProps: out of floor zones for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var tile: Vector2 = FLOOR_ZONES[floor_idx]
				floor_idx += 1
				_spawn_floor_prop(name_s, file_s, tile, fw, fd, has_glow)
			"on-desk":
				if seat_idx >= seats.size():
					push_warning("StudioProps: out of seats for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var seat_tile: Vector2 = seats[seat_idx]
				seat_idx += 1
				_spawn_on_desk_prop(name_s, file_s, seat_tile, has_glow)
			"wall":
				if wall_idx >= WALL_ZONES.size():
					push_warning("StudioProps: out of wall zones for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var uv: Vector2 = WALL_ZONES[wall_idx]
				wall_idx += 1
				_spawn_wall_prop(name_s, file_s, uv, fw, fd, has_glow)
			_:
				push_warning("StudioProps: unknown anchor %s for prop %s" % [anchor, name_s])


func glow_props() -> Array:
	return _glow_props


# -----------------------------------------------------------------------------
# Loader
# -----------------------------------------------------------------------------

func _load_manifest() -> void:
	if not FileAccess.file_exists(PROPS_MANIFEST_PATH):
		push_warning("StudioProps: %s not found" % PROPS_MANIFEST_PATH)
		return
	var f := FileAccess.open(PROPS_MANIFEST_PATH, FileAccess.READ)
	if f == null:
		push_warning("StudioProps: cannot open %s" % PROPS_MANIFEST_PATH)
		return
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_warning("StudioProps: malformed manifest, expected Dictionary at root")
		return
	var eras_block = parsed.get("eras", null)
	if not (eras_block is Dictionary):
		push_warning("StudioProps: manifest has no eras block")
		return
	_manifest = eras_block


# -----------------------------------------------------------------------------
# Spawners
# -----------------------------------------------------------------------------

func _spawn_floor_prop(name_s: String, file_s: String, tile: Vector2, fw: int, fd: int, has_glow: bool) -> void:
	if parent_room == null:
		return
	var center: Vector2 = parent_room.iso_point(tile + Vector2(float(fw) * 0.5, float(fd) * 0.5))
	var w_px: float = float(fw) * _tile_w() * 0.85
	var h_px: float = float(fd) * _tile_d() * 0.85 + _tile_d() * 0.6
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, false, has_glow)


func _spawn_on_desk_prop(name_s: String, file_s: String, seat_tile: Vector2, has_glow: bool) -> void:
	if parent_room == null:
		return
	var center: Vector2 = parent_room.iso_point(seat_tile) + ON_DESK_OFFSET
	var w_px: float = _tile_w() * 0.55
	var h_px: float = _tile_d() * 0.9
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, false, has_glow)


func _spawn_wall_prop(name_s: String, file_s: String, uv: Vector2, fw: int, fd: int, has_glow: bool) -> void:
	if parent_room == null:
		return
	# Try the back-right wall first (windows/posters live there in the manifest).
	var quad: PackedVector2Array = _back_right_wall_quad()
	if quad.size() < 4:
		return
	var center: Vector2 = _iso_pt_in_quad(quad, uv.x, uv.y)
	var w_px: float = float(fw) * _tile_w() * 0.6
	var h_px: float = float(fd) * _tile_d() * 0.8 + _tile_d() * 0.6
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, true, has_glow)


func _spawn_prop_node(name_s: String, file_s: String, center: Vector2, w_px: float, h_px: float, is_wall: bool, has_glow: bool) -> void:
	# Empty space beats a grey square: when the prop PNG is not in the repo yet
	# we used to render a labelled placeholder rectangle so PO could read the
	# layout. The 2026-06-03 playtest showed those squares as broken UI rather
	# than as art-pending markers — Anton read "cat"/"oscilloscope" tiles on the
	# wall as a layout bug. Now we skip the prop entirely; once Cloud Design
	# ships the PNG with the same filename, the prop appears in place with no
	# code change. is_wall and name_s remain in the signature for graceful
	# upgrade and to keep the call sites stable.
	var _unused_name := name_s
	var _unused_wall := is_wall
	var png_path: String = PROPS_PNG_DIR + file_s
	if file_s == "" or not ResourceLoader.exists(png_path):
		return
	var tex_node := TextureRect.new()
	tex_node.texture = load(png_path)
	tex_node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_node.custom_minimum_size = Vector2(w_px, h_px)
	tex_node.size = Vector2(w_px, h_px)
	tex_node.position = center - Vector2(w_px * 0.5, h_px)
	tex_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tex_node)
	_sprites.append(tex_node)
	if has_glow:
		_attach_glow_halo(tex_node, Vector2(w_px, h_px))


func _clear_sprites() -> void:
	# Halos are children of sprites — freeing the parent kills the halo too.
	for s in _sprites:
		if s != null and is_instance_valid(s):
			(s as Node).queue_free()
	_sprites.clear()
	_glow_halos.clear()


# -----------------------------------------------------------------------------
# Glow halo (additive overlay)
# -----------------------------------------------------------------------------

# Attaches a _GlowHalo child to `parent` that draws an additive radial gradient
# in the current era's screenGlow colour. The halo extends GLOW_HALO_PADDING
# beyond the prop bounds on every side and pulses alpha on a 2s loop. Mounted
# as a child of the prop so it inherits position/visibility automatically — no
# manual layout bookkeeping on era switches.
func _attach_glow_halo(parent: Control, prop_size: Vector2) -> void:
	var glow_color: Color = _current_screen_glow()
	# Halo geometry: scale up by padding, recenter around the prop. Negative
	# offset shifts the halo's top-left so its centre stays on the prop centre.
	var pad_x: float = prop_size.x * GLOW_HALO_PADDING
	var pad_y: float = prop_size.y * GLOW_HALO_PADDING
	var halo_size := Vector2(prop_size.x + pad_x * 2.0, prop_size.y + pad_y * 2.0)
	var halo := _GlowHalo.new()
	halo.glow_color = glow_color
	halo.size = halo_size
	halo.custom_minimum_size = halo_size
	halo.position = Vector2(-pad_x, -pad_y)
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Draw the halo *under* the prop sprite (z_index < 0 relative to parent).
	# Additive blend keeps the prop silhouette readable on top.
	halo.z_index = -1
	parent.add_child(halo)
	# Pulsation: alpha oscillates between GLOW_ALPHA_MIN and GLOW_ALPHA_MAX.
	# One infinite tween per halo — cheap, and stops automatically when the
	# parent prop is freed (Tween auto-kills when its bound node leaves the tree).
	var tw: Tween = halo.create_tween()
	tw.set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(halo, "modulate:a", GLOW_ALPHA_MAX, GLOW_PULSE_PERIOD * 0.5).from(GLOW_ALPHA_MIN)
	tw.tween_property(halo, "modulate:a", GLOW_ALPHA_MIN, GLOW_PULSE_PERIOD * 0.5)
	_glow_halos.append(halo)


# Reads the current screenGlow from the studio atmosphere layer. Falls back to
# a deterministic parse of atmo_spec.json when atmosphere is absent (keeps the
# layer working in headless tests that mount studio_props without atmosphere).
func _current_screen_glow() -> Color:
	if parent_room != null:
		var atmo: Variant = parent_room.get("_atmosphere_layer")
		if atmo != null and is_instance_valid(atmo as Node) and (atmo as Object).has_method("current_screen_glow"):
			return (atmo as Object).call("current_screen_glow")
	# Fallback: pull from the manifest's screenGlow field by re-parsing the
	# atmo spec for the current art-era id.
	return _fallback_screen_glow(_current_era_artdir)


func _fallback_screen_glow(artdir_id: String) -> Color:
	const ATMO_PATH := "res://data/art/atmo_spec.json"
	if not FileAccess.file_exists(ATMO_PATH):
		return Color.WHITE
	var f := FileAccess.open(ATMO_PATH, FileAccess.READ)
	if f == null:
		return Color.WHITE
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		return Color.WHITE
	var eras: Variant = (parsed as Dictionary).get("eras", null)
	if not (eras is Dictionary):
		return Color.WHITE
	var era_data: Variant = (eras as Dictionary).get(artdir_id, null)
	if not (era_data is Dictionary):
		return Color.WHITE
	var hex: String = String((era_data as Dictionary).get("screenGlow", "#FFFFFF"))
	if hex.length() != 7 and hex.length() != 9:
		return Color.WHITE
	if not hex.begins_with("#"):
		hex = "#" + hex
	return Color(hex)


# -----------------------------------------------------------------------------
# Studio-room bridges (kept local to avoid a hard class dependency)
# -----------------------------------------------------------------------------

func _tile_w() -> float:
	if parent_room == null:
		return 80.0
	return float(parent_room.TILE_W)


func _tile_d() -> float:
	if parent_room == null:
		return 40.0
	return float(parent_room.TILE_D)


func _wall_height() -> float:
	if parent_room == null:
		return 180.0
	return float(parent_room.WALL_HEIGHT)


func _seat_positions() -> Array:
	if parent_room == null:
		return []
	if parent_room.has_method("_seat_positions"):
		return parent_room._seat_positions()
	# Fallback: const SEAT_POSITIONS lives on the parent (legacy access).
	var raw = parent_room.get("SEAT_POSITIONS")
	if raw is Array:
		return raw
	return []


func _back_right_wall_quad() -> PackedVector2Array:
	# Right wall: top-left at iso(0,0), top-right at iso(FLOOR_TILES_X,0), shifted up by WALL_HEIGHT.
	if parent_room == null:
		return PackedVector2Array()
	var tiles_x: int = int(parent_room.FLOOR_TILES_X)
	var top_l: Vector2 = parent_room.iso_point(Vector2(0, 0))
	var top_r: Vector2 = parent_room.iso_point(Vector2(tiles_x, 0))
	var wh: float = _wall_height()
	var up_l: Vector2 = top_l + Vector2(0.0, -wh)
	var up_r: Vector2 = top_r + Vector2(0.0, -wh)
	return PackedVector2Array([up_l, up_r, top_r, top_l])


func _iso_pt_in_quad(quad: PackedVector2Array, ux: float, uy: float) -> Vector2:
	# Bilinear interp inside a 4-corner quad. Same convention as studio_room.
	if quad.size() < 4:
		return Vector2.ZERO
	var top: Vector2 = quad[0].lerp(quad[1], ux)
	var bot: Vector2 = quad[3].lerp(quad[2], ux)
	return top.lerp(bot, uy)


# -----------------------------------------------------------------------------
# Placeholder visual — drawn deterministically so PO can read the layout
# -----------------------------------------------------------------------------

class _PlaceholderProp extends Control:
	var prop_name: String = "?"
	var box_size: Vector2 = Vector2(40, 40)
	var is_wall: bool = false

	func _draw() -> void:
		var fill := Color(0.55, 0.50, 0.42, 0.85)
		var stroke := Color(0.15, 0.12, 0.10, 0.95)
		if is_wall:
			fill = Color(0.70, 0.65, 0.55, 0.80)
		var rect := Rect2(Vector2.ZERO, box_size)
		draw_rect(rect, fill, true)
		draw_rect(rect, stroke, false, 1.5)
		# Tiny name label, centred. Uses default font so we do not depend on
		# the project theme being loaded during placeholder rendering.
		var font: Font = ThemeDB.fallback_font
		if font == null:
			return
		var font_size: int = max(8, int(box_size.y * 0.14))
		var label_size: Vector2 = font.get_string_size(prop_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2(
			(box_size.x - label_size.x) * 0.5,
			(box_size.y + label_size.y) * 0.5,
		)
		draw_string(font, pos, prop_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.1, 0.08, 0.07, 0.95))


# Additive radial gradient halo used for glow:true props (monitors, holograms,
# RGB strips). Drawn under the prop sprite so the silhouette stays sharp; the
# additive blend brightens whatever pixel sits below the falloff ring. Pulsing
# alpha is driven by an external Tween on modulate:a, not the draw routine —
# we re-render only when alpha changes, which is once per frame at most.
class _GlowHalo extends Control:
	var glow_color: Color = Color.WHITE

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Additive blend = sum of source and destination — gives the "screen is
		# lit" feel without crushing the prop's own colours.
		material = CanvasItemMaterial.new()
		(material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		queue_redraw()

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		# Concentric ellipses with falling alpha = soft radial falloff without a
		# shader. 10 rings is enough at studio prop sizes (40..160 px) to read
		# as a smooth wash; more rings burn fillrate without visible payoff.
		var center: Vector2 = size * 0.5
		var max_r: float = max(size.x, size.y) * 0.55
		var rings: int = 10
		for i in rings:
			# t in (0..1], outer ring = lowest alpha, inner ring = brightest.
			var t: float = 1.0 - float(i) / float(rings)
			var r: float = max_r * (0.10 + 0.90 * (1.0 - t))
			var col: Color = glow_color
			col.a = 0.14 * t
			_fill_ellipse(center, r, col, 24)

	func _fill_ellipse(center: Vector2, radius: float, col: Color, segments: int) -> void:
		if radius <= 0.0:
			return
		var pts := PackedVector2Array()
		pts.resize(segments)
		for i in segments:
			var a: float = (float(i) / float(segments)) * TAU
			# Slight horizontal stretch matches typical CRT/monitor aspect.
			pts[i] = center + Vector2(cos(a) * 1.15, sin(a) * 0.95) * radius
		draw_colored_polygon(pts, col)
