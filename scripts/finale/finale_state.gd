class_name FinaleStateConst
extends RefCounted

# Проход 21 / A1 — Ядро финала Stanley Parable.
#
# FinaleState — каноническая слоёвая модель финала (7 состояний). Заменяет
# раннюю «4-уровневую лабиринт-модель» (legacy), которая теперь живёт как
# тонкий compat-shim в FinaleManager для совместимости с test_loop/sweep.
#
# Источник истины: GameDev/studio/phase-1-pass-21-finale-kickoff.md (АДДЕНДУМ
# 2026-05-29, решение 2 PO).
#
# Прогрессия (см. FinaleManager.progress_to_layer):
#   NORMAL → LAYER_0_BLEEDING (просачивание, 5 weeks или мистическое нажатие)
#   LAYER_0_BLEEDING → LAYER_1_VOICE (8 реакций Narrator или попытка close/save)
#   LAYER_1_VOICE → LAYER_2_BROKEN (15 манипуляций UI или слайдер «Реальность»)
#   LAYER_2_BROKEN → LAYER_3_META (manipulations >= 15 + Реальность < 50)
#   LAYER_3_META → ENDING_PLAYING (choose_ending() определил концовку)
#   ENDING_PLAYING → ENDING_DONE
#
# Ending — каноническая шестёрка концовок (см. FinaleManager.choose_ending).
# Тексты концовок — в `scenes/finale/endings/<name>.tscn` (A6/A7).
#
# Файл-обёртка нужен только для public-export enum'ов через class_name —
# фактически и FinaleState и Ending живут как nested enums внутри
# FinaleManager (см. там). Этот модуль зарезервирован под расширения
# (новые состояния, persisted RNG seed, и т.д.), пока — namespace stub.

enum FinaleState {
	NORMAL = 0,
	LAYER_0_BLEEDING = 1,
	LAYER_1_VOICE = 2,
	LAYER_2_BROKEN = 3,
	LAYER_3_META = 4,
	ENDING_PLAYING = 5,
	ENDING_DONE = 6,
}

enum Ending {
	ARCHITECT = 0,
	GREEDY = 1,
	SLEEPY = 2,
	BURNED = 3,
	BREAKER = 4,
	TRANQUILITY = 5,
}

# Имена концовок для swap_scene в phase_0_ui (соответствуют файлам tscn в
# scenes/finale/endings/<name>.tscn — создают A6/A7).
const ENDING_NAMES: Array[String] = [
	"architect", "greedy", "sleepy", "burned", "breaker", "tranquility"
]

# Канонические reaction_key из voice-playbook.md (для стабильности связки
# Narrator ↔ озвучка Антона). Этот список — справочно; реальное использование
# — в scripts/finale/narrator.gd (A3 создаёт).
const REACTION_KEYS: Array[String] = [
	"try_close", "try_save", "try_pause", "try_settings",
	"idle_short", "idle_long",
	"hire_in_finale", "new_game_in_finale", "change_speed",
	"open_hardware_in_finale", "read_meta_text",
]
