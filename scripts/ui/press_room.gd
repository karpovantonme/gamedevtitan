class_name PressRoom
extends Control

# P15-B: Press Room экран — «Пресс-комната».
# Открывается кнопкой «📰 Пресса» в HUD. Fullscreen overlay поверх main game.
# Дизайн: paper+ink, 3-колонки (publist | pub-detail | recent-reviews).
# Источник данных: data/publications.json + CriticsManager (critics в GameState).
#
# ESC / клик по scrim / повторная кнопка «Пресса» — закрывают.
#
# Деплой: phase_0_ui.gd создаёт PressRoom, добавляет add_child, затем show().
# При закрытии — dismissed.emit() → phase_0_ui убирает.

signal dismissed()

# Ширина левой колонки (список изданий).
const PUBLIST_W: int = 280
# Ширина правой колонки (последние обзоры).
const RECENT_W: int = 300
# Базовые timeline-переходы журналистов — лор-хук. Хранятся in-code.
const LORE_TRANSITIONS: Array[Dictionary] = [
	{"critic_name": "Хольгер Шмидт", "from_pub": "pub_igrotekhnika", "to_pub": "pub_mega_press", "year": 1985, "label": "Хольгер → Mega-Press"},
	{"critic_name": "Найджел Браун", "from_pub": "pub_console_gazette", "to_pub": "pub_pixel_print", "year": 1986, "label": "Найджел → Pixel & Print"},
	{"critic_name": "Григор Калинин", "from_pub": "pub_igrotekhnika", "to_pub": "pub_8bit_hero", "year": 1984, "label": "Григор → 8-Bit Hero"},
]

var _publications: Array = []
var _selected_pub_idx: int = 0
var _scrim: ColorRect
var _publist_box: VBoxContainer
var _detail_panel: PanelContainer
var _recent_panel: PanelContainer
var _timeline_axis: Control
var _roster_grid: GridContainer
var _detail_name_label: Label
var _detail_tagline_label: Label
var _detail_circulation_label: Label
var _detail_influence_label: Label
var _detail_policy_label: Label
var _recent_box: VBoxContainer
var _pub_buttons: Array[Button] = []
var _timeline_dots: Array[Control] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)
	_load_publications()
	_build_layout()
	_select_pub(0)


func _load_publications() -> void:
	var path := "res://data/publications.json"
	if not FileAccess.file_exists(path):
		push_warning("PressRoom: publications.json не найден по пути %s" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("PressRoom: не удалось открыть publications.json")
		return
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not parsed is Dictionary:
		push_warning("PressRoom: ошибка парсинга publications.json")
		return
	_publications = Array((parsed as Dictionary).get("publications", []))


func _build_layout() -> void:
	# Scrim — ink 50%, клик закрывает.
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.5)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	var scrim_btn := Button.new()
	scrim_btn.flat = true
	scrim_btn.focus_mode = Control.FOCUS_NONE
	scrim_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim_btn.pressed.connect(_dismiss)
	_scrim.add_child(scrim_btn)

	# Основная панель — не fullscreen, центрированная большая карточка.
	var panel_wrap := CenterContainer.new()
	panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel_wrap)

	var outer_panel := PanelContainer.new()
	outer_panel.theme_type_variation = "CardLg"
	outer_panel.custom_minimum_size = Vector2(1200, 700)
	outer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_wrap.add_child(outer_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	outer_panel.add_child(vbox)

	# Заголовочная строка.
	var head_hbox := HBoxContainer.new()
	vbox.add_child(head_hbox)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_hbox.add_child(title_vbox)

	var title_lbl := Label.new()
	title_lbl.theme_type_variation = "h1"
	title_lbl.text = "Пресс-комната"
	title_vbox.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.theme_type_variation = "body"
	sub_lbl.text = "Издания, критики и их обзоры твоих игр. Журналисты переходят — их симпатия к серии переходит с ними."
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_vbox.add_child(sub_lbl)

	var close_btn := Button.new()
	close_btn.text = "✕ Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_dismiss)
	head_hbox.add_child(close_btn)

	# Разделитель.
	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Три колонки.
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_4)
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(hbox)

	_build_publist_column(hbox)
	_build_detail_column(hbox)
	_build_recent_column(hbox)


func _build_publist_column(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(PUBLIST_W, 0)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	scroll.add_child(vbox)

	var section_lbl := Label.new()
	section_lbl.theme_type_variation = "xs"
	section_lbl.text = "ИЗДАНИЯ ИНДУСТРИИ"
	vbox.add_child(section_lbl)

	_publist_box = VBoxContainer.new()
	_publist_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	vbox.add_child(_publist_box)

	_pub_buttons.clear()
	for i in _publications.size():
		var pub: Dictionary = _publications[i]
		var pub_btn := _build_pub_list_item(pub, i)
		_publist_box.add_child(pub_btn)
		_pub_buttons.append(pub_btn)


func _build_pub_list_item(pub: Dictionary, idx: int) -> Button:
	var btn := Button.new()
	btn.flat = false
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(PUBLIST_W - 8, 0)
	btn.pressed.connect(_select_pub.bind(idx))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_1)

	var row1 := HBoxContainer.new()
	var nm_lbl := Label.new()
	nm_lbl.theme_type_variation = "h3"
	nm_lbl.text = String(pub.get("name", "?"))
	nm_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(nm_lbl)

	var circ := int(pub.get("circulation", 0))
	var reach_lbl := Label.new()
	reach_lbl.theme_type_variation = "mono"
	reach_lbl.text = "%dk" % (circ / 1000)
	reach_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2 if circ >= 200000 else Colors.INK_SOFT)
	row1.add_child(reach_lbl)
	vbox.add_child(row1)

	var origin_lbl := Label.new()
	origin_lbl.theme_type_variation = "small"
	origin_lbl.text = String(pub.get("origin", ""))
	vbox.add_child(origin_lbl)

	btn.add_child(vbox)
	return btn


func _build_detail_column(parent: HBoxContainer) -> void:
	_detail_panel = PanelContainer.new()
	_detail_panel.theme_type_variation = "CardLg"
	_detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_detail_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	scroll.add_child(vbox)

	# Header издания.
	var ph_hbox := HBoxContainer.new()
	vbox.add_child(ph_hbox)

	var ph_left := VBoxContainer.new()
	ph_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph_hbox.add_child(ph_left)

	_detail_name_label = Label.new()
	_detail_name_label.theme_type_variation = "h1"
	ph_left.add_child(_detail_name_label)

	_detail_tagline_label = Label.new()
	_detail_tagline_label.theme_type_variation = "body"
	_detail_tagline_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	ph_left.add_child(_detail_tagline_label)

	var ph_right := VBoxContainer.new()
	ph_right.add_theme_constant_override("separation", Spacing.SPACE_1)
	ph_hbox.add_child(ph_right)

	_detail_circulation_label = Label.new()
	_detail_circulation_label.theme_type_variation = "mono"
	_detail_circulation_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ph_right.add_child(_detail_circulation_label)

	_detail_influence_label = Label.new()
	_detail_influence_label.theme_type_variation = "small"
	_detail_influence_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ph_right.add_child(_detail_influence_label)

	var pol_sep := HSeparator.new()
	vbox.add_child(pol_sep)

	_detail_policy_label = Label.new()
	_detail_policy_label.theme_type_variation = "body"
	_detail_policy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_policy_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(_detail_policy_label)

	# Ростер критиков.
	var roster_lbl := Label.new()
	roster_lbl.theme_type_variation = "xs"
	roster_lbl.text = "ДЕЙСТВУЮЩИЕ КРИТИКИ"
	vbox.add_child(roster_lbl)

	_roster_grid = GridContainer.new()
	_roster_grid.columns = 2
	_roster_grid.add_theme_constant_override("h_separation", Spacing.SPACE_3)
	_roster_grid.add_theme_constant_override("v_separation", Spacing.SPACE_3)
	vbox.add_child(_roster_grid)

	# Timeline переходов.
	var timeline_lbl := Label.new()
	timeline_lbl.theme_type_variation = "xs"
	timeline_lbl.text = "ХРОНОЛОГИЯ ПЕРЕХОДОВ"
	vbox.add_child(timeline_lbl)

	_timeline_axis = Control.new()
	_timeline_axis.custom_minimum_size = Vector2(0, 80)
	_timeline_axis.draw.connect(_draw_timeline.bind(_timeline_axis))
	vbox.add_child(_timeline_axis)

	var timeline_note := Label.new()
	timeline_note.theme_type_variation = "small"
	timeline_note.text = "Симпатия журналиста к твоим сериям — переходит вместе с ним."
	timeline_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	timeline_note.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(timeline_note)


func _draw_timeline(canvas: Control) -> void:
	# Горизонтальная ось: текущий год ±5.
	var current_year: int = TimeManager.get_year() if TimeManager.has_method("get_year") else 1983
	var start_year: int = current_year - 4
	var end_year: int = current_year + 4
	var span: int = end_year - start_year
	var w: float = canvas.size.x
	var axis_y: float = 40.0
	var ink := Colors.INK

	# Линия оси.
	canvas.draw_line(Vector2(0, axis_y), Vector2(w, axis_y), ink, 2.0)

	# Год-метки.
	for yr_offset in range(0, span + 1, 2):
		var yr: int = start_year + yr_offset
		var x: float = (float(yr_offset) / float(span)) * w
		canvas.draw_line(Vector2(x, axis_y - 6), Vector2(x, axis_y + 6), ink, 1.5)

	# Точки переходов (лор-хуки из LORE_TRANSITIONS).
	for t in LORE_TRANSITIONS:
		var yr: int = int(t.get("year", 0))
		if yr < start_year or yr > end_year:
			continue
		var ratio: float = float(yr - start_year) / float(span)
		var x: float = ratio * w
		var dot_color := Colors.MAGENTA
		canvas.draw_circle(Vector2(x, axis_y), 7.0, dot_color)
		canvas.draw_circle(Vector2(x, axis_y), 7.0, ink)  # border via overdraw trick — just draw ring hint
		# Надпись под точкой.
		var lbl_str: String = String(t.get("label", ""))
		# Текст рисуем через Label — draw_string простой fallback.
		canvas.draw_string(
			ThemeDB.fallback_font,
			Vector2(x - 30, axis_y + 16),
			lbl_str,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
			Colors.INK_SOFT
		)


func _build_recent_column(parent: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "CardLg"
	panel.custom_minimum_size = Vector2(RECENT_W, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	parent.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	scroll.add_child(vbox)

	var section_lbl := Label.new()
	section_lbl.theme_type_variation = "xs"
	section_lbl.text = "СВЕЖИЕ ОБЗОРЫ ТВОИХ ИГР"
	vbox.add_child(section_lbl)

	_recent_box = VBoxContainer.new()
	_recent_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	vbox.add_child(_recent_box)

	_refresh_recent_reviews()


func _select_pub(idx: int) -> void:
	_selected_pub_idx = clampi(idx, 0, _publications.size() - 1)
	for i in _pub_buttons.size():
		var btn: Button = _pub_buttons[i]
		# Визуально выделяем выбранное издание.
		btn.modulate = Color.WHITE if i == _selected_pub_idx else Color(1, 1, 1, 0.7)
	_refresh_detail()


func _refresh_detail() -> void:
	if _publications.is_empty():
		return
	var pub: Dictionary = _publications[_selected_pub_idx]

	_detail_name_label.text = String(pub.get("name", "?"))
	_detail_tagline_label.text = String(pub.get("tagline", ""))
	var circ: int = int(pub.get("circulation", 0))
	_detail_circulation_label.text = "Тираж: %s" % _format_circulation(circ)
	var inf: float = float(pub.get("influence_multiplier", 1.0))
	_detail_influence_label.text = "Влияние: ×%.2f" % inf
	_detail_policy_label.text = String(pub.get("editorial_policy", ""))

	_rebuild_roster(String(pub.get("id", "")))
	if _timeline_axis != null:
		_timeline_axis.queue_redraw()


func _rebuild_roster(pub_id: String) -> void:
	for child in _roster_grid.get_children():
		child.queue_free()

	# P15-A предоставляет get_publication_id(critic_id) через _critic_state.
	CriticsManager.ensure_generated()
	var critics_here: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.get("id", ""))
		var crit_pub: String = CriticsManager.get_publication_id(cid)
		if crit_pub == pub_id:
			critics_here.append(critic)

	if critics_here.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.theme_type_variation = "small"
		empty_lbl.text = "Нет критиков в этом издании"
		empty_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
		_roster_grid.add_child(empty_lbl)
		return

	for critic in critics_here:
		_roster_grid.add_child(_build_critic_card(critic))


func _build_critic_card(critic: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(hbox)

	# Аватар-заглушка (круг с инициалом).
	var avatar := ColorRect.new()
	avatar.custom_minimum_size = Vector2(48, 48)
	avatar.color = Colors.PAPER_3
	hbox.add_child(avatar)
	# Инициал поверх аватара — Label дочерний.
	var init_lbl := Label.new()
	init_lbl.theme_type_variation = "h2"
	var crit_name: String = String(critic.get("name", "?"))
	init_lbl.text = crit_name.left(1).to_upper() if not crit_name.is_empty() else "?"
	init_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	init_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	init_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	avatar.add_child(init_lbl)

	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = crit_name
	info_vbox.add_child(name_lbl)

	var archetype_lbl := Label.new()
	archetype_lbl.theme_type_variation = "small"
	archetype_lbl.text = String(critic.get("archetype", ""))
	archetype_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	info_vbox.add_child(archetype_lbl)

	# stats row: bias avg, severity, mood.
	var bias_dict: Dictionary = critic.get("genre_bias", {})
	var bias_avg: float = 1.0
	if not bias_dict.is_empty():
		var s: float = 0.0
		for v in bias_dict.values():
			s += float(v)
		bias_avg = s / float(bias_dict.size())

	var stats_lbl := Label.new()
	stats_lbl.theme_type_variation = "mono"
	stats_lbl.text = "bias=%.2f  sev=%.2f  mood=%d" % [
		bias_avg,
		float(critic.get("severity", 1.0)),
		int(critic.get("mood", 50))
	]
	info_vbox.add_child(stats_lbl)

	# goodwill к сериям — через P15-A API.
	var cid: String = String(critic.get("id", ""))
	var gw_parts: Array[String] = []
	for fid in GameState.franchises.keys():
		var gw_val: int = CriticsManager.get_goodwill(cid, String(fid))
		if gw_val != 0:
			gw_parts.append("%s %s%d" % [fid, "+" if gw_val >= 0 else "", gw_val])
	if not gw_parts.is_empty():
		var gw_lbl := Label.new()
		gw_lbl.theme_type_variation = "small"
		gw_lbl.text = " · ".join(gw_parts)
		gw_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var is_positive: bool = gw_parts.any(func(s: String): return s.contains("+"))
		gw_lbl.add_theme_color_override("font_color", Colors.LIME_2 if is_positive else Colors.MAGENTA_2)
		info_vbox.add_child(gw_lbl)

	return card


func _refresh_recent_reviews() -> void:
	for child in _recent_box.get_children():
		child.queue_free()

	# Собираем последние рецензии через P15-A API CriticsManager.get_last_reviews().
	var all_reviews: Array[Dictionary] = []
	for critic in GameState.critics:
		var cid: String = String(critic.get("id", ""))
		var reviews: Array = CriticsManager.get_last_reviews(cid)
		for rev in reviews:
			if rev is Dictionary:
				var r: Dictionary = rev.duplicate()
				r["critic_name"] = String(critic.get("name", "?"))
				r["critic_pub"] = CriticsManager.get_publication_id(cid)
				r["game_title"] = String(r.get("project_title", r.get("game_title", "—")))
				all_reviews.append(r)

	# Сортируем по week (desc), берём последние 7.
	all_reviews.sort_custom(func(a, b): return int(a.get("week", 0)) > int(b.get("week", 0)))
	var to_show := all_reviews.slice(0, 7)

	if to_show.is_empty():
		# Показываем заглушку из released_games если есть.
		var released: Array = GameState.released_games
		for i in min(released.size(), 4):
			var rg = released[released.size() - 1 - i]
			if not rg is ReleasedGame:
				continue
			var dummy: Dictionary = {
				"game_title": rg.title,
				"score": rg.rating,
				"week": rg.week_released,
				"critic_name": "—",
				"critic_pub": "",
				"quote": "",
			}
			to_show.append(dummy)

	for rev in to_show:
		_recent_box.add_child(_build_review_card(rev))

	if to_show.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.theme_type_variation = "small"
		empty_lbl.text = "Рецензий пока нет. Выпусти первую игру."
		empty_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recent_box.add_child(empty_lbl)


func _build_review_card(rev: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	card.add_child(vbox)

	var row1 := HBoxContainer.new()
	vbox.add_child(row1)

	var game_lbl := Label.new()
	game_lbl.theme_type_variation = "h3"
	game_lbl.text = String(rev.get("game_title", "—"))
	game_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(game_lbl)

	var score: int = int(rev.get("score", 0))
	var score_lbl := Label.new()
	score_lbl.theme_type_variation = "h2"
	score_lbl.text = str(score)
	var score_color := Colors.LIME_2 if score >= 70 else (Colors.MUSTARD_2 if score >= 50 else Colors.MAGENTA_2)
	score_lbl.add_theme_color_override("font_color", score_color)
	row1.add_child(score_lbl)

	var by_lbl := Label.new()
	by_lbl.theme_type_variation = "small"
	var pub_name: String = _pub_name_for_id(String(rev.get("critic_pub", "")))
	by_lbl.text = "%s · %s" % [String(rev.get("critic_name", "—")), pub_name]
	by_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(by_lbl)

	var quote: String = String(rev.get("quote", ""))
	if not quote.is_empty():
		var quote_lbl := Label.new()
		quote_lbl.theme_type_variation = "body"
		quote_lbl.text = "«%s»" % quote
		quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		quote_lbl.add_theme_color_override("font_color", Colors.INK)
		vbox.add_child(quote_lbl)

	return card


func _pub_name_for_id(pub_id: String) -> String:
	if pub_id.is_empty():
		return ""
	for pub in _publications:
		if String(pub.get("id", "")) == pub_id:
			return String(pub.get("name", pub_id))
	return pub_id


func _format_circulation(n: int) -> String:
	if n >= 1000000:
		return "%.1f M" % (float(n) / 1000000.0)
	if n >= 1000:
		return "%d k" % (n / 1000)
	return str(n)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_dismiss()
			get_viewport().set_input_as_handled()


func _dismiss() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func():
		dismissed.emit()
		queue_free())


# Появление — pop-in.
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)
