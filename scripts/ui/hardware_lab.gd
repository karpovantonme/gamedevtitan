class_name HardwareLab
extends Control

# Hardware Lab — Tier 5 endgame конструктор консолей (Проход 18 / A).
# Открывается кнопкой «⚙ Железо» в HUD при tier5_unlocked.
# Fullscreen overlay поверх основного UI.
#
# Layout (3 колонки):
#   LEFT:   8 OptionButton'ов по категориям компонентов (фильтр по эпохе).
#   CENTER: LivePreview (Sprite2D-style процедурный draw) + stats + performance bar.
#   RIGHT:  цена/себестоимость/маржа + конкурентные доли рынка + verdict аналитика + кнопка.

signal dismissed()

const _LAB_SCRIPT: String = "res://scripts/ui/hardware_lab.gd"

# Категории в порядке отображения.
const CATEGORIES: Array[String] = [
	"cpu", "ram", "gpu", "sound",
	"storage", "cartridge_format", "cooling", "video_output"
]
const CATEGORY_LABELS: Dictionary = {
	"cpu": "Процессор",
	"ram": "Память",
	"gpu": "Графика",
	"sound": "Звук",
	"storage": "Хранилище",
	"cartridge_format": "Носитель",
	"cooling": "Охлаждение",
	"video_output": "Видеовыход",
}
const CATEGORY_ICONS: Dictionary = {
	"cpu": "⚙",
	"ram": "▤",
	"gpu": "▦",
	"sound": "♪",
	"storage": "💾",
	"cartridge_format": "🎴",
	"cooling": "❄",
	"video_output": "📺",
}

# Ценовой слайдер.
const PRICE_MIN: float = 99.99
const PRICE_MAX: float = 499.99
const PRICE_DEFAULT: float = 199.99

# Состояние.
var _components_data: Dictionary = {}   # category → Array[Dict]
var _analysts_templates: Array = []
var _option_buttons: Dictionary = {}    # category → OptionButton
var _current_price: float = PRICE_DEFAULT
var _preview_draw: Control              # рисует LivePreview консоли
var _stats_labels: Dictionary = {}      # category → Label (RIGHT мини-таблица)
var _perf_label: Label
var _cost_label: Label
var _margin_label: Label
var _revenue_forecast_label: Label
var _verdict_label: Label
var _market_bars: Dictionary = {}       # name → {bar: ColorRect, pct_label: Label}
var _launch_btn: Button
var _price_label_display: Label         # текущая цена под слайдером
var _scrim: ColorRect
# Индекс последнего шаблона аналитика (для ротации).
var _last_analyst_idx: int = -1


func _ready() -> void:
	_load_data()
	_build_ui()
	_apply_defaults()
	_refresh_all()
	_build_preview()


func _load_data() -> void:
	# hardware_components.json
	var path_comp: String = "res://data/hardware_components.json"
	if FileAccess.file_exists(path_comp):
		var f := FileAccess.open(path_comp, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				_components_data = parsed.get("components", {}) as Dictionary
	# hardware_analysts.json
	var path_ana: String = "res://data/hardware_analysts.json"
	if FileAccess.file_exists(path_ana):
		var f := FileAccess.open(path_ana, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				var arr: Variant = parsed.get("templates", [])
				if typeof(arr) == TYPE_ARRAY:
					_analysts_templates = arr


func _build_ui() -> void:
	# Scrim (полупрозрачный фон).
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim = ColorRect.new()
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(0.05, 0.04, 0.03, 0.92)
	add_child(_scrim)

	# Root panel.
	var root := PanelContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb_root := StyleBoxFlat.new()
	sb_root.bg_color = Colors.PAPER
	sb_root.border_color = Colors.INK
	sb_root.set_border_width_all(2)
	sb_root.set_corner_radius_all(0)
	sb_root.content_margin_left = Spacing.SPACE_4
	sb_root.content_margin_right = Spacing.SPACE_4
	sb_root.content_margin_top = Spacing.SPACE_3
	sb_root.content_margin_bottom = Spacing.SPACE_3
	root.add_theme_stylebox_override("panel", sb_root)
	add_child(root)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	root.add_child(root_vbox)

	# Header.
	_build_header(root_vbox)

	# 3-column layout.
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", Spacing.SPACE_4)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(columns)

	_build_left_column(columns)
	_build_center_column(columns)
	_build_right_column(columns)


func _build_header(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title_vbox)

	var h1 := Label.new()
	h1.text = "Лаборатория железа"
	h1.theme_type_variation = "h1"
	title_vbox.add_child(h1)

	var sub := Label.new()
	sub.text = "Соберите TIGER PRO — собственную игровую консоль. Доступно на Tier 5."
	sub.theme_type_variation = "body"
	sub.add_theme_color_override("font_color", Colors.INK_SOFT)
	title_vbox.add_child(sub)

	# Tier badge.
	var tier_pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.INK
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(Spacing.R_MD)
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	tier_pill.add_theme_stylebox_override("panel", sb)
	tier_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tier_pill)
	var tier_lbl := Label.new()
	tier_lbl.text = "★ TIER 5"
	tier_lbl.theme_type_variation = "h3"
	tier_lbl.add_theme_color_override("font_color", Colors.MUSTARD)
	tier_pill.add_child(tier_lbl)

	# Close button.
	var close_btn := Button.new()
	close_btn.text = "✕ Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_on_close)
	row.add_child(close_btn)


func _build_left_column(parent: HBoxContainer) -> void:
	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(320, 0)
	vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	parent.add_child(vbox)

	var sec_label := Label.new()
	sec_label.text = "КОМПОНЕНТЫ"
	sec_label.theme_type_variation = "caption"
	sec_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(sec_label)

	for cat in CATEGORIES:
		_build_component_row(vbox, cat)

	# Бюджет разработки консоли.
	var budget_sep := HSeparator.new()
	vbox.add_child(budget_sep)

	var budget_row := HBoxContainer.new()
	vbox.add_child(budget_row)
	var budget_lbl := Label.new()
	budget_lbl.text = "Себестоимость:"
	budget_lbl.theme_type_variation = "body"
	budget_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	budget_row.add_child(budget_lbl)
	_cost_label = Label.new()
	_cost_label.text = "$0"
	_cost_label.theme_type_variation = "h3"
	_cost_label.add_theme_color_override("font_color", Colors.MAGENTA_2)
	budget_row.add_child(_cost_label)


func _build_component_row(parent: VBoxContainer, category: String) -> void:
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(Spacing.R_SM)
	sb.content_margin_left = Spacing.SPACE_2
	sb.content_margin_right = Spacing.SPACE_2
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	card.add_theme_stylebox_override("panel", sb)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	card.add_child(row)

	# Иконка.
	var icon_lbl := Label.new()
	icon_lbl.text = CATEGORY_ICONS.get(category, "○")
	icon_lbl.custom_minimum_size = Vector2(24, 0)
	row.add_child(icon_lbl)

	# Название категории.
	var cat_lbl := Label.new()
	cat_lbl.text = CATEGORY_LABELS.get(category, category)
	cat_lbl.theme_type_variation = "caption"
	cat_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	cat_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(cat_lbl)

	# OptionButton.
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.focus_mode = Control.FOCUS_NONE
	_fill_option_button(opt, category)
	opt.item_selected.connect(_on_component_selected.bind(category))
	row.add_child(opt)
	_option_buttons[category] = opt


func _fill_option_button(opt: OptionButton, category: String) -> void:
	opt.clear()
	var items: Array = _components_data.get(category, [])
	var cur_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	var era_order: Array[String] = GameState.TIER5_ERA_ORDER
	var cur_idx: int = era_order.find(cur_era_id)
	var first: bool = true
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var era_req: String = String(item.get("era_required", "era_dawn"))
		var req_idx: int = era_order.find(era_req)
		if req_idx > cur_idx:
			continue  # недоступно в текущую эпоху
		var perf: int = int(item.get("performance", 0))
		var cost: int = int(item.get("cost", 0))
		var label_text: String = "%s  ↑%d  $%s" % [
			item.get("name", ""),
			perf,
			_format_money(float(cost))
		]
		opt.add_item(label_text)
		opt.set_item_metadata(opt.item_count - 1, item.get("id", ""))
		if first:
			first = false


func _apply_defaults() -> void:
	# Выбираем последний (самый сильный) вариант в каждой категории как дефолт.
	for cat in CATEGORIES:
		var opt: OptionButton = _option_buttons.get(cat) as OptionButton
		if opt == null or opt.item_count == 0:
			continue
		opt.selected = opt.item_count - 1
	# Синхронизируем console_config.
	_sync_config_from_ui()


func _sync_config_from_ui() -> void:
	for cat in CATEGORIES:
		var opt: OptionButton = _option_buttons.get(cat) as OptionButton
		if opt == null or opt.item_count == 0:
			continue
		var sel: int = opt.selected
		if sel < 0:
			sel = 0
		var comp_id: Variant = opt.get_item_metadata(sel)
		if typeof(comp_id) == TYPE_STRING:
			GameState.console_config[cat] = String(comp_id)


func _on_component_selected(_idx: int, _category: String) -> void:
	_sync_config_from_ui()
	_refresh_all()
	_build_preview()


func _build_center_column(parent: HBoxContainer) -> void:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	parent.add_child(vbox)

	var sec_label := Label.new()
	sec_label.text = "ПРЕВЬЮ КОНСОЛИ"
	sec_label.theme_type_variation = "caption"
	sec_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(sec_label)

	# LivePreview box.
	var preview_card := PanelContainer.new()
	var sb_p := StyleBoxFlat.new()
	sb_p.bg_color = Color("#2A2018")
	sb_p.border_color = Colors.INK
	sb_p.set_border_width_all(2)
	sb_p.set_corner_radius_all(Spacing.R_MD)
	sb_p.content_margin_left = Spacing.SPACE_4
	sb_p.content_margin_right = Spacing.SPACE_4
	sb_p.content_margin_top = Spacing.SPACE_4
	sb_p.content_margin_bottom = Spacing.SPACE_4
	preview_card.add_theme_stylebox_override("panel", sb_p)
	preview_card.custom_minimum_size = Vector2(0, 200)
	preview_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(preview_card)

	# Имя консоли.
	var name_lbl := Label.new()
	name_lbl.text = "TIGER PRO"
	name_lbl.theme_type_variation = "h2"
	name_lbl.add_theme_color_override("font_color", Colors.MUSTARD)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_card.add_child(name_lbl)

	# DrawControl для консоли.
	_preview_draw = _make_preview_draw_control()
	preview_card.add_child(_preview_draw)

	# Компактная таблица характеристик.
	var stats_card := PanelContainer.new()
	var sb_s := StyleBoxFlat.new()
	sb_s.bg_color = Colors.PAPER_2
	sb_s.border_color = Colors.INK
	sb_s.set_border_width_all(1)
	sb_s.set_corner_radius_all(Spacing.R_SM)
	sb_s.content_margin_left = Spacing.SPACE_3
	sb_s.content_margin_right = Spacing.SPACE_3
	sb_s.content_margin_top = Spacing.SPACE_2
	sb_s.content_margin_bottom = Spacing.SPACE_2
	stats_card.add_theme_stylebox_override("panel", sb_s)
	vbox.add_child(stats_card)

	var stats_grid := GridContainer.new()
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", Spacing.SPACE_4)
	stats_grid.add_theme_constant_override("v_separation", Spacing.SPACE_1)
	stats_card.add_child(stats_grid)

	for cat in CATEGORIES:
		var lbl_k := Label.new()
		lbl_k.text = CATEGORY_LABELS.get(cat, cat)
		lbl_k.theme_type_variation = "caption"
		lbl_k.add_theme_color_override("font_color", Colors.INK_FAINT)
		stats_grid.add_child(lbl_k)
		var lbl_v := Label.new()
		lbl_v.theme_type_variation = "caption"
		lbl_v.text = "—"
		stats_grid.add_child(lbl_v)
		_stats_labels[cat] = lbl_v

	# Performance bar.
	var perf_card := PanelContainer.new()
	var sb_perf := StyleBoxFlat.new()
	sb_perf.bg_color = Colors.INK
	sb_perf.set_border_width_all(0)
	sb_perf.set_corner_radius_all(Spacing.R_SM)
	sb_perf.content_margin_left = Spacing.SPACE_3
	sb_perf.content_margin_right = Spacing.SPACE_3
	sb_perf.content_margin_top = Spacing.SPACE_2
	sb_perf.content_margin_bottom = Spacing.SPACE_2
	perf_card.add_theme_stylebox_override("panel", sb_perf)
	vbox.add_child(perf_card)

	var perf_row := HBoxContainer.new()
	perf_card.add_child(perf_row)

	var perf_lbl_key := Label.new()
	perf_lbl_key.text = "Performance points"
	perf_lbl_key.theme_type_variation = "caption"
	perf_lbl_key.add_theme_color_override("font_color", Colors.PAPER_3)
	perf_lbl_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	perf_row.add_child(perf_lbl_key)

	_perf_label = Label.new()
	_perf_label.text = "0"
	_perf_label.theme_type_variation = "h2"
	_perf_label.add_theme_color_override("font_color", Colors.LIME if Colors.get("LIME", null) != null else Color("#BCD942"))
	perf_row.add_child(_perf_label)


func _make_preview_draw_control() -> Control:
	var ctl := Control.new()
	ctl.custom_minimum_size = Vector2(180, 140)
	ctl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ctl.draw.connect(_draw_console.bind(ctl))
	return ctl


func _draw_console(ctl: Control) -> void:
	# Параметры корпуса — меняются от CPU.
	var cpu_id: String = String(GameState.console_config.get("cpu", "cpu_8bit"))
	var gpu_id: String = String(GameState.console_config.get("gpu", "gpu_tile"))
	var storage_id: String = String(GameState.console_config.get("storage", "storage_cart_4mbit"))
	var vid_id: String = String(GameState.console_config.get("video_output", "vid_rf"))

	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0

	# Корпус — шире при более мощном CPU.
	var cpu_idx: int = ["cpu_8bit", "cpu_16bit", "cpu_32bit", "cpu_64bit", "cpu_modern"].find(cpu_id)
	if cpu_idx < 0:
		cpu_idx = 0
	var body_w: float = 120.0 + float(cpu_idx) * 10.0
	var body_h: float = 70.0 + float(cpu_idx) * 5.0
	var bx: float = (w - body_w) * 0.5
	var by: float = (h - body_h) * 0.5 - 5.0

	# Корпус.
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#1B1410"), false, 2.0)

	# Верхняя полоса.
	ctl.draw_rect(Rect2(bx, by, body_w, 16.0), Color("#1B1410"))
	# Надпись TIGER PRO (через Label вместо draw_string для простоты — просто линия).
	ctl.draw_line(Vector2(bx + 10, by + 8), Vector2(bx + body_w - 10, by + 8), Color("#E5A93B"), 1.5)

	# LED — цвет от GPU.
	var led_color: Color
	match gpu_id:
		"gpu_tile":   led_color = Color("#BCD942")
		"gpu_mode7":  led_color = Color("#42D4BC")
		"gpu_custom": led_color = Color("#E53D7E")
		"gpu_3d":     led_color = Color("#E5A93B")
		_:            led_color = Color("#BCD942")
	ctl.draw_circle(Vector2(bx + 12, by + body_h - 16), 4.0, led_color)

	# Слот хранилища — форма зависит от storage.
	var slot_w: float
	var slot_h: float
	match storage_id:
		"storage_cart_4mbit", "storage_cart_16mbit":
			slot_w = 40.0; slot_h = 6.0
		"storage_cdrom":
			slot_w = 50.0; slot_h = 4.0
		"storage_dvd":
			slot_w = 55.0; slot_h = 3.0
		_:
			slot_w = 40.0; slot_h = 6.0
	var sx: float = bx + (body_w - slot_w) * 0.5
	var sy: float = by + 22.0
	ctl.draw_rect(Rect2(sx, sy, slot_w, slot_h), Color("#0E0604"))
	ctl.draw_rect(Rect2(sx, sy, slot_w, slot_h), Color("#1B1410"), false, 1.0)

	# Кнопки справа.
	ctl.draw_circle(Vector2(bx + body_w - 12, by + body_h - 16), 4.0, Color("#E53D7E"))
	ctl.draw_circle(Vector2(bx + body_w - 22, by + body_h - 16), 4.0, Color("#2A6FDB"))

	# Порты видео — толщина кабеля зависит от vid_output.
	var cable_thickness: float
	match vid_id:
		"vid_rf":        cable_thickness = 3.0
		"vid_composite": cable_thickness = 2.5
		"vid_component": cable_thickness = 2.0
		"vid_hdmi":      cable_thickness = 1.5
		_:               cable_thickness = 2.5
	# Controller-кабели.
	var port1_x: float = bx + body_w * 0.3
	var port2_x: float = bx + body_w * 0.5
	var port_y: float = by + body_h
	ctl.draw_rect(Rect2(port1_x - 6, port_y, 12, 6), Color("#1B1410"))
	ctl.draw_rect(Rect2(port2_x - 6, port_y, 12, 6), Color("#1B1410"))
	# Кабели вниз.
	ctl.draw_line(
		Vector2(port1_x, port_y + 6),
		Vector2(port1_x - 8, port_y + 22),
		Color("#1B1410"), cable_thickness
	)
	ctl.draw_line(
		Vector2(port2_x, port_y + 6),
		Vector2(port2_x + 6, port_y + 22),
		Color("#1B1410"), cable_thickness
	)


func _build_right_column(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 0)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_END
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# === Стратегия цены ===
	var price_sec := Label.new()
	price_sec.text = "СТРАТЕГИЯ ЦЕНЫ"
	price_sec.theme_type_variation = "caption"
	price_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(price_sec)

	var price_card := PanelContainer.new()
	var sb_pc := StyleBoxFlat.new()
	sb_pc.bg_color = Colors.PAPER_2
	sb_pc.border_color = Colors.INK
	sb_pc.set_border_width_all(1)
	sb_pc.set_corner_radius_all(Spacing.R_SM)
	sb_pc.content_margin_left = Spacing.SPACE_3
	sb_pc.content_margin_right = Spacing.SPACE_3
	sb_pc.content_margin_top = Spacing.SPACE_2
	sb_pc.content_margin_bottom = Spacing.SPACE_2
	price_card.add_theme_stylebox_override("panel", sb_pc)
	vbox.add_child(price_card)

	var price_vbox := VBoxContainer.new()
	price_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	price_card.add_child(price_vbox)

	# Слайдер цены.
	var slider_row := HBoxContainer.new()
	price_vbox.add_child(slider_row)
	var slider_lbl := Label.new()
	slider_lbl.text = "Цена:"
	slider_lbl.theme_type_variation = "body"
	slider_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_row.add_child(slider_lbl)
	_price_label_display = Label.new()
	_price_label_display.text = "$%.2f" % PRICE_DEFAULT
	_price_label_display.theme_type_variation = "h3"
	slider_row.add_child(_price_label_display)

	var slider := HSlider.new()
	slider.min_value = PRICE_MIN
	slider.max_value = PRICE_MAX
	slider.step = 5.0
	slider.value = PRICE_DEFAULT
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_on_price_changed)
	price_vbox.add_child(slider)

	# Строки расчёта.
	_margin_label = _add_price_row(price_vbox, "Маржа:", "—", Colors.LIME if Colors.get("LIME", null) != null else Color("#BCD942"))
	_revenue_forecast_label = _add_price_row(price_vbox, "Прогноз выручки/год:", "—", Colors.MUSTARD)

	# === Конкуренция ===
	var mkt_sec := Label.new()
	mkt_sec.text = "КОНКУРЕНЦИЯ"
	mkt_sec.theme_type_variation = "caption"
	mkt_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(mkt_sec)

	var mkt_card := PanelContainer.new()
	var sb_mc := StyleBoxFlat.new()
	sb_mc.bg_color = Colors.PAPER_2
	sb_mc.border_color = Colors.INK
	sb_mc.set_border_width_all(1)
	sb_mc.set_corner_radius_all(Spacing.R_SM)
	sb_mc.content_margin_left = Spacing.SPACE_3
	sb_mc.content_margin_right = Spacing.SPACE_3
	sb_mc.content_margin_top = Spacing.SPACE_2
	sb_mc.content_margin_bottom = Spacing.SPACE_2
	mkt_card.add_theme_stylebox_override("panel", sb_mc)
	vbox.add_child(mkt_card)

	var mkt_vbox := VBoxContainer.new()
	mkt_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	mkt_card.add_child(mkt_vbox)

	_build_market_bar(mkt_vbox, "snes_pro",  "SNES Pro",  Color("#2A6FDB"), Colors.INK)
	_build_market_bar(mkt_vbox, "genesis_ii","Genesis II", Color("#E53D7E"), Colors.INK)
	_build_market_bar(mkt_vbox, "tiger_pro", "TIGER PRO", Colors.MUSTARD,   Colors.MUSTARD)

	# === Verdict аналитиков ===
	var verdict_sec := Label.new()
	verdict_sec.text = "ПРОГНОЗ АНАЛИТИКОВ"
	verdict_sec.theme_type_variation = "caption"
	verdict_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(verdict_sec)

	var verdict_card := PanelContainer.new()
	var sb_vc := StyleBoxFlat.new()
	sb_vc.bg_color = Colors.PAPER_2
	sb_vc.border_color = Colors.INK
	sb_vc.set_border_width_all(1)
	sb_vc.set_corner_radius_all(Spacing.R_SM)
	sb_vc.content_margin_left = Spacing.SPACE_3
	sb_vc.content_margin_right = Spacing.SPACE_3
	sb_vc.content_margin_top = Spacing.SPACE_2
	sb_vc.content_margin_bottom = Spacing.SPACE_2
	verdict_card.add_theme_stylebox_override("panel", sb_vc)
	vbox.add_child(verdict_card)

	_verdict_label = Label.new()
	_verdict_label.theme_type_variation = "body"
	_verdict_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_verdict_label.text = "Настройте конфигурацию, чтобы получить прогноз."
	verdict_card.add_child(_verdict_label)

	# === Кнопка запуска ===
	_launch_btn = Button.new()
	_launch_btn.text = "⚙ Запустить производство"
	_launch_btn.tooltip_text = "Запустить консоль в производство. Необратимо!"
	_launch_btn.focus_mode = Control.FOCUS_NONE
	_launch_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_launch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_launch_btn.pressed.connect(_on_launch_pressed)
	if GameState.console_in_production:
		_launch_btn.text = "✓ Производство запущено"
		_launch_btn.disabled = true
	vbox.add_child(_launch_btn)


func _add_price_row(parent: VBoxContainer, label: String, value: String, val_color: Color) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label
	lbl.theme_type_variation = "body"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var val_lbl := Label.new()
	val_lbl.text = value
	val_lbl.theme_type_variation = "h3"
	val_lbl.add_theme_color_override("font_color", val_color)
	row.add_child(val_lbl)
	return val_lbl


func _build_market_bar(parent: VBoxContainer, key: String, label: String, bar_color: Color, pct_color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	parent.add_child(row)

	var name_lbl := Label.new()
	name_lbl.text = label
	name_lbl.theme_type_variation = "caption"
	name_lbl.add_theme_color_override("font_color", pct_color)
	name_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(name_lbl)

	var bar_bg := PanelContainer.new()
	bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Colors.PAPER_3
	sb_bg.set_border_width_all(1)
	sb_bg.border_color = Colors.INK
	sb_bg.set_corner_radius_all(4)
	bar_bg.add_theme_stylebox_override("panel", sb_bg)
	bar_bg.custom_minimum_size = Vector2(0, 12)
	row.add_child(bar_bg)

	var bar_fill := ColorRect.new()
	bar_fill.color = bar_color
	bar_fill.anchor_left = 0.0
	bar_fill.anchor_right = 0.0
	bar_fill.anchor_top = 0.0
	bar_fill.anchor_bottom = 1.0
	bar_fill.offset_right = 0.0
	bar_fill.offset_top = 0.0
	bar_fill.offset_bottom = 0.0
	bar_bg.add_child(bar_fill)

	var pct_lbl := Label.new()
	pct_lbl.text = "0%"
	pct_lbl.theme_type_variation = "caption"
	pct_lbl.add_theme_color_override("font_color", pct_color)
	pct_lbl.custom_minimum_size = Vector2(36, 0)
	pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct_lbl)

	_market_bars[key] = {"bar": bar_fill, "pct": pct_lbl, "bar_bg": bar_bg}


func _on_price_changed(value: float) -> void:
	_current_price = value
	if _price_label_display != null:
		_price_label_display.text = "$%.2f" % value
	_refresh_economics()
	_refresh_verdict()


func _on_component_selected_wrapper(_idx: int, _cat: String) -> void:
	_on_component_selected(_idx, _cat)


func _refresh_all() -> void:
	_refresh_stats_labels()
	_refresh_performance()
	_refresh_economics()
	_refresh_market_bars()
	_refresh_verdict()


func _refresh_stats_labels() -> void:
	for cat in CATEGORIES:
		var val_lbl: Label = _stats_labels.get(cat) as Label
		if val_lbl == null:
			continue
		var chosen_id: String = String(GameState.console_config.get(cat, ""))
		var items: Array = _components_data.get(cat, [])
		for item in items:
			if String(item.get("id", "")) == chosen_id:
				val_lbl.text = String(item.get("name", "—"))
				break


func _refresh_performance() -> void:
	var total: int = GameState._compute_console_performance()
	if _perf_label != null:
		_perf_label.text = str(total)
	if _cost_label != null:
		_cost_label.text = "$%s" % _format_money(GameState.compute_console_cost())


func _refresh_economics() -> void:
	var cost: float = GameState.compute_console_cost()
	var margin: float = _current_price - cost
	var margin_pct: float = 0.0
	if _current_price > 0.0:
		margin_pct = (margin / _current_price) * 100.0
	# Прогноз продаж: performance × marketing × некоторый множитель.
	var total_perf: int = GameState._compute_console_performance()
	var marketing_factor: float = 0.5 + (GameState.reputation / 100.0)
	var estimated_units: float = float(total_perf) * marketing_factor * 200000.0
	var revenue_forecast: float = estimated_units * _current_price
	if _margin_label != null:
		var col := Color("#BCD942") if margin >= 0 else Colors.MAGENTA_2
		_margin_label.add_theme_color_override("font_color", col)
		_margin_label.text = "$%s (%.0f%%)" % [_format_money(margin), margin_pct]
	if _revenue_forecast_label != null:
		_revenue_forecast_label.text = "$%s" % _format_money(revenue_forecast)


func _refresh_market_bars() -> void:
	for key in _market_bars.keys():
		var entry: Dictionary = _market_bars[key] as Dictionary
		var bar_fill: ColorRect = entry.get("bar") as ColorRect
		var pct_lbl: Label = entry.get("pct") as Label
		var bar_bg: PanelContainer = entry.get("bar_bg") as PanelContainer
		var share: float = float(GameState.market_share.get(key, 0.0))
		if pct_lbl != null:
			pct_lbl.text = "%.0f%%" % share
		if bar_fill != null and bar_bg != null:
			# Ждём один кадр, чтобы bar_bg получил size — используем anchor.
			bar_fill.anchor_right = clampf(share / 100.0, 0.0, 1.0)
			bar_fill.offset_right = 0.0


func _refresh_verdict() -> void:
	if _verdict_label == null or _analysts_templates.is_empty():
		return
	if GameState.console_config.is_empty():
		return
	# Ротация шаблона.
	_last_analyst_idx = (_last_analyst_idx + 1) % _analysts_templates.size()
	var template: Dictionary = _analysts_templates[_last_analyst_idx] as Dictionary
	var text: String = String(template.get("text", ""))
	# Заполняем плейсхолдеры.
	var total_perf: int = GameState._compute_console_performance()
	var perf_label: String = _performance_label(total_perf)
	var cost: float = GameState.compute_console_cost()
	var margin: float = _current_price - cost
	var margin_pct: float = 0.0
	if _current_price > 0.0:
		margin_pct = (margin / _current_price) * 100.0
	var market_share_est: float = float(total_perf) * (0.3 + GameState.reputation / 100.0 * 0.7)
	market_share_est = clampf(market_share_est, 1.0, 35.0)
	text = text.replace("{console_name}", "TIGER PRO")
	text = text.replace("{performance_label}", perf_label)
	text = text.replace("{price}", _format_money(_current_price))
	text = text.replace("{cost}", _format_money(cost))
	text = text.replace("{margin_pct}", "%.0f" % margin_pct)
	text = text.replace("{market_share_estimate}", "%.0f" % market_share_est)
	_verdict_label.text = text


func _performance_label(perf: int) -> String:
	if perf <= 5:   return "слабой"
	if perf <= 10:  return "базовой"
	if perf <= 15:  return "хорошей"
	if perf <= 20:  return "высокой"
	return "максимальной"


func _build_preview() -> void:
	if _preview_draw != null and is_instance_valid(_preview_draw):
		_preview_draw.queue_redraw()


func _on_launch_pressed() -> void:
	if GameState.console_in_production:
		return
	if GameState.console_config.is_empty():
		return
	GameState.console_in_production = true
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "hardware_lab_launched",
		"config": GameState.console_config.duplicate(),
		"price": _current_price,
	})
	# P19-B Разрыв 3: эмит сигнала для будущих слушателей (Press Room, CriticsManager).
	GameState.console_launched.emit("tiger_pro", GameState.console_config.duplicate())
	if _launch_btn != null:
		_launch_btn.text = "✓ Производство запущено"
		_launch_btn.disabled = true
	_refresh_verdict()


func _on_close() -> void:
	dismissed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and ke.keycode == KEY_ESCAPE:
			_on_close()


# --- helpers ---

static func _format_money(v: float) -> String:
	var abs_v: float = absf(v)
	if abs_v >= 1_000_000.0:
		return "%.1fM" % (v / 1_000_000.0)
	if abs_v >= 1_000.0:
		return "%.0fK" % (v / 1_000.0)
	return "%.0f" % v
