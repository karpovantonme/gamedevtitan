extends Node

# Autoload "EraThemeManager". Applies the correct Godot Theme to the scene root
# whenever the in-game era changes. Setting root.theme in Godot 4 propagates
# to all Control nodes that do not override their own theme.
#
# Theme building is delegated entirely to ThemeBuilder.build_era_theme(era_id).
# The crossfade overlay (EraThemeCrossfade) runs after each theme swap to hide
# the visual snap of a Theme replacement.


signal theme_changed(era_id: String)

var _current_era_id: String = ""

# Defer theme application by one frame so root.theme is not set before the
# scene tree is fully initialised.
var _pending_era_id: String = ""
var _apply_queued: bool = false


func _ready() -> void:
	if TimeManager.has_signal("year_changed"):
		TimeManager.year_changed.connect(_on_year_changed)
	set_theme_for_era("era_dawn")


func _process(_delta: float) -> void:
	if _apply_queued:
		_apply_queued = false
		_do_apply_theme(_pending_era_id)



func set_theme_for_era(era_id: String) -> void:
	if era_id == _current_era_id:
		return
	_pending_era_id = era_id
	_apply_queued = true


func get_current_era_id() -> String:
	return _current_era_id


func _on_year_changed(_year: int) -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String = era.get("id", "era_dawn")
	if era_id != _current_era_id:
		set_theme_for_era(era_id)


func _do_apply_theme(era_id: String) -> void:
	var theme: Theme = _build_theme(era_id)
	if theme == null:
		push_warning("EraThemeManager: no theme for era_id='%s', falling back to era_dawn" % era_id)
		theme = _build_theme("era_dawn")
	if theme == null:
		push_error("EraThemeManager: era_dawn fallback also returned null — ThemeBuilder unavailable?")
		return
	if get_tree() != null and get_tree().root != null:
		get_tree().root.theme = theme
	_current_era_id = era_id
	theme_changed.emit(era_id)
	_play_crossfade()


func _play_crossfade() -> void:
	# Load by path to avoid autoload parse-order dependency on EraThemeCrossfade class_name.
	var script: GDScript = load("res://scripts/ui/era_theme_crossfade.gd")
	if script == null:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	var fade: CanvasLayer = script.new()
	fade.layer = 1000
	tree.root.add_child(fade)
	fade._begin()


func _build_theme(era_id: String) -> Theme:
	return ThemeBuilder.build_era_theme(era_id)
