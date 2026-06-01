class_name EditionPackaging
extends ModalBase

# Edition packaging UI: player chooses which editions to release and their
# component contents. Shown between Project.is_finished() and ReleaseManager.release().
#
# Layout 30/40/30:
#   Left (30%)  — edition table: checkbox, price stepper, cost/profit/copies forecast.
#   Center (40%) — 3D box visualization with component layers + drag-drop zone.
#   Right (30%) — component list by category (print/physical/media).
#
# Contract:
#   signal confirmed(selected_editions: Array, edition_components: Dictionary)
#   Skip → confirmed(["digital", "standard"], {}).

# --- Edition box atlas constants (boxes_all12.png, 924×540) -----------------
# Source HTML layout (1920×1080): 4 types × 3 eras, colX=[330,770,1210,1640], y0=150, dy=300.
# Scale factor to actual PNG: 924/1920 ≈ 0.48125, 540/1080 = 0.5.
# Edition box region width≈150px, height≈212px in source — scaled proportionally.
# Columns: standard=0, deluxe=1, collectors=2, digital=3.
# Rows: era_dawn/8bit/16bit=0 (1985 era), era_3d/cd/online/modern=1 (2000 era), era_hd/future=2 (2020 era).
const BOX_SHEET_PATH: String = "res://art/editions/boxes_all12.png"
const BOX_SHEET_W: int = 924
const BOX_SHEET_H: int = 540
# Source HTML col centers and row y0 in 1920×1080 space.
const _BOX_COL_X_SRC: Array[int] = [330, 770, 1210, 1640]  # center x of each edition column
const _BOX_ROW_Y_SRC: Array[int] = [150, 450, 750]          # top y of each era row
# Rendered box in source HTML: fw=150, fh=212, dep max 40px. Box starts at cx-fw/2.
const _BOX_SRC_W: int = 200   # generous crop including 3D depth/shadow
const _BOX_SRC_H: int = 280   # generous crop including shadow
const _SRC_SCALE_X: float = 924.0 / 1920.0
const _SRC_SCALE_Y: float = 540.0 / 1080.0

const _BOX_EDITION_COL: Dictionary = {
	"standard": 0, "deluxe": 1, "collectors": 2, "digital": 3
}
const _BOX_ERA_ROW: Dictionary = {
	# Early eras map to 1985-style row
	"era_dawn": 0, "era_8bit": 0, "era_16bit": 0,
	# Mid eras map to 2000-style row
	"era_3d": 1, "era_cd": 1, "era_online": 1, "era_modern": 1,
	# Late eras map to 2020-style row
	"era_hd": 2, "era_future": 2
}

static var _box_sheet: Texture2D = null

# --- Component atlas constants (components.png) -----------------------------
# Pass 30.1 — components.png ships ten component portraits in source order:
# manual_bw, manual_color, poster, sticker, map, playing_cards, button_badge,
# key_ring, soundtrack, collector_figure. Sheet assumed laid out in a 5x2 grid
# (5 cols, 2 rows). Cell size is computed from the sheet's actual texture size
# at first use; placeholder SVGs continue to work as a fallback for any
# component without a matching atlas region (e.g. if Artdir reshapes the grid).
const COMPONENT_SHEET_PATH: String = "res://art/editions/components.png"
const COMPONENT_GRID_COLS: int = 5
const COMPONENT_GRID_ROWS: int = 2
const _COMPONENT_ORDER: Array[String] = [
	"manual_bw", "manual_color", "poster", "sticker", "map",
	"playing_cards", "button_badge", "key_ring", "soundtrack", "collector_figure",
]
static var _component_sheet: Texture2D = null

signal confirmed(selected_editions: Array, edition_components_map: Dictionary)

# Эстимат — нужны для прогноза тиража. Передаются в populate().
var _base_audience: float = 1000.0
var _projected_rating: int = 60
var _current_era_id: String = "era_dawn"

# Состояние UI.
var _editions_data: Array = []                # копия EditionsManager.get_editions()
var _components_data: Array = []              # копия EditionsManager.get_components()
var _edition_active: Dictionary = {}          # edition_id -> bool
var _edition_components_state: Dictionary = {} # edition_id -> Array of component_id
var _edition_price_override: Dictionary = {}  # edition_id -> float (после ↕)
var _focused_edition: String = ""             # какое издание сейчас в центре

# Узлы UI.
var _scrim: ColorRect
var _editions_table_container: VBoxContainer
var _box_visualization: Control
var _components_columns: HBoxContainer
var _confirm_btn: Button
var _skip_btn: Button

# Анимации компонентов в коробке.
var _box_components_layer: Control  # сюда летят SVG компонентов
var _box_base_texture: TextureRect

# Кэш для UI обновлений.
var _edition_row_widgets: Dictionary = {}  # edition_id -> {row, cost_label, profit_label, copies_label, checkbox}


func _ready() -> void:
	super._ready()
	_attach_full_rect()
	_load_data()
	_build_layout()


func _load_data() -> void:
	_editions_data = EditionsManager.get_editions()
	_components_data = EditionsManager.get_components()
	# Инициализируем state из default_active.
	for ed in _editions_data:
		var ed_id: String = String(ed.get("id", ""))
		var available: bool = EditionsManager.is_edition_available_for_era(ed_id, _current_era_id)
		var default_active: bool = bool(ed.get("default_active", false)) and available
		_edition_active[ed_id] = default_active
		_edition_components_state[ed_id] = []
		_edition_price_override[ed_id] = float(ed.get("base_price", 0.0))
	# Focused edition — первое активное, иначе первое из списка.
	for ed in _editions_data:
		var ed_id_v: String = String(ed.get("id", ""))
		if bool(_edition_active.get(ed_id_v, false)):
			_focused_edition = ed_id_v
			break
	if _focused_edition == "" and not _editions_data.is_empty():
		_focused_edition = String(_editions_data[0].get("id", ""))


# Главный entry-point: вызывается до show().
func populate(era_id: String, base_audience: float, projected_rating: int) -> void:
	_current_era_id = era_id
	_base_audience = base_audience
	_projected_rating = projected_rating
	# Перенакатать data чтобы применить новый era_id к default_active.
	_load_data()
	# Если уже построено — перерисовать.
	if _editions_table_container != null:
		_refresh_editions_table()
	if _components_columns != null:
		_refresh_components_columns()
	if _box_visualization != null:
		_refresh_box_visualization()


func _build_layout() -> void:
	# Scrim
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.55)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	_install_scrim_click(_scrim)

	# Card center
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"
	card.custom_minimum_size = Vector2(1100, 620)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.add_child(card)

	var vroot := VBoxContainer.new()
	vroot.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vroot)

	# Заголовок
	var title := Label.new()
	title.theme_type_variation = "h2"
	title.text = "Упаковка"
	vroot.add_child(title)

	var subtitle := Label.new()
	subtitle.theme_type_variation = "body"
	subtitle.text = "Выберите издания и состав упаковки. Стоимость и прибыль обновляются мгновенно."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", Colors.INK_SOFT)
	vroot.add_child(subtitle)

	vroot.add_child(HSeparator.new())

	# 30/40/30 row
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_4)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vroot.add_child(row)

	# Левая 30% — таблица изданий.
	var left_panel := PanelContainer.new()
	left_panel.theme_type_variation = "Card"
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 3.0
	row.add_child(left_panel)
	_editions_table_container = VBoxContainer.new()
	_editions_table_container.add_theme_constant_override("separation", Spacing.SPACE_2)
	left_panel.add_child(_editions_table_container)
	_refresh_editions_table()

	# Центр 40% — визуализация коробки.
	var center_panel := PanelContainer.new()
	center_panel.theme_type_variation = "Card"
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_stretch_ratio = 4.0
	center_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(center_panel)
	_box_visualization = Control.new()
	_box_visualization.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box_visualization.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box_visualization.custom_minimum_size = Vector2(360, 480)
	_box_visualization.mouse_filter = Control.MOUSE_FILTER_PASS
	# Drag-and-drop drop-zone — переопределяем _can_drop_data/_drop_data через
	# Object.set_meta + проксирование через скрипт visualization-control'а ниже.
	center_panel.add_child(_box_visualization)
	_setup_box_visualization()

	# Правая 30% — компоненты.
	var right_panel := PanelContainer.new()
	right_panel.theme_type_variation = "Card"
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 3.0
	row.add_child(right_panel)
	_components_columns = HBoxContainer.new()
	_components_columns.add_theme_constant_override("separation", Spacing.SPACE_3)
	right_panel.add_child(_components_columns)
	_refresh_components_columns()

	# Кнопки внизу.
	vroot.add_child(HSeparator.new())
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vroot.add_child(btn_row)

	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить упаковку"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_on_skip_pressed)
	btn_row.add_child(_skip_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "Выпустить"
	_confirm_btn.theme_type_variation = "Primary"
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)


# --- Левая колонка: таблица изданий ---

func _refresh_editions_table() -> void:
	if _editions_table_container == null:
		return
	for child in _editions_table_container.get_children():
		child.queue_free()
	_edition_row_widgets.clear()

	# Шапка таблицы.
	var header_label := Label.new()
	header_label.theme_type_variation = "h3"
	header_label.text = "Издания"
	_editions_table_container.add_child(header_label)
	_editions_table_container.add_child(HSeparator.new())

	for ed in _editions_data:
		var ed_id: String = String(ed.get("id", ""))
		var row := _build_edition_row(ed)
		_editions_table_container.add_child(row)
		_edition_row_widgets[ed_id] = row.get_meta("widgets")


func _build_edition_row(ed: Dictionary) -> Control:
	var ed_id: String = String(ed.get("id", ""))
	var available: bool = EditionsManager.is_edition_available_for_era(ed_id, _current_era_id)
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	if not available:
		panel.modulate = Color(1, 1, 1, 0.45)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", Spacing.SPACE_1)
	panel.add_child(vb)

	# Header line: checkbox + name + price stepper
	var hl := HBoxContainer.new()
	hl.add_theme_constant_override("separation", Spacing.SPACE_2)
	vb.add_child(hl)

	var checkbox := CheckBox.new()
	checkbox.text = String(ed.get("name", ed_id))
	checkbox.focus_mode = Control.FOCUS_NONE
	checkbox.set_pressed_no_signal(bool(_edition_active.get(ed_id, false)))
	checkbox.disabled = not available
	if available:
		checkbox.toggled.connect(_on_edition_toggled.bind(ed_id))
	# Клик по строке (вне чекбокса) — фокус на это издание в центре.
	checkbox.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_focus_edition(ed_id)
	)
	hl.add_child(checkbox)

	# Price stepper
	var price_box := HBoxContainer.new()
	price_box.add_theme_constant_override("separation", 2)
	hl.add_child(price_box)
	var price_lbl := Label.new()
	price_lbl.theme_type_variation = "mono"
	price_lbl.text = "$%.2f" % float(_edition_price_override.get(ed_id, ed.get("base_price", 0.0)))
	price_lbl.custom_minimum_size = Vector2(72, 0)
	price_box.add_child(price_lbl)
	var down := Button.new()
	down.text = "−"
	down.focus_mode = Control.FOCUS_NONE
	down.custom_minimum_size = Vector2(24, 24)
	down.disabled = not available
	down.pressed.connect(_on_price_step.bind(ed_id, -1.0, price_lbl))
	price_box.add_child(down)
	var up := Button.new()
	up.text = "+"
	up.focus_mode = Control.FOCUS_NONE
	up.custom_minimum_size = Vector2(24, 24)
	up.disabled = not available
	up.pressed.connect(_on_price_step.bind(ed_id, 1.0, price_lbl))
	price_box.add_child(up)

	# Stats row: cost / profit / copies forecast
	var stats_box := VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 0)
	vb.add_child(stats_box)
	var cost_lbl := Label.new()
	cost_lbl.theme_type_variation = "small"
	stats_box.add_child(cost_lbl)
	var profit_lbl := Label.new()
	profit_lbl.theme_type_variation = "small"
	stats_box.add_child(profit_lbl)
	var copies_lbl := Label.new()
	copies_lbl.theme_type_variation = "small"
	copies_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	stats_box.add_child(copies_lbl)

	# Era-locked hint
	if not available:
		var lock_lbl := Label.new()
		lock_lbl.theme_type_variation = "small"
		lock_lbl.text = "недоступно в этой эпохе"
		lock_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		vb.add_child(lock_lbl)

	# Сохраняем widgets для refresh.
	panel.set_meta("widgets", {
		"checkbox": checkbox,
		"price_label": price_lbl,
		"cost_label": cost_lbl,
		"profit_label": profit_lbl,
		"copies_label": copies_lbl,
	})
	_recalculate_edition_stats(ed_id)
	return panel


func _on_edition_toggled(pressed: bool, ed_id: String) -> void:
	_edition_active[ed_id] = pressed
	if pressed:
		_focus_edition(ed_id)
	_recalculate_edition_stats(ed_id)
	_update_confirm_state()


func _on_price_step(ed_id: String, direction: float, price_lbl: Label) -> void:
	var cur: float = float(_edition_price_override.get(ed_id, 0.0))
	cur = clampf(cur + direction, 0.99, 999.99)
	_edition_price_override[ed_id] = cur
	if price_lbl != null:
		price_lbl.text = "$%.2f" % cur
	_recalculate_edition_stats(ed_id)


# Расчёт cost/profit/copies для одной строки таблицы.
func _recalculate_edition_stats(ed_id: String) -> void:
	var widgets: Dictionary = _edition_row_widgets.get(ed_id, {})
	if widgets.is_empty():
		return
	var components: Array = _edition_components_state.get(ed_id, [])
	var per_copy_cost: float = EditionsManager.compute_edition_cost(ed_id, components)
	var price: float = float(_edition_price_override.get(ed_id, 0.0))
	var profit_per_copy: float = price - per_copy_cost
	# Прогноз тиража (приблизительно как EditionsManager.compute_edition_revenue copies).
	var ed: Dictionary = EditionsManager.get_edition(ed_id)
	var copies_multiplier: float = float(ed.get("copies_multiplier", 1.0))
	var rating_factor: float = pow(clampf(float(_projected_rating) / 100.0, 0.0, 1.0), EditionsManager.RATING_EXPONENT_FOR_EDITIONS)
	var copies_forecast: int = int(roundf(_base_audience * rating_factor * copies_multiplier))

	var cost_lbl: Label = widgets.get("cost_label")
	if cost_lbl != null:
		cost_lbl.text = "Себестоимость: $%.2f" % per_copy_cost
	var profit_lbl: Label = widgets.get("profit_label")
	if profit_lbl != null:
		profit_lbl.text = "Прибыль с копии: $%.2f" % profit_per_copy
		var col: Color = Colors.INK if profit_per_copy >= 0.0 else Color(0.7, 0.15, 0.1)
		profit_lbl.add_theme_color_override("font_color", col)
	var copies_lbl: Label = widgets.get("copies_label")
	if copies_lbl != null:
		copies_lbl.text = "Прогноз тиража: %d копий" % copies_forecast


# --- Box atlas helper ---

# Returns an AtlasTexture cropping the correct box from boxes_all12.png.
# edition_id must be one of: standard, deluxe, collectors, digital.
# era_id is the current era; unknown eras fall back to era_modern (2000-style row).
func _edition_box_atlas(edition_id: String, era_id: String) -> AtlasTexture:
	if _box_sheet == null:
		_box_sheet = load(BOX_SHEET_PATH) as Texture2D
	if _box_sheet == null:
		return null
	var col: int = _BOX_EDITION_COL.get(edition_id, 0)
	var row: int = _BOX_ERA_ROW.get(era_id, 1)
	# Convert source 1920×1080 coords to actual PNG coords.
	var src_cx: int = _BOX_COL_X_SRC[col]
	var src_y: int  = _BOX_ROW_Y_SRC[row]
	var src_x: int  = src_cx - _BOX_SRC_W / 2
	# Clamp to sheet bounds.
	src_x = clampi(src_x, 0, BOX_SHEET_W - _BOX_SRC_W)
	var rx: float = float(src_x) * _SRC_SCALE_X
	var ry: float = float(src_y) * _SRC_SCALE_Y
	var rw: float = float(_BOX_SRC_W) * _SRC_SCALE_X
	var rh: float = float(_BOX_SRC_H) * _SRC_SCALE_Y
	var atlas := AtlasTexture.new()
	atlas.atlas = _box_sheet
	atlas.region = Rect2(rx, ry, rw, rh)
	return atlas


# --- Центр: визуализация коробки ---

func _setup_box_visualization() -> void:
	# Background paper colour
	var bg := ColorRect.new()
	bg.color = Color(0.96, 0.94, 0.86)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_visualization.add_child(bg)

	# Box sprite from atlas — replaced placeholder SVG with AtlasTexture from boxes_all12.png.
	_box_base_texture = TextureRect.new()
	_box_base_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_box_base_texture.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_box_base_texture.custom_minimum_size = Vector2(240, 320)
	_box_base_texture.size = Vector2(240, 320)
	# Center manually; avoid PRESET_FULL_RECT which overrides explicit size.
	_box_base_texture.set_anchors_preset(Control.PRESET_CENTER)
	_box_base_texture.position = Vector2(-120, -160)
	_box_base_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Initial texture set by _refresh_box_visualization after edition state is known.
	_box_visualization.add_child(_box_base_texture)

	# Components layer — поверх коробки.
	_box_components_layer = Control.new()
	_box_components_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box_components_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_visualization.add_child(_box_components_layer)

	# Edition name label
	var name_lbl := Label.new()
	name_lbl.name = "EditionName"
	name_lbl.theme_type_variation = "h3"
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	name_lbl.position.y = 8
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_visualization.add_child(name_lbl)

	# Drop-zone behavior: проксируем через скрипт через set_drag_forwarding.
	_box_visualization.set_drag_forwarding(
		Callable(),  # _get_drag_data — центр не источник drag
		Callable(self, "_box_can_drop"),
		Callable(self, "_box_drop")
	)

	_refresh_box_visualization()


func _refresh_box_visualization() -> void:
	if _box_visualization == null:
		return
	var name_lbl: Label = _box_visualization.get_node_or_null("EditionName") as Label
	if name_lbl != null:
		var ed: Dictionary = EditionsManager.get_edition(_focused_edition)
		name_lbl.text = String(ed.get("name", "—"))
	# Update box sprite: swap atlas region to reflect focused edition + current era.
	if _box_base_texture != null:
		var atlas_tex := _edition_box_atlas(_focused_edition, _current_era_id)
		if atlas_tex != null:
			_box_base_texture.texture = atlas_tex
	# Rebuild component layer.
	for child in _box_components_layer.get_children():
		child.queue_free()
	var comps: Array = _edition_components_state.get(_focused_edition, [])
	# Раскладываем компоненты вдоль низа коробки + два ряда выше.
	var ix: int = 0
	for cid in comps:
		var cid_s: String = String(cid)
		var icon := _make_component_icon(cid_s, ix)
		_box_components_layer.add_child(icon)
		_animate_component_appear(icon)
		ix += 1


func _make_component_icon(component_id: String, slot_index: int) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(48, 48)
	holder.size = Vector2(48, 48)
	# Раскладываем 2 ряда по 5 — снизу-вверх.
	var col: int = slot_index % 5
	var row_i: int = slot_index / 5
	var base_x: float = _box_visualization.size.x * 0.5 - 120.0 + 40.0
	var base_y: float = _box_visualization.size.y * 0.5 + 100.0 - 56.0 * float(row_i)
	holder.position = Vector2(base_x + col * 44.0, base_y)

	var tex_rect := TextureRect.new()
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Pass 30.1 — prefer the painted components.png atlas over the placeholder
	# SVG. Falls back to the SVG when the atlas region cannot be resolved.
	var atlas: AtlasTexture = _component_atlas_for(component_id)
	if atlas != null:
		tex_rect.texture = atlas
	else:
		var svg_path: String = "res://assets/editions/placeholder/component_%s.svg" % component_id
		if ResourceLoader.exists(svg_path):
			var tex: Texture2D = load(svg_path) as Texture2D
			if tex != null:
				tex_rect.texture = tex
	holder.add_child(tex_rect)
	return holder


# Resolve a component id to its region in components.png. Returns null when
# the sheet is missing or the id has no slot — callers fall back to the SVG
# placeholders in that case.
static func _component_atlas_for(component_id: String) -> AtlasTexture:
	if _component_sheet == null:
		if not ResourceLoader.exists(COMPONENT_SHEET_PATH):
			return null
		_component_sheet = load(COMPONENT_SHEET_PATH) as Texture2D
	if _component_sheet == null:
		return null
	var idx: int = _COMPONENT_ORDER.find(component_id)
	if idx < 0:
		return null
	var sheet_w: int = _component_sheet.get_width()
	var sheet_h: int = _component_sheet.get_height()
	if sheet_w <= 0 or sheet_h <= 0 or COMPONENT_GRID_COLS <= 0 or COMPONENT_GRID_ROWS <= 0:
		return null
	var cell_w: float = float(sheet_w) / float(COMPONENT_GRID_COLS)
	var cell_h: float = float(sheet_h) / float(COMPONENT_GRID_ROWS)
	var col: int = idx % COMPONENT_GRID_COLS
	var row: int = idx / COMPONENT_GRID_COLS
	var atlas := AtlasTexture.new()
	atlas.atlas = _component_sheet
	atlas.region = Rect2(col * cell_w, row * cell_h, cell_w, cell_h)
	return atlas


func _animate_component_appear(node: Control) -> void:
	node.scale = Vector2(0.0, 0.0)
	var initial_y: float = node.position.y
	node.position.y = initial_y + 40.0
	node.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(node, "scale", Vector2(1.0, 1.0), 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position:y", initial_y, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_LINEAR)


func _focus_edition(ed_id: String) -> void:
	if ed_id == _focused_edition:
		return
	_focused_edition = ed_id
	_refresh_box_visualization()
	_refresh_components_columns()


# --- Drop-zone callbacks для центра ---

func _box_can_drop(_pos: Vector2, data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	if String((data as Dictionary).get("kind", "")) != "edition_component":
		return false
	# Должно быть активное издание выбрано.
	if _focused_edition == "" or not bool(_edition_active.get(_focused_edition, false)):
		return false
	return true


func _box_drop(_pos: Vector2, data: Variant) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		return
	var component_id: String = String((data as Dictionary).get("component_id", ""))
	if component_id == "":
		return
	# Добавляем компонент в фокусное издание (только если ещё нет).
	var comps: Array = _edition_components_state.get(_focused_edition, []).duplicate()
	if not comps.has(component_id):
		comps.append(component_id)
		_edition_components_state[_focused_edition] = comps
		_recalculate_edition_stats(_focused_edition)
		_refresh_box_visualization()
		_refresh_components_columns()


# --- Правая колонка: компоненты ---

func _refresh_components_columns() -> void:
	if _components_columns == null:
		return
	for child in _components_columns.get_children():
		child.queue_free()
	# 3 категории.
	for cat in ["print", "physical", "media"]:
		var col := _build_category_column(cat)
		_components_columns.add_child(col)


func _build_category_column(category: String) -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", Spacing.SPACE_1)
	var title := Label.new()
	title.theme_type_variation = "small"
	title.text = _category_label(category)
	title.add_theme_color_override("font_color", Colors.INK_SOFT)
	v.add_child(title)
	for comp in EditionsManager.get_components_by_category(category):
		v.add_child(_build_component_row(comp))
	return v


func _category_label(cat: String) -> String:
	match cat:
		"print": return "Полиграфия"
		"physical": return "Физика"
		"media": return "Медиа"
	return cat


func _build_component_row(comp: Dictionary) -> Control:
	var comp_id: String = String(comp.get("id", ""))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", Spacing.SPACE_2)
	# Чекбокс активности для фокусного издания.
	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	var current_comps: Array = _edition_components_state.get(_focused_edition, [])
	cb.set_pressed_no_signal(current_comps.has(comp_id))
	cb.disabled = (_focused_edition == "" or not bool(_edition_active.get(_focused_edition, false)))
	cb.toggled.connect(_on_component_toggled.bind(comp_id))
	hb.add_child(cb)

	# Mini icon + label
	var icon := TextureRect.new()
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(28, 28)
	var svg_path: String = "res://assets/editions/placeholder/component_%s.svg" % comp_id
	if ResourceLoader.exists(svg_path):
		var t: Texture2D = load(svg_path) as Texture2D
		if t != null:
			icon.texture = t
	icon.mouse_filter = Control.MOUSE_FILTER_PASS
	hb.add_child(icon)

	var lbl := Label.new()
	lbl.theme_type_variation = "small"
	lbl.text = "%s · $%.2f" % [String(comp.get("name", comp_id)), float(comp.get("price", 0.0))]
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(lbl)

	# Drag source: вешаем skin'у на сам ряд (через subclass — не overrideable on Control без subclass).
	# Используем set_drag_forwarding на hb (forwarding в _get_drag_data callable).
	hb.set_drag_forwarding(
		Callable(self, "_component_get_drag_data").bind(comp_id),
		Callable(),
		Callable()
	)
	# Иконка тоже draggable.
	icon.set_drag_forwarding(
		Callable(self, "_component_get_drag_data").bind(comp_id),
		Callable(),
		Callable()
	)
	return hb


func _on_component_toggled(pressed: bool, comp_id: String) -> void:
	if _focused_edition == "":
		return
	var comps: Array = _edition_components_state.get(_focused_edition, []).duplicate()
	if pressed:
		if not comps.has(comp_id):
			comps.append(comp_id)
	else:
		comps.erase(comp_id)
	_edition_components_state[_focused_edition] = comps
	_recalculate_edition_stats(_focused_edition)
	_refresh_box_visualization()


# Возвращает данные drag из правой колонки. comp_id — bind-захваченный id.
func _component_get_drag_data(_pos: Vector2, comp_id: String) -> Variant:
	if _focused_edition == "" or not bool(_edition_active.get(_focused_edition, false)):
		return null
	# Drag preview.
	var preview := TextureRect.new()
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(40, 40)
	var svg_path: String = "res://assets/editions/placeholder/component_%s.svg" % comp_id
	if ResourceLoader.exists(svg_path):
		var t: Texture2D = load(svg_path) as Texture2D
		if t != null:
			preview.texture = t
	preview.modulate.a = 0.85
	set_drag_preview(preview)
	return {"kind": "edition_component", "component_id": comp_id}


# --- Confirm/skip ---

func _update_confirm_state() -> void:
	# Кнопка confirm доступна если выбрано ≥1 издание (стандарт — fallback на digital+standard).
	var any_active: bool = false
	for ed_id in _edition_active.keys():
		if bool(_edition_active[ed_id]):
			any_active = true
			break
	if _confirm_btn != null:
		_confirm_btn.disabled = not any_active


func _on_confirm_pressed() -> void:
	var selected: Array = _collect_selected()
	if selected.is_empty():
		# fallback на defaults.
		selected = _default_selection()
	var components_map: Dictionary = {}
	for ed_id in selected:
		var ed_id_s: String = String(ed_id)
		components_map[ed_id_s] = (_edition_components_state.get(ed_id_s, []) as Array).duplicate()
	confirmed.emit(selected, components_map)
	_dismiss()


func _on_skip_pressed() -> void:
	# Пропустить → defaults: digital (если доступно) + standard, без компонентов.
	var selected: Array = _default_selection()
	confirmed.emit(selected, {})
	_dismiss()


func _handle_escape() -> void:
	_on_skip_pressed()


func _collect_selected() -> Array:
	var out: Array = []
	for ed in _editions_data:
		var ed_id: String = String(ed.get("id", ""))
		if bool(_edition_active.get(ed_id, false)):
			out.append(ed_id)
	return out


func _default_selection() -> Array:
	var out: Array = []
	for ed in _editions_data:
		var ed_id: String = String(ed.get("id", ""))
		var default_active: bool = bool(ed.get("default_active", false))
		var available: bool = EditionsManager.is_edition_available_for_era(ed_id, _current_era_id)
		if default_active and available:
			out.append(ed_id)
	# Гарантируем хотя бы один — standard fallback.
	if out.is_empty():
		out.append("standard")
	return out


func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.25)
