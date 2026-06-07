extends Node

# Layer 3 "Meta" autoload — OS-level narrative hooks, WM_CLOSE interception,
# distortion shader, and periodic meta-commentary.
#
# What it does:
#   1. OS API (ethical, within finale shaping rules §9):
#      - Day of week (Time.get_datetime_dict_from_system → Russian name for Narrator)
#      - Window size (DisplayServer.window_get_size)
#      - Processor name (OS.get_processor_name)
#      - Days since last quit (GameState.last_quit_timestamp; written on WM_CLOSE)
#   2. NOTIFICATION_WM_CLOSE_REQUEST interception in Layer 3 — 3 attempts:
#      - attempt 1 → Narrator.react("meta_close_1"), window stays open
#      - attempt 2 → Narrator.react("meta_close_2"), window stays open
#      - attempt 3 → write last_quit_timestamp, save, quit
#      Outside Layer 3 — handler passes through; SaveManager autosaves normally.
#      SaveManager guard (PO decision #3): SaveManager checks FinaleManager.is_finale_active()
#      and defers to this handler in Layer 3.
#   3. clear_save double confirmation (PO decision #4) — two dialogs, Layer 3 only.
#      After the second "Yes" → SaveManager.clear_save() + play_ending(SLEEPY).
#   4. Periodic meta-commentary in LAYER_3: random reaction from
#      {meta_weekday, meta_window, meta_processor} every 2–3 minutes.
#   5. meta_returned — on session start, if in Layer 3 and last_quit_timestamp > 0
#      → Narrator.react("meta_returned").
#   6. meta_idle_30 → ENDING.TRANQUILITY when finale_idle_seconds >= 30*60.
#   7. apply_distortion_shader — attaches finale_distortion.gdshader as a
#      ColorRect overlay on the root CanvasLayer.
#
# Ethics constraints (finale shaping §9):
#   - NO files outside user://save.json.
#   - NO browser launches.
#   - NO OS notifications outside the game window.
#   - NO reading email, username, or filesystem paths.
#   - ONLY: processor name, window size, date/time, our own save.
#
# Registration: project.godot autoload entry
#   `MetaLayer="*res://scripts/finale/meta_layer.gd"`
#
# Dependencies:
#   - GameState fields: finale_layer, finale_ending, finale_idle_seconds,
#     last_quit_timestamp (added by FinaleManager).
#   - Signal: GameState.finale_layer_changed.
#   - Narrator.react(reaction_key) — scripts/finale/narrator.gd.
#   - FinaleManager.is_in_layer_3(), is_finale_active(), play_ending(int).
#   - FinaleStateConst.FinaleState.LAYER_3_META, FinaleStateConst.Ending.SLEEPY.

# === State ===

# WM_CLOSE counter — 3 attempts in Layer 3.
var _close_attempts: int = 0

# Pending flag for double-confirm clear_save.
# false → first click shows the first modal; true → second click shows the final modal.
var _clear_save_pending: bool = false

# Distortion shader state.
var _distortion_active: bool = false
var _distortion_overlay: ColorRect = null
var _distortion_canvas_layer: CanvasLayer = null
var _distortion_shader_path: String = "res://scripts/finale/shaders/finale_distortion.gdshader"

# Periodic meta-commentary timer (active only in LAYER_3).
var _meta_timer: Timer = null

# Reaction keys for periodic commentary (excludes meta_returned / meta_idle_30 — those fire on trigger).
const META_PERIODIC_KEYS: Array[String] = ["meta_weekday", "meta_window", "meta_processor"]
const META_PERIODIC_MIN_SEC: float = 120.0  # 2 min
const META_PERIODIC_MAX_SEC: float = 180.0  # 3 min

# Idle threshold for the hidden Tranquility ending.
const TRANQUILITY_IDLE_SECONDS: float = 30.0 * 60.0  # 30 minutes

# meta_returned fires only if the player was away >= 1 hour (3600 s),
# so a quick restart during a session doesn't trigger "I was waiting for you".
const META_RETURNED_MIN_GAP_SEC: int = 3600

# One-shot guards — each fires at most once per session / finale.
var _meta_returned_emitted: bool = false
var _tranquility_triggered: bool = false

# Russian weekday names for get_system_weekday — player-facing content, do not translate.
const WEEKDAY_RU: Array[String] = [
	"воскресенье", "понедельник", "вторник", "среда",
	"четверг", "пятница", "суббота"
]

# Mirror of FinaleStateConst enums — kept in sync manually with finale_state.gd.
# Runtime load bypasses parse-time class_name resolution; these local consts let
# this file parse even if finale_manager.gd has errors.
const _LAYER_3_META: int = 4              # FinaleStateConst.FinaleState.LAYER_3_META
const _ENDING_ARCHITECT: int = 0          # FinaleStateConst.Ending.ARCHITECT
const _ENDING_GREEDY: int = 1
const _ENDING_SLEEPY: int = 2
const _ENDING_BURNED: int = 3
const _ENDING_BREAKER: int = 4
const _ENDING_TRANQUILITY: int = 5

# Path for runtime load of FinaleManager (avoids parse-time class_name dependency).
const _FINALE_MANAGER_PATH: String = "res://scripts/managers/finale_manager.gd"


# === Lifecycle ===

func _ready() -> void:
	# Intercept WM_CLOSE ourselves so we can decide whether to block it (Layer 3)
	# or pass through to SaveManager autosave.
	get_tree().auto_accept_quit = false

	# Watch for layer changes — start/stop the periodic timer and check meta_returned.
	if GameState.has_signal("finale_layer_changed"):
		var sig: Signal = GameState.finale_layer_changed
		if not sig.is_connected(_on_finale_layer_changed):
			sig.connect(_on_finale_layer_changed)

	# Reality slider → distortion shader (settings_modal writes GameState.finale_reality_value).
	if GameState.has_signal("finale_reality_changed"):
		GameState.finale_reality_changed.connect(_on_reality_changed)

	# Timer for periodic meta-commentary. Activated only when entering Layer 3.
	_meta_timer = Timer.new()
	_meta_timer.one_shot = true
	_meta_timer.timeout.connect(_on_meta_timer_timeout)
	add_child(_meta_timer)

	# If the game is loaded already in Layer 3 (save migration) — activate immediately.
	if _is_layer_3_now():
		_activate_layer_3_systems()


func _process(delta: float) -> void:
	# Track idle time for the hidden Tranquility ending.
	# finale_idle_seconds is a GameState field; Narrator may also increment it
	# on reaction misses.
	if _tranquility_triggered:
		return
	if not _is_layer_3_now():
		return
	if not _has_gs_field("finale_idle_seconds"):
		return
	var idle_sec: float = float(GameState.get("finale_idle_seconds"))
	if idle_sec >= TRANQUILITY_IDLE_SECONDS:
		_trigger_tranquility()


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if not _is_layer_3_now():
		# Outside Layer 3 — let SaveManager's _notification autosave and quit.
		_quit_normally()
		return
	_handle_close_attempt()


# === Public API ===

# Returns the current day of week in Russian (for Narrator meta_weekday line).
func get_system_weekday() -> String:
	var dict: Dictionary = Time.get_datetime_dict_from_system()
	var w: int = int(dict.get("weekday", 0))  # Godot: 0 = Sunday.
	if w < 0 or w >= WEEKDAY_RU.size():
		return "сегодня"
	return WEEKDAY_RU[w]


# Returns current hour (0..23) for meta_weekday line substitution.
func get_system_hour() -> int:
	var dict: Dictionary = Time.get_datetime_dict_from_system()
	return int(dict.get("hour", 0))


# Returns current window size as Vector2i.
func get_window_size() -> Vector2i:
	return DisplayServer.window_get_size()


# Returns processor name (or fallback).
# OS.get_processor_name() is public info, permitted by shaping rules §9.
func get_processor_name() -> String:
	var pname: String = ""
	if OS.has_method("get_processor_name"):
		pname = OS.get_processor_name()
	if pname.is_empty():
		return "процессор"
	return pname


# Days since the last game quit, based on GameState.last_quit_timestamp (Unix seconds).
# Returns 0 if no data or the gap is less than a day.
func get_days_since_last_quit() -> int:
	if not _has_gs_field("last_quit_timestamp"):
		return 0
	var ts: int = int(GameState.get("last_quit_timestamp"))
	if ts <= 0:
		return 0
	var now: int = int(Time.get_unix_time_from_system())
	var delta: int = now - ts
	if delta < 86400:
		return 0
	return int(delta / 86400)


# Returns substitution values for the Narrator voice playbook (§3 substitutions).
func get_meta_substitutions() -> Dictionary:
	var size: Vector2i = get_window_size()
	return {
		"weekday": get_system_weekday(),
		"hour": get_system_hour(),
		"window_w": size.x,
		"window_h": size.y,
		"window_str": "%d×%d" % [size.x, size.y],
		"processor": get_processor_name(),
		"days_since_quit": get_days_since_last_quit(),
	}


# Initiates save erasure with mandatory double-confirm. Layer 3 only (PO decision #4).
# Does not call SaveManager.clear_save directly — shows dialogs first.
func request_clear_save() -> void:
	if not _is_layer_3_now():
		push_warning("[MetaLayer] request_clear_save outside Layer 3 — rejected")
		return
	if not _clear_save_pending:
		_clear_save_pending = true
		_show_first_clear_save_modal()
	else:
		_show_second_clear_save_modal()


# Reset the pending flag (e.g. player pressed Escape on the modal).
func cancel_clear_save() -> void:
	_clear_save_pending = false


# Attaches the distortion shader as a full-rect ColorRect on a top CanvasLayer.
# Calling again while active only updates intensity.
func apply_distortion_shader(intensity: float = 0.5) -> void:
	if _distortion_active and _distortion_overlay != null:
		_set_distortion_intensity(intensity)
		return

	var shader_res: Shader = load(_distortion_shader_path) as Shader
	if shader_res == null:
		push_warning("[MetaLayer] failed to load shader %s" % _distortion_shader_path)
		return

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader_res
	mat.set_shader_parameter("intensity", clamp(intensity, 0.0, 1.0))

	var rect: ColorRect = ColorRect.new()
	rect.name = "FinaleDistortionOverlay"
	rect.color = Color(1, 1, 1, 1)
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)

	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "FinaleDistortionLayer"
	# layer = 100 — above most UI, below debug overlay (typically 1000+).
	layer.layer = 100
	layer.add_child(rect)

	# Attach to tree root so it survives scene changes.
	get_tree().root.add_child.call_deferred(layer)

	_distortion_canvas_layer = layer
	_distortion_overlay = rect
	_distortion_active = true


# Removes the distortion shader (on Layer 3 exit or finale reset).
func remove_distortion_shader() -> void:
	if _distortion_canvas_layer != null and is_instance_valid(_distortion_canvas_layer):
		_distortion_canvas_layer.queue_free()
	_distortion_canvas_layer = null
	_distortion_overlay = null
	_distortion_active = false


# Updates distortion intensity in place (for the Reality slider from Layer 2).
func _set_distortion_intensity(intensity: float) -> void:
	if _distortion_overlay == null:
		return
	var mat: ShaderMaterial = _distortion_overlay.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("intensity", clamp(intensity, 0.0, 1.0))


# === Reality slider → distortion shader ===

# Handler for GameState.finale_reality_changed(value: float).
# value 0..100: 100 = no distortion, 0 = maximum.
func _on_reality_changed(value: float) -> void:
	var intensity: float = clampf((100.0 - value) / 100.0, 0.0, 1.0)
	if intensity > 0.01:
		apply_distortion_shader(intensity)
	else:
		remove_distortion_shader()


# === WM_CLOSE 3-attempt handler ===

func _handle_close_attempt() -> void:
	_close_attempts += 1
	if _close_attempts == 1:
		_react_safe("meta_close_1")
		# Absorb the event — auto_accept_quit is already false from _ready.
		return
	if _close_attempts == 2:
		_react_safe("meta_close_2")
		return
	# Third attempt — write timestamp, save, quit.
	if _has_gs_field("last_quit_timestamp"):
		GameState.set("last_quit_timestamp", int(Time.get_unix_time_from_system()))
	_save_via_save_manager()
	get_tree().quit()


# Normal quit — for cases outside Layer 3. Lets SaveManager autosave then quits.
func _quit_normally() -> void:
	_save_via_save_manager()
	get_tree().quit()


# Safe call to SaveManager.save_to_file — the autoload may be absent in tests.
func _save_via_save_manager() -> void:
	var sm: Node = get_tree().root.get_node_or_null("SaveManager")
	if sm == null:
		return
	if sm.has_method("save_to_file"):
		sm.call("save_to_file")


# === clear_save double confirmation ===

func _show_first_clear_save_modal() -> void:
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.title = "Стереть память?"
	dlg.dialog_text = "Это удалит сохранение. Подумай ещё раз."
	dlg.ok_button_text = "Стереть"
	dlg.cancel_button_text = "Отмена"
	dlg.confirmed.connect(_on_first_clear_save_confirmed)
	dlg.canceled.connect(cancel_clear_save)
	dlg.close_requested.connect(cancel_clear_save)
	# Auto-cleanup when the dialog closes.
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()


func _on_first_clear_save_confirmed() -> void:
	if not _is_layer_3_now():
		_clear_save_pending = false
		return
	_show_second_clear_save_modal()


func _show_second_clear_save_modal() -> void:
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.title = "Точно стереть?"
	dlg.dialog_text = "Последнее предупреждение. Сохранение исчезнет навсегда."
	dlg.ok_button_text = "Да, стереть"
	dlg.cancel_button_text = "Не надо"
	dlg.confirmed.connect(_on_clear_save_confirmed_twice)
	dlg.canceled.connect(cancel_clear_save)
	dlg.close_requested.connect(cancel_clear_save)
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()


func _on_clear_save_confirmed_twice() -> void:
	if not _is_layer_3_now():
		_clear_save_pending = false
		return
	var sm: Node = get_tree().root.get_node_or_null("SaveManager")
	if sm != null and sm.has_method("clear_save"):
		sm.call("clear_save")
	_clear_save_pending = false
	# "Erased memory" ending is not built in this pass — route to Sleepy (PO decision #4).
	_play_ending_safe("SLEEPY")


# === Periodic meta-commentary / layer change handler ===

func _on_finale_layer_changed(new_layer: int) -> void:
	if new_layer == _LAYER_3_META:
		_activate_layer_3_systems()
	else:
		_deactivate_layer_3_systems()


func _activate_layer_3_systems() -> void:
	# meta_returned — once per session, only if the player was actually away.
	if not _meta_returned_emitted:
		var ts_field_present: bool = _has_gs_field("last_quit_timestamp")
		if ts_field_present:
			var ts: int = int(GameState.get("last_quit_timestamp"))
			if ts > 0:
				var gap: int = int(Time.get_unix_time_from_system()) - ts
				if gap >= META_RETURNED_MIN_GAP_SEC:
					_react_safe("meta_returned")
					_meta_returned_emitted = true

	apply_distortion_shader(0.5)
	_schedule_next_meta_periodic()


func _deactivate_layer_3_systems() -> void:
	if _meta_timer != null and not _meta_timer.is_stopped():
		_meta_timer.stop()
	remove_distortion_shader()


func _schedule_next_meta_periodic() -> void:
	if _meta_timer == null:
		return
	var t: float = randf_range(META_PERIODIC_MIN_SEC, META_PERIODIC_MAX_SEC)
	_meta_timer.start(t)


func _on_meta_timer_timeout() -> void:
	if not _is_layer_3_now():
		return
	if META_PERIODIC_KEYS.is_empty():
		return
	var key: String = META_PERIODIC_KEYS[randi() % META_PERIODIC_KEYS.size()]
	_react_safe(key)
	_schedule_next_meta_periodic()


func _trigger_tranquility() -> void:
	if _tranquility_triggered:
		return
	_tranquility_triggered = true
	_react_safe("meta_idle_30")
	_play_ending_safe("TRANQUILITY")


# === Helpers (isolation from components that may not be loaded yet) ===

# Cached FinaleManager script — runtime load bypasses parse-time class_name resolution,
# so this file parses even if finale_manager.gd contains errors.
var _finale_manager_script: GDScript = null


func _get_finale_manager() -> GDScript:
	if _finale_manager_script != null:
		return _finale_manager_script
	var res: Resource = load(_FINALE_MANAGER_PATH)
	if res is GDScript:
		_finale_manager_script = res
	return _finale_manager_script


func _is_layer_3_now() -> bool:
	# Try FinaleManager.is_in_layer_3 first. Fall back to reading GameState.finale_layer directly.
	var fm: GDScript = _get_finale_manager()
	if fm != null and fm.has_method("is_in_layer_3"):
		return bool(fm.call("is_in_layer_3"))
	if not _has_gs_field("finale_layer"):
		return false
	return int(GameState.get("finale_layer")) == _LAYER_3_META


# Safe Narrator.react(key) call — push_warning and no-op if Narrator isn't loaded yet.
func _react_safe(key: String) -> void:
	var n: Node = get_tree().root.get_node_or_null("Narrator")
	if n == null:
		push_warning("[MetaLayer] Narrator node not found, reaction '%s' skipped" % key)
		return
	if n.has_method("react"):
		n.call("react", key)


# Safe FinaleManager.play_ending by ending name string.
func _play_ending_safe(ending_name: String) -> void:
	var fm: GDScript = _get_finale_manager()
	if fm == null:
		push_warning("[MetaLayer] FinaleManager not loaded, play_ending(%s) skipped" % ending_name)
		return
	var ending_id: int = _ending_name_to_id(ending_name)
	if fm.has_method("play_ending"):
		fm.call("play_ending", ending_id)


func _ending_name_to_id(ending_name: String) -> int:
	match ending_name:
		"ARCHITECT":   return _ENDING_ARCHITECT
		"GREEDY":      return _ENDING_GREEDY
		"SLEEPY":      return _ENDING_SLEEPY
		"BURNED":      return _ENDING_BURNED
		"BREAKER":     return _ENDING_BREAKER
		"TRANQUILITY": return _ENDING_TRANQUILITY
		_: return _ENDING_SLEEPY


# Checks whether a GameState field exists — guards against parse-ordering issues
# where meta_layer.gd is loaded before finale_manager.gd adds its fields.
func _has_gs_field(field_name: String) -> bool:
	if GameState == null:
		return false
	var props: Array = GameState.get_property_list()
	for p in props:
		if String(p.get("name", "")) == field_name:
			return true
	return false
