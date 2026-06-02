class_name EraPortrait
extends RefCounted

# DS15 per-era character portraits. Replaces the P35 ERA_TREAT shader
# treatment for characters that have explicit per-era artwork. Shader
# fallback kicks in only when a canon file is absent — keeps old SVG
# avatars and Antigravity PNGs rendering through the shader path.

const ERA_TO_FILE: Dictionary = {
	"era_dawn":   {"path": "res://assets/characters/%s.svg", "pixel": false},
	"era_8bit":   {"path": "res://assets/characters/eras/%s/8bit.png", "pixel": true},
	"era_16bit":  {"path": "res://assets/characters/eras/%s/16bit.png", "pixel": true},
	"era_cd":     {"path": "res://assets/characters/eras/%s/cd.svg", "pixel": false},
	"era_online": {"path": "res://assets/characters/eras/%s/online.svg", "pixel": false},
	"era_modern": {"path": "res://assets/characters/eras/%s/streaming.svg", "pixel": false},
	"era_future": {"path": "res://assets/characters/eras/%s/future.svg", "pixel": false},
}


# Returns res://… path if a per-era portrait exists for this canon id,
# otherwise "". Caller falls back to legacy path + ERA_TREAT shader.
static func resolve_path(canon_id: String, era_id: String) -> String:
	if canon_id.is_empty():
		return ""
	var spec_v: Variant = ERA_TO_FILE.get(era_id, null)
	if spec_v == null:
		return ""
	var path: String = String((spec_v as Dictionary).get("path", "")) % canon_id
	if not ResourceLoader.exists(path):
		return ""
	return path


# Returns true when the era uses pixel art and the consumer should set
# TEXTURE_FILTER_NEAREST on the TextureRect (or its CanvasItem ancestor).
static func is_pixel_era(era_id: String) -> bool:
	var spec_v: Variant = ERA_TO_FILE.get(era_id, null)
	if spec_v == null:
		return false
	return bool((spec_v as Dictionary).get("pixel", false))


# Convenience: load the texture (or null) for a canon+era combo.
static func texture_for(canon_id: String, era_id: String) -> Texture2D:
	var path: String = resolve_path(canon_id, era_id)
	if path.is_empty():
		return null
	var res: Resource = load(path)
	return res as Texture2D
