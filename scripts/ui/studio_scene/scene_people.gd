class_name ScenePeople
extends RefCounted

# Procedural people figures for the studio scene, composed per the accepted
# concepts-pack-3 frames: a person is a FIGURE seated BEHIND the desk (head
# clearly above the monitor), never a portrait medallion on the desktop.
#
# The final painted sprite sheet (char_atlas.png) has not shipped — only its
# layout JSON and a ghost template exist in the repo. These figures follow the
# etalon shapes (round head, hair cap, coloured sweater = specialisation) and
# the canon archetype colours from the Artdir roster, so when the sheet
# arrives the visual slot swaps to an AtlasTexture without touching the scene.
#
# Geometry contract (asserted in dev builds): the head circle stays above the
# desk's monitor top — "человек ЗА столом, голова НАД монитором".

# Canon specialisation colours from the roster frame (creator orange,
# perfectionist purple, researcher teal, team green, leader blue,
# crafter yellow).
const ARCHETYPE_SWEATER: Dictionary = {
	"creator":       Color("#D87838"),
	"perfectionist": Color("#8A5AB8"),
	"researcher":    Color("#3EAE9E"),
	"team":          Color("#56A85E"),
	"leader":        Color("#4A6AB8"),
	"crafter":       Color("#D8A838"),
}

const SKIN: Color = Color("#F2CBA2")
const HAIR_DARK: Color = Color("#3A2A1E")
const HAIR_MID: Color = Color("#5A4430")
const INK: Color = Color("#2A1E14")

# Design-space sizes (renderer.s() scales them with zoom/panel). Proportions
# from zarya-v2: the figure towers over the desk, face legible across the room.
const HEAD_R: float = 19.0
const TORSO_W: float = 64.0
const TORSO_H: float = 52.0


static func archetype_for_id(emp_id: String) -> String:
	var keys: Array = ARCHETYPE_SWEATER.keys()
	return String(keys[abs(hash(emp_id)) % keys.size()])


# Draw callable for a "person" registry object. obj.anim drives the state:
#   pose: "idle" | "working" | "happy"     (default working at a desk)
#   reveal: 0..1 fade-in alpha              (cascade / hire)
#   morale: 0..100                          (low → slouch)
#   burnout: bool                           (desaturate)
#   phase: float                            (micro-life desync)
# obj.tile = the seat anchor handed out by the desk object (фурнитура-якорь).
static func draw_person(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject) -> void:
	var reveal: float = clampf(float(obj.anim.get("reveal", 1.0)), 0.0, 1.0)
	if reveal <= 0.01:
		obj.last_rect = Rect2()
		return
	var pose: String = String(obj.anim.get("pose", "working"))
	var morale: float = float(obj.anim.get("morale", 70.0))
	var burnout: bool = bool(obj.anim.get("burnout", false))
	var phase: float = float(obj.anim.get("phase", 0.0))

	var sweater: Color = ARCHETYPE_SWEATER.get(
		String(obj.anim.get("archetype", "creator")), ARCHETYPE_SWEATER["creator"])
	var skin: Color = SKIN
	var hair: Color = HAIR_DARK if abs(hash(obj.employee_id)) % 2 == 0 else HAIR_MID
	if burnout:
		sweater = _desaturate(sweater, 0.7)
		skin = _desaturate(skin, 0.4)
		hair = _desaturate(hair, 0.4)
	sweater.a = reveal
	skin.a = reveal
	hair.a = reveal

	if pose == "walking":
		_draw_walking_person(r, obj, sweater, skin, hair, reveal)
		return

	# Breathing bob — tiny, desynced per person so the room never pulses.
	var bob: float = sin(r.ambient_time * TAU / 4.0 + phase) * r.s(1.2)
	# Low morale reads as a slouch: the whole upper body sits lower.
	var slouch: float = r.s(6.0) * clampf((40.0 - morale) / 40.0, 0.0, 1.0)

	# The figure is seated: its waistline starts at chair height (handed out by
	# the desk record as base_lift), so the torso rises from behind the desk
	# top instead of drowning in the floor.
	var base: Vector2 = r.iso_point(obj.tile) - Vector2(0, r.s(float(obj.anim.get("base_lift", 0.0))))
	var torso_w: float = r.s(TORSO_W)
	var torso_h: float = r.s(TORSO_H)
	var head_r: float = r.s(HEAD_R)
	var torso_top: float = base.y - torso_h + slouch + bob
	var head_c: Vector2 = Vector2(base.x, torso_top - head_r * 0.72)

	# Torso: rounded sweater silhouette (etalon figures are flat shapes).
	var half: float = torso_w * 0.5
	var shoulder_y: float = torso_top + torso_h * 0.18
	r.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - half * 0.92, base.y),
		Vector2(base.x - half * 0.86, shoulder_y + torso_h * 0.10),
		Vector2(base.x - half * 0.55, torso_top),
		Vector2(base.x + half * 0.55, torso_top),
		Vector2(base.x + half * 0.86, shoulder_y + torso_h * 0.10),
		Vector2(base.x + half * 0.92, base.y),
	]), sweater)

	# Arms: pose-dependent. Working — forearms toward the desk; happy — up.
	var arm_c: Color = sweater.darkened(0.12)
	arm_c.a = reveal
	if pose == "happy":
		var t: float = 0.5 + 0.5 * sin(r.ambient_time * TAU / 1.2 + phase)
		var lift: float = torso_h * (0.55 + 0.15 * t)
		r.draw_line(Vector2(base.x - half * 0.8, shoulder_y),
			Vector2(base.x - half * 1.15, shoulder_y - lift), arm_c, r.s(7.0))
		r.draw_line(Vector2(base.x + half * 0.8, shoulder_y),
			Vector2(base.x + half * 1.15, shoulder_y - lift), arm_c, r.s(7.0))
	elif pose == "working":
		r.draw_line(Vector2(base.x - half * 0.8, shoulder_y),
			Vector2(base.x - half * 0.45, base.y - r.s(2.0)), arm_c, r.s(7.0))
		r.draw_line(Vector2(base.x + half * 0.8, shoulder_y),
			Vector2(base.x + half * 0.45, base.y - r.s(2.0)), arm_c, r.s(7.0))

	# Head + hair cap.
	r.draw_circle(head_c, head_r, skin)
	_draw_hair(r, head_c, head_r, hair)

	# Face: dot eyes + smile; rare blink, desynced. Glasses are a stable
	# per-person trait (etalon shows some figures with glasses).
	var blink: bool = fmod(r.ambient_time + phase, 6.0) < 0.12
	var eye_y: float = head_c.y - head_r * 0.05
	var eye_dx: float = head_r * 0.38
	var face: Color = INK
	face.a = reveal
	if blink:
		r.draw_line(Vector2(head_c.x - eye_dx - r.s(2), eye_y),
			Vector2(head_c.x - eye_dx + r.s(2), eye_y), face, r.s(1.5))
		r.draw_line(Vector2(head_c.x + eye_dx - r.s(2), eye_y),
			Vector2(head_c.x + eye_dx + r.s(2), eye_y), face, r.s(1.5))
	else:
		r.draw_circle(Vector2(head_c.x - eye_dx, eye_y), r.s(2.0), face)
		r.draw_circle(Vector2(head_c.x + eye_dx, eye_y), r.s(2.0), face)
	if abs(hash(obj.employee_id)) % 3 == 0:
		var gc: Color = INK
		gc.a = reveal * 0.9
		r.draw_arc(Vector2(head_c.x - eye_dx, eye_y), r.s(4.5), 0, TAU, 12, gc, r.s(1.3))
		r.draw_arc(Vector2(head_c.x + eye_dx, eye_y), r.s(4.5), 0, TAU, 12, gc, r.s(1.3))
		r.draw_line(Vector2(head_c.x - eye_dx + r.s(4.5), eye_y),
			Vector2(head_c.x + eye_dx - r.s(4.5), eye_y), gc, r.s(1.3))
	if not burnout:
		r.draw_arc(Vector2(head_c.x, head_c.y + head_r * 0.30), head_r * 0.32,
			0.25 * PI, 0.75 * PI, 10, face, r.s(1.6))

	# Hit-test + geometry-assert data for this frame.
	obj.last_rect = Rect2(
		Vector2(base.x - half, head_c.y - head_r),
		Vector2(torso_w, base.y - (head_c.y - head_r)))
	obj.anchors["head"] = Rect2(
		Vector2(head_c.x - head_r, head_c.y - head_r),
		Vector2(head_r * 2.0, head_r * 2.0))


# Standing figure for the door→desk walk-in: same head/torso proportions,
# plus legs that actually step. The walk_phase comes from the scene's walk
# clock so step cadence is tied to travel, not wall time.
static func _draw_walking_person(r: StudioSceneRenderer, obj: RoomRegistry.RoomObject,
		sweater: Color, skin: Color, hair: Color, reveal: float) -> void:
	var base: Vector2 = r.iso_point(obj.tile)
	var torso_w: float = r.s(TORSO_W) * 0.92
	var torso_h: float = r.s(TORSO_H)
	var head_r: float = r.s(HEAD_R)
	var leg_h: float = r.s(26.0)
	var step: float = sin(float(obj.anim.get("walk_phase", 0.0)) * TAU * 2.2)
	var leg_c: Color = Color("#4A3A2E")
	leg_c.a = reveal
	var hip: Vector2 = base + Vector2(0, -leg_h)
	r.draw_line(hip + Vector2(-torso_w * 0.18, 0),
		base + Vector2(-torso_w * 0.18 + step * r.s(7.0), 0), leg_c, r.s(7.0))
	r.draw_line(hip + Vector2(torso_w * 0.18, 0),
		base + Vector2(torso_w * 0.18 - step * r.s(7.0), 0), leg_c, r.s(7.0))
	var torso_top: float = hip.y - torso_h
	var half: float = torso_w * 0.5
	r.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - half * 0.9, hip.y),
		Vector2(base.x - half * 0.55, torso_top),
		Vector2(base.x + half * 0.55, torso_top),
		Vector2(base.x + half * 0.9, hip.y),
	]), sweater)
	var head_c: Vector2 = Vector2(base.x, torso_top - head_r * 0.72)
	r.draw_circle(head_c, head_r, skin)
	_draw_hair(r, head_c, head_r, hair)
	obj.last_rect = Rect2(Vector2(base.x - half, head_c.y - head_r),
		Vector2(torso_w, base.y - (head_c.y - head_r)))
	obj.anchors["head"] = Rect2(Vector2(head_c.x - head_r, head_c.y - head_r),
		Vector2(head_r * 2.0, head_r * 2.0))


static func _draw_hair(r: StudioSceneRenderer, head_c: Vector2, head_r: float, hair: Color) -> void:
	# Bowl cut: upper half-dome plus a short band BELOW the equator. The band
	# must extend outside the dome, otherwise the polygon self-intersects and
	# Godot's triangulation rejects it.
	var pts := PackedVector2Array()
	var steps: int = 16
	for i in steps + 1:
		var a: float = PI + PI * float(i) / float(steps)
		pts.append(head_c + Vector2(cos(a), sin(a)) * head_r * 1.04)
	pts.append(head_c + Vector2(head_r * 1.04, head_r * 0.10))
	pts.append(head_c + Vector2(-head_r * 1.04, head_r * 0.10))
	r.draw_colored_polygon(pts, hair)


static func _desaturate(c: Color, amount: float) -> Color:
	var grey: float = c.r * 0.3 + c.g * 0.59 + c.b * 0.11
	return Color(lerpf(c.r, grey, amount), lerpf(c.g, grey, amount), lerpf(c.b, grey, amount), c.a)
