extends Node

# StoryFeedback — autoload "StoryFeedback".
# Subscribes to GameState / TimeManager signals and emits Feedback.toast()
# when an emergent story actually happens in the data.
#
# Principles:
#   - Each story is a single _detect_*() method.
#   - Cooldowns: most stories fire at most once every N weeks.
#   - Does not duplicate toasts from phase_0_ui / feedback_layer.
#   - Uses Feedback.toast(text, kind); adds the "warning" kind (orange).
#
# Implemented stories:
#   1.  Star leaving        — employee_left for a high-skill employee
#   2.  Critic war          — 3 low scores in a row from the same critic
#   3.  Retro revival       — life_event_pending type=retro_boom
#   4.  Dark horse          — rating>80 while reputation<DARK_HORSE_MAX_REP
#   5.  Sequel fatigue      — series release_count >= SEQUEL_FATIGUE_THRESHOLD
#   6.  Franchise hype hit  — sequel with weight > FRANCHISE_HIT_WEIGHT
#   7.  Viral hit           — fanbase_changed delta >= VIRAL_FANBASE_DELTA
#   8.  Cash crisis         — money < LOW_CASH_THRESHOLD
#   9.  Hype bubble popped  — was_bubble entry in event_log at release
#   10. Era ending          — within ERA_ENDING_YEARS_BEFORE of era.end_year
#   11. Garage comeback     — release with rating>=70 after a low-cash spell
#
# Stories without backing data (not detected here):
#   12. Genre fatigue            — genre trend decay not implemented yet
#   13. Buyout / meta payback    — final branches, owned elsewhere

# --- Constants ---

const LOW_CASH_THRESHOLD: float = 8000.0
const LOW_CASH_COMEBACK_THRESHOLD: float = 12000.0
const CASH_TOAST_COOLDOWN_WEEKS: int = 12
const VIRAL_FANBASE_DELTA: float = 300.0
const VIRAL_TOAST_COOLDOWN_WEEKS: int = 24
const DARK_HORSE_RATING: int = 80
const DARK_HORSE_MAX_REP: float = 42.0
const DARK_HORSE_TOAST_COOLDOWN_WEEKS: int = 52
const CRITIC_WAR_STREAK: int = 3          # consecutive bad scores from one critic to trigger
const CRITIC_BAD_SCORE: int = 45
const CRITIC_WAR_COOLDOWN_WEEKS: int = 52
const ERA_ENDING_YEARS_BEFORE: int = 2
const ERA_ENDING_TOAST_COOLDOWN_WEEKS: int = 52
const FRANCHISE_HIT_WEIGHT: float = 70.0
const FRANCHISE_HIT_COOLDOWN_WEEKS: int = 26
const STAR_SKILL_THRESHOLD: float = 0.60  # avg skill threshold for a "star" (0..1 scale)

# --- State (all local, never in GameState) ---

# Cooldown trackers: key -> week of the last toast.
var _last_toast_week: Dictionary = {}

# Critic war: critic_id -> Array of the last N scores.
var _critic_recent_scores: Dictionary = {}

# Era ending: era_id -> already warned?
var _era_ending_warned: Dictionary = {}

# Garage comeback: was there a low-cash spell?
var _had_low_cash: bool = false
var _low_cash_week: int = -999
var _comeback_cooldown_week: int = -999


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	# Subscribe to GameState/TimeManager signals.
	GameState.employee_left.connect(_on_employee_left)
	GameState.project_released.connect(_on_project_released)
	GameState.life_event_pending.connect(_on_life_event_pending)
	GameState.fanbase_changed.connect(_on_fanbase_changed)
	GameState.money_changed.connect(_on_money_changed)
	TimeManager.tick.connect(_on_week_tick)


# ===========================================================================
# Story 1 — Star leaving
# ===========================================================================

func _on_employee_left(employee: Employee, reason: String) -> void:
	if employee == null:
		return
	# A "star" employee has avg skill >= STAR_SKILL_THRESHOLD (0..1 scale).
	var skill_sum: float = 0.0
	var skill_count: int = 0
	for key in employee.skills.keys():
		skill_sum += float(employee.skills[key])
		skill_count += 1
	if skill_count == 0:
		return
	var avg_skill: float = skill_sum / float(skill_count)
	if avg_skill < STAR_SKILL_THRESHOLD:
		return
	var reason_str: String = ""
	match reason:
		"unpaid_wages":
			reason_str = "не получала зарплату"
		"talent_poach":
			reason_str = "ушла к конкурентам"
		"quit_high_morale", "quit_offer":
			reason_str = "ушла добровольно"
		_:
			reason_str = reason
	Feedback.toast("Звезда команды %s %s — студия потеряла ключевого человека" % [employee.employee_name, reason_str], "bad")


# ===========================================================================
# Story 2 — Critic war
# (score tracking is updated from _on_project_released via _track_critic_scores)
# ===========================================================================

func _track_critic_scores(project_genre_id: String, rating: int) -> void:
	# Collect per-critic scores at release time and detect bad streaks.
	if GameState.critics.is_empty():
		return
	var baseline: float = float(rating)  # final rating as proxy — no per-critic field on ReleasedGame
	# Recompute per-critic scores here without going through CriticsManager,
	# which would require the live Project object. ReleasedGame stores
	# genre_id/theme_id/console_id, so we apply critic genre_bias directly.
	var idx: int = GameState.released_games.size() - 1
	if idx < 0:
		return
	var released: ReleasedGame = GameState.released_games[idx]
	for critic in GameState.critics:
		var bias: float = float(critic.get("genre_bias", {}).get(released.genre_id, 1.0))
		var mood: float = float(critic.get("mood", 50.0))
		var severity: float = float(critic.get("severity", 1.0))
		var critic_score: float = float(released.rating) * bias * (0.75 + mood / 200.0) * severity
		critic_score = clampf(critic_score, 0.0, 100.0)
		var critic_id: String = String(critic.get("id", ""))
		if critic_id == "":
			continue
		if not _critic_recent_scores.has(critic_id):
			_critic_recent_scores[critic_id] = []
		var arr: Array = _critic_recent_scores[critic_id]
		arr.append(int(roundf(critic_score)))
		# Keep the last 5 for streak detection.
		if arr.size() > 5:
			arr = arr.slice(arr.size() - 5)
		_critic_recent_scores[critic_id] = arr
		_detect_critic_war(critic)


func _detect_critic_war(critic: Dictionary) -> void:
	var critic_id: String = String(critic.get("id", ""))
	if critic_id == "":
		return
	var arr: Array = _critic_recent_scores.get(critic_id, [])
	if arr.size() < CRITIC_WAR_STREAK:
		return
	# Last CRITIC_WAR_STREAK scores — all bad?
	var streak_start: int = arr.size() - CRITIC_WAR_STREAK
	var all_bad: bool = true
	for i in range(streak_start, arr.size()):
		if int(arr[i]) > CRITIC_BAD_SCORE:
			all_bad = false
			break
	if not all_bad:
		return
	var cooldown_key: String = "critic_war_%s" % critic_id
	if _is_on_cooldown(cooldown_key, CRITIC_WAR_COOLDOWN_WEEKS):
		return
	_mark_cooldown(cooldown_key)
	var critic_name: String = String(critic.get("name", "Критик"))
	Feedback.toast("%s снова разнёс нашу игру — война с критиком" % critic_name, "bad")


# ===========================================================================
# Story 3 — Retro revival (detected via life_event_pending)
# ===========================================================================

func _on_life_event_pending(event: Dictionary) -> void:
	var event_type: String = String(event.get("type", ""))
	if event_type != "retro_boom":
		return
	var title: String = String(event.get("title", ""))
	var rating: int = int(event.get("original_rating", 0))
	Feedback.toast("Ретро-волна: «%s» снова на слуху — ностальгия возвращается" % title, "era")


# ===========================================================================
# Stories 4-6, 9, 11 — fired on release
# ===========================================================================

func _on_project_released(released_game: ReleasedGame) -> void:
	if released_game == null:
		return
	var rating: int = released_game.rating
	var title: String = released_game.title
	var franchise_id: String = _get_franchise_id(released_game)

	# Story 9 — Hype bubble popped.
	_detect_hype_bubble(title)

	# Story 4 — Dark horse.
	_detect_dark_horse(title, rating)

	# Story 5 — Sequel fatigue.
	_detect_sequel_fatigue(title, franchise_id, rating)

	# Story 6 — Franchise hype hit.
	_detect_franchise_hit(title, franchise_id)

	# Story 11 — Garage comeback (low-cash spell -> good release).
	_detect_garage_comeback(title, rating)

	# Story 2 — critic score tracking.
	_track_critic_scores(released_game.genre_id, rating)


func _get_franchise_id(released_game: ReleasedGame) -> String:
	if released_game == null:
		return ""
	return released_game.franchise_id


# Story 4 — Dark horse.
func _detect_dark_horse(title: String, rating: int) -> void:
	if rating < DARK_HORSE_RATING:
		return
	if GameState.reputation >= DARK_HORSE_MAX_REP:
		return
	if _is_on_cooldown("dark_horse", DARK_HORSE_TOAST_COOLDOWN_WEEKS):
		return
	_mark_cooldown("dark_horse")
	Feedback.toast("Тёмная лошадка: «%s» получила %d/100 — никто не ждал" % [title, rating], "good")


# Story 5 — Sequel fatigue.
func _detect_sequel_fatigue(title: String, franchise_id: String, rating: int) -> void:
	if franchise_id == "":
		return
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return
	var count: int = int(record.get("release_count", 0))
	# Sequel fatigue activates at release_count >= SEQUEL_FATIGUE_THRESHOLD (3).
	# "Is a sequel" — count >= 2 (second instalment or later).
	if count < FranchiseManager.SEQUEL_FATIGUE_THRESHOLD:
		return
	if _is_on_cooldown("sequel_fatigue_%s" % franchise_id, 52):
		return
	_mark_cooldown("sequel_fatigue_%s" % franchise_id)
	var series_name: String = String(record.get("name", title))
	Feedback.toast("Серия «%s» устала — критики разочарованы %d-й частью" % [series_name, count], "bad")


# Story 6 — Franchise hype hit.
func _detect_franchise_hit(title: String, franchise_id: String) -> void:
	if franchise_id == "":
		return
	var weight: float = FranchiseManager.compute_weight(franchise_id)
	if weight < FRANCHISE_HIT_WEIGHT:
		return
	# Require a sequel (not the first entry).
	var record: Dictionary = GameState.franchises.get(franchise_id, {})
	if record.is_empty():
		return
	var count: int = int(record.get("release_count", 0))
	if count < 2:
		return
	if _is_on_cooldown("franchise_hit_%s" % franchise_id, FRANCHISE_HIT_COOLDOWN_WEEKS):
		return
	_mark_cooldown("franchise_hit_%s" % franchise_id)
	var series_name: String = String(record.get("name", title))
	Feedback.toast("Фанаты ждали «%s» — хайп оправдан, серия живёт" % series_name, "good")


# Story 9 — Hype bubble popped.
func _detect_hype_bubble(title: String) -> void:
	# Look for a hype_bubble entry near the tail of event_log for this release.
	var log_size: int = GameState.event_log.size()
	# Check the last few entries — bubble events are appended in
	# _apply_reception_effects.
	var check_from: int = max(0, log_size - 5)
	for i in range(log_size - 1, check_from - 1, -1):
		var entry: Dictionary = GameState.event_log[i]
		if String(entry.get("type", "")) == "hype_bubble":
			var entry_title: String = String(entry.get("project_title", ""))
			if entry_title == title:
				Feedback.toast("Хайп-пузырь: «%s» не оправдала ожиданий — репутационный удар" % title, "bad")
				return


# Story 11 — Garage comeback.
func _detect_garage_comeback(title: String, rating: int) -> void:
	if rating < 70:
		return
	if not _had_low_cash:
		return
	if TimeManager.current_week <= _comeback_cooldown_week:
		return
	# Comeback: low-cash spell preceded a strong release.
	_had_low_cash = false
	_comeback_cooldown_week = TimeManager.current_week + 104  # 2-year cooldown
	Feedback.toast("Гаражное выживание: «%s» вытащила студию — история на века" % title, "good")


# ===========================================================================
# Story 7 — Viral hit
# ===========================================================================

func _on_fanbase_changed(new_value: float, delta: float, reason: String) -> void:
	if delta < VIRAL_FANBASE_DELTA:
		return
	if _is_on_cooldown("viral", VIRAL_TOAST_COOLDOWN_WEEKS):
		return
	_mark_cooldown("viral")
	# Try to extract a title from reason ("успешный релиз rating=N (+XXXX)"),
	# otherwise show a generic toast.
	var title_hint: String = _extract_title_from_reason(reason)
	if title_hint != "":
		Feedback.toast("Виральный успех: фанбаза взлетела на %.0f — «%s» зацепила всех" % [delta, title_hint], "good")
	else:
		Feedback.toast("Виральный успех: фанбаза выросла на %.0f — игра зацепила всех" % delta, "good")


func _extract_title_from_reason(reason: String) -> String:
	# FanbaseManager reason format: "успешный релиз rating=N (+XXXX)".
	# Fall back to the last released game.
	if GameState.released_games.is_empty():
		return ""
	var last: ReleasedGame = GameState.released_games[GameState.released_games.size() - 1]
	if last == null:
		return ""
	return last.title


# ===========================================================================
# Story 8 — Cash crisis
# ===========================================================================

func _on_money_changed(new_value: float) -> void:
	# Track the low-cash spell for story 11 (garage comeback).
	if new_value < LOW_CASH_THRESHOLD and not _had_low_cash:
		_had_low_cash = true
		_low_cash_week = TimeManager.current_week

	# Toast "cash critically low" — but stay silent during the actual CRISIS event.
	if new_value >= LOW_CASH_THRESHOLD:
		return
	if new_value < 0.0:
		return  # CrisisManager already shows the soft-bankruptcy event when money<0
	if _is_on_cooldown("low_cash", CASH_TOAST_COOLDOWN_WEEKS):
		return
	_mark_cooldown("low_cash")
	Feedback.toast("Касса на исходе — осталось %.0f$, нужен релиз" % new_value, "warning")


# ===========================================================================
# Story 10 — Era ending
# ===========================================================================

func _on_week_tick(_week: int) -> void:
	_detect_era_ending()


func _detect_era_ending() -> void:
	var era: Dictionary = EraManager.current_era()
	if era.is_empty():
		return
	var era_id: String = String(era.get("id", ""))
	if era_id == "":
		return
	# Already warned about this era?
	if _era_ending_warned.get(era_id, false):
		return
	var end_year: int = int(era.get("end_year", 9999))
	var current_year: int = TimeManager.get_year()
	var years_left: int = end_year - current_year
	if years_left < 0 or years_left > ERA_ENDING_YEARS_BEFORE:
		return
	# Not yet warned, and the era ends within ERA_ENDING_YEARS_BEFORE years.
	_era_ending_warned[era_id] = true
	var era_name: String = String(era.get("name", era_id))
	# Find the next era's name.
	var next_era_name: String = _find_next_era_name(end_year)
	if next_era_name != "":
		Feedback.toast("Эпоха «%s» близится к концу — готовься к %s" % [era_name, next_era_name], "warning")
	else:
		Feedback.toast("Эпоха «%s» близится к концу" % era_name, "warning")


func _find_next_era_name(current_end_year: int) -> String:
	var best_start: int = 99999
	var best_name: String = ""
	for era_id in ContentLoader.era_ids():
		var era: Dictionary = ContentLoader.get_era(era_id)
		var start: int = int(era.get("start_year", 0))
		if start > current_end_year and start < best_start:
			best_start = start
			best_name = String(era.get("name", ""))
	return best_name


# ===========================================================================
# Cooldown helpers
# ===========================================================================

func _is_on_cooldown(key: String, cooldown_weeks: int) -> bool:
	var last: int = _last_toast_week.get(key, -9999)
	return (TimeManager.current_week - last) < cooldown_weeks


func _mark_cooldown(key: String) -> void:
	_last_toast_week[key] = TimeManager.current_week
