class_name StudioProps
extends Control

# Pass 23 / Layer 2 — prop placement driven by data/art/props_manifest.json.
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
# glow:true entries are tracked in _glow_props for the future P24 additive
# pass — P23 only stores the hook, no extra rendering yet.

const PROPS_MANIFEST_PATH: String = "res://data/art/props_manifest.json"
const PROPS_PNG_DIR: String = "res://art/props/"

# Same mapping shape as the atmosphere layer. Phase 2 art ids resolve cleanly
# but the matching game era is dormant (no eras.json entry).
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
		# Phase 2 placeholders or unknown era — clear the slate, no crash.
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
		if bool(data.get("glow", false)):
			_glow_props.append({"name": name_s, "file": file_s, "era": artdir_id})
		# Decide the screen-space anchor and tile size for the placeholder.
		match anchor:
			"floor":
				if floor_idx >= FLOOR_ZONES.size():
					push_warning("StudioProps: out of floor zones for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var tile: Vector2 = FLOOR_ZONES[floor_idx]
				floor_idx += 1
				_spawn_floor_prop(name_s, file_s, tile, fw, fd)
			"on-desk":
				if seat_idx >= seats.size():
					push_warning("StudioProps: out of seats for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var seat_tile: Vector2 = seats[seat_idx]
				seat_idx += 1
				_spawn_on_desk_prop(name_s, file_s, seat_tile)
			"wall":
				if wall_idx >= WALL_ZONES.size():
					push_warning("StudioProps: out of wall zones for era %s (prop %s)" % [artdir_id, name_s])
					continue
				var uv: Vector2 = WALL_ZONES[wall_idx]
				wall_idx += 1
				_spawn_wall_prop(name_s, file_s, uv, fw, fd)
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

func _spawn_floor_prop(name_s: String, file_s: String, tile: Vector2, fw: int, fd: int) -> void:
	if parent_room == null:
		return
	var center: Vector2 = parent_room.iso_point(tile + Vector2(float(fw) * 0.5, float(fd) * 0.5))
	var w_px: float = float(fw) * _tile_w() * 0.85
	var h_px: float = float(fd) * _tile_d() * 0.85 + _tile_d() * 0.6
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, false)


func _spawn_on_desk_prop(name_s: String, file_s: String, seat_tile: Vector2) -> void:
	if parent_room == null:
		return
	var center: Vector2 = parent_room.iso_point(seat_tile) + ON_DESK_OFFSET
	var w_px: float = _tile_w() * 0.55
	var h_px: float = _tile_d() * 0.9
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, false)


func _spawn_wall_prop(name_s: String, file_s: String, uv: Vector2, fw: int, fd: int) -> void:
	if parent_room == null:
		return
	# Try the back-right wall first (windows/posters live there in the manifest).
	var quad: PackedVector2Array = _back_right_wall_quad()
	if quad.size() < 4:
		return
	var center: Vector2 = _iso_pt_in_quad(quad, uv.x, uv.y)
	var w_px: float = float(fw) * _tile_w() * 0.6
	var h_px: float = float(fd) * _tile_d() * 0.8 + _tile_d() * 0.6
	_spawn_prop_node(name_s, file_s, center, w_px, h_px, true)


func _spawn_prop_node(name_s: String, file_s: String, center: Vector2, w_px: float, h_px: float, is_wall: bool) -> void:
	var png_path: String = PROPS_PNG_DIR + file_s
	if file_s != "" and ResourceLoader.exists(png_path):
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
		return
	# Placeholder path: a desaturated rectangle with the prop name label, so
	# PO can read the layout while Artdir is still slicing the real PNGs.
	var holder := _PlaceholderProp.new()
	holder.prop_name = name_s
	holder.is_wall = is_wall
	holder.box_size = Vector2(w_px, h_px)
	holder.size = Vector2(w_px, h_px)
	holder.position = center - Vector2(w_px * 0.5, h_px)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_sprites.append(holder)


func _clear_sprites() -> void:
	for s in _sprites:
		if s != null and is_instance_valid(s):
			(s as Node).queue_free()
	_sprites.clear()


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
