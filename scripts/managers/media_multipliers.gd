extends Node

# Autoload that listens on TimeManager.tick and, once per in-game year,
# consults AntigravityContent.get_media_event_for_year(year) to activate sales
# multipliers for the affected genres for DURATION_WEEKS weeks.
#
# Public API:
#   MediaMultipliers.get_active_multiplier(genre_id, week) -> float (default 1.0)
#   MediaMultipliers.list_active_events()                  -> Array
#
# Signals:
#   media_event_started(event_data: Dictionary)  — a new event activated.
#   decade_trend_changed(trend_data: Dictionary) — the decade-long cultural trend flipped.

signal media_event_started(event_data: Dictionary)
signal decade_trend_changed(trend_data: Dictionary)

# Default media event duration. JSON entries can override via "duration_weeks".
const DEFAULT_DURATION_WEEKS: int = 26  # ~half a year

# Upper cap on the resulting multiplier — safety net against runaway balance.
const MAX_MULTIPLIER: float = 2.0

# Step between decade-trend flips (game years, not calendar decades).
const DECADE_SPAN_YEARS: int = 10

# --- State ---

# Active multipliers. Each entry: {event_data, genre_id, multiplier, expire_week}.
var _active: Array = []

# Year for which we last fired an event — prevents duplicates within a year.
var _last_event_year: int = -1

# Last decade boundary on which the trend flipped.
var _last_trend_year: int = -1
var _current_trend: Dictionary = {}


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	if TimeManager != null:
		TimeManager.tick.connect(_on_week_tick)


# ===========================================================================
# Public API
# ===========================================================================

# Combined sales multiplier for a genre at a given week. Overlapping events
# multiply (capped at MAX_MULTIPLIER). Returns 1.0 when nothing is active.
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


# Snapshot of currently active events. Returns a copy so callers can't mutate.
# Fields per entry: event_data, genre_id, multiplier, expire_week.
func list_active_events() -> Array:
	_expire(TimeManager.current_week)
	return _active.duplicate()


# Current decade trend (entry from AntigravityContent.trends, or {}).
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
	# At most one event per year — guard against multiple ticks inside the same year.
	if year == _last_event_year:
		return
	_last_event_year = year

	if not AntigravityContent.is_loaded():
		return

	var event: Dictionary = AntigravityContent.get_media_event_for_year(year)
	if event.is_empty():
		return

	# One active entry per affected genre.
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

	# Signal — FeedbackLayer picks this up and shows a toast.
	media_event_started.emit(event)


func _check_decade_trend(year: int) -> void:
	# Trend flips every DECADE_SPAN_YEARS game years.
	var decade_year: int = (year / DECADE_SPAN_YEARS) * DECADE_SPAN_YEARS
	if decade_year == _last_trend_year:
		return
	_last_trend_year = decade_year

	if not AntigravityContent.is_loaded():
		return

	# Use the decade-start year; fall back to the closest available trend.
	var trend: Dictionary = AntigravityContent.get_active_trend(decade_year)
	if trend.is_empty():
		return

	_current_trend = trend
	decade_trend_changed.emit(trend)


# Drop expired entries.
func _expire(week: int) -> void:
	_active = _active.filter(func(e: Dictionary) -> bool:
		return int(e.get("expire_week", 0)) >= week
	)


# Dev/test helper: activate an event manually. Emits media_event_started the
# same way _check_media_event does.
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
