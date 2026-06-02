extends Node

# Autoload "TimeManager". One tick = one in-game week; 52 weeks = one year.
# Graphic mode: driven by _process accumulator. Headless: caller drives via advance().

signal tick(week: int)
signal year_changed(year: int)
# speed_changed: fired on any set_speed() call that changes the value.
# pause_toggled: fired only when crossing the 0↔>0 boundary (paused=true means speed became 0).
# Both are harmless in normal play — only Narrator (scripts/finale/narrator.gd) listens.
signal speed_changed(new_speed: float)
signal pause_toggled(paused: bool)

const WEEKS_PER_YEAR: int = 52
const START_YEAR: int = 1977  # dawn era start; home PCs already on the market

var current_week: int = 0
var weeks_per_second: float = 0.0  # 0 = manual mode (default)

var _accumulator: float = 0.0
# Modal pause counter: push/pop via open/close of any modal.
# Multiple open modals keep the counter > 0.
# Does NOT clear weeks_per_second — the player's chosen speed is preserved.
# advance() in headless mode ignores this; it only gates _process ticks.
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
	# Manual time advance. Used by headless mode and the "next" UI button.
	for i in weeks:
		_advance_one()


func set_speed(weeks_per_sec: float) -> void:
	var prev_speed: float = weeks_per_second
	weeks_per_second = max(0.0, weeks_per_sec)
	if not is_equal_approx(prev_speed, weeks_per_second):
		speed_changed.emit(weeks_per_second)
		# pause_toggled only fires when crossing the 0↔>0 boundary.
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


# Floor division: first 52 weeks all belong to START_YEAR.
func get_year() -> int:
	return START_YEAR + int(current_week / WEEKS_PER_YEAR)


func _advance_one() -> void:
	var prev_year: int = get_year()
	current_week += 1
	tick.emit(current_week)
	var new_year: int = get_year()
	if new_year != prev_year:
		year_changed.emit(new_year)
