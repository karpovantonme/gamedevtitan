extends Node

# TimeManager — игровое время (autoload).
# Единица времени Фазы 0 — неделя. Один tick = одна неделя.
# 52 недели = 1 игровой год.
# Графический режим: тикает по таймеру/нажатию. Headless: тикает вручную через advance().

signal tick(week: int)

const WEEKS_PER_YEAR: int = 52
const START_YEAR: int = 1977  # начало «Зари», home_pc уже на рынке

var current_week: int = 0
var weeks_per_second: float = 0.0  # 0 = ручной режим (по умолчанию)

var _accumulator: float = 0.0


func _process(delta: float) -> void:
	if weeks_per_second <= 0.0:
		return
	_accumulator += delta * weeks_per_second
	while _accumulator >= 1.0:
		_accumulator -= 1.0
		_advance_one()


func reset() -> void:
	current_week = 0
	_accumulator = 0.0


func advance(weeks: int = 1) -> void:
	# Ручное продвижение времени. Используется headless-режимом и UI-кнопкой «дальше».
	for i in weeks:
		_advance_one()


func set_speed(weeks_per_sec: float) -> void:
	weeks_per_second = max(0.0, weeks_per_sec)


func pause() -> void:
	weeks_per_second = 0.0


# Текущий игровой год. Округление вниз: первые 52 недели — START_YEAR.
func get_year() -> int:
	return START_YEAR + int(current_week / WEEKS_PER_YEAR)


func _advance_one() -> void:
	current_week += 1
	tick.emit(current_week)
