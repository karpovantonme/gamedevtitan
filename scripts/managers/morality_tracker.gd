class_name MoralityTracker
extends RefCounted

# Трекер «жадности/жёсткости» игрока (рубеж 7 Фазы 1).
# Накапливает баллы из выборов в прологе и решений в основной игре. Используется
# мета-финалом (FinaleManager) для развилки «обычная / негативная ветка».
#
# Веса по решениям PO (рубеж 7, B + поправка по ремастерам):
#   Пролог:
#     - «уйти, прихватив прототип» +10
#     - «срезать углы» +5
#     - «продавить настойчиво» +3
#   Основная игра:
#     - let_go при talent_poach или quit_offer: +5
#     - хайп-пузырь: +10
#     - accept_big ангел: +5
#     - ремастеры: 0 (PO уточнил: пере-выпустить свою старую игру — нормальный
#       бизнес, не «жадность». Убрано из счётчика.)
#
# Порог негативной ветки: TOTAL_NEGATIVE_THRESHOLD = 50.
# Обычное «совестливое» прохождение в этот порог не попадает (проверяется
# в --sweep после интеграции).

const TOTAL_NEGATIVE_THRESHOLD: int = 50

const WEIGHT_LET_GO: int = 5
const WEIGHT_HYPE_BUBBLE: int = 10
const WEIGHT_ACCEPT_BIG: int = 5
# P4: КРИЗИС-варианты. Layoff мягче (увольнение от безысходности),
# investor сильнее (продал часть студии — главная дорога в negative ветку).
const WEIGHT_LAYOFF: int = 2
const WEIGHT_INVESTOR: int = 5


# Накопить вклад в greed_score. Пишет в event_log с причиной.
static func record(amount: int, reason: String) -> void:
	if amount == 0:
		return
	var before: int = GameState.greed_score
	GameState.greed_score += amount
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "greed_increment",
		"delta": amount,
		"value_before": before,
		"value_after": GameState.greed_score,
		"reason": reason,
	})
	# P6: реактивно дёргаем UI (greed-chip + warning-toast на порогах 25/50).
	GameState.greed_changed.emit(GameState.greed_score, amount, reason)


static func is_negative_branch() -> bool:
	return GameState.greed_score >= TOTAL_NEGATIVE_THRESHOLD


# Снимок для UI/тестов: счёт + ветка + причины (последние N записей).
static func breakdown() -> Dictionary:
	var reasons: Array = []
	for entry in GameState.event_log:
		if String(entry.get("type", "")) == "greed_increment":
			reasons.append({
				"week": entry.get("week", 0),
				"delta": entry.get("delta", 0),
				"reason": entry.get("reason", ""),
			})
	return {
		"score": GameState.greed_score,
		"threshold": TOTAL_NEGATIVE_THRESHOLD,
		"branch": "negative" if is_negative_branch() else "default",
		"reasons": reasons,
	}
