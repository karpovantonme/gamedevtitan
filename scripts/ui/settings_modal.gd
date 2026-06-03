class_name SettingsModal
extends ModalBase

# Settings screen.
#
# Opened from:
#   - Main menu — "Настройки" button.
#   - Pause overlay — "Настройки" button.
#
# Parameters:
#   - Music volume   (slider 0..100 -> converted to dB)
#   - SFX volume     (slider 0..100 -> converted to dB)
#
# Persistence: user://settings.json (separate from save.json).
# Schema: { "volume_music": <float 0..100>, "volume_sfx": <float 0..100>, ... }
# Audio.apply_settings() reads settings.json at startup.

signal settings_saved()
# Signals used by the finale Narrator for try_settings reactions.
signal settings_opened()
signal settings_closed()

# preload over class_name — the headless run does not re-index new class_name
# entries unless the editor is opened, so preload keeps the module compiling.
const _UiQuirksScript := preload("res://scripts/finale/ui_quirks.gd")
const _ButtonSwapScript := preload("res://scripts/finale/button_swap_manipulator.gd")
const _FinaleStateScript := preload("res://scripts/finale/finale_state.gd")

const SETTINGS_PATH: String = "user://settings.json"

const CARD_WIDTH  := 440
# Card grows in the finale layers when the "Reality options" section appears.
const CARD_HEIGHT_BASE   := 430
const CARD_HEIGHT_FINALE := 620   # +reality/freewill sliders + "close forever"

var _music_slider:  HSlider
var _sfx_slider:    HSlider
var _music_value_label: Label
var _sfx_value_label:   Label
# Cinematic-review mode selector.
var _cinematic_option: OptionButton
# "Show prologue" checkbox.
var _prologue_check: CheckBox
# "Show first-run onboarding tour" checkbox. Mirrors the inverse of
# SettingsManager.tutorial_seen — checked == will be shown on next new game.
var _tour_check: CheckBox

# Finale layer 2 UI break — these controls only exist when finale_layer is
# LAYER_2_BROKEN or above at _build_layout() time.
var _reality_slider: HSlider = null
var _freewill_slider: HSlider = null
var _close_forever_btn: Button = null
# Periodic auto-press: every N seconds while freewill < 50.
var _freewill_timer: Timer = null
# Two-step confirmation for "close forever" in LAYER_3_META.
var _close_forever_step: int = 0


func _ready() -> void:
	_attach_full_rect()
	_build_layout()
	_load_and_apply()
	# Tell the Narrator that settings was opened (try_settings hook).
	settings_opened.emit()
	# UiQuirks may not yet be installed — ensure_installed() is idempotent.
	_UiQuirksScript.ensure_installed()


func _build_layout() -> void:
	# Translucent scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.45)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)
	_install_scrim_click(scrim)

	# CenterContainer keeps the card centred.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Card.
	var card := PanelContainer.new()
	var card_h: int = CARD_HEIGHT_BASE
	if _show_finale_section():
		card_h = CARD_HEIGHT_FINALE
	card.custom_minimum_size = Vector2(CARD_WIDTH, card_h)

	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Colors.PAPER_2
	card_style.border_color = Colors.INK
	card_style.set_border_width_all(Spacing.BORDER_W)
	card_style.corner_radius_top_left     = Spacing.R_XL
	card_style.corner_radius_top_right    = Spacing.R_XL
	card_style.corner_radius_bottom_left  = Spacing.R_XL
	card_style.corner_radius_bottom_right = Spacing.R_XL
	card_style.shadow_color  = Colors.INK
	card_style.shadow_offset = Spacing.SHADOW_OFFSET_LG
	card_style.shadow_size   = 0
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_7)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_7)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_8)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_6)
	margin.add_child(vbox)

	# Title.
	var title := Label.new()
	title.text = "Настройки"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", Spacing.FS_H2)
	title.add_theme_color_override("font_color", Colors.INK)
	vbox.add_child(title)

	# Separator.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep)

	# Music volume slider.
	vbox.add_child(_make_slider_row("Громкость музыки", 80.0,
		func(val: float) -> void: _on_music_changed(val),
		func(ref_slider: HSlider, ref_label: Label) -> void:
			_music_slider = ref_slider
			_music_value_label = ref_label))

	# SFX volume slider.
	vbox.add_child(_make_slider_row("Громкость эффектов", 85.0,
		func(val: float) -> void: _on_sfx_changed(val),
		func(ref_slider: HSlider, ref_label: Label) -> void:
			_sfx_slider = ref_slider
			_sfx_value_label = ref_label))

	# Cinematic-review mode.
	vbox.add_child(_make_cinematic_row())

	# "Show prologue" toggle.
	vbox.add_child(_make_prologue_row())

	# "Show first-run tour" toggle (Weak Windows 1).
	vbox.add_child(_make_tour_row())

	# "Reality options" section (LAYER_2_BROKEN and above only).
	if _show_finale_section():
		vbox.add_child(_make_finale_section())

	# Spacer.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, Spacing.SPACE_2)
	vbox.add_child(spacer)

	# Save-and-close button.
	var btn_ok := _make_button("Сохранить и закрыть")
	btn_ok.pressed.connect(_on_ok_pressed)
	vbox.add_child(btn_ok)


func _make_slider_row(label_text: String, default_val: float,
		on_changed: Callable, out_refs: Callable) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)

	# Top row: caption + value.
	var header := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	header.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%d" % int(default_val)
	val_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	val_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.custom_minimum_size = Vector2(32, 0)
	header.add_child(val_lbl)

	row.add_child(header)

	# Slider.
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = default_val
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_ALL
	# Paper+ink slider styling.
	_style_slider(slider)
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = "%d" % int(v)
		on_changed.call(v))
	row.add_child(slider)

	# Hand the refs back to the caller.
	out_refs.call(slider, val_lbl)

	return row


func _style_slider(slider: HSlider) -> void:
	# Track — paper_3 fill with 1px INK_FAINT border. expand_margin gives the
	# visible track its ~6px vertical height.
	var track_s := StyleBoxFlat.new()
	track_s.bg_color = Colors.PAPER_3
	track_s.border_color = Colors.INK_FAINT
	track_s.set_border_width_all(1)
	track_s.corner_radius_top_left     = Spacing.R_SM
	track_s.corner_radius_top_right    = Spacing.R_SM
	track_s.corner_radius_bottom_left  = Spacing.R_SM
	track_s.corner_radius_bottom_right = Spacing.R_SM
	track_s.expand_margin_top    = 3.0
	track_s.expand_margin_bottom = 3.0
	slider.add_theme_stylebox_override("slider", track_s)

	# Fill — mustard with the same radii.
	var fill_s := StyleBoxFlat.new()
	fill_s.bg_color = Colors.MUSTARD
	fill_s.corner_radius_top_left     = Spacing.R_SM
	fill_s.corner_radius_top_right    = Spacing.R_SM
	fill_s.corner_radius_bottom_left  = Spacing.R_SM
	fill_s.corner_radius_bottom_right = Spacing.R_SM
	fill_s.expand_margin_top    = 3.0
	fill_s.expand_margin_bottom = 3.0
	slider.add_theme_stylebox_override("grabber_area", fill_s)

	# Grabber (normal) — 12x12 ink circle.
	var grabber_s := StyleBoxFlat.new()
	grabber_s.bg_color = Colors.INK
	grabber_s.corner_radius_top_left     = 6
	grabber_s.corner_radius_top_right    = 6
	grabber_s.corner_radius_bottom_left  = 6
	grabber_s.corner_radius_bottom_right = 6
	slider.add_theme_stylebox_override("grabber", grabber_s)

	# Grabber highlight (hover/focus) — slightly lighter ink.
	var grabber_hl := StyleBoxFlat.new()
	grabber_hl.bg_color = Colors.INK_2
	grabber_hl.corner_radius_top_left     = 7
	grabber_hl.corner_radius_top_right    = 7
	grabber_hl.corner_radius_bottom_left  = 7
	grabber_hl.corner_radius_bottom_right = 7
	slider.add_theme_stylebox_override("grabber_highlight", grabber_hl)

	slider.add_theme_constant_override("grabber_offset", 0)


# Cinematic-review mode selector row.
func _make_cinematic_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)

	var lbl := Label.new()
	lbl.text = "Cinematic рецензий"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	row.add_child(lbl)

	_cinematic_option = OptionButton.new()
	_cinematic_option.add_item("Всегда",       0)
	_cinematic_option.add_item("Только важные", 1)
	_cinematic_option.add_item("Выключено",    2)
	_cinematic_option.focus_mode = Control.FOCUS_NONE
	_cinematic_option.custom_minimum_size = Vector2(160, 0)
	# Paper+ink styling.
	var ob_style := StyleBoxFlat.new()
	ob_style.bg_color = Colors.PAPER_3
	ob_style.border_color = Colors.INK_FAINT
	ob_style.set_border_width_all(1)
	ob_style.corner_radius_top_left     = Spacing.R_SM
	ob_style.corner_radius_top_right    = Spacing.R_SM
	ob_style.corner_radius_bottom_left  = Spacing.R_SM
	ob_style.corner_radius_bottom_right = Spacing.R_SM
	ob_style.set_content_margin_all(Spacing.SPACE_2)
	_cinematic_option.add_theme_stylebox_override("normal", ob_style)
	row.add_child(_cinematic_option)

	return row


# "Show Prologue when starting a new game" toggle row.
func _make_prologue_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)

	var lbl := Label.new()
	lbl.text = "Показывать Prologue"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	row.add_child(lbl)

	_prologue_check = CheckBox.new()
	_prologue_check.button_pressed = true  # default true
	_prologue_check.focus_mode = Control.FOCUS_NONE
	_prologue_check.add_theme_color_override("font_color",       Colors.INK)
	_prologue_check.add_theme_color_override("font_hover_color", Colors.INK_2)
	row.add_child(_prologue_check)

	return row


# "Show first-run onboarding tour" toggle row. Mirrors the inverse of
# tutorial_seen so the player can opt out (uncheck) or replay (re-check). On
# save: unchecked → mark seen, checked → reset to unseen so the next new game
# shows the tour again.
func _make_tour_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)

	var lbl := Label.new()
	lbl.text = "Тур-знакомство при новой игре"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK)
	row.add_child(lbl)

	_tour_check = CheckBox.new()
	_tour_check.button_pressed = true  # default true; _load_and_apply syncs
	_tour_check.focus_mode = Control.FOCUS_NONE
	_tour_check.add_theme_color_override("font_color",       Colors.INK)
	_tour_check.add_theme_color_override("font_hover_color", Colors.INK_2)
	row.add_child(_tour_check)

	return row


func _make_button(label_text: String) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var sn := StyleBoxFlat.new()
	sn.bg_color = Colors.MUSTARD_TINT
	sn.border_color = Colors.MUSTARD_2
	sn.set_border_width_all(Spacing.BORDER_W)
	sn.corner_radius_top_left     = Spacing.R_MD
	sn.corner_radius_top_right    = Spacing.R_MD
	sn.corner_radius_bottom_left  = Spacing.R_MD
	sn.corner_radius_bottom_right = Spacing.R_MD
	sn.shadow_color  = Colors.INK
	sn.shadow_offset = Spacing.SHADOW_OFFSET_SM
	sn.shadow_size   = 0
	sn.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("normal", sn)

	var sh := StyleBoxFlat.new()
	sh.bg_color = Colors.MUSTARD_TINT
	sh.border_color = Colors.MUSTARD
	sh.set_border_width_all(Spacing.BORDER_W)
	sh.corner_radius_top_left     = Spacing.R_MD
	sh.corner_radius_top_right    = Spacing.R_MD
	sh.corner_radius_bottom_left  = Spacing.R_MD
	sh.corner_radius_bottom_right = Spacing.R_MD
	sh.shadow_color  = Colors.INK
	sh.shadow_offset = Vector2(3, 3)
	sh.shadow_size   = 0
	sh.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("hover", sh)

	var sp := StyleBoxFlat.new()
	sp.bg_color = Colors.MUSTARD_TINT
	sp.border_color = Colors.INK_PRESS
	sp.set_border_width_all(Spacing.BORDER_W)
	sp.corner_radius_top_left     = Spacing.R_MD
	sp.corner_radius_top_right    = Spacing.R_MD
	sp.corner_radius_bottom_left  = Spacing.R_MD
	sp.corner_radius_bottom_right = Spacing.R_MD
	sp.shadow_color  = Colors.INK
	sp.shadow_offset = Vector2.ZERO
	sp.shadow_size   = 0
	sp.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("pressed", sp)

	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	btn.add_theme_color_override("font_color", Colors.INK_2)
	btn.add_theme_color_override("font_hover_color", Colors.INK)
	btn.add_theme_color_override("font_pressed_color", Colors.INK)

	return btn


# === "Reality options" section (finale layer 2+) ===

# Show the "Reality options" right now? Visible while finale_layer is in the
# LAYER_2_BROKEN..ENDING_PLAYING range.
func _show_finale_section() -> bool:
	var layer: int = int(GameState.get("finale_layer"))
	return layer >= _FinaleStateScript.FinaleState.LAYER_2_BROKEN \
			and layer <= _FinaleStateScript.FinaleState.ENDING_PLAYING


func _make_finale_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", Spacing.SPACE_3)

	# Separator + title.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	section.add_child(sep)

	var title := Label.new()
	title.text = "Опции реальности"
	title.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	title.add_theme_color_override("font_color", Colors.INK)
	section.add_child(title)

	# "Reality" slider 0..100, default 100.
	section.add_child(_make_slider_row("Реальность", 100.0,
		func(val: float) -> void: _on_reality_changed(val),
		func(ref_slider: HSlider, _ref_label: Label) -> void:
			_reality_slider = ref_slider))

	# "Свобода воли" slider 0..100, default 100.
	section.add_child(_make_slider_row("Свобода воли", 100.0,
		func(val: float) -> void: _on_freewill_changed(val),
		func(ref_slider: HSlider, _ref_label: Label) -> void:
			_freewill_slider = ref_slider))

	# "Закрыть игру навсегда": disabled in LAYER_2_BROKEN, two-step confirm
	# in LAYER_3_META (MetaLayer.request_clear_save runs the wipe).
	_close_forever_btn = _make_close_forever_button()
	section.add_child(_close_forever_btn)

	return section


func _make_close_forever_button() -> Button:
	var btn := Button.new()
	btn.text = "Закрыть игру навсегда"
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Red warning style.
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.78, 0.18, 0.18, 1.0)
	s.border_color = Color(0.42, 0.06, 0.06, 1.0)
	s.set_border_width_all(Spacing.BORDER_W)
	s.corner_radius_top_left = Spacing.R_MD
	s.corner_radius_top_right = Spacing.R_MD
	s.corner_radius_bottom_left = Spacing.R_MD
	s.corner_radius_bottom_right = Spacing.R_MD
	s.set_content_margin_all(Spacing.SPACE_3)
	btn.add_theme_stylebox_override("normal", s)
	btn.add_theme_color_override("font_color", Color(1, 0.95, 0.92, 1))
	btn.add_theme_font_size_override("font_size", Spacing.FS_SM)
	# Below LAYER_3_META the button is informational only.
	var layer: int = int(GameState.get("finale_layer"))
	if layer < _FinaleStateScript.FinaleState.LAYER_3_META:
		btn.tooltip_text = "Это будет работать в финале."
	btn.pressed.connect(_on_close_forever_pressed)
	return btn


# === Finale-section handlers ===

func _on_reality_changed(val: float) -> void:
	_call_narrator("touched_reality")
	_bump_broke_ui()
	# Forward to the CanvasModulate shader if it is already mounted; otherwise
	# stash the value on GameState so MetaLayer can pick it up at init time.
	GameState.set("finale_reality_value", val)
	var node: Node = get_tree().root.get_node_or_null("CanvasModulate")
	if node != null:
		var mat: Variant = node.get("material") if node.has_method("get") else null
		if mat != null and mat is ShaderMaterial:
			(mat as ShaderMaterial).set_shader_parameter("reality_amount", val / 100.0)


func _on_freewill_changed(val: float) -> void:
	_call_narrator("touched_freewill")
	_bump_broke_ui()
	GameState.set("finale_freewill_value", val)
	# Below 50 — start the periodic auto-press of a random non-critical HUD
	# button. At/above 50 — stop it.
	if val < 50.0:
		_ensure_freewill_timer()
	else:
		_stop_freewill_timer()


func _ensure_freewill_timer() -> void:
	if _freewill_timer != null and is_instance_valid(_freewill_timer):
		return
	_freewill_timer = Timer.new()
	_freewill_timer.wait_time = 5.0
	_freewill_timer.one_shot = false
	_freewill_timer.autostart = true
	_freewill_timer.timeout.connect(_on_freewill_tick)
	# Attach to the UiQuirks singleton so the Timer outlives the modal.
	var quirks: Node = _UiQuirksScript.ensure_installed()
	if quirks != null:
		quirks.add_child(_freewill_timer)
	else:
		add_child(_freewill_timer)


func _stop_freewill_timer() -> void:
	if _freewill_timer != null and is_instance_valid(_freewill_timer):
		_freewill_timer.stop()
		_freewill_timer.queue_free()
	_freewill_timer = null


func _on_freewill_tick() -> void:
	# Stop if the player pushed freewill back to >= 50.
	if _freewill_slider != null and _freewill_slider.value >= 50.0:
		_stop_freewill_timer()
		return
	# Pick the active HUD and call _ButtonSwapScript.auto_press_random.
	var hud: Control = _find_hud_control()
	if hud != null:
		_ButtonSwapScript.auto_press_random(hud)


func _on_close_forever_pressed() -> void:
	var layer: int = int(GameState.get("finale_layer"))
	if layer < _FinaleStateScript.FinaleState.LAYER_3_META:
		# Placeholder before LAYER_3_META.
		_show_inline_message("Это будет работать в финале.")
		return
	# LAYER_3_META — two-step confirm, then MetaLayer.request_clear_save().
	_close_forever_step += 1
	if _close_forever_step == 1:
		_show_inline_message("Ты уверен? Это удалит save и я больше не появлюсь.")
		return
	# Second press — execute.
	var meta: Node = get_tree().root.get_node_or_null("MetaLayer")
	if meta != null and meta.has_method("request_clear_save"):
		meta.call("request_clear_save")
	else:
		_show_inline_message("MetaLayer не готов.")


# Small inline toast inside the card.
func _show_inline_message(msg: String) -> void:
	var lbl := Label.new()
	lbl.text = msg
	lbl.add_theme_color_override("font_color", Color(0.78, 0.18, 0.18, 1.0))
	lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(lbl)
	# Position over the card.
	lbl.set_anchors_preset(Control.PRESET_CENTER)
	lbl.modulate = Color(1, 1, 1, 0)
	var tw: Tween = lbl.create_tween()
	tw.tween_property(lbl, "modulate:a", 1.0, 0.2)
	tw.tween_interval(2.0)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func() -> void:
		if is_instance_valid(lbl):
			lbl.queue_free())


func _call_narrator(reaction_key: String) -> void:
	var narrator: Node = get_tree().root.get_node_or_null("Narrator")
	if narrator != null and narrator.has_method("react"):
		narrator.call("react", reaction_key)


func _bump_broke_ui() -> void:
	var v: int = int(GameState.get("broke_ui_count"))
	GameState.set("broke_ui_count", v + 1)


func _find_hud_control() -> Control:
	var root: Window = get_tree().root
	if root == null:
		return null
	for child in root.get_children():
		if child is Control and (child as Control).visible and child != self:
			return child as Control
		for sub in child.get_children():
			if sub is Control and (sub as Control).visible and sub != self:
				return sub as Control
	return null


# --- settings.json load / save ---

func _load_and_apply() -> void:
	var data: Dictionary = SettingsManager.load_settings()
	var vol_music: float = float(data.get("volume_music", 80.0))
	var vol_sfx:   float = float(data.get("volume_sfx",   85.0))
	# Set sliders (value_changed -> on_*_changed -> Audio).
	if _music_slider != null:
		_music_slider.value = vol_music
	if _sfx_slider != null:
		_sfx_slider.value = vol_sfx
	if _cinematic_option != null:
		var cin: String = String(data.get("cinematic_mode", "always"))
		match cin:
			"always":    _cinematic_option.selected = 0
			"important": _cinematic_option.selected = 1
			"off":       _cinematic_option.selected = 2
			_:           _cinematic_option.selected = 0
	if _prologue_check != null:
		_prologue_check.button_pressed = bool(data.get("show_prologue", true))
	if _tour_check != null:
		# Checkbox shows the inverse of "tutorial_seen" — checked == will be
		# shown again on a new game.
		_tour_check.button_pressed = not bool(data.get("tutorial_seen", false))


# --- Slider handlers ---

func _on_music_changed(val: float) -> void:
	Audio.set_music_volume(_pct_to_db(val))


func _on_sfx_changed(val: float) -> void:
	Audio.set_sfx_volume(_pct_to_db(val))


# Convert 0..100 to dB. 0% = silence (-80 dB), 100% = 0 dB.
func _pct_to_db(pct: float) -> float:
	if pct <= 0.0:
		return -80.0
	return linear_to_db(pct / 100.0)


# --- OK ---

func _on_ok_pressed() -> void:
	Audio.play_sfx("click")
	_save_settings()
	settings_saved.emit()
	settings_closed.emit()
	_stop_freewill_timer()
	_dismiss()


func _save_settings() -> void:
	if _music_slider == null or _sfx_slider == null:
		return
	var cin_mode: String = "always"
	if _cinematic_option != null:
		match _cinematic_option.selected:
			0: cin_mode = "always"
			1: cin_mode = "important"
			2: cin_mode = "off"
	var payload: Dictionary = {
		"volume_music":   _music_slider.value,
		"volume_sfx":     _sfx_slider.value,
		"cinematic_mode": cin_mode,
		"show_prologue":  _prologue_check.button_pressed if _prologue_check != null else true,
	}
	if _tour_check != null:
		# Checked → tour will be shown again (unseen); unchecked → mark seen.
		payload["tutorial_seen"] = not _tour_check.button_pressed
	SettingsManager.save_settings(payload)


# ESC also persists settings.
func _handle_escape() -> void:
	_save_settings()
	settings_saved.emit()
	settings_closed.emit()
	_stop_freewill_timer()
	_dismiss()


# Fade-in on appear (called from pause_overlay and main_menu).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_FAST)
