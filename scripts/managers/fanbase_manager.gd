class_name FanbaseManager
extends RefCounted

# Атом «Хайп и фанбаза» (фанбаза-сторона) из слоя репутации и культуры.
# Шкала — целое число «преданных покупателей» (хранится во float для точности
# при умножении × 0.85 / 0.7).
#
# По решению PO (H):
#   - Старт: 0.
#   - Успех (rating ≥ 70): fanbase += audience × FAN_GAIN_FACTOR × rating/100.
#   - Провал (rating ≤ 40): fanbase × FAN_FAIL_MULT (теряется ~15%).
#   - Пузырь: fanbase × FAN_BUBBLE_MULT (теряется ~30%) — поверх provala если был.
#   - Доход: revenue += fanbase × FAN_PRICE — лояльные покупатели вне зависимости от рейтинга.

const FAN_GAIN_FACTOR: float = 0.02
const FAN_FAIL_MULT: float = 0.85
const FAN_BUBBLE_MULT: float = 0.7
const FAN_PRICE: float = 4.0


# Применить эффект релиза. Возвращает delta фанбазы (для лога).
static func apply_release_effect(project: Project, rating: int, was_bubble: bool) -> float:
	var before: float = GameState.fanbase
	var audience: float = float(ContentLoader.get_console(project.console_id).get("audience", 0.0))

	if rating >= 70:
		var gain: float = audience * FAN_GAIN_FACTOR * (float(rating) / 100.0)
		_set_fanbase(GameState.fanbase + gain, "успешный релиз rating=%d (+%.0f)" % [rating, gain])
	elif rating <= 40:
		_set_fanbase(GameState.fanbase * FAN_FAIL_MULT, "провал релиза rating=%d (×%.2f)" % [rating, FAN_FAIL_MULT])

	if was_bubble:
		_set_fanbase(GameState.fanbase * FAN_BUBBLE_MULT, "хайп-пузырь лопнул (×%.2f)" % FAN_BUBBLE_MULT)

	return GameState.fanbase - before


# Доход от фанбазы (лояльные покупатели). Добавляется к продажам в SalesManager.
static func revenue_from_fanbase() -> float:
	return GameState.fanbase * FAN_PRICE


# Прирост фанбазы от ретро-события (ремастер/re-release вернули старых фанов).
static func apply_remaster_gain(gain: float, reason: String) -> void:
	if gain <= 0.0:
		return
	_set_fanbase(GameState.fanbase + gain, reason)


# --- internals ---

static func _set_fanbase(value: float, reason: String) -> void:
	var new_value: float = max(0.0, value)
	if is_equal_approx(GameState.fanbase, new_value):
		return
	var before: float = GameState.fanbase
	GameState.fanbase = new_value
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "fanbase_change",
		"delta": new_value - before,
		"value_before": before,
		"value_after": new_value,
		"reason": reason,
	})
	GameState.fanbase_changed.emit(new_value, new_value - before, reason)
