class_name PostReleaseChoice
extends Control

# P20-A6: Экран выбора дистрибуции после релиза игры.
# Появляется поверх основного UI после завершения release_modal.
# Три карточки: «Издать самому», «Найти издателя», «Сделать DLC» (placeholder).
# Можно пропустить кнопкой «Пропустить» — игра продолжается с self_publish default.
#
# Архитектура: signal-based, не блокирующий main thread.
# phase_0_ui.gd инстанцирует и вызывает populate() + appear().
# При выборе — emit choice_made → phase_0_ui → GameState.post_release_choice_made.

signal choice_made(choice: String, params: Dictionary)

# Константы для card-данных.
const CARD_SELF := {
	"key": "self_publish",
	"title": "Издать самому",
	"desc": "[b]100%[/b] выручки нам.\nНет маркетингового буста.\nРиск: продажи зависят только от репутации.",
	"risk_label": "Риск: средний",
	"bg_color": "mustard",
}
const CARD_PUBLISHER := {
	"key": "publisher",
	"title": "Найти издателя",
	"desc": "[b]+30%[/b] маркетинговый буст.\nИздатель забирает [color=#E53D7E]40%[/color] выручки.\nВыбор из доступных изданий.",
	"risk_label": "Риск: зависимость",
	"bg_color": "blue",
}
const CARD_DLC := {
	"key": "dlc",
	"title": "Сделать DLC",
	"desc": "Расширение текущей игры.\n[color=#8E7C66]Доступно в следующем обновлении (Phase 2).[/color]",
	"risk_label": "Скоро",
	"bg_color": "disabled",
	"disabled": true,
}

var _released_game: ReleasedGame

# Refs к карточкам для hover-эффекта.
var _card_panels: Array[PanelContainer] = []

# Флаг что overlay уже закрывается — не принимаем повторный выбор.
var _closing: bool = false


func populate(released_game: ReleasedGame) -> void:
	_released_game = released_game
	_build_ui()


func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.3).set_ease(Tween.EASE_OUT)


# =============================================================================
# Построение UI
# =============================================================================

func _build_ui() -> void:
	# Убеждаемся что занимаем весь экран.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Backdrop — полупрозрачная заливка.
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := Colors.INK
	bg.a = 0.82
	backdrop.color = bg
	add_child(backdrop)

	# Клик по backdrop = Пропустить (convenience).
	backdrop.gui_input.connect(_on_backdrop_input)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP

	# Центровка панели через MarginContainer.
	var center_wrap := CenterContainer.new()
	center_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_wrap)

	# Основная панель — paper-стиль.
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 0)
	_style_panel(panel)
	center_wrap.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	_add_padding(vbox, 24)

	# Заголовок.
	var header := Label.new()
	var title_str: String = _released_game.title if _released_game != null else "игра"
	header.text = "Что делать с релизом «%s»?" % title_str
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 22)
	header.add_theme_color_override("font_color", Colors.INK)
	vbox.add_child(header)

	# Подзаголовок.
	var subtitle := Label.new()
	subtitle.text = "Выбери стратегию дистрибуции или пропусти — игра выйдет самостоятельно."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Colors.INK_SOFT)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(subtitle)

	# Разделитель.
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep)

	# Ряд карточек.
	var card_row := HBoxContainer.new()
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	card_row.add_theme_constant_override("separation", 16)
	vbox.add_child(card_row)

	var cards_data: Array = [CARD_SELF, CARD_PUBLISHER, CARD_DLC]
	for card_data in cards_data:
		var card := _build_card(card_data)
		card_row.add_child(card)
		_card_panels.append(card)

	# Разделитель.
	var sep2 := HSeparator.new()
	sep2.add_theme_color_override("color", Colors.PAPER_4)
	vbox.add_child(sep2)

	# Кнопка «Пропустить».
	var skip_btn := Button.new()
	skip_btn.text = "Пропустить, начать новый проект"
	skip_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	skip_btn.add_theme_font_size_override("font_size", 13)
	skip_btn.flat = true
	skip_btn.add_theme_color_override("font_color", Colors.INK_FAINT)
	skip_btn.add_theme_color_override("font_hover_color", Colors.INK_SOFT)
	skip_btn.pressed.connect(_on_skip_pressed)
	var skip_wrap := CenterContainer.new()
	skip_wrap.add_child(skip_btn)
	vbox.add_child(skip_wrap)

	_add_padding(vbox, 8)


func _build_card(card_data: Dictionary) -> PanelContainer:
	var is_disabled: bool = bool(card_data.get("disabled", false))
	var key: String = String(card_data.get("key", ""))

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(240, 200)
	_style_card(card, card_data, false)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	if is_disabled:
		card.modulate.a = 0.55

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	_add_padding(vbox, 16)

	# Иконка-точка (цветной SVG placeholder).
	var icon_row := CenterContainer.new()
	var icon_dot := ColorRect.new()
	icon_dot.custom_minimum_size = Vector2(40, 40)
	icon_dot.color = _card_accent_color(card_data)
	# Скруглим через StyleBoxFlat.
	var icon_style := StyleBoxFlat.new()
	icon_style.bg_color = _card_accent_color(card_data)
	icon_style.corner_radius_top_left = 20
	icon_style.corner_radius_top_right = 20
	icon_style.corner_radius_bottom_left = 20
	icon_style.corner_radius_bottom_right = 20
	icon_dot.add_theme_stylebox_override("panel", icon_style)
	# ColorRect не имеет stylebox; используем Panel вместо ColorRect для скругления.
	var icon_panel := Panel.new()
	icon_panel.custom_minimum_size = Vector2(40, 40)
	icon_panel.add_theme_stylebox_override("panel", icon_style)
	icon_row.add_child(icon_panel)
	vbox.add_child(icon_row)

	# Заголовок карточки.
	var title_lbl := Label.new()
	title_lbl.text = String(card_data.get("title", ""))
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", Colors.INK if not is_disabled else Colors.INK_FAINT)
	vbox.add_child(title_lbl)

	# Описание — RichTextLabel.
	var desc_lbl := RichTextLabel.new()
	desc_lbl.bbcode_enabled = true
	desc_lbl.text = String(card_data.get("desc", ""))
	desc_lbl.fit_content = true
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.custom_minimum_size = Vector2(0, 80)
	desc_lbl.add_theme_font_size_override("normal_font_size", 12)
	desc_lbl.add_theme_color_override("default_color", Colors.INK_SOFT)
	vbox.add_child(desc_lbl)

	# Метка риска / статуса.
	var risk_lbl := Label.new()
	risk_lbl.text = String(card_data.get("risk_label", ""))
	risk_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	risk_lbl.add_theme_font_size_override("font_size", 11)
	var risk_color := _card_accent_color(card_data)
	risk_color.a = 0.8
	risk_lbl.add_theme_color_override("font_color", risk_color)
	vbox.add_child(risk_lbl)

	_add_padding(vbox, 8)

	# Hover + click — только для enabled карточек.
	if not is_disabled:
		card.mouse_entered.connect(_on_card_hover_in.bind(card, card_data))
		card.mouse_exited.connect(_on_card_hover_out.bind(card, card_data))
		card.gui_input.connect(_on_card_input.bind(key))

	return card


func _add_padding(parent: Container, amount: int) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, amount)
	parent.add_child(spacer)


# =============================================================================
# Стили
# =============================================================================

func _style_panel(p: PanelContainer) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.set_border_width_all(2)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.shadow_color = Colors.INK
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	sb.set_content_margin_all(24)
	p.add_theme_stylebox_override("panel", sb)


func _style_card(p: PanelContainer, card_data: Dictionary, hovered: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2 if not hovered else Colors.PAPER
	sb.border_color = _card_accent_color(card_data) if hovered else Colors.PAPER_4
	sb.set_border_width_all(2)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(16)
	if hovered:
		sb.shadow_color = _card_accent_color(card_data)
		sb.shadow_size = 6
	p.add_theme_stylebox_override("panel", sb)


func _card_accent_color(card_data: Dictionary) -> Color:
	var bg: String = String(card_data.get("bg_color", "mustard"))
	match bg:
		"mustard":  return Colors.MUSTARD
		"blue":     return Colors.BLUE
		"disabled": return Colors.INK_FAINT
		_:          return Colors.MUSTARD


# =============================================================================
# Hover и выбор
# =============================================================================

func _on_card_hover_in(card: PanelContainer, card_data: Dictionary) -> void:
	if _closing:
		return
	_style_card(card, card_data, true)
	var tw := create_tween()
	tw.tween_property(card, "scale", Vector2(1.05, 1.05), 0.12).set_ease(Tween.EASE_OUT)
	card.pivot_offset = card.size / 2.0


func _on_card_hover_out(card: PanelContainer, card_data: Dictionary) -> void:
	if _closing:
		return
	_style_card(card, card_data, false)
	var tw := create_tween()
	tw.tween_property(card, "scale", Vector2(1.0, 1.0), 0.10).set_ease(Tween.EASE_IN)


func _on_card_input(event: InputEvent, key: String) -> void:
	if _closing:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_handle_choice(key)


func _on_backdrop_input(event: InputEvent) -> void:
	if _closing:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_on_skip_pressed()


# =============================================================================
# Логика выбора
# =============================================================================

func _handle_choice(key: String) -> void:
	match key:
		"self_publish":
			_on_choice_self()
		"publisher":
			_on_choice_publisher()
		"dlc":
			_on_choice_dlc()


func _on_choice_self() -> void:
	if _released_game != null:
		_released_game.distribution_choice = "self_publish"
	choice_made.emit("self_publish", {})
	_close()


func _on_choice_publisher() -> void:
	_show_publisher_selection()


func _on_choice_dlc() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "DLC"
	dialog.dialog_text = "Эта функция появится в следующем обновлении (Phase 2).\n\nPDLC-система позволит расширять выпущенную игру и продавать дополнительный контент."
	dialog.ok_button_text = "Понял"
	add_child(dialog)
	dialog.popup_centered()
	# После закрытия диалога — не закрываем сам overlay, пусть игрок выберет другое.


func _on_skip_pressed() -> void:
	if _closing:
		return
	if _released_game != null:
		_released_game.distribution_choice = "skipped"
	choice_made.emit("skipped", {})
	_close()


# =============================================================================
# Publisher selection modal
# =============================================================================

func _show_publisher_selection() -> void:
	# Берём публикации из ContentLoader.publications (Dictionary id->dict).
	var pubs_dict: Dictionary = ContentLoader.publications
	var pubs_array: Array = []
	for pub_id in pubs_dict.keys():
		var pub: Dictionary = pubs_dict[pub_id]
		pubs_array.append(pub)

	# Если публикаций нет — fallback на встроенный список.
	if pubs_array.is_empty():
		pubs_array = [
			{"id": "pub_igrotekhnika", "name": "Игротехника", "circulation": 340000, "audience_type": "хардкор"},
			{"id": "pub_mega_press",   "name": "Mega-Press",  "circulation": 520000, "audience_type": "массовая"},
		]

	var dialog := AcceptDialog.new()
	dialog.title = "Выбор издателя"
	dialog.ok_button_text = "Закрыть"
	dialog.size = Vector2(460, 320)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)

	var hint := Label.new()
	hint.text = "Издатель забирает 40% выручки, но даёт +30% маркетинговый буст."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Colors.INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	for pub in pubs_array:
		var pub_id: String = String(pub.get("id", ""))
		var pub_name: String = String(pub.get("name", "Неизвестно"))
		var circulation: int = int(pub.get("circulation", 0))

		var btn := Button.new()
		var circ_str: String = "%dk" % (circulation / 1000) if circulation >= 1000 else str(circulation)
		btn.text = "%s   (тираж %s)" % [pub_name, circ_str]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(_on_publisher_selected.bind(pub_id, dialog))
		vbox.add_child(btn)

	dialog.add_child(vbox)
	add_child(dialog)
	dialog.popup_centered()


func _on_publisher_selected(pub_id: String, dialog: AcceptDialog) -> void:
	if _closing:
		return
	if _released_game != null:
		_released_game.distribution_choice = "publisher:" + pub_id
		_released_game.revenue *= 0.6          # издатель забирает 40%
		_released_game.marketing_boost = 1.3   # +30% маркетинговый буст
	dialog.queue_free()
	choice_made.emit("publisher", {"publisher_id": pub_id})
	_close()


# =============================================================================
# Закрытие overlay
# =============================================================================

func _close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)
