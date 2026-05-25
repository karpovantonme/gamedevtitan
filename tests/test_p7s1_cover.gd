extends Node

# Проход 7 / Этап 1 — disposable injector для скриншот-проверки процедурных
# обложек (GameCover) без полной партии.
#
# Запуск:
#   Godot --path . -- --p7s1-cover
#
# Делает: skip prologue → строит grid 4×3 = 12 обложек разных комбинаций
# (жанр × тема × эпоха) поверх ColorRect-фона → ждёт 1.0с до отрисовки →
# сохраняет /tmp/p7s1-cover.png → quit(0).
#
# Цель снимка: убедиться, что обложки различаются между эпохами (era_dawn /
# era_8bit / era_16bit) и между жанрами/темами. PO смотрит на сетку и решает,
# где докрутить мотив/стиль.

const SNAPSHOT_PATH: String = "/tmp/p7s1-cover.png"
const PRE_INJECT_WAIT: float = 1.0
const POST_BUILD_WAIT: float = 1.0

# 12 комбинаций — каждая строка эпохи имеет 4 разных жанра×тем.
# Консоли подобраны так, чтобы era_id попадало в нужную эпоху:
#   home_pc / arcade_box / handheld_a → era_dawn
#   home_console_a / handheld_b / pc_8bit → era_8bit
#   home_console_b / advanced_pc → era_16bit
const SAMPLE_GAMES: Array = [
	# era_dawn (3:4 brown-wood plaque, толстая рамка)
	{"title": "Тёмное Подземелье", "genre": "rpg",        "theme": "fantasy",         "console": "home_pc"},
	{"title": "Звёздный Курьер",   "genre": "shooter",    "theme": "sci_fi",          "console": "arcade_box"},
	{"title": "Загадка Полночи",   "genre": "puzzle",     "theme": "mystery",         "console": "handheld_a"},
	{"title": "Гонка Богов",       "genre": "racing",     "theme": "historical",      "console": "arcade_box"},
	# era_8bit (золотой шильдик, mustard tag)
	{"title": "Прыжок Сказочника", "genre": "platformer", "theme": "fairytale",       "console": "home_console_a"},
	{"title": "Принц Болот",       "genre": "adventure",  "theme": "post_apocalypse", "console": "handheld_b"},
	{"title": "Бизнес-Атака",      "genre": "strategy",   "theme": "business",        "console": "pc_8bit"},
	{"title": "Олимпия 8",         "genre": "sports",     "theme": "sports",          "console": "home_console_a"},
	# era_16bit (gradient stripe, drop-shadow)
	{"title": "Холодный Фронт",    "genre": "shooter",    "theme": "military",        "console": "home_console_b"},
	{"title": "Тени над Городом",  "genre": "action",     "theme": "dystopia",        "console": "home_console_b"},
	{"title": "Магия и Сталь",     "genre": "rpg",        "theme": "fantasy",         "console": "advanced_pc"},
	{"title": "Жилищный Менеджер", "genre": "simulation", "theme": "business",        "console": "advanced_pc"},
]

const COVER_W: float = 140.0
const COVER_H: float = 186.0  # 3:4 крупнее DEFAULT — снимок будет читаться
const COLS: int = 4
const ROWS: int = 3
const PAD_X: float = 20.0
const PAD_Y: float = 36.0  # доп. место под подпись


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== P7-S1 cover grid injector: старт ===")
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		print("[P7-S1] force_complete prologue")
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	await _wait(PRE_INJECT_WAIT)
	# Строим overlay-Control поверх всего UI.
	var root := Control.new()
	root.name = "P7S1CoverGrid"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().root.add_child(root)
	# Фон — paper-полотно (отделяем от UI студии).
	var bg := ColorRect.new()
	bg.color = Colors.PAPER
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	# Header.
	var header := Label.new()
	header.text = "GameCover grid — 12 комбинаций (era_dawn → era_8bit → era_16bit)"
	header.add_theme_color_override("font_color", Colors.INK)
	header.position = Vector2(40, 20)
	header.size = Vector2(1200, 30)
	root.add_child(header)
	# Era-метки слева (по строкам).
	var era_labels: Array[String] = ["era_dawn (1972-1982)", "era_8bit (1983-1990)", "era_16bit (1989-1995)"]
	for row in ROWS:
		var lbl := Label.new()
		lbl.text = era_labels[row]
		lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		lbl.position = Vector2(8, 70 + float(row) * (COVER_H + PAD_Y))
		lbl.size = Vector2(140, 20)
		lbl.rotation = 0
		root.add_child(lbl)
	# Сетка обложек.
	var origin_x: float = 160.0
	var origin_y: float = 60.0
	for i in SAMPLE_GAMES.size():
		var row: int = i / COLS
		var col: int = i % COLS
		var data: Dictionary = SAMPLE_GAMES[i]
		# Подпись над обложкой — жанр/тема (helpful для ревью).
		var meta_lbl := Label.new()
		var g: Dictionary = ContentLoader.get_genre(String(data["genre"]))
		var t: Dictionary = ContentLoader.get_theme(String(data["theme"]))
		meta_lbl.text = "%s · %s" % [String(g.get("name", data["genre"])), String(t.get("name", data["theme"]))]
		meta_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
		meta_lbl.position = Vector2(
			origin_x + float(col) * (COVER_W + PAD_X),
			origin_y + float(row) * (COVER_H + PAD_Y) - 22.0
		)
		meta_lbl.size = Vector2(COVER_W, 18)
		root.add_child(meta_lbl)
		# Сама обложка.
		var cover := GameCover.new()
		cover.custom_minimum_size = Vector2(COVER_W, COVER_H)
		cover.size = Vector2(COVER_W, COVER_H)
		cover.position = Vector2(
			origin_x + float(col) * (COVER_W + PAD_X),
			origin_y + float(row) * (COVER_H + PAD_Y)
		)
		cover.populate(
			String(data["title"]),
			String(data["genre"]),
			String(data["theme"]),
			String(data["console"]),
		)
		root.add_child(cover)
	print("[P7-S1] grid построен: %d обложек" % SAMPLE_GAMES.size())
	await _wait(POST_BUILD_WAIT)
	_take_snapshot(SNAPSHOT_PATH)
	await _wait(0.3)
	print("=== P7-S1 cover grid injector: OK ===")
	get_tree().quit(0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _take_snapshot(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P7-S1] no viewport")
		return
	var tex: ViewportTexture = vp.get_texture()
	if tex == null:
		printerr("[P7-S1] no viewport texture")
		return
	var img: Image = tex.get_image()
	if img == null:
		printerr("[P7-S1] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[P7-S1] save_png failed err=%d path=%s" % [err, path])
		return
	print("[P7-S1] snapshot saved → %s (size %dx%d)" % [path, img.get_width(), img.get_height()])
