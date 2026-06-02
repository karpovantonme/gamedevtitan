class_name SaveSlotsModal
extends Control

# Save slots screen — shown from main menu "Сохранения" button.
#
# SaveManager supports one slot (user://save.json). This modal shows:
#   - One save entry if save exists: load / delete buttons.
#   - "Нет сохранений" message if no save.
#   - Close button + ESC to dismiss.
#
# Signals:
#   load_requested  — emitted when player chooses "Загрузить".
#   closed          — emitted when modal is dismissed without loading.

signal load_requested
signal closed

const CARD_WIDTH  := 480
const CARD_HEIGHT := 360

var _overlay: ColorRect


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_deferred("size", get_parent_area_size())
	theme = UIThemeBuilder.build_main()
	_build_layout()


func _build_layout() -> void:
	# Dim overlay behind the modal card.
	_overlay = ColorRect.new()
	_overlay.color = Color(0.0, 0.0, 0.0, 0.45)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Card.
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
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
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_8)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_9)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_9)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_theme_constant_override("separation", Spacing.SPACE_5)
	margin.add_child(vbox)

	# Title.
	var title := Label.new()
	title.text = "Сохранения"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", Spacing.FS_H2)
	title.add_theme_color_override("font_color", Colors.INK)
	vbox.add_child(title)

	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep)

	# Save slot area.
	var has_save := SaveManager.has_save()
	var has_valid := SaveManager.has_valid_save()

	if not has_save:
		_add_empty_state(vbox)
	else:
		_add_slot_row(vbox, has_valid)

	# Spacer.
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	# Close button.
	var btn_close := _make_button("Закрыть", true)
	btn_close.pressed.connect(_on_close_pressed)
	vbox.add_child(btn_close)


func _add_empty_state(parent: VBoxContainer) -> void:
	var lbl := Label.new()
	lbl.text = "Сохранений пока нет."
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(lbl)


func _add_slot_row(parent: VBoxContainer, valid: bool) -> void:
	# Slot info row.
	var slot_panel := PanelContainer.new()
	var slot_style := StyleBoxFlat.new()
	slot_style.bg_color = Colors.PAPER_3
	slot_style.border_color = Colors.PAPER_4
	slot_style.set_border_width_all(Spacing.BORDER_W)
	slot_style.corner_radius_top_left     = Spacing.R_MD
	slot_style.corner_radius_top_right    = Spacing.R_MD
	slot_style.corner_radius_bottom_left  = Spacing.R_MD
	slot_style.corner_radius_bottom_right = Spacing.R_MD
	slot_panel.add_theme_stylebox_override("panel", slot_style)
	parent.add_child(slot_panel)

	var slot_margin := MarginContainer.new()
	slot_margin.add_theme_constant_override("margin_top",    Spacing.SPACE_4)
	slot_margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_4)
	slot_margin.add_theme_constant_override("margin_left",   Spacing.SPACE_5)
	slot_margin.add_theme_constant_override("margin_right",  Spacing.SPACE_5)
	slot_panel.add_child(slot_margin)

	var slot_hbox := HBoxContainer.new()
	slot_hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	slot_margin.add_child(slot_hbox)

	var slot_label := Label.new()
	if valid:
		slot_label.text = "Сохранение"
		slot_label.add_theme_color_override("font_color", Colors.INK)
	else:
		slot_label.text = "Сохранение (несовместимая версия)"
		slot_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	slot_label.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	slot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_hbox.add_child(slot_label)

	# Action buttons — "Загрузить" active only when valid.
	var btn_load   := _make_button("Загрузить", valid)
	var btn_delete := _make_button("Удалить",   true)
	btn_load.pressed.connect(_on_load_pressed)
	btn_delete.pressed.connect(_on_delete_pressed)
	slot_hbox.add_child(btn_load)
	slot_hbox.add_child(btn_delete)

	if not valid:
		var note := Label.new()
		note.text = "Сохранение от другой версии игры — загрузить нельзя, только удалить."
		note.add_theme_font_size_override("font_size", Spacing.FS_XS)
		note.add_theme_color_override("font_color", Colors.INK_SOFT)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		parent.add_child(note)


func _make_button(label_text: String, enabled: bool) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.disabled = not enabled
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var sn := StyleBoxFlat.new()
	sn.bg_color = Colors.PAPER_2
	sn.border_color = Colors.INK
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
	sh.bg_color = Colors.PAPER_3
	sh.border_color = Colors.INK_2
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

	var sd := StyleBoxFlat.new()
	sd.bg_color = Colors.PAPER_4
	sd.border_color = Colors.INK_FAINT
	sd.set_border_width_all(Spacing.BORDER_W)
	sd.corner_radius_top_left     = Spacing.R_MD
	sd.corner_radius_top_right    = Spacing.R_MD
	sd.corner_radius_bottom_left  = Spacing.R_MD
	sd.corner_radius_bottom_right = Spacing.R_MD
	sd.shadow_size = 0
	sd.set_content_margin_all(Spacing.SPACE_4)
	btn.add_theme_stylebox_override("disabled", sd)

	btn.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	btn.add_theme_color_override("font_color",          Colors.INK)
	btn.add_theme_color_override("font_hover_color",    Colors.INK)
	btn.add_theme_color_override("font_disabled_color", Colors.INK_FAINT)

	if not enabled:
		btn.self_modulate.a = 0.45

	return btn


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_on_close_pressed()


func _on_load_pressed() -> void:
	Audio.play_sfx("click")
	load_requested.emit()
	queue_free()


func _on_delete_pressed() -> void:
	Audio.play_sfx("click")
	SaveManager.clear_save()
	# Rebuild the layout to reflect the deleted state.
	for child in get_children():
		child.queue_free()
	_build_layout()


func _on_close_pressed() -> void:
	Audio.play_sfx("click")
	closed.emit()
	queue_free()
