class_name GamesBrowser
extends Control

# Games Browser — fullscreen overlay over the main game.
# Dismissed by ESC, scrim click, or pressing the source button again.
#
# Layout:
#   top bar: filters (genre, era, year range) + sort (rating/year/sales).
#   main area: VirtualizedGrid on the left, detail pane on the right (DETAIL_W).
#
# VirtualizedGrid: a POOL_SIZE pool of _GameCardNode nodes. On scroll only the
# visible ones receive data bindings; the rest stay hidden. Canvas size is the
# full grid height.
#
# Card: 200×280 px. GameCover (150px) + title + studio/year + rating chip +
# sparkline. Magenta "ВЫ" badge for the player's own games.
#
# Detail pane: cover 96×128, four stat cards, sparkline, three review lines.

signal dismissed()

# --- Layout constants -------------------------------------------------------

const CARD_W: int       = 200
const CARD_H: int       = 280
const CARD_GAP: int     = 12
const COVER_H: int      = 150
const DETAIL_W: int     = 340
const TOPBAR_H: int     = 56
const SPARKLINE_H: int  = 28
const POOL_SIZE: int    = 80

# --- Sorting ----------------------------------------------------------------

enum SortMode { RATING, YEAR, SALES }

# --- State ------------------------------------------------------------------

var _all_games: Array   = []
var _filtered: Array    = []
var _selected = null    # CompetitorGames.CompetitorGame or null

var _filter_genre: String  = ""
var _filter_era: String    = ""
var _filter_year_from: int = 0
var _filter_year_to: int   = 0   # initialized to current game year in _ready
var _sort_mode: SortMode   = SortMode.RATING

# VirtualizedGrid.
var _pool: Array           = []   # Array[_GameCardNode]
var _pool_data_idx: Array  = []   # pool[i] -> index in _filtered, -1 = unused
var _grid_content: Control
var _scroll: ScrollContainer
var _last_scroll_y: float  = -1.0

# UI refs.
var _scrim: ColorRect
var _genre_pick: OptionButton
var _era_pick: OptionButton
var _year_from_spin: SpinBox
var _year_to_spin: SpinBox
var _sort_rating_btn: Button
var _sort_year_btn: Button
var _sort_sales_btn: Button
var _count_label: Label
var _detail_pane: PanelContainer
var _detail_cover: GameCover
var _detail_title_lbl: Label
var _detail_studio_lbl: Label
var _detail_rating_val: Label
var _detail_sales_val: Label
var _detail_year_val: Label
var _detail_platform_val: Label
var _detail_genre_icon: TextureRect      # genre atlas icon in detail pane
var _detail_platform_icon: TextureRect   # platform atlas icon in detail pane
var _detail_spark_ctrl: Control
var _detail_reviews_box: VBoxContainer
var _detail_spark_data: Array = []
var _year_range_label: Label   # shows "Годы 1977—XXXX" next to spinboxes

# --- Filter dropdown data ---------------------------------------------------

const GENRES: Array[String] = [
	"", "action", "rpg", "strategy", "puzzle",
	"simulation", "racing", "sports", "shooter", "adventure", "platformer"
]
const GENRE_LABELS: Array[String] = [
	"Все жанры", "Action", "RPG", "Strategy", "Puzzle",
	"Simulation", "Racing", "Sports", "Shooter", "Adventure", "Platformer"
]
const ERAS: Array[String] = [
	"", "era_dawn", "era_8bit", "era_16bit", "era_3d",
	"era_online", "era_modern", "era_hd", "era_future"
]
const ERA_LABELS: Array[String] = [
	"Все эпохи", "Заря (72-82)", "8-бит (83-90)", "16-бит (89-95)",
	"3D (96-00)", "Онлайн (01-06)", "Совр. (07-12)", "HD (13-18)", "Будущее"
]

const REVIEW_AVATARS: Array[String] = ["👓", "🎩", "🕹"]
const REVIEW_NAMES: Array[String]   = ["Хольгер Шмидт", "Найджел Браун", "Григор Калинин"]


# ===========================================================================
# _ready / _input
# ===========================================================================

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)

	# Initialize year filter to current game year so we only show games that
	# have already been released in the current timeline — no games from the future.
	_filter_year_to = TimeManager.get_year()

	_load_games()
	_apply_filter_sort()
	_build_layout()
	_populate_pool()
	_update_grid_canvas_size()
	_refresh_visible_cards()
	_show_detail(null)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()


# ===========================================================================
# Data loading
# ===========================================================================

func _load_games() -> void:
	# Prefer autoload CompetitorGames singleton.
	if Engine.has_singleton("CompetitorGames"):
		_all_games = Engine.get_singleton("CompetitorGames").get_all()
		return

	# Fallback: прямо из AntigravityContent.
	var ac: Node = _get_node_in_tree("AntigravityContent")
	if ac == null:
		return
	var releases: Array = ac.get("competitor_releases")
	if not releases is Array:
		return
	for d in releases:
		if not d is Dictionary:
			continue
		var g := CompetitorGame.new()
		g.fill_from_antigravity(d)
		_all_games.append(g)


func _apply_filter_sort() -> void:
	_filtered = []
	for g in _all_games:
		if _filter_genre != "" and g.genre != _filter_genre:
			continue
		if _filter_era != "" and g.era_id != _filter_era:
			continue
		if _filter_year_from > 0 and g.year < _filter_year_from:
			continue
		if _filter_year_to > 0 and g.year > _filter_year_to:
			continue
		_filtered.append(g)

	match _sort_mode:
		SortMode.RATING:
			_filtered.sort_custom(func(a, b) -> bool: return a.rating > b.rating)
		SortMode.YEAR:
			_filtered.sort_custom(func(a, b) -> bool: return a.year > b.year)
		SortMode.SALES:
			_filtered.sort_custom(func(a, b) -> bool: return a.sales > b.sales)

	if _count_label != null:
		_count_label.text = "%d игр" % _filtered.size()


# ===========================================================================
# Layout build
# ===========================================================================

func _build_layout() -> void:
	# Scrim (closes on click).
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.5)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	_scrim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_close()
	)

	# Main panel.
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", _style_panel())
	add_child(panel)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 0)
	panel.add_child(root_vbox)

	_build_topbar(root_vbox)

	var content_hbox := HBoxContainer.new()
	content_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_hbox.add_theme_constant_override("separation", 0)
	root_vbox.add_child(content_hbox)

	# Grid + scroll.
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.clip_contents = true
	content_hbox.add_child(_scroll)

	_grid_content = Control.new()
	_grid_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_grid_content)

	_scroll.get_v_scroll_bar().value_changed.connect(func(_v: float): _on_scroll_changed())
	_scroll.resized.connect(func():
		_update_grid_canvas_size()
		_refresh_visible_cards()
	)

	# Detail pane.
	_build_detail_pane(content_hbox)


func _build_topbar(parent: VBoxContainer) -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _style_topbar())
	bar.custom_minimum_size = Vector2(0, TOPBAR_H)
	parent.add_child(bar)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	bar.add_child(hbox)

	# Back button — visible exit per compass rule "every screen needs a visible way out".
	var back_btn := Button.new()
	back_btn.text = "← Назад"
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back_btn.add_theme_color_override("font_color", Colors.INK_SOFT)
	back_btn.pressed.connect(_close)
	hbox.add_child(back_btn)

	var sep0 := VSeparator.new()
	hbox.add_child(sep0)

	# Title.
	var title_lbl := Label.new()
	title_lbl.text = "Индустрия"
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Colors.INK)
	hbox.add_child(title_lbl)

	var sep1 := VSeparator.new()
	hbox.add_child(sep1)

	# Genre filter.
	var g_lbl := Label.new()
	g_lbl.text = "Жанр"
	g_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hbox.add_child(g_lbl)
	_genre_pick = OptionButton.new()
	_genre_pick.focus_mode = Control.FOCUS_NONE
	for i: int in GENRES.size():
		_genre_pick.add_item(GENRE_LABELS[i])
	_genre_pick.item_selected.connect(func(idx: int):
		_filter_genre = GENRES[idx]
		_on_filter_changed()
	)
	hbox.add_child(_genre_pick)

	# Era filter.
	var e_lbl := Label.new()
	e_lbl.text = "Эпоха"
	e_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hbox.add_child(e_lbl)
	_era_pick = OptionButton.new()
	_era_pick.focus_mode = Control.FOCUS_NONE
	for i: int in ERAS.size():
		_era_pick.add_item(ERA_LABELS[i])
	_era_pick.item_selected.connect(func(idx: int):
		_filter_era = ERAS[idx]
		_on_filter_changed()
	)
	hbox.add_child(_era_pick)

	# Year range — label shows "Годы XXXX—YYYY" reflecting current filter state.
	_year_range_label = Label.new()
	_year_range_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_year_range_label.add_theme_font_size_override("font_size", 12)
	hbox.add_child(_year_range_label)
	_update_year_range_label()

	_year_from_spin = SpinBox.new()
	_year_from_spin.min_value = 0
	_year_from_spin.max_value = 2099
	_year_from_spin.step = 1
	_year_from_spin.value = _filter_year_from
	_year_from_spin.custom_minimum_size = Vector2(80, 0)
	_year_from_spin.value_changed.connect(func(v: float):
		_filter_year_from = int(v)
		_update_year_range_label()
		_on_filter_changed()
	)
	hbox.add_child(_year_from_spin)
	var dash := Label.new()
	dash.text = "—"
	hbox.add_child(dash)
	_year_to_spin = SpinBox.new()
	_year_to_spin.min_value = 0
	_year_to_spin.max_value = 2099
	_year_to_spin.step = 1
	_year_to_spin.value = _filter_year_to
	_year_to_spin.custom_minimum_size = Vector2(80, 0)
	_year_to_spin.value_changed.connect(func(v: float):
		_filter_year_to = int(v)
		_update_year_range_label()
		_on_filter_changed()
	)
	hbox.add_child(_year_to_spin)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	# Sort.
	var sort_lbl := Label.new()
	sort_lbl.text = "Сорт:"
	sort_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hbox.add_child(sort_lbl)

	_sort_rating_btn = Button.new()
	_sort_rating_btn.text = "Оценка"
	_sort_rating_btn.toggle_mode = true
	_sort_rating_btn.button_pressed = true
	_sort_rating_btn.focus_mode = Control.FOCUS_NONE
	_sort_rating_btn.pressed.connect(func(): _set_sort(SortMode.RATING))
	hbox.add_child(_sort_rating_btn)

	_sort_year_btn = Button.new()
	_sort_year_btn.text = "Год"
	_sort_year_btn.toggle_mode = true
	_sort_year_btn.focus_mode = Control.FOCUS_NONE
	_sort_year_btn.pressed.connect(func(): _set_sort(SortMode.YEAR))
	hbox.add_child(_sort_year_btn)

	_sort_sales_btn = Button.new()
	_sort_sales_btn.text = "Тираж"
	_sort_sales_btn.toggle_mode = true
	_sort_sales_btn.focus_mode = Control.FOCUS_NONE
	_sort_sales_btn.pressed.connect(func(): _set_sort(SortMode.SALES))
	hbox.add_child(_sort_sales_btn)

	var sep2 := VSeparator.new()
	hbox.add_child(sep2)

	_count_label = Label.new()
	_count_label.text = "0 игр"
	_count_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	hbox.add_child(_count_label)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.pressed.connect(_close)
	hbox.add_child(close_btn)


func _build_detail_pane(parent: HBoxContainer) -> void:
	_detail_pane = PanelContainer.new()
	_detail_pane.custom_minimum_size = Vector2(DETAIL_W, 0)
	_detail_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_pane.add_theme_stylebox_override("panel", _style_detail())
	parent.add_child(_detail_pane)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	_detail_pane.add_child(vbox)

	# Cover.
	var cover_wrap := CenterContainer.new()
	cover_wrap.custom_minimum_size = Vector2(0, 140)
	vbox.add_child(cover_wrap)
	_detail_cover = GameCover.new()
	_detail_cover.custom_minimum_size = Vector2(96, 128)
	_detail_cover.size = Vector2(96, 128)
	cover_wrap.add_child(_detail_cover)

	_detail_title_lbl = Label.new()
	_detail_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_title_lbl.add_theme_font_size_override("font_size", 15)
	_detail_title_lbl.add_theme_color_override("font_color", Colors.INK)
	_detail_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_detail_title_lbl)

	_detail_studio_lbl = Label.new()
	_detail_studio_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_studio_lbl.add_theme_font_size_override("font_size", 12)
	_detail_studio_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(_detail_studio_lbl)

	# Genre + platform icons row (era-matched style, shown between studio label and stats).
	var icon_row := HBoxContainer.new()
	icon_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	icon_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(icon_row)

	_detail_genre_icon = TextureRect.new()
	_detail_genre_icon.custom_minimum_size = Vector2(20, 20)
	_detail_genre_icon.size = Vector2(20, 20)
	_detail_genre_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_genre_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_row.add_child(_detail_genre_icon)

	_detail_platform_icon = TextureRect.new()
	_detail_platform_icon.custom_minimum_size = Vector2(20, 20)
	_detail_platform_icon.size = Vector2(20, 20)
	_detail_platform_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_platform_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_row.add_child(_detail_platform_icon)

	var div := HSeparator.new()
	div.add_theme_color_override("separator_color", Colors.PAPER_4)
	vbox.add_child(div)

	# 4 stat cards (2×2).
	var stat_grid := GridContainer.new()
	stat_grid.columns = 2
	stat_grid.add_theme_constant_override("h_separation", Spacing.SPACE_2)
	stat_grid.add_theme_constant_override("v_separation", Spacing.SPACE_2)
	vbox.add_child(stat_grid)
	_detail_rating_val   = _add_stat_card(stat_grid, "Оценка", "—")
	_detail_sales_val    = _add_stat_card(stat_grid, "Тираж",  "—")
	_detail_year_val     = _add_stat_card(stat_grid, "Год",    "—")
	_detail_platform_val = _add_stat_card(stat_grid, "Платформа", "—")

	# Sparkline.
	var spark_hdr := Label.new()
	spark_hdr.text = "Продажи по неделям"
	spark_hdr.add_theme_font_size_override("font_size", 11)
	spark_hdr.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(spark_hdr)

	_detail_spark_ctrl = Control.new()
	_detail_spark_ctrl.custom_minimum_size = Vector2(0, 48)
	_detail_spark_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_spark_ctrl.draw.connect(_draw_detail_sparkline)
	vbox.add_child(_detail_spark_ctrl)

	# Reviews header.
	var rev_hdr := Label.new()
	rev_hdr.text = "Обзоры"
	rev_hdr.add_theme_font_size_override("font_size", 11)
	rev_hdr.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(rev_hdr)

	_detail_reviews_box = VBoxContainer.new()
	_detail_reviews_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	vbox.add_child(_detail_reviews_box)

	# Select-hint (shown when nothing selected, positioned in pane root).
	var hint := Label.new()
	hint.text = "Выбери игру"
	hint.add_theme_color_override("font_color", Colors.INK_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.name = "SelectHint"
	hint.set_anchors_preset(Control.PRESET_CENTER)
	_detail_pane.add_child(hint)


func _add_stat_card(parent: GridContainer, lbl_text: String, val_text: String) -> Label:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style_stat_card())
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	card.add_child(vb)
	var lbl := Label.new()
	lbl.text = lbl_text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	vb.add_child(lbl)
	var val_lbl := Label.new()
	val_lbl.text = val_text
	val_lbl.add_theme_font_size_override("font_size", 14)
	val_lbl.add_theme_color_override("font_color", Colors.INK)
	vb.add_child(val_lbl)
	return val_lbl


# ===========================================================================
# VirtualizedGrid — pool approach
# ===========================================================================

func _populate_pool() -> void:
	for card in _pool:
		if is_instance_valid(card):
			card.queue_free()
	_pool.clear()
	_pool_data_idx.clear()

	for i: int in POOL_SIZE:
		var card := _GameCardNode.new()
		card.visible = false
		card.custom_minimum_size = Vector2(CARD_W, CARD_H)
		card.size = Vector2(CARD_W, CARD_H)
		_grid_content.add_child(card)
		card.card_selected.connect(_on_card_selected)
		_pool.append(card)
		_pool_data_idx.append(-1)


func _compute_cols() -> int:
	var available: float = _scroll.size.x if _scroll.size.x > 16 else 1000.0
	return max(1, int(available / float(CARD_W + CARD_GAP)))


func _update_grid_canvas_size() -> void:
	var cols: int = _compute_cols()
	var rows: int = ceili(float(_filtered.size()) / float(max(1, cols)))
	var h: float = float(rows) * float(CARD_H + CARD_GAP) + float(CARD_GAP)
	_grid_content.custom_minimum_size = Vector2(_scroll.size.x, h)


func _on_scroll_changed() -> void:
	var scroll_y: float = _scroll.get_v_scroll_bar().value
	if abs(scroll_y - _last_scroll_y) < 4.0:
		return
	_last_scroll_y = scroll_y
	_refresh_visible_cards()


func _refresh_visible_cards() -> void:
	if _filtered.is_empty():
		for i: int in _pool.size():
			_pool[i].visible = false
		return

	var cols: int = _compute_cols()
	var scroll_y: float = _scroll.get_v_scroll_bar().value
	var viewport_h: float = max(10.0, _scroll.size.y)
	var row_h: float = float(CARD_H + CARD_GAP)

	var first_row: int = max(0, int((scroll_y - CARD_GAP) / row_h))
	var last_row: int  = int((scroll_y + viewport_h) / row_h) + 1
	var first_idx: int = first_row * cols
	var last_idx: int  = min(_filtered.size() - 1, (last_row + 1) * cols - 1)

	# Hide all pool cards first.
	for i: int in _pool.size():
		_pool_data_idx[i] = -1
		_pool[i].visible = false

	# Hand out pool slots.
	var pool_ptr: int = 0
	for data_idx: int in range(first_idx, last_idx + 1):
		if pool_ptr >= _pool.size():
			break
		var game = _filtered[data_idx]
		var card: _GameCardNode = _pool[pool_ptr]
		_pool_data_idx[pool_ptr] = data_idx

		var col: int = data_idx % cols
		var row: int = data_idx / cols
		card.position = Vector2(
			float(CARD_GAP) + float(col) * float(CARD_W + CARD_GAP),
			float(CARD_GAP) + float(row) * float(CARD_H + CARD_GAP)
		)
		card.size = Vector2(CARD_W, CARD_H)
		card.bind_game(game)
		card.visible = true
		pool_ptr += 1


# ===========================================================================
# _GameCardNode — inner class (pool element)
# ===========================================================================

class _GameCardNode extends Control:
	signal card_selected(game)

	var _game = null
	var _cover: GameCover
	var _title_lbl: Label
	var _sub_lbl: Label
	var _rating_chip: Label
	var _player_badge: Label
	var _genre_icon: TextureRect   # small genre icon below cover
	var _spark_data: Array = []
	var _hovered: bool = false

	const _CARD_W: int         = 200
	const _CARD_H: int         = 280
	const _COVER_H: int        = 150
	const _SPARK_H: int        = 28
	const _SPARK_Y_OFFSET: int = 4
	const _GENRE_ICON_SIZE: int = 16   # px — fits in the sub-label row

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		_cover = GameCover.new()
		_cover.position = Vector2.ZERO
		_cover.size = Vector2(_CARD_W, _COVER_H)
		_cover.custom_minimum_size = Vector2(_CARD_W, _COVER_H)
		add_child(_cover)

		_title_lbl = Label.new()
		_title_lbl.position = Vector2(6, _COVER_H + 4)
		_title_lbl.size = Vector2(_CARD_W - 42, 22)
		_title_lbl.add_theme_font_size_override("font_size", 11)
		_title_lbl.add_theme_color_override("font_color", Colors.INK)
		_title_lbl.clip_contents = true
		add_child(_title_lbl)

		# Genre icon — 16×16 at start of sub-label row.
		_genre_icon = TextureRect.new()
		_genre_icon.position = Vector2(6, _COVER_H + 28)
		_genre_icon.size = Vector2(_GENRE_ICON_SIZE, _GENRE_ICON_SIZE)
		_genre_icon.custom_minimum_size = Vector2(_GENRE_ICON_SIZE, _GENRE_ICON_SIZE)
		_genre_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_genre_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_genre_icon)

		_sub_lbl = Label.new()
		# Offset right of genre icon with 2px gap.
		_sub_lbl.position = Vector2(6 + _GENRE_ICON_SIZE + 2, _COVER_H + 26)
		_sub_lbl.size = Vector2(_CARD_W - 12 - _GENRE_ICON_SIZE - 2, 16)
		_sub_lbl.add_theme_font_size_override("font_size", 10)
		_sub_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		_sub_lbl.clip_contents = true
		add_child(_sub_lbl)

		_rating_chip = Label.new()
		_rating_chip.position = Vector2(_CARD_W - 38, _COVER_H + 4)
		_rating_chip.size = Vector2(34, 20)
		_rating_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_rating_chip.add_theme_font_size_override("font_size", 11)
		add_child(_rating_chip)

		_player_badge = Label.new()
		_player_badge.position = Vector2(4, 4)
		_player_badge.size = Vector2(36, 16)
		_player_badge.text = "ВЫ"
		_player_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_player_badge.add_theme_font_size_override("font_size", 9)
		_player_badge.add_theme_color_override("font_color", Colors.PAPER_2)
		_player_badge.visible = false
		add_child(_player_badge)

	func bind_game(game) -> void:
		_game = game
		_title_lbl.text = game.title
		_sub_lbl.text   = "%s  %d" % [game.studio, game.year]

		var chip_color: Color
		if game.rating >= 80:
			chip_color = Colors.LIME
		elif game.rating >= 60:
			chip_color = Colors.MUSTARD
		else:
			chip_color = Colors.MAGENTA
		_rating_chip.text = str(game.rating)
		_rating_chip.add_theme_color_override("font_color", chip_color)

		_player_badge.visible = game.is_player

		# Genre icon: era-matched style so Zaря games show pixel-mono, future shows holo.
		if _genre_icon != null:
			var style: int = IconAtlas.style_for_era(game.era_id)
			var genre_tex := IconAtlas.icon_for_genre(game.genre, style)
			_genre_icon.texture = genre_tex   # null = no icon, TextureRect shows empty

		# Cover.
		_cover.populate(game.title, game.genre, game.theme_id, _console_for_era(game.era_id))
		_cover.size = Vector2(_CARD_W, _COVER_H)

		# Sparkline — процедурная peak+decay.
		var peak: float = minf(game.sales / 10.0, 300.0) + 10.0
		_spark_data = _gen_sparkline(game.id, peak, 16)
		queue_redraw()

	func _draw() -> void:
		# Border.
		var border_color: Color = Colors.MUSTARD if _hovered else Colors.PAPER_4
		draw_rect(Rect2(Vector2.ZERO, size), border_color, false, 1.5 if _hovered else 1.0)
		# Background.
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), Colors.PAPER_2, true)

		# Player badge background (magenta pill behind text).
		if _player_badge != null and _player_badge.visible:
			draw_rect(Rect2(Vector2(3, 3), Vector2(38, 18)), Colors.MAGENTA, true)

		# Sparkline.
		if _spark_data.is_empty():
			return
		var spark_y: float = float(_CARD_H) - float(_SPARK_H) - float(_SPARK_Y_OFFSET)
		var w: float = float(_CARD_W) - 12.0
		var h: float = float(_SPARK_H)
		var max_val: float = 1.0
		for v: float in _spark_data:
			if v > max_val:
				max_val = v
		var pts: PackedVector2Array = []
		var count: int = _spark_data.size()
		for i: int in count:
			var x: float = 6.0 + float(i) / float(max(1, count - 1)) * w
			var y: float = spark_y + h - (_spark_data[i] / max_val) * h * 0.85
			pts.append(Vector2(x, y))
		if pts.size() >= 2:
			draw_polyline(pts, Colors.LIME_2, 1.5)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var me := event as InputEventMouseButton
			if me.pressed and me.button_index == MOUSE_BUTTON_LEFT:
				if _game != null:
					card_selected.emit(_game)

	func _mouse_enter() -> void:
		_hovered = true
		queue_redraw()

	func _mouse_exit() -> void:
		_hovered = false
		queue_redraw()

	# Deterministic sparkline (peak + decay).
	static func _gen_sparkline(game_id: String, peak: float, length: int) -> Array:
		var rng := RandomNumberGenerator.new()
		rng.seed = abs(hash(game_id))
		var week_peak: int = rng.randi_range(0, 2)
		var decay: float = rng.randf_range(0.65, 0.85)
		var noise: float = peak * 0.12
		var result: Array = []
		for i: int in length:
			var v: float
			if i < week_peak:
				v = peak * lerp(0.3, 1.0, float(i) / float(max(1, week_peak)))
			elif i == week_peak:
				v = peak
			else:
				v = peak * pow(decay, i - week_peak)
			v += rng.randf_range(-noise, noise)
			result.append(maxf(0.0, v))
		return result

	static func _console_for_era(era: String) -> String:
		match era:
			"era_dawn":   return "atari_2600"
			"era_8bit":   return "nes"
			"era_16bit":  return "snes"
			"era_3d":     return "ps1"
			"era_online": return "ps2"
			"era_modern": return "ps3"
			"era_hd":     return "ps4"
			_:            return "home_pc"


# ===========================================================================
# Detail pane update
# ===========================================================================

func _show_detail(game) -> void:
	_selected = game
	var hint: Node = _detail_pane.get_node_or_null("SelectHint")

	if game == null:
		if hint != null:
			hint.visible = true
		_detail_cover.visible = false
		_detail_title_lbl.text = ""
		_detail_studio_lbl.text = ""
		_detail_rating_val.text  = "—"
		_detail_sales_val.text   = "—"
		_detail_year_val.text    = "—"
		_detail_platform_val.text = "—"
		if _detail_genre_icon != null:
			_detail_genre_icon.texture = null
		if _detail_platform_icon != null:
			_detail_platform_icon.texture = null
		_detail_spark_ctrl.visible = false
		_detail_reviews_box.visible = false
		return

	if hint != null:
		hint.visible = false
	_detail_cover.visible = true
	_detail_spark_ctrl.visible = true
	_detail_reviews_box.visible = true

	var console_id: String = _GameCardNode._console_for_era(game.era_id)
	_detail_cover.populate(game.title, game.genre, game.theme_id, console_id)
	_detail_cover.size = Vector2(96, 128)

	_detail_title_lbl.text = game.title
	_detail_studio_lbl.text = game.studio

	_detail_rating_val.text = str(game.rating)
	_detail_rating_val.add_theme_color_override("font_color", _rating_color(game.rating))
	_detail_sales_val.text   = _fmt_sales(game.sales)
	_detail_year_val.text    = str(game.year)
	_detail_platform_val.text = game.platform

	# Genre and platform icons — era-matched style.
	var detail_style: int = IconAtlas.style_for_era(game.era_id)
	if _detail_genre_icon != null:
		_detail_genre_icon.texture = IconAtlas.icon_for_genre(game.genre, detail_style)
	if _detail_platform_icon != null:
		_detail_platform_icon.texture = IconAtlas.icon_for_console(console_id, detail_style)

	# Sparkline for detail.
	var peak: float = minf(game.sales / 10.0, 300.0) + 10.0
	_detail_spark_data = _GameCardNode._gen_sparkline(game.id, peak, 16)
	_detail_spark_ctrl.queue_redraw()

	# Reviews — 3 строки.
	for c: Node in _detail_reviews_box.get_children():
		c.queue_free()
	for i: int in 3:
		var text: String = _get_review(game, i)
		var row := _build_review_row(REVIEW_AVATARS[i], REVIEW_NAMES[i], text)
		_detail_reviews_box.add_child(row)


func _draw_detail_sparkline() -> void:
	if _detail_spark_data.is_empty():
		return
	var ctrl: Control = _detail_spark_ctrl
	var w: float = ctrl.size.x
	var h: float = ctrl.size.y
	if w < 4 or h < 4:
		return
	var max_val: float = 1.0
	for v: float in _detail_spark_data:
		if v > max_val:
			max_val = v
	var pts: PackedVector2Array = []
	var count: int = _detail_spark_data.size()
	for i: int in count:
		var x: float = float(i) / float(max(1, count - 1)) * w
		var y: float = h - (_detail_spark_data[i] / max_val) * (h - 4.0)
		pts.append(Vector2(x, y))
	if pts.size() >= 2:
		_detail_spark_ctrl.draw_polyline(pts, Colors.LIME_2, 2.0)
	_detail_spark_ctrl.draw_line(Vector2(0, h - 1), Vector2(w, h - 1), Colors.PAPER_4, 1.0)


func _get_review(game, idx: int) -> String:
	# Try AntigravityContent first.
	var ac: Node = _get_node_in_tree("AntigravityContent")
	if ac != null and ac.has_method("get_critic_review"):
		var bucket: String
		if game.rating >= 75:
			bucket = "positive"
		elif game.rating >= 55:
			bucket = "mixed"
		else:
			bucket = "negative"
		var text: String = ac.get_critic_review(game.genre, game.era_id, bucket)
		if text != "":
			return text
	# Fallback.
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(hash(game.id + str(idx)))
	var pos: Array[String] = [
		"Обязательная покупка для поклонников жанра.",
		"Отличный дизайн — один из лучших релизов года.",
		"Высокая планка исполнения, хорошая реиграбельность."
	]
	var neg: Array[String] = [
		"Мало нового по сравнению с конкурентами.",
		"Интересная механика, но слабая финальная часть.",
		"Технически сыро, идеи заслуживают внимания."
	]
	var pool: Array[String] = pos if game.rating >= 65 else neg
	return pool[rng.randi() % pool.size()]


func _build_review_row(avatar: String, name: String, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)

	var av := Label.new()
	av.text = avatar
	av.custom_minimum_size = Vector2(24, 0)
	row.add_child(av)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 0)
	row.add_child(vb)

	var nm := Label.new()
	nm.text = name
	nm.add_theme_font_size_override("font_size", 10)
	nm.add_theme_color_override("font_color", Colors.INK_SOFT)
	vb.add_child(nm)

	var tx := Label.new()
	tx.text = text
	tx.add_theme_font_size_override("font_size", 11)
	tx.add_theme_color_override("font_color", Colors.INK)
	tx.autowrap_mode = TextServer.AUTOWRAP_WORD
	tx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(tx)

	return row


# ===========================================================================
# Event handlers
# ===========================================================================

func _on_card_selected(game) -> void:
	_show_detail(game)


func _on_filter_changed() -> void:
	_apply_filter_sort()
	_update_grid_canvas_size()
	_scroll.get_v_scroll_bar().value = 0.0
	_last_scroll_y = -1.0
	_refresh_visible_cards()
	if _count_label != null:
		_count_label.text = "%d игр" % _filtered.size()


func _set_sort(mode: SortMode) -> void:
	_sort_mode = mode
	_sort_rating_btn.button_pressed = (mode == SortMode.RATING)
	_sort_year_btn.button_pressed   = (mode == SortMode.YEAR)
	_sort_sales_btn.button_pressed  = (mode == SortMode.SALES)
	_on_filter_changed()


func _close() -> void:
	dismissed.emit()
	queue_free()


# ===========================================================================
# Appear
# ===========================================================================

func appear() -> void:
	modulate = Color(1, 1, 1, 0)
	var tw := create_tween()
	tw.tween_property(self, "modulate", Color(1, 1, 1, 1), 0.15)


# ===========================================================================
# Style helpers
# ===========================================================================

func _style_panel() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Colors.PAPER
	return s


func _style_topbar() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Colors.PAPER_2
	s.border_width_bottom = 1
	s.border_color = Colors.PAPER_4
	s.content_margin_left   = 12
	s.content_margin_right  = 12
	s.content_margin_top    = 8
	s.content_margin_bottom = 8
	return s


func _style_detail() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Colors.PAPER_2
	s.border_width_left = 1
	s.border_color = Colors.PAPER_4
	s.content_margin_left   = 12
	s.content_margin_right  = 12
	s.content_margin_top    = 12
	s.content_margin_bottom = 12
	return s


func _style_stat_card() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Colors.PAPER
	s.corner_radius_top_left     = 4
	s.corner_radius_top_right    = 4
	s.corner_radius_bottom_left  = 4
	s.corner_radius_bottom_right = 4
	s.border_width_top    = 1
	s.border_width_bottom = 1
	s.border_width_left   = 1
	s.border_width_right  = 1
	s.border_color = Colors.PAPER_4
	s.content_margin_left   = 8
	s.content_margin_right  = 8
	s.content_margin_top    = 6
	s.content_margin_bottom = 6
	return s


# --- Format helpers ---------------------------------------------------------

func _rating_color(rating: int) -> Color:
	if rating >= 80:
		return Colors.LIME
	elif rating >= 60:
		return Colors.MUSTARD
	return Colors.MAGENTA


func _fmt_sales(sales: float) -> String:
	if sales >= 1_000_000.0:
		return "%.1fM" % (sales / 1_000_000.0)
	elif sales >= 1_000.0:
		return "%.0fK" % (sales / 1_000.0)
	return "%.0f" % sales


# --- Year range label -------------------------------------------------------

# Updates the "Годы XXXX—YYYY" label next to the year spinboxes.
# Shows the active filter range; if from==0, shows START_YEAR as the left bound.
func _update_year_range_label() -> void:
	if _year_range_label == null:
		return
	var from_display: int = _filter_year_from if _filter_year_from > 0 else TimeManager.START_YEAR
	var to_display: int   = _filter_year_to   if _filter_year_to   > 0 else TimeManager.get_year()
	_year_range_label.text = "Годы %d—%d" % [from_display, to_display]


# --- Tree helper ------------------------------------------------------------

func _get_node_in_tree(node_name: String) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name)
