extends Node

# Etalon-diff gate for the studio scene rebuild (graphical run):
#   Godot --path . -- --room-diff dawn [8bit] [cd]
#
# Renders the registry StudioScene standalone (no HUD), captures the
# viewport, and measures per-zone pixel divergence against the accepted
# concepts-pack-3 frame. Composition quality stops depending on whether a
# human looked carefully: a zone above its threshold is a red test with a
# difference image saved next to the pair.
#
# Alignment: both images are reduced to the "room island" bounding box
# (everything that differs from the dark surround), and zones are defined in
# island-normalized coordinates — so the gate is immune to scale/offset
# differences between the Artdir render and the live scene.
#
# Etalons are loaded with Image.load_from_file from the vault (absolute
# paths) — deliberately outside the .import pipeline.

const OUT_DIR: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/screens/room-rebuild/"
const ETALON_DIR: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/concepts-pack-3/"

const ETALON_FOR_KEY: Dictionary = {
	"dawn": "artdir-2026-05-29-studio-room-zarya-v2.png",
	"8bit": "artdir-2026-05-29-studio-room-8bit.png",
	"16bit": "artdir-2026-05-29-studio-room-16bit.png",
	"cd": "artdir-2026-05-29-studio-room-cd.png",
	"online": "artdir-2026-05-29-studio-room-online.png",
	"modern": "artdir-2026-05-29-studio-room-modern.png",
	"future": "artdir-2026-05-30-studio-room-future.png",
}

# Mid-era target years, mirroring main.gd's --era injector.
const YEAR_FOR_KEY: Dictionary = {
	"dawn": 1977, "8bit": 1985, "16bit": 1992, "cd": 1998,
	"online": 2007, "modern": 2018, "future": 2028,
}

# Zones in island-normalized (u, v). Thresholds are mean RGB distance
# (0..1, Euclidean / sqrt(3)) — tuned to fail on composition errors
# (missing/duplicated objects, wrong palette) while tolerating the
# procedural-vs-painted rendering gap.
const ZONES: Array[Dictionary] = [
	{"name": "walls", "u0": 0.02, "v0": 0.02, "u1": 0.98, "v1": 0.42, "threshold": 0.105},
	{"name": "floor", "u0": 0.05, "v0": 0.45, "u1": 0.95, "v1": 0.98, "threshold": 0.105},
	{"name": "seats", "u0": 0.22, "v0": 0.28, "u1": 0.95, "v1": 0.78, "threshold": 0.135},
]

# Text chips burned into the etalon frames (header, buttons, footer) —
# excluded from bbox detection and from sampling, in image-normalized coords.
const ETALON_MASKS: Array[Rect2] = [
	Rect2(0.0, 0.0, 1.0, 0.07),
	Rect2(0.85, 0.0, 0.15, 0.10),
	Rect2(0.70, 0.95, 0.30, 0.05),
]

# Eras whose composition is formally accepted against their etalon — only
# these drive the gate's exit code. The rest print as ADVISORY: tracked,
# visible, but a red advisory era is "art density pending", not a regression.
# Grow this list as eras get accepted; thresholds themselves never move
# without a written justification.
const ACCEPTED_KEYS: Array[String] = ["dawn"]

# Surround-vs-island separation: pixels further than this from the sampled
# background colour belong to the island.
const BG_EPS: float = 0.055
const SAMPLE_STEP: int = 3

var _scene: Control = null
var _fail: bool = false


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var keys: Array[String] = _keys_from_args()
	if keys.is_empty():
		keys = ["dawn"]
	_hide_overlays()
	for key in keys:
		_ensure_fake_team(int(TEAM_FOR_KEY.get(key, 3)))
		await _check_era(key)
	print("[room-diff] %s" % ("FAIL" if _fail else "OK"))
	get_tree().quit(1 if _fail else 0)


func _keys_from_args() -> Array[String]:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var keys: Array[String] = []
	var grab: bool = false
	for a in args:
		if a == "--room-diff":
			grab = true
			continue
		if grab:
			if a.begins_with("--"):
				break
			if a == "all":
				for k in ETALON_FOR_KEY.keys():
					keys.append(String(k))
				break
			if ETALON_FOR_KEY.has(a):
				keys.append(a)
			else:
				printerr("[room-diff] unknown era key '%s' (all | dawn | 8bit | 16bit | cd | online | modern | future)" % a)
	return keys


# Staff matches each etalon's population: zarya seats 3, the 8-bit lab 4,
# the CD-era studios 5, the open-space eras 6.
const TEAM_FOR_KEY: Dictionary = {
	"dawn": 3, "8bit": 4, "16bit": 5, "cd": 5, "online": 6, "modern": 6, "future": 6,
}


func _ensure_fake_team(count: int) -> void:
	var names: Array[String] = ["Игорь", "Аня", "Боря", "Лена", "Марк", "Нина"]
	for i in count:
		if GameState.team.size() > i:
			continue
		var skills: Dictionary = {"design": 0.5, "code": 0.5, "art": 0.4, "sound": 0.4}
		GameState.add_employee(Employee.new("diff_emp_%d" % i, names[i % names.size()], skills, 120.0))


func _check_era(key: String) -> void:
	_force_era(key)
	await get_tree().process_frame
	_rebuild_scene()
	# Match the zarya etalon shirts on the first three seats (leader blue,
	# creator orange, perfectionist purple) — figure colour is a trait of the
	# frame being reproduced, not of the random fake ids.
	_override_archetypes(["leader", "creator", "perfectionist"])
	await get_tree().create_timer(1.0).timeout
	var game_img: Image = get_viewport().get_texture().get_image()
	var etalon_img: Image = Image.load_from_file(ETALON_DIR + String(ETALON_FOR_KEY[key]))
	if etalon_img == null:
		printerr("[room-diff] cannot load etalon for %s" % key)
		_fail = true
		return
	game_img.convert(Image.FORMAT_RGB8)
	etalon_img.convert(Image.FORMAT_RGB8)

	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	game_img.save_png(OUT_DIR + "game-%s.png" % key)

	var game_bbox: Rect2i = _island_bbox(game_img, false)
	var etalon_bbox: Rect2i = _island_bbox(etalon_img, true)
	if game_bbox.size.x < 50 or etalon_bbox.size.x < 50:
		printerr("[room-diff] %s: island not found (game=%s etalon=%s)" % [key, game_bbox, etalon_bbox])
		_fail = true
		return

	# Geometry invariants from real frame rects ("head above the monitor",
	# "head outside the desk top") — every gate run re-checks composition.
	if not bool(_scene.call("debug_assert_geometry")):
		printerr("[room-diff] %s: geometry asserts FAILED" % key)
		_fail = true

	_game_blur = float(game_bbox.size.x) / float(maxi(etalon_bbox.size.x, 1)) >= 1.5
	var era_failed: bool = false
	var advisory: bool = not ACCEPTED_KEYS.has(key)
	var cells_mode: bool = "--cells" in OS.get_cmdline_user_args()
	for zone in ZONES:
		var stats: Dictionary = _zone_stats(game_img, game_bbox, etalon_img, etalon_bbox, zone)
		var metric: float = float(stats["metric"])
		var over: bool = metric > float(zone["threshold"])
		var marker: String = ""
		if over:
			marker = " ← OVER (advisory)" if advisory else " ← OVER"
		print("[room-diff] %s/%s: %.4f (threshold %.3f)%s | mean game %s vs etalon %s" % [
			key, zone["name"], metric, zone["threshold"], marker,
			stats["mean_game"], stats["mean_etalon"]])
		if over and not advisory:
			era_failed = true
		if cells_mode and over:
			_print_worst_cells(game_img, game_bbox, etalon_img, etalon_bbox, zone, key)
	_save_diff_image(game_img, game_bbox, etalon_img, etalon_bbox, key)
	if era_failed:
		_fail = true


# Toast layers (Feedback, StoryFeedback) draw over the standalone scene and
# leak random text into the island bbox — frames must contain ONLY the room.
func _hide_overlays() -> void:
	for autoload_name in ["Feedback", "StoryFeedback"]:
		var layer: Node = get_node_or_null("/root/" + autoload_name)
		if layer != null and layer is CanvasLayer:
			(layer as CanvasLayer).visible = false


func _force_era(key: String) -> void:
	var year: int = int(YEAR_FOR_KEY.get(key, 1977))
	TimeManager.pause()
	TimeManager.current_week = (year - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	TimeManager.tick.emit(TimeManager.current_week)


func _rebuild_scene() -> void:
	if _scene != null and is_instance_valid(_scene):
		remove_child(_scene)
		_scene.queue_free()
	_scene = StudioScene.new()
	add_child(_scene)
	_scene.position = Vector2.ZERO
	_scene.size = Vector2(get_viewport().get_visible_rect().size)
	# The atmosphere layer ships exactly as the player sees it — its spec is
	# calibrated against these etalons, so the gate measures WITH the light.
	# Capture the settled room, not the build cascade / walk-ins.
	_scene.call("skip_intro")


func _override_archetypes(archetypes: Array) -> void:
	var registry: RoomRegistry = _scene.get("_registry")
	if registry == null:
		return
	for i in archetypes.size():
		var person: RoomRegistry.RoomObject = registry.get_object("person", "seat-%d" % i)
		if person != null:
			person.anim["archetype"] = String(archetypes[i])


func _masked(img: Image, x: int, y: int, is_etalon: bool) -> bool:
	if not is_etalon:
		return false
	var u: float = float(x) / float(img.get_width())
	var v: float = float(y) / float(img.get_height())
	for m in ETALON_MASKS:
		if m.has_point(Vector2(u, v)):
			return true
	return false


func _island_bbox(img: Image, is_etalon: bool) -> Rect2i:
	# Background sampled at the left edge mid-height — dark surround in every
	# frame, away from header chips and the floor tip.
	var bg: Color = img.get_pixel(8, int(img.get_height() * 0.5))
	var min_x: int = img.get_width()
	var min_y: int = img.get_height()
	var max_x: int = -1
	var max_y: int = -1
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			if _masked(img, x, y, is_etalon):
				continue
			if _color_dist(img.get_pixel(x, y), bg) > BG_EPS:
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	if max_x < 0:
		return Rect2i()
	return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)


# Returns {"metric": float, "mean_game": Color, "mean_etalon": Color} — the
# zone means calibrate palette tones from data instead of pixel-picking.
func _zone_stats(game: Image, gb: Rect2i, etalon: Image, eb: Rect2i, zone: Dictionary) -> Dictionary:
	var total: float = 0.0
	var count: int = 0
	var sum_g := Vector3.ZERO
	var sum_e := Vector3.ZERO
	var u0: float = float(zone["u0"])
	var v0: float = float(zone["v0"])
	var u1: float = float(zone["u1"])
	var v1: float = float(zone["v1"])
	var steps_x: int = maxi(1, int((u1 - u0) * eb.size.x / SAMPLE_STEP))
	var steps_y: int = maxi(1, int((v1 - v0) * eb.size.y / SAMPLE_STEP))
	for iy in steps_y:
		var v: float = v0 + (v1 - v0) * (float(iy) + 0.5) / float(steps_y)
		for ix in steps_x:
			var u: float = u0 + (u1 - u0) * (float(ix) + 0.5) / float(steps_x)
			var ex: int = eb.position.x + int(u * eb.size.x)
			var ey: int = eb.position.y + int(v * eb.size.y)
			if _masked(etalon, ex, ey, true):
				continue
			var gx: int = gb.position.x + int(u * gb.size.x)
			var gy: int = gb.position.y + int(v * gb.size.y)
			if ex >= etalon.get_width() or ey >= etalon.get_height():
				continue
			if gx >= game.get_width() or gy >= game.get_height():
				continue
			var gc: Color = _game_sample(game, gx, gy)
			var ec: Color = etalon.get_pixel(ex, ey)
			total += _color_dist(gc, ec)
			sum_g += Vector3(gc.r, gc.g, gc.b)
			sum_e += Vector3(ec.r, ec.g, ec.b)
			count += 1
	var n: float = float(maxi(count, 1))
	var mg: Vector3 = sum_g / n
	var me: Vector3 = sum_e / n
	return {
		"metric": total / n,
		"mean_game": Color(mg.x, mg.y, mg.z).to_html(false),
		"mean_etalon": Color(me.x, me.y, me.z).to_html(false),
	}


# --cells: split an over-threshold zone into an 8×8 grid and print the top-5
# worst cells with island-uv coordinates and both mean colours — turns "walls
# are off" into "fix the rectangle at u 0.30-0.39, v 0.21-0.31".
func _print_worst_cells(game: Image, gb: Rect2i, etalon: Image, eb: Rect2i,
		zone: Dictionary, key: String) -> void:
	var u0: float = float(zone["u0"])
	var v0: float = float(zone["v0"])
	var u1: float = float(zone["u1"])
	var v1: float = float(zone["v1"])
	var cells: Array = []
	for cy in 8:
		for cx in 8:
			var cell := {
				"u0": lerpf(u0, u1, float(cx) / 8.0),
				"u1": lerpf(u0, u1, float(cx + 1) / 8.0),
				"v0": lerpf(v0, v1, float(cy) / 8.0),
				"v1": lerpf(v0, v1, float(cy + 1) / 8.0),
			}
			var st: Dictionary = _zone_stats(game, gb, etalon, eb, cell)
			cells.append({"m": st["metric"], "cell": cell, "g": st["mean_game"], "e": st["mean_etalon"]})
	cells.sort_custom(func(a, b): return float(a["m"]) > float(b["m"]))
	for i in 5:
		var c: Dictionary = cells[i]
		var r: Dictionary = c["cell"]
		print("[room-diff]   %s/%s cell u %.2f-%.2f v %.2f-%.2f: %.4f | game %s vs etalon %s" % [
			key, zone["name"], r["u0"], r["u1"], r["v0"], r["v1"], c["m"], c["g"], c["e"]])


# Scaled-down etalons (924×540) are antialiased; sampling the native game
# frame with a nearest pixel compares sharp edges against blurred ones and
# inflates the metric on fine structure. When the game island is ≥1.5× the
# etalon island we average a 2×2 block — the same low-pass the etalon went
# through. Not a threshold tweak: a symmetry fix of the comparison itself.
var _game_blur: bool = false


func _game_sample(game: Image, gx: int, gy: int) -> Color:
	if not _game_blur:
		return game.get_pixel(gx, gy)
	var sum := Vector3.ZERO
	var n: int = 0
	for dy in 2:
		for dx in 2:
			var x: int = mini(gx + dx, game.get_width() - 1)
			var y: int = mini(gy + dy, game.get_height() - 1)
			var c: Color = game.get_pixel(x, y)
			sum += Vector3(c.r, c.g, c.b)
			n += 1
	return Color(sum.x / n, sum.y / n, sum.z / n)


func _color_dist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length() / sqrt(3.0)


# Amplified |game − etalon| over the island, in etalon resolution — the
# artefact a human (or the next session) reads to see WHERE the scene drifts.
func _save_diff_image(game: Image, gb: Rect2i, etalon: Image, eb: Rect2i, key: String) -> void:
	var w: int = eb.size.x
	var h: int = eb.size.y
	var diff := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			var ex: int = eb.position.x + x
			var ey: int = eb.position.y + y
			var gx: int = gb.position.x + int(float(x) / float(w) * gb.size.x)
			var gy: int = gb.position.y + int(float(y) / float(h) * gb.size.y)
			var c: Color = Color.BLACK
			if not _masked(etalon, ex, ey, true) \
					and ex < etalon.get_width() and ey < etalon.get_height() \
					and gx < game.get_width() and gy < game.get_height():
				var a: Color = game.get_pixel(gx, gy)
				var b: Color = etalon.get_pixel(ex, ey)
				c = Color(absf(a.r - b.r) * 3.0, absf(a.g - b.g) * 3.0, absf(a.b - b.b) * 3.0)
			for dy in 2:
				for dx in 2:
					if x + dx < w and y + dy < h:
						diff.set_pixel(x + dx, y + dy, c)
	diff.save_png(OUT_DIR + "diff-%s.png" % key)
	print("[room-diff] %s: diff image → %sdiff-%s.png" % [key, OUT_DIR, key])
