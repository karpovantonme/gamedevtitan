extends Node

# MediaMultipliers — Проход 13 / MediaTrends.
# Autoload "MediaMultipliers". Слушает TimeManager.tick, каждый новый игровой год
# опрашивает AntigravityContent.get_media_event_for_year(year) и активирует
# мультипликатор продаж для соответствующих жанров на DURATION_WEEKS недель.
#
# Публичный API:
#   MediaMultipliers.get_active_multiplier(genre_id, week) -> float   (default 1.0)
#   MediaMultipliers.list_active_events()                  -> Array   (активные эффекты)
#
# Сигналы:
#   media_event_started(event_data: Dictionary)  — при активации нового события.
#   decade_trend_changed(trend_data: Dictionary) — при смене тренда десятилетия.

signal media_event_started(event_data: Dictionary)
signal decade_trend_changed(trend_data: Dictionary)

# Сколько недель длится эффект media event по умолчанию.
# Если в JSON присутствует поле "duration_weeks" — используем его.
const DEFAULT_DURATION_WEEKS: int = 26  # ~полгода

# Cap множителя сверху — предохранитель от катастрофического разгона баланса.
const MAX_MULTIPLIER: float = 2.0

# Граница смены «культурного десятилетия» (не calendar-decade — игровой шаг).
const DECADE_SPAN_YEARS: int = 10

# --- Состояние ---

# Активные события: Array[Dictionary].
# Каждый элемент: {event_data, genre_id, multiplier, expire_week}
var _active: Array = []

# Последний год, для которого запустили событие — не дублируем в одном году.
var _last_event_year: int = -1

# Последний год/десятилетие тренда.
var _last_trend_year: int = -1
var _current_trend: Dictionary = {}


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	if TimeManager != null:
		TimeManager.tick.connect(_on_week_tick)


# ===========================================================================
# Публичный API
# ===========================================================================

# Возвращает суммарный мультипликатор продаж для жанра на данной неделе.
# Если несколько событий перекрываются — перемножаем (cap MAX_MULTIPLIER).
# Возвращает 1.0 если нет активных событий для жанра.
func get_active_multiplier(genre_id: String, week: int) -> float:
	_expire(week)
	var result: float = 1.0
	for entry in _active:
		if int(entry.get("expire_week", 0)) < week:
			continue
		var entry_genre: String = str(entry.get("genre_id", ""))
		if entry_genre != genre_id:
			continue
		var m: float = float(entry.get("multiplier", 1.0))
		result *= m
	return minf(result, MAX_MULTIPLIER)


# Возвращает список активных событий (копия — внешний код не мутирует).
# Каждый элемент содержит поля: event_data, genre_id, multiplier, expire_week.
func list_active_events() -> Array:
	_expire(TimeManager.current_week)
	return _active.duplicate()


# Возвращает текущий тренд десятилетия (словарь из AntigravityContent.trends или {}).
func get_current_trend() -> Dictionary:
	return _current_trend


# ===========================================================================
# Signal handlers
# ===========================================================================

func _on_week_tick(week: int) -> void:
	_expire(week)
	var year: int = TimeManager.get_year()
	_check_media_event(year, week)
	_check_decade_trend(year)


# ===========================================================================
# Internals
# ===========================================================================

func _check_media_event(year: int, week: int) -> void:
	# Одно событие в год (не дублировать если несколько тиков в одном году).
	if year == _last_event_year:
		return
	_last_event_year = year

	if not AntigravityContent.is_loaded():
		return

	var event: Dictionary = AntigravityContent.get_media_event_for_year(year)
	if event.is_empty():
		return

	# Активируем запись для каждого жанра из multipliers{}
	var multipliers: Dictionary = event.get("multipliers", {})
	if multipliers.is_empty():
		return

	var duration: int = int(event.get("duration_weeks", DEFAULT_DURATION_WEEKS))
	var expire_week: int = week + duration

	for genre_id in multipliers.keys():
		var mult: float = float(multipliers[genre_id])
		_active.append({
			"event_data": event,
			"genre_id":   genre_id,
			"multiplier": mult,
			"expire_week": expire_week,
		})

	# Сигнал — FeedbackLayer подхватит и покажет toast.
	media_event_started.emit(event)


func _check_decade_trend(year: int) -> void:
	# Смена тренда каждые DECADE_SPAN_YEARS игровых лет.
	var decade_year: int = (year / DECADE_SPAN_YEARS) * DECADE_SPAN_YEARS
	if decade_year == _last_trend_year:
		return
	_last_trend_year = decade_year

	if not AntigravityContent.is_loaded():
		return

	# Берём тренд для начала десятилетия; fallback — ближайший год с данными.
	var trend: Dictionary = AntigravityContent.get_active_trend(decade_year)
	if trend.is_empty():
		return

	_current_trend = trend
	decade_trend_changed.emit(trend)


# Удаляем истёкшие записи.
func _expire(week: int) -> void:
	_active = _active.filter(func(e: Dictionary) -> bool:
		return int(e.get("expire_week", 0)) >= week
	)


# Dev/test helper: активировать событие вручную (smoke-тест, dev-инжектор).
# Эмитирует media_event_started так же как _check_media_event.
func _inject_event(event: Dictionary, at_week: int) -> void:
	var multipliers: Dictionary = event.get("multipliers", {})
	var duration: int = int(event.get("duration_weeks", DEFAULT_DURATION_WEEKS))
	var expire_week: int = at_week + duration
	for genre_id in multipliers.keys():
		var mult: float = float(multipliers[genre_id])
		_active.append({
			"event_data": event,
			"genre_id":   genre_id,
			"multiplier": mult,
			"expire_week": expire_week,
		})
	media_event_started.emit(event)
