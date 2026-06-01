extends Control

# P21 / B1 — E5: preload для FinaleStateConst (доступ к enum).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")
# Pass 24 / Agent-B — sand mini-game scene (drawing on sand) appended after
# the 60-second auto-cinematic regression. Brief: §5.2 of the finale shaping
# document, 2026-05-30 update.
const SandMinigameScript = preload("res://scripts/finale/sand_minigame.gd")

# Проход 21 / A6 — Концовка «Жадный».
#
# Условие: bankruptcy_history == true OR money < 0
# (FinaleManager.choose_ending → GREEDY).
#
# Визуал placeholder:
#   - ColorRect серый, постепенно темнеет за 60 секунд (Tween alpha + color)
#   - Каждые 5 секунд — Label «Эпоха N» (откат от Era 9 назад к Era 1)
#   - Финальный кадр: Label «=====» (деревянные счёты ASCII)
#   - 4 реплики end_greedy_1..4 через Narrator.react()
#   - Legacy негативный текст из _level_3_data (Антонов!)
#   - Длительность 60 секунд
#
# Pass 24 — after the auto-cinematic the scene hands off to SandMinigame
# (~30 s of player-driven drawing + a stick-figure pathwalk + fade) before
# completing the GREEDY ending. The original labels / abacus / regression
# tween are preserved as the lead-in; the mini-game appears on top with the
# darkened background still visible at 50% alpha behind it.
#
# Аудио: voice_end_greedy_N.ogg — пустые строки, Антон запишет позже.

const ENDING_DURATION_SEC: float = 60.0
const BG_START_COLOR: Color = Color(0.55, 0.55, 0.55, 1.0)
const BG_END_COLOR: Color = Color(0.0, 0.0, 0.0, 1.0)
const BG_PATH: String = "res://art/finale/greedy.png"
# Метки «отката эпох»: каждые 5 сек меняем
const ERA_LABELS: Array = [
	"Эра 9: Распределённые миры",
	"Эра 8: Облачные платформы",
	"Эра 7: Мобильный рынок",
	"Эра 6: HD-консоли",
	"Эра 5: Первые 3D",
	"Эра 4: 16-битные хиты",
	"Эра 3: 8-битная классика",
	"Эра 2: Аркадный бум",
	"Эра 1: Рассвет",
	"",  # деревянные счёты
]

@onready var _bg: ColorRect = $BG
@onready var _era_label: Label = $VBox/EraLabel
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _abacus_label: Label = $VBox/AbacusLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel

var _elapsed: float = 0.0
var _era_tick: float = 0.0
var _era_index: int = 0
var _sequence_done: bool = false
# Pass 24 — guard so the mini-game is spawned exactly once and finishing the
# ending is gated on its completion signal.
var _minigame_spawned: bool = false
var _minigame: Control = null

var _narrator_lines: Array[String] = [
	"[TODO Антон: end_greedy_1] Ты выжимал всё. Людей, время, рынок. Рынок запомнил.",
	"[TODO Антон: end_greedy_2]",  # регрессия — без слов (placeholder)
	"[TODO Антон: end_greedy_3] Вот они, твои миллиарды. Десять в девятой степени деревянных костяшек. Посчитай, если хочешь.",
	"[TODO Антон: end_greedy_4] Четвёртая мировая будет на палках и копьях. Спасибо тебе.",
]
# Таймы для реплик (в секундах от старта)
var _narrator_timings: Array[float] = [2.0, 18.0, 50.0, 56.0]
var _narrator_fired: Array[bool] = [false, false, false, false]
var _narrator_keys: Array[String] = [
	"end_greedy_1", "end_greedy_2", "end_greedy_3", "end_greedy_4"
]


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_load_legacy_text()
	_start_bg_tween()


func _process(delta: float) -> void:
	_elapsed += delta
	_era_tick += delta

	# Откат эпох каждые 5 секунд
	if _era_tick >= 5.0 and _era_index < ERA_LABELS.size():
		_era_tick = 0.0
		_era_label.text = ERA_LABELS[_era_index]
		_era_index += 1
		if _era_index >= ERA_LABELS.size():
			_show_abacus()

	# Реплики по таймингам
	for i in range(_narrator_timings.size()):
		if not _narrator_fired[i] and _elapsed >= _narrator_timings[i]:
			_narrator_fired[i] = true
			_show_narrator_line(i)
			_narrator_react(_narrator_keys[i])

	# Pass 24 — after the auto-cinematic ends, spawn the sand mini-game
	# instead of completing the ending immediately. The ending is finalised
	# once the mini-game emits `minigame_finished` (~30 s later).
	if not _sequence_done and _elapsed >= ENDING_DURATION_SEC:
		_sequence_done = true
		_spawn_sand_minigame()


# ---------- UI builder ----------

func _build_ui() -> void:
	# Background: real PNG under the darkening overlay, ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		move_child(tex, 0)
		# Start transparent — Tween darkens it to opaque black over ENDING_DURATION_SEC.
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)
	else:
		_bg.color = BG_START_COLOR

	_era_label.text = ERA_LABELS[0]
	_era_index = 1
	_era_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_era_label.add_theme_font_size_override("font_size", 18)
	_era_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8, 1.0))

	_narrator_label.text = ""
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 18)
	_narrator_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.85, 1.0))

	_abacus_label.text = ""
	_abacus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_abacus_label.add_theme_font_size_override("font_size", 24)
	_abacus_label.add_theme_color_override("font_color", Color(0.7, 0.6, 0.4, 1.0))
	_abacus_label.visible = false

	_legacy_label.text = ""
	_legacy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legacy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legacy_label.add_theme_font_size_override("font_size", 13)
	_legacy_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5, 0.8))
	_legacy_label.visible = false


func _load_legacy_text() -> void:
	var legacy_text: String = ""
	if Engine.has_singleton("FinaleManager"):
		legacy_text = FinaleManager.get_legacy_level_3_for_branch("negative")
	else:
		legacy_text = "Студия достигла всех высот. К 2030 году индустрия регрессировала — " \
			+ "игры опять считают на счётах, фанаты ушли в книги. " \
			+ "Где-то это ваша заслуга: каждый раз, когда был выбор, вы выбирали деньги. " \
			+ "И вы их получили. Они в вас сейчас, как тёплый чай в холодный вечер. " \
			+ "И вы сидите один."
	_legacy_label.text = legacy_text


func _start_bg_tween() -> void:
	var tw: Tween = create_tween()
	tw.set_ease(Tween.EASE_IN)
	tw.set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_bg, "color", BG_END_COLOR, ENDING_DURATION_SEC)


func _show_abacus() -> void:
	_abacus_label.visible = true
	_abacus_label.text = "○●○●○●○●○●  ○●○●○●○●○●  ○●○●○●○●○●\n= = = = = = = = = = =\n[счёты]"
	_legacy_label.visible = true
	var tw: Tween = create_tween()
	tw.tween_property(_legacy_label, "modulate:a", 1.0, 4.0)


func _show_narrator_line(idx: int) -> void:
	if idx < _narrator_lines.size() and not _narrator_lines[idx].is_empty():
		_narrator_label.text = _narrator_lines[idx]


func _narrator_react(key: String) -> void:
	if Engine.has_singleton("Narrator"):
		Narrator.react(key)


# ---------- Завершение ----------

func _on_finish() -> void:
	# P21 / B1 — E5: complete_ending() вместо прямого GameState.finale_layer = 6.
	FinaleManager.complete_ending(FinaleStateConst.Ending.GREEDY)
	# Нет кнопки «Начать заново» — концовка просто затухает в чёрном


# ---------- Pass 24 / Agent-B — Sand mini-game hand-off ----------

func _spawn_sand_minigame() -> void:
	if _minigame_spawned:
		return
	_minigame_spawned = true

	# Dim the auto-cinematic backdrop so the sand panel reads as the focal
	# element. We keep the era / narrator labels in place — they have already
	# played their last line ("Четвёртая мировая будет на палках и копьях").
	if is_instance_valid(_bg):
		# At this point the regression tween has driven _bg to BG_END_COLOR
		# (opaque black or the PNG-darkening end colour). Knock it down to
		# half so the sand panel sits above a recognisable cave silhouette.
		var dim_tw: Tween = create_tween()
		dim_tw.tween_property(_bg, "modulate:a", 0.5, 0.8)

	_minigame = SandMinigameScript.new()
	_minigame.name = "SandMinigame"
	add_child(_minigame)
	_minigame.minigame_finished.connect(_on_sand_minigame_finished)


func _on_sand_minigame_finished() -> void:
	_on_finish()
