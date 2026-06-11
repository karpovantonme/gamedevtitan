class_name EraAvatarTreat
extends RefCounted

# Per-era avatar treatment — wraps the ERA_TREAT shader and an aging overlay.
#
# The studio carries memory of its eras: an avatar hired in the dawn era keeps
# wearing the studio's current visual language. Faces from era_dawn look like
# sepia photographs, era_8bit faces snap to 16x16 pixels with crushed contrast,
# era_future faces glow holographic cyan. The overlay (see AgeOverlay) ages
# people in by how many eras they've outlived since they joined.
#
# Caching strategy:
#   - One ShaderMaterial per era id, shared across every avatar in that era.
#   - apply_to() is a no-op when target.material already matches the cached
#     instance, so era_theme transitions repeated apply_to passes are cheap.
#
# Stream A (P35) owns: this helper, the shader, and the wiring points. The
# AgeOverlay class (compute_level + set_aging) is built by Stream B; until it
# lands the attach_age_overlay call quietly skips, which keeps Stream A
# committable independently.

const SHADER_PATH := "res://scripts/shaders/era_avatar.gdshader"
const AGE_OVERLAY_PATH := "res://scripts/ui/age_overlay.gd"

# ERA_TREAT values — direct port of the JSX reference for the seven canonical
# era ids. See ~/Downloads/GameDevTitan Design System (13)/ui_kits/tycoon/
# AgeOverlay.jsx → ERA_TREAT. Future glow colour mirrors the JSX literal.
const ERA_TREAT_VALUES: Dictionary = {
	"era_dawn": {
		"pixel": 0.0,
		"sepia": 0.5,
		"saturate": 1.0,
		"contrast": 1.05,
		"brightness": 1.03,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_8bit": {
		"pixel": 16.0,
		"sepia": 0.0,
		"saturate": 1.5,
		"contrast": 1.4,
		"brightness": 1.0,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_16bit": {
		"pixel": 30.0,
		"sepia": 0.0,
		"saturate": 1.35,
		"contrast": 1.2,
		"brightness": 1.0,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_cd": {
		"pixel": 0.0,
		"sepia": 0.0,
		"saturate": 1.3,
		"contrast": 1.04,
		"brightness": 1.0,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_online": {
		"pixel": 0.0,
		"sepia": 0.0,
		"saturate": 1.06,
		"contrast": 1.0,
		"brightness": 1.0,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_modern": {
		"pixel": 0.0,
		"sepia": 0.0,
		"saturate": 1.2,
		"contrast": 1.0,
		"brightness": 1.03,
		"glow": Color(0, 0, 0, 0),
		"glow_strength": 0.0,
	},
	"era_future": {
		"pixel": 0.0,
		"sepia": 0.0,
		"saturate": 1.1,
		"contrast": 1.0,
		"brightness": 1.05,
		"glow": Color(0.4353, 0.898, 0.7843, 1.0),   # #6FE5C8
		"glow_strength": 0.6,
	},
}

# Lifetime-wide cache: era_id -> ShaderMaterial. Cleared only via clear_cache()
# (mostly useful for tests). Because the dictionary is `static var` it lives
# as long as the GDScript class object — one copy per runtime.
static var _material_cache: Dictionary = {}

# Cached probe for AgeOverlay availability. ResourceLoader.exists() is cheap
# but we still want one log line per session, not per avatar.
static var _age_overlay_probed: bool = false
static var _age_overlay_available: bool = false


static func material_for(era_id: String) -> ShaderMaterial:
	if _material_cache.has(era_id):
		return _material_cache[era_id]
	var values: Dictionary = ERA_TREAT_VALUES.get(era_id, ERA_TREAT_VALUES["era_dawn"])
	var shader: Shader = load(SHADER_PATH)
	if shader == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("pixel_count", float(values.get("pixel", 0.0)))
	mat.set_shader_parameter("sepia", float(values.get("sepia", 0.0)))
	mat.set_shader_parameter("saturate_amt", float(values.get("saturate", 1.0)))
	mat.set_shader_parameter("contrast_amt", float(values.get("contrast", 1.0)))
	mat.set_shader_parameter("brightness_amt", float(values.get("brightness", 1.0)))
	mat.set_shader_parameter("glow_color", values.get("glow", Color(0, 0, 0, 0)))
	mat.set_shader_parameter("glow_strength", float(values.get("glow_strength", 0.0)))
	_material_cache[era_id] = mat
	return mat


static func apply_to(target: CanvasItem, era_id: String) -> void:
	# Re-applying the same cached material is a no-op — Godot still does an
	# assignment but no shader rebuild, and avoiding it keeps the inspector
	# clean during crossfades.
	if target == null or not is_instance_valid(target):
		return
	var mat: ShaderMaterial = material_for(era_id)
	if mat == null:
		return
	if target.material == mat:
		return
	target.material = mat


static func clear_cache() -> void:
	_material_cache.clear()


# Attach (or refresh) the per-employee aging overlay on top of an avatar wrap.
# Skips silently when:
#   - emp is null
#   - emp has no hired_era_id yet (set by team_manager / hiring_manager via B)
#   - level resolves to 0 (newcomer in the current era)
#   - the AgeOverlay class isn't available yet (Stream B still in flight)
static func attach_age_overlay(parent_wrap: Control, emp, current_era_id: String, size_px: int) -> void:
	if parent_wrap == null or not is_instance_valid(parent_wrap):
		return
	if emp == null:
		return
	# Guard rail: B hasn't merged its hired_era_id field yet, treat missing as
	# unknown and skip — better no overlay than a wrong one.
	var hired_era_id: String = ""
	if "hired_era_id" in emp:
		hired_era_id = String(emp.hired_era_id)
	if hired_era_id == "":
		return
	if not _ensure_age_overlay_probe():
		return
	var overlay_script: GDScript = load(AGE_OVERLAY_PATH)
	if overlay_script == null:
		return
	# Reuse existing overlay if one is already wired in — refresh path during
	# era crossfade calls attach_age_overlay again on the same wrap.
	# has_meta guard: get_meta with a null default still logs an engine ERROR
	# for a missing key, which spammed four red lines on every boot.
	var overlay: Node = null
	if parent_wrap.has_meta("age_overlay"):
		overlay = parent_wrap.get_meta("age_overlay")
	var level: int = int(overlay_script.call("compute_level", emp, current_era_id))
	if level <= 0:
		if overlay != null and is_instance_valid(overlay):
			parent_wrap.remove_child(overlay)
			overlay.queue_free()
			parent_wrap.set_meta("age_overlay", null)
		return
	if overlay == null or not is_instance_valid(overlay):
		overlay = overlay_script.new()
		parent_wrap.add_child(overlay)
		parent_wrap.set_meta("age_overlay", overlay)
	if overlay.has_method("set_aging"):
		overlay.call("set_aging", level, size_px)


static func _ensure_age_overlay_probe() -> bool:
	if _age_overlay_probed:
		return _age_overlay_available
	_age_overlay_probed = true
	_age_overlay_available = ResourceLoader.exists(AGE_OVERLAY_PATH)
	return _age_overlay_available
