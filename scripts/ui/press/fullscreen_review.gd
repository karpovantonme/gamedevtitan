class_name FullscreenReview
extends Control

# P20-A5: Полноэкранный газетный разворот рецензии.
# Показывается для топ-3 рецензий каждого релиза (по score).
# Обычные рецензии (не топ-3) используют CinematicReview (ModalBase 30/40/30).
#
# Триггер: GameState.fullscreen_review_requested(critic_id, project, score, full_text)
#           ← emit'ится из CriticsManager._emit_top3_reviews_for_project()
#           после того как пришли все ожидаемые рецензии ИЛИ сработал fallback-таймер.
#
# Layout — газетный stretch:
#   Backdrop (dark scrim)
#   PaperBg (PanelContainer, cream #F5EFDC тон)
#     Header (publication name, логотип-монограмма, дата)
#     HSeparator
#     Title (RichTextLabel, typewriter, большой жирный)
#     IllustrationRow (GameCover | ReviewBody | CriticAvatar)
#     HSeparator
#     Footer (ScoreLabel цветной, кнопка «Закрыть»)
#
# BBcode-эффекты: rainbow / shake / wave на эмоциональные слова.
# Era-зависимый размер шрифта заголовка.
# Fade-in 0.4s при появлении, fade-out 0.2s при закрытии.

const TYPEWRITER_SPEED: float = 0.025  # секунд на символ

# Бумажный тон — тёплый кремовый (газетный placeholder).
const PAPER_CREAM: Color    = Color("#F5EFDC")
const PAPER_CREAM_DARK: Color = Color("#E8DFC4")  # для header bg
const INK_DARK: Color       = Color("#1A1A1A")
const INK_MEDIUM: Color     = Color("#3D3020")
const BACKDROP_COLOR: Color = Color(0.05, 0.04, 0.03, 0.88)

# Размеры шрифта заголовка по эре.
const TITLE_FONT_SIZE_DEFAULT: int = 32
const TITLE_FONT_SIZE_DAWN: int    = 36

# Геометрия.
const PAPER_SIDE_MARGIN: int   = 56
const PAPER_TOP_MARGIN: int    = 40
const PAPER_BOTTOM_MARGIN: int = 32
const COVER_SIZE: Vector2      = Vector2(200, 260)
const AVATAR_SIZE: Vector2     = Vector2(100, 100)

# Пары слов для BBcode-украшений (eng/rus — оба варианта на случай mixed контента).
const RAINBOW_WORDS: Array[String] = [
	"впечатляюще", "гениально", "шедевр", "блестяще", "великолепно",
	"masterpiece", "brilliant", "stunning",
]
const SHAKE_WORDS: Array[String] = [
	"провал", "катастрофа", "провалился", "катастрофический", "провальный",
	"catastrophe", "disaster", "terrible",
]
const WAVE_WORDS: Array[String] = [
	"магия", "волшебно", "волшебство", "чарует", "зачаровывает",
	"magic", "magical", "enchanting",
]

var _full_body_text: String = ""
var _displayed_chars: int   = 0
var _typewriter_timer: float = 0.0
var _typewriter_running: bool = false

# Нода строится программно через _build_layout() — сцена .tscn содержит только
# корневой Control и загружает этот скрипт. Все узлы создаются здесь.
# Это избегает проблем с .uid и binary .tscn в git.

# Refs созданных узлов (устанавливаются в _build_layout).
var _title_rl: RichTextLabel
var _body_rl: RichTextLabel
var _score_lbl: Label
var _pub_name_lbl: Label
var _date_lbl: Label
var _pub_mono_lbl: Label
var _game_cover_ctrl: Control    # placeholder прямоугольник
var _critic_avatar_lbl: Label    # инициалы критика
var _close_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)
	_build_layout()


func _build_layout() -> void:
	# --- Backdrop (полупрозрачный тёмный фон) ---
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = BACKDROP_COLOR
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	# Клик по backdrop = закрытие.
	var backdrop_btn := Button.new()
	backdrop_btn.flat = true
	backdrop_btn.focus_mode = Control.FOCUS_NONE
	backdrop_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop_btn.pressed.connect(_on_close_pressed)
	backdrop.add_child(backdrop_btn)

	# --- CenterContainer для paper ---
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	# --- PaperBg ---
	var paper := PanelContainer.new()
	paper.name = "PaperBg"
	paper.mouse_filter = Control.MOUSE_FILTER_STOP
	paper.custom_minimum_size = Vector2(900, 560)
	var paper_style := StyleBoxFlat.new()
	paper_style.bg_color = PAPER_CREAM
	paper_style.border_color = INK_MEDIUM
	paper_style.set_border_width_all(2)
	paper_style.corner_radius_top_left     = Spacing.R_XL
	paper_style.corner_radius_top_right    = Spacing.R_XL
	paper_style.corner_radius_bottom_left  = Spacing.R_XL
	paper_style.corner_radius_bottom_right = Spacing.R_XL
	paper_style.shadow_color  = Color(0.0, 0.0, 0.0, 0.45)
	paper_style.shadow_offset = Vector2(4, 6)
	paper_style.shadow_size   = 0
	paper.add_theme_stylebox_override("panel", paper_style)
	center.add_child(paper)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    PAPER_TOP_MARGIN)
	margin.add_theme_constant_override("margin_bottom", PAPER_BOTTOM_MARGIN)
	margin.add_theme_constant_override("margin_left",   PAPER_SIDE_MARGIN)
	margin.add_theme_constant_override("margin_right",  PAPER_SIDE_MARGIN)
	paper.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	# --- Header ---
	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 12)
	vbox.add_child(header)

	# Publication logo — монограмма-квадрат.
	_pub_mono_lbl = Label.new()
	_pub_mono_lbl.name = "PublicationMono"
	_pub_mono_lbl.custom_minimum_size = Vector2(52, 52)
	_pub_mono_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pub_mono_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_pub_mono_lbl.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_pub_mono_lbl.add_theme_color_override("font_color", PAPER_CREAM)
	var mono_style := StyleBoxFlat.new()
	mono_style.bg_color = INK_DARK
	mono_style.corner_radius_top_left     = 6
	mono_style.corner_radius_top_right    = 6
	mono_style.corner_radius_bottom_left  = 6
	mono_style.corner_radius_bottom_right = 6
	_pub_mono_lbl.add_theme_stylebox_override("normal", mono_style)
	_pub_mono_lbl.text = "P"
	header.add_child(_pub_mono_lbl)

	var pub_vbox := VBoxContainer.new()
	pub_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(pub_vbox)

	_pub_name_lbl = Label.new()
	_pub_name_lbl.name = "PublicationName"
	_pub_name_lbl.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_pub_name_lbl.add_theme_color_override("font_color", INK_DARK)
	_pub_name_lbl.text = "Издание"
	pub_vbox.add_child(_pub_name_lbl)

	_date_lbl = Label.new()
	_date_lbl.name = "DateLabel"
	_date_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_date_lbl.add_theme_color_override("font_color", INK_MEDIUM)
	_date_lbl.text = ""
	pub_vbox.add_child(_date_lbl)

	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_spacer)

	# --- Separator ---
	var sep_top := HSeparator.new()
	sep_top.add_theme_color_override("color", PAPER_CREAM_DARK)
	sep_top.add_theme_constant_override("separation", 2)
	vbox.add_child(sep_top)

	# --- Title (RichTextLabel, typewriter позже) ---
	_title_rl = RichTextLabel.new()
	_title_rl.name = "Title"
	_title_rl.bbcode_enabled = true
	_title_rl.fit_content = true
	_title_rl.scroll_active = false
	_title_rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_rl.add_theme_font_size_override("normal_font_size", TITLE_FONT_SIZE_DEFAULT)
	_title_rl.add_theme_color_override("default_color", INK_DARK)
	_title_rl.text = ""
	vbox.add_child(_title_rl)

	# --- Illustration row ---
	var illus_row := HBoxContainer.new()
	illus_row.name = "IllustrationRow"
	illus_row.add_theme_constant_override("separation", 20)
	illus_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(illus_row)

	# GameCover placeholder.
	_game_cover_ctrl = _make_cover_placeholder()
	illus_row.add_child(_game_cover_ctrl)

	# ReviewBody.
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	illus_row.add_child(body_scroll)

	_body_rl = RichTextLabel.new()
	_body_rl.name = "ReviewBody"
	_body_rl.bbcode_enabled = true
	_body_rl.fit_content = true
	_body_rl.scroll_active = false
	_body_rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_rl.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	_body_rl.add_theme_font_size_override("normal_font_size", Spacing.FS_BODY + 1)
	_body_rl.add_theme_color_override("default_color", INK_MEDIUM)
	_body_rl.text = ""
	body_scroll.add_child(_body_rl)

	# CriticAvatar.
	_critic_avatar_lbl = Label.new()
	_critic_avatar_lbl.name = "CriticAvatar"
	_critic_avatar_lbl.custom_minimum_size = AVATAR_SIZE
	_critic_avatar_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_critic_avatar_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_critic_avatar_lbl.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_critic_avatar_lbl.add_theme_color_override("font_color", PAPER_CREAM)
	var avatar_style := StyleBoxFlat.new()
	avatar_style.bg_color = INK_MEDIUM
	avatar_style.corner_radius_top_left     = Spacing.R_XL
	avatar_style.corner_radius_top_right    = Spacing.R_XL
	avatar_style.corner_radius_bottom_left  = Spacing.R_XL
	avatar_style.corner_radius_bottom_right = Spacing.R_XL
	_critic_avatar_lbl.add_theme_stylebox_override("normal", avatar_style)
	_critic_avatar_lbl.text = "?"
	illus_row.add_child(_critic_avatar_lbl)

	# --- Separator ---
	var sep_bot := HSeparator.new()
	sep_bot.add_theme_color_override("color", PAPER_CREAM_DARK)
	sep_bot.add_theme_constant_override("separation", 2)
	vbox.add_child(sep_bot)

	# --- Footer ---
	var footer := HBoxContainer.new()
	footer.name = "FooterBox"
	footer.add_theme_constant_override("separation", 12)
	vbox.add_child(footer)

	_score_lbl = Label.new()
	_score_lbl.name = "ScoreLabel"
	_score_lbl.add_theme_font_size_override("font_size", 48)
	_score_lbl.add_theme_color_override("font_color", Colors.MUSTARD)
	_score_lbl.text = "—/100"
	footer.add_child(_score_lbl)

	var footer_spacer := Control.new()
	footer_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(footer_spacer)

	_close_btn = Button.new()
	_close_btn.name = "CloseButton"
	_close_btn.text = "Закрыть"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.pressed.connect(_on_close_pressed)
	footer.add_child(_close_btn)


# Заглушка-коробка для GameCover (процедурный прямоугольник).
func _make_cover_placeholder() -> Control:
	var wrap := PanelContainer.new()
	wrap.name = "GameCover"
	wrap.custom_minimum_size = COVER_SIZE
	var cov_style := StyleBoxFlat.new()
	cov_style.bg_color     = INK_MEDIUM
	cov_style.border_color = PAPER_CREAM_DARK
	cov_style.set_border_width_all(2)
	cov_style.corner_radius_top_left     = 6
	cov_style.corner_radius_top_right    = 6
	cov_style.corner_radius_bottom_left  = 6
	cov_style.corner_radius_bottom_right = 6
	wrap.add_theme_stylebox_override("panel", cov_style)
	var cover_lbl := Label.new()
	cover_lbl.text = "ОБЛОЖКА"
	cover_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cover_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	cover_lbl.add_theme_color_override("font_color", PAPER_CREAM_DARK)
	cover_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	wrap.add_child(cover_lbl)
	return wrap


# === PUBLIC API ===

# Заполнить разворот данными из системы рецензий.
# critic_data — словарь критика из CriticsManager (_critic_state или GameState.critics).
# project     — объект Project (для названия, жанра и т.д.).
# score       — итоговый балл рецензии (0..100).
# full_text   — полный текст рецензии (quote) — прогоняется через _enhance_with_bbcode.
func populate(critic_data: Dictionary, project: Project, score: int, full_text: String) -> void:
	if _pub_name_lbl == null:
		return  # _build_layout не завершён — защита

	# Header.
	var pub_name: String = String(critic_data.get("publication_name", ""))
	if pub_name == "":
		# Запасной путь: ищем publication_id в state.
		var cid: String = String(critic_data.get("id", ""))
		var pub_id: String = CriticsManager.get_publication_id(cid)
		pub_name = _publication_display_name(pub_id)
	_pub_name_lbl.text = pub_name if pub_name != "" else "Пресса"

	var pub_initials: String = _make_initials(pub_name if pub_name != "" else "П")
	if _pub_mono_lbl != null:
		_pub_mono_lbl.text = pub_initials.left(2)

	# Дата — текущий год из TimeManager.
	if _date_lbl != null:
		var year: int = TimeManager.START_YEAR + int(TimeManager.current_week / TimeManager.WEEKS_PER_YEAR)
		_date_lbl.text = "Выпуск %d" % year

	# Заголовок — имя критика + «рецензирует» + название игры.
	var critic_name: String = String(critic_data.get("name", ""))
	var project_title: String = project.title if project != null else "игра"
	var review_title: String
	if critic_name != "":
		review_title = "[b]%s рецензирует «%s»[/b]" % [critic_name, project_title]
	else:
		review_title = "[b]Рецензия на «%s»[/b]" % project_title
	if _title_rl != null:
		_title_rl.text = review_title
		_apply_era_title_font()

	# Avatar — инициалы критика.
	if _critic_avatar_lbl != null:
		_critic_avatar_lbl.text = _make_initials(critic_name if critic_name != "" else "К").left(2)

	# Score.
	if _score_lbl != null:
		_score_lbl.text = "%d/100" % score
		_score_lbl.add_theme_color_override("font_color", _color_for_score(score))

	# Body text — BBcode-обогащение + typewriter-старт.
	var raw_text: String = full_text
	if raw_text == "":
		raw_text = "Эта игра произвела неоднозначное впечатление. Команда явно вложила душу, но результат говорит сам за себя — %d баллов из 100." % score
	_full_body_text = _enhance_with_bbcode(raw_text, critic_data)
	_displayed_chars = 0
	_typewriter_timer = 0.0
	_typewriter_running = true
	if _body_rl != null:
		_body_rl.bbcode_enabled = true
		_body_rl.text = ""


# Запустить fade-in анимацию.
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.4)


# === TYPEWRITER ===

func _process(delta: float) -> void:
	if not _typewriter_running or _body_rl == null:
		return
	_typewriter_timer += delta
	var target_chars: int = int(_typewriter_timer / TYPEWRITER_SPEED)
	if target_chars > _displayed_chars:
		_displayed_chars = min(target_chars, _full_body_text.length())
		_body_rl.text = _full_body_text.substr(0, _displayed_chars)
		if _displayed_chars >= _full_body_text.length():
			_typewriter_running = false
			# Показать всё полностью через visible_characters=-1 (bbcode-safe).
			_body_rl.text = _full_body_text


# === BBcode ENHANCEMENT ===

func _enhance_with_bbcode(text: String, _critic_data: Dictionary) -> String:
	var enhanced: String = text
	# [rainbow] для восторженных слов.
	for word in RAINBOW_WORDS:
		if enhanced.findn(word) >= 0:
			enhanced = _replace_word_case_insensitive(
				enhanced, word,
				"[rainbow freq=0.5 sat=0.8 val=0.8]%s[/rainbow]" % word
			)
	# [shake] для катастрофических слов.
	for word in SHAKE_WORDS:
		if enhanced.findn(word) >= 0:
			enhanced = _replace_word_case_insensitive(
				enhanced, word,
				"[shake rate=10 level=4]%s[/shake]" % word
			)
	# [wave] для волшебных слов.
	for word in WAVE_WORDS:
		if enhanced.findn(word) >= 0:
			enhanced = _replace_word_case_insensitive(
				enhanced, word,
				"[wave amp=20 freq=3]%s[/wave]" % word
			)
	return enhanced


# Замена слова без учёта регистра (первое вхождение).
func _replace_word_case_insensitive(source: String, word: String, replacement: String) -> String:
	var idx: int = source.findn(word)
	if idx < 0:
		return source
	# Берём оригинальный кусок (сохраняет регистр) и заменяем.
	return source.left(idx) + replacement + source.right(source.length() - idx - word.length())


# === HELPERS ===

func _color_for_score(score: int) -> Color:
	if score >= 80:
		return Color(0.25, 0.70, 0.25, 1.0)   # зелёный
	elif score >= 60:
		return Colors.MUSTARD                   # жёлтый
	elif score >= 40:
		return Color(0.85, 0.55, 0.15, 1.0)   # оранжевый
	return Color(0.80, 0.22, 0.18, 1.0)        # красный


func _make_initials(name: String) -> String:
	var parts: PackedStringArray = name.split(" ", false)
	var result: String = ""
	for p in parts:
		if p.length() > 0:
			result += p[0].to_upper()
	return result


# Привести publication_id к читаемому названию.
# Если publications.json загружен — берём оттуда. Иначе — capitalize id.
func _publication_display_name(pub_id: String) -> String:
	if pub_id == "" or pub_id == "unknown":
		return "Редакция"
	# Попытаться получить из ContentLoader если метод есть.
	if ContentLoader.has_method("get_publication"):
		var pub_data: Dictionary = ContentLoader.call("get_publication", pub_id)
		var name_val: String = String(pub_data.get("name", ""))
		if name_val != "":
			return name_val
	# Fallback — читаемый вид id (pub_megapress → Megapress).
	return pub_id.replace("pub_", "").capitalize()


# Era-зависимый стиль заголовка.
func _apply_era_title_font() -> void:
	if _title_rl == null:
		return
	var era_id: String = String(EraManager.current_era().get("id", ""))
	match era_id:
		"era_dawn":
			_title_rl.add_theme_font_size_override("normal_font_size", TITLE_FONT_SIZE_DAWN)
			_title_rl.add_theme_color_override("default_color", INK_DARK)
		"era_modern", "era_future1", "era_future2_distributed":
			_title_rl.add_theme_font_size_override("normal_font_size", TITLE_FONT_SIZE_DEFAULT)
			_title_rl.add_theme_color_override("default_color", Color("#0A0A0A"))
		_:
			_title_rl.add_theme_font_size_override("normal_font_size", TITLE_FONT_SIZE_DEFAULT)
			_title_rl.add_theme_color_override("default_color", INK_DARK)




# === INPUT & CLOSE ===

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			if _typewriter_running:
				# Первое ESC — мгновенно завершить typewriter.
				_typewriter_running = false
				if _body_rl != null:
					_body_rl.text = _full_body_text
			else:
				_on_close_pressed()
			get_viewport().set_input_as_handled()


func _on_close_pressed() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(queue_free)
