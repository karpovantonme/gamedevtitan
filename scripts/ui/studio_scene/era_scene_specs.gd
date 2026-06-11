class_name EraSceneSpecs
extends RefCounted

# Scene composition per era, rebuilt from the accepted concepts-pack-3 frames.
# zarya-v2 is the master reference: a warm checker-floor island in a dark
# surround, ONE accent per wall segment (space poster / single moon window /
# single vinyl shelf / board), per-seat pools of lamp light, figures seated
# behind desks.
#
# Everything here goes through the registry — builders add RoomObjects, draw
# callables paint them in the renderer's single pass. Positions are tile/uv
# anchors only (no free pixels). A desk is ONE object (top + legs + base +
# computer as a single visual unit, per the etalon); the person anchors to the
# desk's seat node, never to a bare tile.

# Base palettes sampled from the etalon frames of all seven eras (pипеткой,
# previous pass) + zarya accent colours sampled from zarya-v2.
# Optional accent keys per era (defaults = zarya): desk_top/left/right tint
# the ONE desk object; checker_flip swaps the floor parity; poster picks the
# wall-art variant (cosmos | byte | planet); notice (tan | whiteboard) and
# right3 (corkboard | radiator | dotpanel) follow each etalon's wall set.
# 8bit/cd accent colours sampled from their frames on 2026-06-11.
const PALETTES: Dictionary = {
	"era_dawn":   {"bg": Color("#150E09"), "wall": Color("#7E5E3C"), "floor_a": Color("#6E4626"), "floor_b": Color("#5A3719"), "seam": Color("#2C1E12"), "glow": Color("#A86A3A")},
	"era_8bit":   {"bg": Color("#16140C"), "wall": Color("#9C8A66"), "floor_a": Color("#8A7A52"), "floor_b": Color("#7A6A44"), "seam": Color("#332E1E"), "glow": Color("#4E7A66"),
		"desk_top": Color("#5B4E32"), "desk_left": Color("#4C3918"), "desk_right": Color("#2B271A"),
		"poster": "byte", "right3": "radiator",
		"window_uv": Vector2(0.36, 0.18)},
	"era_16bit":  {"bg": Color("#12161C"), "wall": Color("#C2C8CE"), "floor_a": Color("#9AA1A8"), "floor_b": Color("#8B929A"), "seam": Color("#222932"), "glow": Color("#6A6AB8"),
		"desk_top": Color("#B8B2A2"), "desk_left": Color("#979182"), "desk_right": Color("#6E6A60"),
		"poster": "planet", "notice": "whiteboard", "right3": "dotpanel"},
	"era_cd":     {"bg": Color("#121418"), "wall": Color("#C2C2BC"), "floor_a": Color("#93938B"), "floor_b": Color("#93938B"), "seam": Color("#26282C"), "glow": Color("#6A7AA0"),
		"desk_top": Color("#D2C8B0"), "desk_left": Color("#A6A192"), "desk_right": Color("#8A8780"),
		"poster": "planet", "notice": "whiteboard", "right3": "dotpanel"},
	# Late-era tones kept from the pипетка pass: the rederive-from-zone-means
	# experiment overshot dark (zone means include decor + surround slivers);
	# with these values the gate's zone means already sit within 2-5 units of
	# the etalon — the residual is open-space layout density, not tone.
	"era_online": {"bg": Color("#0C1416"), "wall": Color("#2E9E8E"), "floor_a": Color("#C8A878"), "floor_b": Color("#B8986A"), "seam": Color("#1B2C31"), "glow": Color("#2E9E8E"),
		"desk_top": Color("#D2C8B0"), "desk_left": Color("#A6A192"), "desk_right": Color("#8A8780"),
		"poster": "planet", "notice": "whiteboard", "right3": "dotpanel"},
	"era_modern": {"bg": Color("#0E1219"), "wall": Color("#E7EAEF"), "floor_a": Color("#C9CDD4"), "floor_b": Color("#BBC0C8"), "seam": Color("#202732"), "glow": Color("#8A93A5"),
		"desk_top": Color("#E2DED2"), "desk_left": Color("#B8B4A8"), "desk_right": Color("#94908A"),
		"poster": "planet", "notice": "whiteboard", "right3": "dotpanel"},
	"era_future": {"bg": Color("#0B1418"), "wall": Color("#EAF0F2"), "floor_a": Color("#C8D0D6"), "floor_b": Color("#BAC2C9"), "seam": Color("#1C2E34"), "glow": Color("#4EC2D6"),
		"desk_top": Color("#E2E6E8"), "desk_left": Color("#B8C0C4"), "desk_right": Color("#929A9E"),
		"poster": "planet", "notice": "whiteboard", "right3": "dotpanel"},
}

# Zarya accents (sampled from zarya-v2; other eras reuse shapes with their
# palette until their accent deltas land — flagged for the Artdir delta).
const DESK_TOP: Color = Color("#9A6A38")
const DESK_LEFT: Color = Color("#7E5226")
const DESK_RIGHT: Color = Color("#5E3A1A")
const PC_BODY: Color = Color("#C9BA9B")
const PC_SIDE: Color = Color("#A8997C")
const PC_SCREEN: Color = Color("#D8CFB6")
const PC_LINES: Color = Color("#8A8068")
const MUG: Color = Color("#C04020")
const PAPERS: Color = Color("#EDE6D2")
const POSTER_BLUE: Color = Color("#1E3A6E")
const POSTER_YELLOW: Color = Color("#E8C84A")
const PICTURE_ORANGE: Color = Color("#D2571E")
const FRAME_DARK: Color = Color("#4A3420")
const NOTICE_TAN: Color = Color("#C9A05E")
const NOTICE_LINES: Color = Color("#6E5630")
const WINDOW_SKY: Color = Color("#232F47")
const MOON: Color = Color("#FED88A")
const HILLS: Color = Color("#2C403A")
const WINDOW_FRAME: Color = Color("#3C2C1A")
const SHELF_BOARD: Color = Color("#4A3018")
const VINYL_SPINES: Array[Color] = [
	Color("#C04030"), Color("#D87838"), Color("#E8C84A"), Color("#56A85E"),
	Color("#4A6AB8"), Color("#8A5AB8"), Color("#3EAE9E"),
]
const CORK: Color = Color("#B89868")
const CORK_DOTS: Color = Color("#7E6840")
const MAT_PURPLE: Color = Color("#5A4A7E")
const PLANT_GREEN: Color = Color("#5FA84E")
const PLANT_DARK: Color = Color("#47803A")
const POT: Color = Color("#A55E32")
const LEDGE: Color = Color("#3E342A")
const LEDGE_OBJ: Color = Color("#1E1A16")

# Desk height in design px; the seated figure's waistline (base_lift) hangs
# off it so person and furniture stay glued through any size iteration.
const DESK_HEIGHT: float = 50.0
const SEAT_BASE_LIFT: float = DESK_HEIGHT * 0.9

# Seat layouts per the etalon frames: the garage (dawn) works at three desks
# running diagonally along the right wall; later rooms fill toward the full
# six-seat grid the rest of the game was composed against.
const SEAT_TILES_DEFAULT: Array[Vector2] = [
	Vector2(1, 1), Vector2(5, 1), Vector2(9, 1),
	Vector2(1, 4), Vector2(5, 4), Vector2(9, 4),
]
const SEAT_TILES_DAWN: Array[Vector2] = [
	Vector2(4.0, 1.0), Vector2(6.5, 2.5), Vector2(9.0, 4.0),
]
# cd studio per its frame: a staggered five — left worker, top-center pair
# zone, mid-right, right-lower anchor, bottom-center (cells u0.77-0.95
# v0.47-0.66 of the etalon hold a desk my old grid left empty).
const SEAT_TILES_CD: Array[Vector2] = [
	Vector2(1.5, 2.0), Vector2(5.0, 1.0), Vector2(9.0, 1.0), Vector2(1.0, 4.0), Vector2(5.0, 4.0),
]
const BASE_SEATS: Dictionary = {"era_dawn": 3, "era_8bit": 4, "era_16bit": 5, "era_cd": 5}


static func base_seat_count(era_id: String) -> int:
	return int(BASE_SEATS.get(era_id, 6))


# Era layout first, then default-grid seats fill in when the team outgrows
# the etalon population — desks appear with people, growth stays visible.
static func seat_tiles(era_id: String, count: int) -> Array[Vector2]:
	var tiles: Array[Vector2] = []
	match era_id:
		"era_dawn":
			tiles = SEAT_TILES_DAWN.duplicate()
		"era_cd", "era_16bit":
			tiles = SEAT_TILES_CD.duplicate()
		_:
			tiles.assign(SEAT_TILES_DEFAULT.slice(0, base_seat_count(era_id)))
	for extra in SEAT_TILES_DEFAULT:
		if tiles.size() >= count:
			break
		var crowded: bool = false
		for t in tiles:
			if t.distance_to(extra) < 1.8:
				crowded = true
				break
		if not crowded:
			tiles.append(extra)
	return tiles.slice(0, maxi(count, 1))


static func palette_for(era_id: String) -> Dictionary:
	return PALETTES.get(era_id, PALETTES["era_dawn"])


# Seat node of a desk: straight up on screen, half a tile behind in iso —
# the desk's front face naturally crops the figure's lower body (the
# "человек ЗА столом" invariant comes from geometry, not tuning).
static func seat_anchor(desk_tile: Vector2) -> Vector2:
	return desk_tile + Vector2(-0.5, -0.5)


# --- Composition ---------------------------------------------------------

static func populate(reg: RoomRegistry, era_id: String, seat_count: int = 3) -> void:
	var B := RoomRegistry.Band

	_add(reg, "surround", "bg", B.BACKDROP, Vector2(-99, -99), EraSceneSpecs.draw_surround)
	_add(reg, "floor", "main", B.BACKDROP, Vector2(-50, -50), EraSceneSpecs.draw_floor)
	_add(reg, "mat", "entrance", B.BACKDROP, Vector2(8.6, 5.4), EraSceneSpecs.draw_door_mat)

	_add(reg, "wall", "left", B.WALLS, Vector2(-10, 0), EraSceneSpecs.draw_wall_left)
	_add(reg, "wall", "right", B.WALLS, Vector2(-10, 1), EraSceneSpecs.draw_wall_right)
	# One accent per wall segment (etalon): left wall — picture / notice /
	# space poster; right wall — ONE window / ONE vinyl shelf / board.
	_add_wall(reg, "picture", "left-1", "left", Vector2(0.30, 0.42), EraSceneSpecs.draw_picture)
	_add_wall(reg, "notice", "left-2", "left", Vector2(0.55, 0.34), EraSceneSpecs.draw_notice)
	var pal: Dictionary = palette_for(era_id)
	_add_wall(reg, "poster", "left-3", "left", pal.get("poster_uv", Vector2(0.88, 0.22)), EraSceneSpecs.draw_poster_space)
	_add_wall(reg, "window", "right-1", "right", pal.get("window_uv", Vector2(0.36, 0.30)), EraSceneSpecs.draw_window_night)
	_add_wall(reg, "shelf", "right-2", "right", Vector2(0.63, 0.42), EraSceneSpecs.draw_vinyl_shelf)
	_add_wall(reg, "shelf_lower", "right-2b", "right", Vector2(0.64, 0.56), EraSceneSpecs.draw_lower_shelf)
	_add_wall(reg, "board", "right-3", "right", Vector2(0.88, 0.60), EraSceneSpecs.draw_corkboard)
	_add_wall(reg, "ledge", "left-door", "left", Vector2(0.10, 0.88), EraSceneSpecs.draw_ledge)

	var plant := _add(reg, "plant", "corner", B.FLOOR_OBJECTS, Vector2(0.55, 2.1), EraSceneSpecs.draw_plant)
	plant.shadow = {"kind": "ellipse", "color": Color(0, 0, 0, 0.22), "w": 44.0, "h": 14.0}
	plant.anim["phase"] = _stable_phase("plant")

	var tiles: Array[Vector2] = seat_tiles(era_id, seat_count)
	for i in tiles.size():
		var desk := _add(reg, "desk", "seat-%d" % i, B.FLOOR_OBJECTS, tiles[i], EraSceneSpecs.draw_desk)
		desk.footprint = Vector2(1.6, 1.0)
		desk.layer = 1  # the person at the same seat draws first (layer 0, behind)
		# No "color" key: seat_glow defaults to the era palette glow at draw time.
		desk.shadow = {"kind": "seat_glow", "w": 220.0, "h": 110.0}
		desk.anim["phase"] = _stable_phase("desk-%d" % i)


# Desynced but deterministic phases: micro-life breathes out of step while
# every etalon-diff frame stays reproducible (no randf in scene composition).
static func _stable_phase(key: String) -> float:
	return float(abs(hash(key)) % 628) / 100.0


static func _add(reg: RoomRegistry, type: String, slot: String, band: int,
		tile: Vector2, draw_fn: Callable) -> RoomRegistry.RoomObject:
	var obj := RoomRegistry.RoomObject.new()
	obj.type = type
	obj.slot = slot
	obj.band = band
	obj.tile = tile
	obj.draw = draw_fn
	return reg.add(obj)


static func _add_wall(reg: RoomRegistry, type: String, slot: String, wall: String,
		uv: Vector2, draw_fn: Callable) -> RoomRegistry.RoomObject:
	var decor_row: float = 2.0 if wall == "right" else 1.0
	var obj := _add(reg, type, slot, RoomRegistry.Band.WALLS, Vector2(-9, decor_row), draw_fn)
	obj.wall = wall
	obj.wall_uv = uv
	return obj


# --- Visuals: backdrop ----------------------------------------------------

static func draw_surround(r: StudioSceneRenderer, _obj: RoomRegistry.RoomObject) -> void:
	r.draw_rect(Rect2(Vector2.ZERO, r.size), r.palette["bg"], true)


static func draw_floor(r: StudioSceneRenderer, _obj: RoomRegistry.RoomObject) -> void:
	var a: Color = r.palette["floor_a"]
	var b: Color = r.palette["floor_b"]
	var seam: Color = r.palette["seam"]
	# Later-era etalons lay a FINER checker than the 1-tile garage floor —
	# checker_subdiv splits each tile into n×n sub-tiles (cd reads as 2).
	var subdiv: int = int(r.palette.get("checker_subdiv", 1))
	var parity: int = 1 if bool(r.palette.get("checker_flip", false)) else 0
	var step: float = 1.0 / float(subdiv)
	for ty_i in r.FLOOR_TILES_Y * subdiv:
		for tx_i in r.FLOOR_TILES_X * subdiv:
			var fx: float = float(tx_i) * step
			var fy: float = float(ty_i) * step
			var tx: int = tx_i / subdiv
			var ty: int = ty_i / subdiv
			var p0: Vector2 = r.iso_point(Vector2(fx, fy))
			var p1: Vector2 = r.iso_point(Vector2(fx + step, fy))
			var p2: Vector2 = r.iso_point(Vector2(fx + step, fy + step))
			var p3: Vector2 = r.iso_point(Vector2(fx, fy + step))
			var col: Color = a if (tx_i + ty_i) % 2 == parity else b
			# Radial falloff toward the floor edges — the etalon floor is an
			# island of lamp light, its rim sinks toward the dark surround.
			var nx: float = (float(tx) + 0.5 - float(r.FLOOR_TILES_X) * 0.5) / (float(r.FLOOR_TILES_X) * 0.5)
			var ny: float = (float(ty) + 0.5 - float(r.FLOOR_TILES_Y) * 0.5) / (float(r.FLOOR_TILES_Y) * 0.5)
			var edge: float = clampf((Vector2(nx, ny).length() - 0.55) / 0.45, 0.0, 1.0)
			if edge > 0.0:
				col = col.darkened(edge * float(r.palette.get("floor_vignette", 0.40)))
			r.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), col)
	# Grout: thin seams along both tile axes read as the etalon checker.
	for ty2 in r.FLOOR_TILES_Y + 1:
		r.draw_line(r.iso_point(Vector2(0, ty2)), r.iso_point(Vector2(r.FLOOR_TILES_X, ty2)), seam, maxf(1.0, r.s(1.2)))
	for tx2 in r.FLOOR_TILES_X + 1:
		r.draw_line(r.iso_point(Vector2(tx2, 0)), r.iso_point(Vector2(tx2, r.FLOOR_TILES_Y)), seam, maxf(1.0, r.s(1.2)))


static func draw_door_mat(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var c: Vector2 = obj.tile
	var pts := PackedVector2Array([
		r.iso_point(c + Vector2(-0.65, -0.30)),
		r.iso_point(c + Vector2(0.65, -0.30)),
		r.iso_point(c + Vector2(0.65, 0.30)),
		r.iso_point(c + Vector2(-0.65, 0.30)),
	])
	r.draw_colored_polygon(pts, MAT_PURPLE)
	var rim: Color = MAT_PURPLE.darkened(0.25)
	for i in 4:
		r.draw_line(pts[i], pts[(i + 1) % 4], rim, maxf(1.0, r.s(1.5)))


# --- Visuals: walls -------------------------------------------------------

static func _draw_wall_plane(r: StudioSceneRenderer, which: String) -> void:
	var q: PackedVector2Array = r.wall_quad(which)
	# Two-tone walls per the etalon: one plane keeps the palette tone, the
	# shadowed one sits ~15% darker. Which side is shadowed flips per era
	# (zarya darkens the right plane, the 8bit/cd frames the left one).
	var fill: Color = r.palette["wall"]
	if which == String(r.palette.get("dark_wall", "right")):
		fill = fill.darkened(0.155)
	r.draw_colored_polygon(q, fill)
	# Thin dark rim along the top edge.
	var rim: Color = r.palette["seam"]
	r.draw_line(q[0], q[1], rim, maxf(1.5, r.s(2.5)))
	# Deep shadow where wall meets floor (etalon shades the lower ~14%).
	var shade: Color = Color(0, 0, 0, 0.25)
	r.draw_colored_polygon(PackedVector2Array([
		q[0].lerp(q[3], 0.86), q[1].lerp(q[2], 0.86), q[2], q[3],
	]), shade)


static func draw_wall_left(r: StudioSceneRenderer, _obj: RoomRegistry.RoomObject) -> void:
	_draw_wall_plane(r, "left")


static func draw_wall_right(r: StudioSceneRenderer, _obj: RoomRegistry.RoomObject) -> void:
	_draw_wall_plane(r, "right")


static func _wall_panel(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject,
		half_u: float, half_v: float, fill: Color, border: Color, border_w: float) -> PackedVector2Array:
	var quad: PackedVector2Array = r.wall_rect(obj.wall, obj.wall_uv, half_u, half_v)
	r.draw_colored_polygon(quad, fill)
	if border.a > 0.0:
		for i in 4:
			r.draw_line(quad[i], quad[(i + 1) % 4], border, maxf(1.0, r.s(border_w)))
	# Screen-space bbox for snapshot dumps and zone metrics.
	obj.last_rect = _bbox(quad)
	return quad


static func draw_picture(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	# Warm orange print in the garage; the cd-era studio hangs a cyan one.
	var cyan: bool = String(r.palette.get("picture", "orange")) == "cyan"
	var fill: Color = Color("#8FD0E0") if cyan else PICTURE_ORANGE
	var frame: Color = Color("#FFFFFF") if cyan else FRAME_DARK
	_wall_panel(r, obj, 0.050, 0.105, fill, frame, 3.0)


static func draw_notice(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var whiteboard: bool = String(r.palette.get("notice", "tan")) == "whiteboard"
	var fill: Color = Color("#E8E8E2") if whiteboard else NOTICE_TAN
	var lines: Color = Color("#8A94A0") if whiteboard else NOTICE_LINES
	var quad := _wall_panel(r, obj, 0.075 if whiteboard else 0.062, 0.082, fill, FRAME_DARK, 2.5)
	for i in 4:
		var t: float = 0.25 + 0.16 * float(i)
		var p_a: Vector2 = quad[0].lerp(quad[3], t).lerp(quad[1].lerp(quad[2], t), 0.12)
		var p_b: Vector2 = quad[0].lerp(quad[3], t).lerp(quad[1].lerp(quad[2], t), 0.88)
		r.draw_line(p_a, p_b, lines, maxf(1.0, r.s(1.5)))


static func draw_poster_space(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var style: String = String(r.palette.get("poster", "cosmos"))
	var half_u: float = 0.066
	var half_v: float = 0.150
	if style == "byte":
		# BYTE zine poster (8bit etalon): green field, pixel marks, light tag.
		var quad_b := _wall_panel(r, obj, 0.060, 0.115, Color("#2E7E3E"), Color("#1E5228"), 2.5)
		for i in 4:
			var p_b: Vector2 = quad_b[0].lerp(quad_b[1], 0.22 + 0.18 * float(i)).lerp(
				quad_b[3].lerp(quad_b[2], 0.22 + 0.18 * float(i)), 0.30)
			r.draw_rect(Rect2(p_b - Vector2(r.s(4.0), r.s(4.0)), Vector2(r.s(8.0), r.s(8.0))), Color("#D8E8C8"), true)
		var tag_b: Vector2 = quad_b[0].lerp(quad_b[1], 0.5).lerp(quad_b[3].lerp(quad_b[2], 0.5), 0.72)
		r.draw_rect(Rect2(tag_b - Vector2(r.s(14.0), r.s(3.0)), Vector2(r.s(28.0), r.s(6.0))), Color("#D8E8C8"), true)
		return
	if style == "planet":
		# Planet poster (cd etalon): near-black field, ringed planet.
		var quad_p := _wall_panel(r, obj, 0.052, 0.115, Color("#10141E"), Color("#2A3244"), 2.5)
		var c_p: Vector2 = quad_p[0].lerp(quad_p[1], 0.5).lerp(quad_p[3].lerp(quad_p[2], 0.5), 0.40)
		r.draw_circle(c_p, r.s(13.0), Color("#5A7AA8"))
		r.draw_arc(c_p, r.s(18.0), -0.5, PI - 0.5, 16, Color("#8AA0BE"), r.s(2.2))
		return
	_wall_panel(r, obj, half_u, half_v, POSTER_BLUE, POSTER_BLUE.lightened(0.15), 2.0)
	# "КОСМОС" reads as a warm-yellow arc of marks + the 1974 tag. Anchored in
	# wall-uv space so the marks stay INSIDE the poster at any wall scale (the
	# old pixel offsets floated above the frame like fairy lights).
	for i in 5:
		var t: float = float(i) / 4.0
		var du: float = lerpf(-half_u * 0.55, half_u * 0.55, t)
		var dv: float = -half_v * 0.62 - half_v * 0.22 * sin(t * PI)
		r.draw_circle(r.wall_point(obj.wall, obj.wall_uv + Vector2(du, dv)), r.s(3.6), POSTER_YELLOW)
	var bar_c: Vector2 = r.wall_point(obj.wall, obj.wall_uv + Vector2(0, -half_v * 0.30))
	r.draw_rect(Rect2(bar_c - Vector2(r.s(12.0), r.s(3.0)), Vector2(r.s(24.0), r.s(6.0))), POSTER_YELLOW, true)


# ONE window per the etalon: night with a breathing moon in the dawn garage,
# plain daylight in every later era (8bit/cd frames show day skies).
static func draw_window_night(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var half: Vector2 = r.palette.get("window_half", Vector2(0.085, 0.155))
	var half_u: float = half.x
	var half_v: float = half.y
	var night: bool = r.era_id == "era_dawn" or r.era_id == ""
	var sky: Color = WINDOW_SKY if night else Color("#AEC8D6")
	var quad := _wall_panel(r, obj, half_u, half_v, sky, WINDOW_FRAME, 4.0)
	if night:
		# Night hills along the bottom third.
		r.draw_colored_polygon(PackedVector2Array([
			quad[0].lerp(quad[3], 0.62), quad[1].lerp(quad[2], 0.74),
			quad[2], quad[3],
		]), HILLS)
		# The moon breathes (slow alpha shimmer, desynced via object phase).
		var phase: float = float(obj.anim.get("phase", 0.0))
		var glow: float = 0.85 + 0.15 * (0.5 + 0.5 * sin(phase + r.ambient_time * TAU / 5.0))
		var moon_c: Vector2 = quad[0].lerp(quad[1], 0.68).lerp(quad[3].lerp(quad[2], 0.68), 0.34)
		var moon: Color = MOON
		moon.a = glow
		r.draw_circle(moon_c, r.s(10.0), moon)
		var halo: Color = MOON
		halo.a = 0.10 * glow
		r.draw_circle(moon_c, r.s(17.0), halo)
	else:
		# Soft cloud band keeps the day sky from reading as a flat rect.
		var band: Color = Color(1, 1, 1, 0.35)
		r.draw_colored_polygon(PackedVector2Array([
			quad[0].lerp(quad[3], 0.30), quad[1].lerp(quad[2], 0.38),
			quad[1].lerp(quad[2], 0.52), quad[0].lerp(quad[3], 0.44),
		]), band)
	# Frame cross: 2×2 panes.
	var m_top: Vector2 = quad[0].lerp(quad[1], 0.5)
	var m_bot: Vector2 = quad[3].lerp(quad[2], 0.5)
	r.draw_line(m_top, m_bot, WINDOW_FRAME, maxf(2.0, r.s(3.0)))
	var m_l: Vector2 = quad[0].lerp(quad[3], 0.5)
	var m_r: Vector2 = quad[1].lerp(quad[2], 0.5)
	r.draw_line(m_l, m_r, WINDOW_FRAME, maxf(2.0, r.s(3.0)))


static func draw_vinyl_shelf(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var board_quad: PackedVector2Array = r.wall_rect(obj.wall, obj.wall_uv + Vector2(0, 0.035), 0.085, 0.012)
	# Spines stand on the board: a row of colourful records (etalon rainbow).
	var n: int = VINYL_SPINES.size()
	for i in n:
		var u: float = -0.072 + 0.144 * float(i) / float(n - 1)
		var base_c: Vector2 = r.wall_point(obj.wall, obj.wall_uv + Vector2(u, 0.023))
		var top_c: Vector2 = r.wall_point(obj.wall, obj.wall_uv + Vector2(u + 0.006, -0.045))
		var w: float = r.s(7.0)
		r.draw_line(base_c, top_c, VINYL_SPINES[i], w)
	r.draw_colored_polygon(board_quad, SHELF_BOARD)
	obj.last_rect = _bbox(board_quad).grow(r.s(20.0))


# Lower shelf under the vinyl row: a thin board with dark leaning sleeves
# (etalon shows a second, muted record shelf below the rainbow one).
static func draw_lower_shelf(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var board_quad: PackedVector2Array = r.wall_rect(obj.wall, obj.wall_uv + Vector2(0, 0.030), 0.080, 0.010)
	var sleeve: Color = Color("#2E2218")
	for i in 9:
		var u: float = -0.066 + 0.132 * float(i) / 8.0
		var base_c: Vector2 = r.wall_point(obj.wall, obj.wall_uv + Vector2(u, 0.020))
		var top_c: Vector2 = r.wall_point(obj.wall, obj.wall_uv + Vector2(u + 0.004, -0.030))
		r.draw_line(base_c, top_c, sleeve.lightened(0.06 * float(i % 3)), r.s(6.0))
	r.draw_colored_polygon(board_quad, SHELF_BOARD)
	obj.last_rect = _bbox(board_quad).grow(r.s(16.0))


# Third right-wall accent varies by era: cork pinboard (dawn), dark radiator
# slats (8bit lab), or the dotted electronics panel (cd studio onward).
static func draw_corkboard(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var style: String = String(r.palette.get("right3", "corkboard"))
	if style == "radiator":
		var quad_r := _wall_panel(r, obj, 0.030, 0.085, Color("#26221C"), Color(0, 0, 0, 0), 0.0)
		for i in 5:
			var t: float = 0.14 + 0.18 * float(i)
			r.draw_line(quad_r[0].lerp(quad_r[1], t).lerp(quad_r[3].lerp(quad_r[2], t), 0.06),
				quad_r[0].lerp(quad_r[1], t).lerp(quad_r[3].lerp(quad_r[2], t), 0.94),
				Color("#3A352C"), r.s(3.0))
		return
	if style == "dotpanel":
		var quad_d := _wall_panel(r, obj, 0.052, 0.045, Color("#14181E"), Color("#2A3038"), 2.0)
		var dot_colors: Array[Color] = [Color("#C04030"), Color("#D8A838"), Color("#56A85E"), Color("#4A6AB8")]
		for i in dot_colors.size():
			var t: float = 0.20 + 0.20 * float(i)
			var p_d: Vector2 = quad_d[0].lerp(quad_d[1], t).lerp(quad_d[3].lerp(quad_d[2], t), 0.5)
			r.draw_circle(p_d, r.s(2.6), dot_colors[i])
		return
	var quad := _wall_panel(r, obj, 0.055, 0.10, CORK, FRAME_DARK, 2.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7  # stable scatter — the board must not shimmer between frames
	for i in 14:
		var u: float = rng.randf_range(0.12, 0.88)
		var v: float = rng.randf_range(0.12, 0.88)
		var p: Vector2 = quad[0].lerp(quad[1], u).lerp(quad[3].lerp(quad[2], u), v)
		r.draw_circle(p, r.s(1.8), CORK_DOTS)


static func draw_ledge(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var quad := _wall_panel(r, obj, 0.052, 0.018, LEDGE, Color(0, 0, 0, 0), 0.0)
	# Dark unit on the ledge (etalon: small black box near the door side).
	var c: Vector2 = quad[0].lerp(quad[1], 0.5).lerp(quad[3].lerp(quad[2], 0.5), 0.5)
	r.draw_rect(Rect2(c - Vector2(r.s(11.0), r.s(16.0)), Vector2(r.s(22.0), r.s(14.0))), LEDGE_OBJ, true)


# --- Visuals: floor objects ----------------------------------------------

static func draw_plant(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var base: Vector2 = r.iso_point(obj.tile)
	var sway: float = sin(float(obj.anim.get("phase", 0.0)) + r.ambient_time * TAU / 6.0) * 0.035
	# Pot: trapezoid.
	var pw: float = r.s(26.0)
	var ph: float = r.s(22.0)
	r.draw_colored_polygon(PackedVector2Array([
		base + Vector2(-pw * 0.5, -ph),
		base + Vector2(pw * 0.5, -ph),
		base + Vector2(pw * 0.36, 0),
		base + Vector2(-pw * 0.36, 0),
	]), POT)
	# Leaves: three lobes, swaying around the pot rim.
	var rim: Vector2 = base + Vector2(0, -ph)
	for i in 3:
		var dir: float = float(i - 1) * 0.55 + sway
		var leaf_c: Vector2 = rim + Vector2(sin(dir) * r.s(10.0), -r.s(16.0) - float(i % 2) * r.s(7.0))
		var col: Color = PLANT_GREEN if i != 1 else PLANT_DARK
		r._draw_ellipse(leaf_c, Vector2(r.s(7.0), r.s(12.0)), col)
	obj.last_rect = Rect2(base - Vector2(pw, ph + r.s(30.0)), Vector2(pw * 2.0, ph + r.s(32.0)))


# A workstation is ONE object: desk box + computer + mug + papers, painted as
# a unit by the etalon (no composites from mismatched styles). The pool of
# lamp light comes through shadow_spec (seat_glow), so killing the desk kills
# its light with it.
static func draw_desk(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var c: Vector2 = obj.tile
	var hw: float = 0.78  # half width in tiles
	var hd: float = 0.46  # half depth in tiles
	var h: float = r.s(DESK_HEIGHT)

	var top0: Vector2 = r.iso_point(c + Vector2(-hw, -hd)) - Vector2(0, h)
	var top1: Vector2 = r.iso_point(c + Vector2(hw, -hd)) - Vector2(0, h)
	var top2: Vector2 = r.iso_point(c + Vector2(hw, hd)) - Vector2(0, h)
	var top3: Vector2 = r.iso_point(c + Vector2(-hw, hd)) - Vector2(0, h)
	var bot2: Vector2 = r.iso_point(c + Vector2(hw, hd))
	var bot3: Vector2 = r.iso_point(c + Vector2(-hw, hd))
	var bot1: Vector2 = r.iso_point(c + Vector2(hw, -hd))

	# Faces: left-front, right-front, then top (top last hides the seam).
	# Wood tones default to zarya; later eras tint via palette accents.
	r.draw_colored_polygon(PackedVector2Array([top3, top2, bot2, bot3]), r.palette.get("desk_left", DESK_LEFT))
	r.draw_colored_polygon(PackedVector2Array([top2, top1, bot1, bot2]), r.palette.get("desk_right", DESK_RIGHT))
	r.draw_colored_polygon(PackedVector2Array([top0, top1, top2, top3]), r.palette.get("desk_top", DESK_TOP))
	var edge: Color = r.palette["seam"]
	r.draw_line(top3, top2, edge, maxf(1.0, r.s(1.5)))
	r.draw_line(top2, top1, edge, maxf(1.0, r.s(1.5)))

	# Computer: a small box on the desk top, screen facing the viewer. Narrower
	# than the figure behind it — the etalon person reads larger than the
	# monitor, with the head fully above it.
	var pc_c: Vector2 = top0.lerp(top2, 0.52)
	var pc_w: float = r.s(50.0)
	var pc_h: float = r.s(40.0)
	var monitor_top_y: float = pc_c.y - pc_h
	r.draw_colored_polygon(PackedVector2Array([
		pc_c + Vector2(-pc_w * 0.5, -pc_h),
		pc_c + Vector2(pc_w * 0.5, -pc_h),
		pc_c + Vector2(pc_w * 0.5 + r.s(10.0), -pc_h + r.s(7.0)),
		pc_c + Vector2(pc_w * 0.5 + r.s(10.0), r.s(7.0)),
		pc_c + Vector2(pc_w * 0.5, 0),
		pc_c + Vector2(-pc_w * 0.5, 0),
	]), PC_SIDE)
	r.draw_rect(Rect2(pc_c + Vector2(-pc_w * 0.5, -pc_h), Vector2(pc_w, pc_h)), PC_BODY, true)
	# Screen inset with flickering content lines (monitor glow micro-life).
	# The dawn garage glows warm paper-beige; later-era etalons show dark CRT
	# glass with light text — "screen_dark" flips the polarity per palette.
	var flick: float = 1.0 + 0.05 * sin(float(obj.anim.get("phase", 0.0)) + r.ambient_time * TAU / 4.0)
	var dark_crt: bool = bool(r.palette.get("screen_dark", false))
	var scr: Color = Color("#262B26") if dark_crt else PC_SCREEN
	var line_col: Color = Color("#C8D8C4") if dark_crt else PC_LINES
	scr = scr.lightened(clampf((flick - 1.0) * 2.0, -0.1, 0.1))
	var scr_rect := Rect2(pc_c + Vector2(-pc_w * 0.36, -pc_h * 0.82), Vector2(pc_w * 0.72, pc_h * 0.58))
	r.draw_rect(scr_rect, scr, true)
	for i in 3:
		var ly: float = scr_rect.position.y + scr_rect.size.y * (0.28 + 0.22 * float(i))
		r.draw_line(Vector2(scr_rect.position.x + r.s(4.0), ly),
			Vector2(scr_rect.position.x + scr_rect.size.x * (0.86 - 0.18 * float(i)), ly),
			line_col, maxf(1.0, r.s(1.8)))

	# Mug + papers at the desk's front edge (etalon: red mug left, papers right).
	var front: Vector2 = top3.lerp(top2, 0.30)
	r.draw_rect(Rect2(front + Vector2(-r.s(5.0), -r.s(10.0)), Vector2(r.s(10.0), r.s(10.0))), MUG, true)
	var paper_c: Vector2 = top3.lerp(top2, 0.62)
	r.draw_colored_polygon(PackedVector2Array([
		paper_c + Vector2(-r.s(14.0), -r.s(2.0)),
		paper_c + Vector2(r.s(10.0), -r.s(6.0)),
		paper_c + Vector2(r.s(16.0), r.s(2.0)),
		paper_c + Vector2(-r.s(8.0), r.s(6.0)),
	]), PAPERS)

	obj.last_rect = _bbox(PackedVector2Array([top0, top1, bot1, bot2, bot3, top3]))
	obj.anchors["desk_top"] = _bbox(PackedVector2Array([top0, top1, top2, top3]))
	obj.anchors["monitor_top"] = Rect2(Vector2(pc_c.x - pc_w * 0.5, monitor_top_y), Vector2(pc_w, 2.0))


static func _bbox(pts: PackedVector2Array) -> Rect2:
	var rect := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		rect = rect.expand(p)
	return rect
