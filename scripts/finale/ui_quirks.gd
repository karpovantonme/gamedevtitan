class_name UiQuirks
extends Node

# Layer 2 "UI Breakage" orchestrator — fires small quirks while the finale is
# in LAYER_2_BROKEN or LAYER_3_META state.
#
# Activated by GameState.finale_layer_changed → LAYER_2_BROKEN. Runs several
# Timers, each applying one small quirk on a random interval:
#   Q1: shift a random panel 5 px (every ~12 s).
#   Q2: random_swap two buttons via ButtonSwapManipulator (every ~40 s).
#   Q3: flash a fake money amount for 0.5 s (every ~20 s).
#   Q4: overlay a semi-transparent color drift (every ~30 s).
#   Q5: swap the tooltip text of a random Control for ~10 s (every ~25 s).
#   Q6: float a "something should be here" label for 3 s (every ~55 s).
#   Q7: auto-press a random button when Free Will < 50 (managed by settings_modal).
#
# Each quirk increments GameState.ui_manipulations_count and broke_ui_count —
# these affect choose_ending (BREAKER threshold: broke >= 5).
#
# Install: UiQuirks.ensure_installed() — idempotent self-bootstrap. Any node or
# manager can call it; subsequent calls are no-ops.

const SINGLETON_NAME := "UiQuirks"
const FINALE_THEME_PATH := "res://theme/finale.tres"

# Preload — headless mode doesn't index class_name without the editor.
const _ButtonSwapScript := preload("res://scripts/finale/button_swap_manipulator.gd")
const _FinaleStateScript := preload("res://scripts/finale/finale_state.gd")

# Quirk IDs and their [min, max] timer intervals in seconds.
var _timers: Dictionary = {}
var _intervals: Dictionary = {
	"panel_shift":    [10.0, 16.0],
	"button_swap":    [30.0, 60.0],
	"money_blink":    [16.0, 26.0],
	"bg_drift":       [22.0, 38.0],
	"tooltip_swap":   [20.0, 32.0],
	"settings_ghost": [42.0, 70.0],
}
var _original_root_theme: Theme = null
var _finale_theme_applied: bool = false
var _last_money_text: String = ""
var _ghost_tooltip_owner: Control = null
var _ghost_tooltip_original: String = ""


# Idempotent bootstrap — creates the singleton and subscribes to signals.
# Safe to call multiple times; repeated calls return the existing instance.
static func ensure_installed() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	var tree: SceneTree = loop as SceneTree
	if tree.root == null:
		return null
	var existing: Node = tree.root.get_node_or_null(SINGLETON_NAME)
	if existing != null:
		return existing
	# Load via script path to avoid referencing class_name UiQuirks inside its own body
	# (the headless parser hasn't registered the class_name yet at parse time).
	var self_script: Script = load("res://scripts/finale/ui_quirks.gd")
	var inst: Node = self_script.new()
	inst.name = SINGLETON_NAME
	tree.root.add_child(inst)
	return inst


func _ready() -> void:
	if GameState.has_signal("finale_layer_changed"):
		if not GameState.finale_layer_changed.is_connected(_on_finale_layer_changed):
			GameState.finale_layer_changed.connect(_on_finale_layer_changed)
	# If already in LAYER_2_BROKEN on load (save migration) — activate immediately.
	var cur: int = int(GameState.get("finale_layer"))
	if cur == _FinaleStateScript.FinaleState.LAYER_2_BROKEN \
			or cur == _FinaleStateScript.FinaleState.LAYER_3_META:
		_activate()


func _on_finale_layer_changed(new_layer: int) -> void:
	if new_layer == _FinaleStateScript.FinaleState.LAYER_2_BROKEN \
			or new_layer == _FinaleStateScript.FinaleState.LAYER_3_META:
		_activate()
	else:
		_deactivate()


func _activate() -> void:
	if not _timers.is_empty():
		return  # already running
	_apply_finale_theme()
	for quirk_id in _intervals.keys():
		var t := Timer.new()
		t.one_shot = false
		t.autostart = true
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var rng_range: Array = _intervals[quirk_id]
		var lo: float = float(rng_range[0])
		var hi: float = float(rng_range[1])
		t.wait_time = rng.randf_range(lo, hi)
		t.timeout.connect(_make_quirk_handler(quirk_id, lo, hi))
		add_child(t)
		_timers[quirk_id] = t


func _deactivate() -> void:
	for t in _timers.values():
		if t != null and is_instance_valid(t):
			t.stop()
			t.queue_free()
	_timers.clear()
	_restore_root_theme()
	_restore_ghost_tooltip()


# Returns a Callable that runs the quirk and re-randomizes the Timer interval.
func _make_quirk_handler(quirk_id: String, lo: float, hi: float) -> Callable:
	return func() -> void:
		_run_quirk(quirk_id)
		var t: Timer = _timers.get(quirk_id, null)
		if t != null and is_instance_valid(t):
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			t.wait_time = rng.randf_range(lo, hi)


func _run_quirk(quirk_id: String) -> void:
	match quirk_id:
		"panel_shift":     _q_panel_shift()
		"button_swap":     _q_button_swap()
		"money_blink":     _q_money_blink()
		"bg_drift":        _q_bg_drift()
		"tooltip_swap":    _q_tooltip_swap()
		"settings_ghost": _q_settings_ghost()


# === Quirk implementations ===

# Q1: shift a random visible PanelContainer 5 px on X, then restore.
func _q_panel_shift() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var panels: Array[Control] = []
	_collect_panels(hud, panels, 0, 4)
	if panels.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var p: Control = panels[rng.randi_range(0, panels.size() - 1)]
	if p.get_parent() is Container:
		return  # Container overrides position every frame — skip
	var orig: Vector2 = p.position
	var dx: float = 5.0 if rng.randf() > 0.5 else -5.0
	var tw: Tween = p.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", orig + Vector2(dx, 0), 0.25)
	tw.tween_interval(2.5)
	tw.tween_property(p, "position", orig, 0.4)
	_bump_counters()


# Q2: random button swap via ButtonSwapManipulator.
func _q_button_swap() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	_ButtonSwapScript.random_swap_in_panel(hud)
	# swap_buttons already calls _bump_counters internally.


# Q3: flash a fake money amount on the money label for 0.5 s, then restore.
# Finds by group "hud_money" first; falls back to the first Label containing "$".
func _q_money_blink() -> void:
	var money_lbl: Label = _find_money_label()
	if money_lbl == null:
		return
	if _last_money_text.is_empty():
		_last_money_text = money_lbl.text
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var fake_amount: int = rng.randi_range(0, 9999999)
	var orig_text: String = money_lbl.text
	money_lbl.text = "$%s" % str(fake_amount)
	var tw: Tween = money_lbl.create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		if is_instance_valid(money_lbl):
			money_lbl.text = orig_text)
	_bump_counters()


# Q4: overlay a semi-transparent color drift on the HUD for ~2 s.
# Uses a full-rect ColorRect rather than root.modulate so it doesn't bleed
# through CanvasLayer boundaries.
func _q_bg_drift() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var rect := ColorRect.new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var hue: float = rng.randf()
	rect.color = Color.from_hsv(hue, 0.35, 0.95, 0.12)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(rect)
	var tw: Tween = rect.create_tween()
	tw.tween_property(rect, "modulate:a", 0.0, 2.0).from(1.0)
	tw.tween_callback(func() -> void:
		if is_instance_valid(rect):
			rect.queue_free())
	_bump_counters()


# Q5: swap a random Control's tooltip with a neighbor's for ~10 s.
func _q_tooltip_swap() -> void:
	# Restore the previous swap first if it's still active.
	_restore_ghost_tooltip()
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var controls: Array[Control] = []
	_collect_controls_with_tooltip(hud, controls, 0, 5)
	if controls.size() < 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var owner_idx: int = rng.randi_range(0, controls.size() - 1)
	var donor_idx: int = rng.randi_range(0, controls.size() - 1)
	if donor_idx == owner_idx:
		donor_idx = (owner_idx + 1) % controls.size()
	_ghost_tooltip_owner = controls[owner_idx]
	_ghost_tooltip_original = _ghost_tooltip_owner.tooltip_text
	_ghost_tooltip_owner.tooltip_text = controls[donor_idx].tooltip_text
	# Restore after 10 s.
	var tw: Tween = _ghost_tooltip_owner.create_tween()
	tw.tween_interval(10.0)
	tw.tween_callback(_restore_ghost_tooltip)
	_bump_counters()


# Q6: float a "something should be here" label for 3 s.
# Placeholder for the full hook where the Settings button shows this instead of
# the menu — the full override requires a settings_modal._open() hook (deferred).
func _q_settings_ghost() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = "Здесь должно быть что-то"
	label.add_theme_color_override("font_color", Color(0.96, 0.078, 0.94, 1))
	panel.add_child(label)
	hud.add_child(panel)
	panel.position = Vector2(hud.size.x * 0.5 - 100, hud.size.y * 0.5 - 16)
	panel.modulate = Color(1, 1, 1, 0)
	var tw: Tween = panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.3)
	tw.tween_interval(2.4)
	tw.tween_property(panel, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func() -> void:
		if is_instance_valid(panel):
			panel.queue_free())
	_bump_counters()


# === Theme ===

func _apply_finale_theme() -> void:
	if _finale_theme_applied:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	if not ResourceLoader.exists(FINALE_THEME_PATH):
		return
	var finale_theme := load(FINALE_THEME_PATH) as Theme
	if finale_theme == null:
		return
	_original_root_theme = tree.root.theme
	tree.root.theme = finale_theme
	_finale_theme_applied = true


func _restore_root_theme() -> void:
	if not _finale_theme_applied:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		_finale_theme_applied = false
		return
	tree.root.theme = _original_root_theme
	_original_root_theme = null
	_finale_theme_applied = false


# === Search helpers ===

# Finds the "active HUD" — the main phase_0_ui Control. Strategy: walk root's
# children and return the first visible Control (or the first visible child of a
# non-Control root node for the main.tscn → Node wrapper pattern).
func _find_active_hud() -> Control:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	for child in tree.root.get_children():
		if child is Control and (child as Control).visible:
			return child as Control
		for sub in child.get_children():
			if sub is Control and (sub as Control).visible:
				return sub as Control
	return null


func _collect_panels(node: Node, acc: Array[Control], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is PanelContainer or child is Panel:
			if (child as Control).visible:
				acc.append(child as Control)
		if child is Node:
			_collect_panels(child, acc, depth + 1, max_depth)


func _collect_controls_with_tooltip(node: Node, acc: Array[Control], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is Control:
			var c: Control = child as Control
			if not c.tooltip_text.is_empty() and c.visible:
				acc.append(c)
		if child is Node:
			_collect_controls_with_tooltip(child, acc, depth + 1, max_depth)


func _find_money_label() -> Label:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	# Try the "hud_money" group first — nodes opt in by calling add_to_group("hud_money").
	var grp: Array = tree.get_nodes_in_group("hud_money")
	for n in grp:
		if n is Label and (n as Label).visible:
			return n as Label
	# Fallback — walk the HUD for the first visible Label containing "$".
	var hud: Control = _find_active_hud()
	if hud == null:
		return null
	return _find_label_with_dollar(hud, 0, 6)


func _find_label_with_dollar(node: Node, depth: int, max_depth: int) -> Label:
	if depth > max_depth:
		return null
	for child in node.get_children():
		if child is Label:
			var l: Label = child as Label
			if l.visible and l.text.contains("$"):
				return l
		var r: Label = _find_label_with_dollar(child, depth + 1, max_depth)
		if r != null:
			return r
	return null


func _restore_ghost_tooltip() -> void:
	if _ghost_tooltip_owner != null and is_instance_valid(_ghost_tooltip_owner):
		_ghost_tooltip_owner.tooltip_text = _ghost_tooltip_original
	_ghost_tooltip_owner = null
	_ghost_tooltip_original = ""


# Defensive set/get in case GameState fields aren't declared yet when this runs.
func _bump_counters() -> void:
	var ui_m: int = int(GameState.get("ui_manipulations_count"))
	var broke: int = int(GameState.get("broke_ui_count"))
	GameState.set("ui_manipulations_count", ui_m + 1)
	GameState.set("broke_ui_count", broke + 1)
