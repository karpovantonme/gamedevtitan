class_name ReputationManager
extends RefCounted

# Атом «Репутация студии» из слоя репутации и культуры (карта механик, раздел 5).
# Шкала 0..100, старт STARTING_REPUTATION (молодая безымянная студия).
# По решению PO (рубеж 3, A) дрейфа нет — двигают только события:
# релизы (B) и хайп-пузыри (G). Репутация — «вес имени», не настроение.
#
# Все изменения пишутся в GameState.event_log с указанием причины.

const STARTING_REPUTATION: float = 30.0
const REPUTATION_MIN: float = 0.0
const REPUTATION_MAX: float = 100.0

# Дельты от релиза (решение B).
const RELEASE_GREAT_DELTA: float = 8.0        # rating >= 85
const RELEASE_GOOD_DELTA: float = 4.0         # rating >= 70
const RELEASE_OK_DELTA: float = 0.0           # 41..69
const RELEASE_FAIL_DELTA: float = -6.0        # rating <= 40
const BUBBLE_EXTRA_DELTA: float = -10.0       # дополнительно при хайп-пузыре

const RELEASE_GREAT_THRESHOLD: int = 85
const RELEASE_GOOD_THRESHOLD: int = 70
const RELEASE_FAIL_THRESHOLD: int = 40


static func apply_change(delta: float, reason: String) -> void:
	if is_equal_approx(delta, 0.0):
		return
	var before: float = GameState.reputation
	GameState.reputation = clampf(GameState.reputation + delta, REPUTATION_MIN, REPUTATION_MAX)
	if is_equal_approx(before, GameState.reputation):
		return
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "reputation_change",
		"delta": GameState.reputation - before,
		"value_before": before,
		"value_after": GameState.reputation,
		"reason": reason,
	})
	GameState.reputation_changed.emit(GameState.reputation, GameState.reputation - before, reason)


# Эффект релиза на репутацию.
# was_bubble — лопнул ли хайп-пузырь (блок 3).
static func apply_release_effect(rating: int, was_bubble: bool) -> void:
	var delta: float = _delta_for_rating(rating)
	if delta != 0.0:
		apply_change(delta, "релиз rating=%d" % rating)
	if was_bubble:
		apply_change(BUBBLE_EXTRA_DELTA, "лопнул хайп-пузырь")


# Множитель «стартового хайпа» новых проектов — от репутации.
# Используется HypeManager (блок 3): чем выше репутация, тем быстрее копится хайп.
static func hype_accumulation_factor() -> float:
	return GameState.reputation / 50.0  # 0 при 0 репутации, 2.0 при максимуме


# --- internals ---

static func _delta_for_rating(rating: int) -> float:
	if rating >= RELEASE_GREAT_THRESHOLD:
		return RELEASE_GREAT_DELTA
	if rating >= RELEASE_GOOD_THRESHOLD:
		return RELEASE_GOOD_DELTA
	if rating <= RELEASE_FAIL_THRESHOLD:
		return RELEASE_FAIL_DELTA
	return RELEASE_OK_DELTA
