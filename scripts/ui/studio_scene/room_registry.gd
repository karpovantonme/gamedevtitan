class_name RoomRegistry
extends RefCounted

# Single owner of everything visible in the studio scene.
#
# Every drawable — floor decals, walls, furniture, props, people, effects —
# is one RoomObject entry in this registry. The renderer makes exactly ONE
# pass over `ordered()` per frame; nothing draws outside the registry, so
# duplicate windows, orphan shadows and "poster under poster" become
# impossible by construction rather than by review.
#
# Key invariants enforced here:
#   * One object per (type, slot): a second "window" in the same wall slot is
#     rejected with push_warning instead of silently stacking.
#   * A shadow is a FIELD of its object, drawn immediately before the object's
#     visual in the same pass. No object → no shadow. There is no shadow layer.
#   * Painter's order is deterministic: band → tile.y → tile.x → layer,
#     recomputed on every structural change, never "whatever add order was".

# Horizontal bands of the scene, back to front. Within FLOOR_OBJECTS the
# (tile.y, tile.x) sort gives correct iso overlap; the other bands hold
# geometry that never interleaves with floor objects.
enum Band {
	BACKDROP,       # dark surround, floor checker, rug, scuffs, mat
	WALLS,          # wall planes + wall-anchored decor (posters, window, shelf)
	FLOOR_OBJECTS,  # desks, plant, sofa, people — iso-sorted
	EFFECTS,        # badges, glyphs, ticks, speech bubbles — above the crowd
	ATMOSPHERE,     # vignette / grain / tone wash — always last
}


class RoomObject:
	var id: String = ""
	var type: String = ""            # "desk", "window", "person", "poster", ...
	var slot: String = ""            # uniqueness key within type ("left-wall-1")
	var band: int = Band.FLOOR_OBJECTS
	var layer: int = 0               # tie-breaker inside one tile (desk=0, person=1)
	var tile: Vector2 = Vector2.ZERO # floor anchor in tile coords (floor objects)
	var wall_uv: Vector2 = Vector2.ZERO  # anchor inside a wall quad (wall decor)
	var wall: String = ""            # "" | "left" | "right"
	var footprint: Vector2 = Vector2.ONE # tiles occupied (w, d) for geometry asserts
	# The visual. Exactly one of:
	#   draw:    Callable(renderer: Control, obj: RoomObject) — paints in the pass
	#   hosted:  real node positioned/shown by the registry owner (project
	#            poster, drop zone, steam particles). Still a registry record:
	#            position, visibility and z-band are dictated here, the node
	#            only supplies pixels. CanvasItem covers Control AND Node2D.
	var draw: Callable = Callable()
	var hosted: CanvasItem = null
	# Shadow spec drawn right before `draw`/hosted placement. Empty = no shadow.
	# {"kind": "seat_glow"|"ellipse", "color": Color, "w": float, "h": float,
	#  "offset": Vector2}  — sizes in unscaled px, renderer applies _s().
	var shadow: Dictionary = {}
	# Mutable per-object animation state (reveal alpha, sway phase, pose, ...).
	# Renderer and animators read/write here; the object stays the single owner.
	var anim: Dictionary = {}
	# Employee id for clickable people, "" otherwise. The scene's input router
	# hit-tests against `last_rect` of clickable objects — there are no Button
	# children, so no global animator can ever steal their alpha again.
	var employee_id: String = ""
	# Screen rect of the last drawn frame (filled by the renderer). Used for
	# click/hover hit-testing and for the head/desk geometry asserts.
	var last_rect: Rect2 = Rect2()
	# Optional named anchor rects in screen space from the last frame
	# ("head", "desk_top", "seat") — populated by visuals that expose geometry
	# for asserts and for anchoring badges to heads rather than tiles.
	var anchors: Dictionary = {}


var _objects: Array[RoomObject] = []
var _by_key: Dictionary = {}        # "type/slot" -> RoomObject
var _ordered_dirty: bool = true
var _ordered_cache: Array[RoomObject] = []


func add(obj: RoomObject) -> RoomObject:
	# Reject duplicates of the same (type, slot) — the class of bug this whole
	# module exists to kill. Loud in dev, harmless in release (first one wins).
	var key: String = obj.type + "/" + obj.slot
	if _by_key.has(key):
		push_warning("RoomRegistry: duplicate %s rejected (already present)" % key)
		return _by_key[key]
	if obj.id == "":
		obj.id = key
	_by_key[key] = obj
	_objects.append(obj)
	_ordered_dirty = true
	return obj


func remove(type: String, slot: String) -> void:
	var key: String = type + "/" + slot
	var obj: RoomObject = _by_key.get(key, null)
	if obj == null:
		return
	_by_key.erase(key)
	_objects.erase(obj)
	_ordered_dirty = true


func get_object(type: String, slot: String) -> RoomObject:
	return _by_key.get(type + "/" + slot, null)


func clear() -> void:
	_objects.clear()
	_by_key.clear()
	_ordered_cache.clear()
	_ordered_dirty = true


func mark_dirty() -> void:
	_ordered_dirty = true


func all_objects() -> Array[RoomObject]:
	return _objects


# Deterministic painter's order: band, then iso depth (tile.y → tile.x),
# then explicit layer for same-tile stacking (desk before the person on it).
func ordered() -> Array[RoomObject]:
	if _ordered_dirty:
		_ordered_cache = _objects.duplicate()
		_ordered_cache.sort_custom(func(a: RoomObject, b: RoomObject) -> bool:
			if a.band != b.band:
				return a.band < b.band
			if a.tile.y != b.tile.y:
				return a.tile.y < b.tile.y
			if a.tile.x != b.tile.x:
				return a.tile.x < b.tile.x
			return a.layer < b.layer)
		_ordered_dirty = false
	return _ordered_cache


# Clickable objects front-to-back, so hit-testing picks the visually topmost.
func clickables_topmost_first() -> Array[RoomObject]:
	var result: Array[RoomObject] = []
	for obj in ordered():
		if obj.employee_id != "":
			result.append(obj)
	result.reverse()
	return result
