extends Node

# TimeManager — игровое время (autoload).
# Единица времени Фазы 0 — неделя. Один tick = одна неделя.
# 52 недели = 1 игровой год.
# Графический режим: тикает по таймеру/нажатию. Headless: тикает вручную через advance().

signal tick(week: int)
signal year_changed(year: int)
# Проход 21 / A3 — голос Рассказчика реагирует на смену темпа/паузы в финале.
# speed_changed эмитится при любом изменении weeks_per_second через set_speed().
# pause_toggled эмитится при переходе weeks_per_second 0↔>0 (paused = true когда стало 0).
# В обычной игре сигналы безвредны — слушатель только Narrator (см. scripts/finale/narrator.gd).
signal speed_changed(new_speed: float)
signal pause_toggled(paused: bool)

const WEEKS_PER_YEAR: int = 52
const START_YEAR: int = 1977  # начало «Зари», home_pc уже на рынке

var current_week: int = 0
var weeks_per_second: float = 0.0  # 0 = ручной режим (по умолчанию)

var _accumulator: float = 0.0
# P5: счётчик «модал паузит время». Push/pop через open/close модала.
# Несколько одновременно открытых модалов держат счётчик > 0.
# НЕ затирает weeks_per_second — игрок не теряет выбранную скорость.
# Headless через advance() игнорирует — это flag только для _process tick'ов.
var _modal_pause_count: int = 0


func _process(delta: float) -> void:
	if _modal_pause_count > 0:
		return
	if weeks_per_second <= 0.0:
		return
	_accumulator += delta * weeks_per_second
	while _accumulator >= 1.0:
		_accumulator -= 1.0
		_advance_one()


func reset() -> void:
	current_week = 0
	_accumulator = 0.0
	_modal_pause_count = 0


func push_modal_pause() -> void:
	_modal_pause_count += 1


func pop_modal_pause() -> void:
	_modal_pause_count = max(0, _modal_pause_count - 1)


func is_paused_by_modal() -> bool:
	return _modal_pause_count > 0


func advance(weeks: int = 1) -> void:
	# Ручное продвижение времени. Используется headless-режимом и UI-кнопкой «дальше».
	for i in weeks:
		_advance_one()


func set_speed(weeks_per_sec: float) -> void:
	var prev_speed: float = weeks_per_second
	weeks_per_second = max(0.0, weeks_per_sec)
	if not is_equal_approx(prev_speed, weeks_per_second):
		speed_changed.emit(weeks_per_second)
		# pause_toggled — только при переходе границы 0 ↔ >0.
		var was_paused: bool = prev_speed <= 0.0
		var is_paused_now: bool = weeks_per_second <= 0.0
		if was_paused != is_paused_now:
			pause_toggled.emit(is_paused_now)


func pause() -> void:
	var was_paused: bool = weeks_per_second <= 0.0
	weeks_per_second = 0.0
	if not was_paused:
		speed_changed.emit(0.0)
		pause_toggled.emit(true)


# Текущий игровой год. Округление вниз: первые 52 недели — START_YEAR.
func get_year() -> int:
	return START_YEAR + int(current_week / WEEKS_PER_YEAR)


func _advance_one() -> void:
	var prev_year: int = get_year()
	current_week += 1
	tick.emit(current_week)
	var new_year: int = get_year()
	if new_year != prev_year:
		year_changed.emit(new_year)
