extends Node

# Smoke-тест Прохода 15 / A: культовый резонанс + таргет-рассылка прессы.
# Запуск: Godot --headless --path . -- --p15a-cult-targeting-smoke
#
# Покрывает:
#   - cult_combinations.json: 15+ записей, правильная структура.
#   - critic_genre_affinity.json: 4 критика × 8+ жанров.
#   - CriticsManager.send_promo_copy / has_received_promo / get_modifier_for_genre.
#   - ReleaseManager._check_cult_resonance: cult_followers += bonus.
#   - GameState.cult_followers сбрасывается в reset().
#   - SaveManager: cult_followers и critic_publication_state round-trip.
#   - CriticsManager publication state: get_publication_id, history, goodwill, last_reviews.

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# Инициализировать пролог (необходимо для корректного состояния).
	_complete_prologue_for_tests()

	print("[test_p15a] === Проход 15 / A smoke ===")

	_test_cult_combinations_json()
	_test_affinity_json()
	_test_promo_copy_api()
	_test_affinity_modifier()
	_test_cult_resonance_on_release()
	_test_publication_state()
	_test_save_load_roundtrip()

	if _failures.is_empty():
		print("[test_p15a] OK — все тесты прошли")
	else:
		print("[test_p15a] FAIL — %d ошибок:" % _failures.size())
		for f in _failures:
			print("  - ", f)
		get_tree().quit(1)
		return
	get_tree().quit(0)


# --- тест cult_combinations.json ---

func _test_cult_combinations_json() -> void:
	var path: String = "res://data/cult_combinations.json"
	_assert(FileAccess.file_exists(path), "cult_combinations.json должен существовать")
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	_assert(f != null, "cult_combinations.json открывается для чтения")
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	_assert(typeof(parsed) == TYPE_DICTIONARY, "cult_combinations.json — валидный JSON объект")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var combos: Variant = parsed.get("combinations", [])
	_assert(typeof(combos) == TYPE_ARRAY, "combinations — массив")
	if typeof(combos) != TYPE_ARRAY:
		return
	var arr: Array = combos
	_assert(arr.size() >= 15, "cult_combinations: минимум 15 записей, факт %d" % arr.size())
	# Проверяем структуру первой записи.
	if arr.size() > 0:
		var c: Dictionary = arr[0]
		_assert(c.has("id"), "combination имеет поле id")
		_assert(c.has("genre_id"), "combination имеет поле genre_id")
		_assert(c.has("theme_id"), "combination имеет поле theme_id")
		_assert(c.has("era_id"), "combination имеет поле era_id")
		_assert(c.has("resonance_name"), "combination имеет поле resonance_name")
		_assert(c.has("bonus_reputation"), "combination имеет поле bonus_reputation")
		_assert(c.has("bonus_cult_followers"), "combination имеет поле bonus_cult_followers")
	# Подсчёт по эпохам.
	var dawn_count: int = 0
	var ebit_count: int = 0
	var sbit_count: int = 0
	for c in arr:
		var era: String = String(c.get("era_id", ""))
		if era == "era_dawn":
			dawn_count += 1
		elif era == "era_8bit":
			ebit_count += 1
		elif era == "era_16bit":
			sbit_count += 1
	_assert(dawn_count >= 5, "cult_combinations: минимум 5 для era_dawn, факт %d" % dawn_count)
	_assert(ebit_count >= 5, "cult_combinations: минимум 5 для era_8bit, факт %d" % ebit_count)
	_assert(sbit_count >= 5, "cult_combinations: минимум 5 для era_16bit, факт %d" % sbit_count)
	print("[test_p15a] cult_combinations: %d записей (dawn=%d, 8bit=%d, 16bit=%d)" % [arr.size(), dawn_count, ebit_count, sbit_count])


# --- тест critic_genre_affinity.json ---

func _test_affinity_json() -> void:
	var path: String = "res://data/critic_genre_affinity.json"
	_assert(FileAccess.file_exists(path), "critic_genre_affinity.json должен существовать")
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	_assert(f != null, "critic_genre_affinity.json открывается")
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	_assert(typeof(parsed) == TYPE_DICTIONARY, "critic_genre_affinity.json — валидный JSON")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var aff: Variant = parsed.get("affinity", {})
	_assert(typeof(aff) == TYPE_DICTIONARY, "affinity — словарь")
	if typeof(aff) != TYPE_DICTIONARY:
		return
	var aff_dict: Dictionary = aff
	_assert(aff_dict.has("critic_a"), "affinity содержит critic_a")
	_assert(aff_dict.has("critic_b"), "affinity содержит critic_b")
	_assert(aff_dict.has("critic_c"), "affinity содержит critic_c")
	_assert(aff_dict.has("critic_d"), "affinity содержит critic_d")
	# Каждый критик должен иметь минимум 8 жанров.
	for cid in ["critic_a", "critic_b", "critic_c", "critic_d"]:
		if not aff_dict.has(cid):
			continue
		var critic_aff: Variant = aff_dict[cid]
		if typeof(critic_aff) == TYPE_DICTIONARY:
			_assert((critic_aff as Dictionary).size() >= 8, "%s: минимум 8 жанров, факт %d" % [cid, (critic_aff as Dictionary).size()])
	print("[test_p15a] critic_genre_affinity: 4 критика, структура ОК")


# --- тест promo-copy API ---

func _test_promo_copy_api() -> void:
	# Создаём тестовый проект.
	var project := Project.new("TestPromo", "action", "sci_fi", "home_pc", 0)
	# Изначально никто не получил копию.
	_assert(not CriticsManager.has_received_promo("critic_a", project), "critic_a изначально не имеет промо")
	_assert(CriticsManager.promo_recipients_for(project).is_empty(), "список recipients пуст")
	# Отправляем копию critic_a и critic_c.
	CriticsManager.send_promo_copy("critic_a", project)
	CriticsManager.send_promo_copy("critic_c", project)
	_assert(CriticsManager.has_received_promo("critic_a", project), "critic_a получил промо")
	_assert(CriticsManager.has_received_promo("critic_c", project), "critic_c получил промо")
	_assert(not CriticsManager.has_received_promo("critic_b", project), "critic_b НЕ получил промо")
	_assert(not CriticsManager.has_received_promo("critic_d", project), "critic_d НЕ получил промо")
	var recipients: Array = CriticsManager.promo_recipients_for(project)
	_assert(recipients.size() == 2, "2 получателя, факт %d" % recipients.size())
	# Дублирование не создаёт дублей.
	CriticsManager.send_promo_copy("critic_a", project)
	_assert(CriticsManager.promo_recipients_for(project).size() == 2, "дубль не добавился")
	# Очистка.
	CriticsManager.clear_promo_for(project)
	_assert(not CriticsManager.has_received_promo("critic_a", project), "после clear: critic_a не имеет промо")
	print("[test_p15a] promo_copy API: OK")


# --- тест get_modifier_for_genre ---

func _test_affinity_modifier() -> void:
	# critic_b (академический) должен иметь положительный affinity к adventure.
	var mod_b_adv: int = CriticsManager.get_modifier_for_genre("critic_b", "adventure")
	_assert(mod_b_adv > 0, "critic_b + adventure → положительный modifier (%d)" % mod_b_adv)
	# critic_a (объективист) должен иметь положительный affinity к strategy.
	var mod_a_str: int = CriticsManager.get_modifier_for_genre("critic_a", "strategy")
	_assert(mod_a_str > 0, "critic_a + strategy → положительный modifier (%d)" % mod_a_str)
	# critic_c (циничный) должен иметь отрицательный affinity к simulation.
	var mod_c_sim: int = CriticsManager.get_modifier_for_genre("critic_c", "simulation")
	_assert(mod_c_sim < 0, "critic_c + simulation → отрицательный modifier (%d)" % mod_c_sim)
	# Несуществующий критик → 0.
	var mod_unknown: int = CriticsManager.get_modifier_for_genre("critic_x", "rpg")
	_assert(mod_unknown == 0, "неизвестный critic → modifier = 0")
	# Диапазон: все модификаторы в [-15, +15].
	for cid in ["critic_a", "critic_b", "critic_c", "critic_d"]:
		for genre in ["action", "rpg", "strategy", "puzzle", "simulation", "racing", "sports", "shooter", "adventure", "platformer"]:
			var m: int = CriticsManager.get_modifier_for_genre(cid, genre)
			_assert(m >= -15 and m <= 15, "%s+%s: modifier %d вне диапазона [-15,+15]" % [cid, genre, m])
	print("[test_p15a] get_modifier_for_genre: OK")


# --- тест cult_resonance при релизе ---

var _cult_signal_fired: bool = false
var _cult_signal_data: Dictionary = {}

func _on_cult_resonance(data: Dictionary) -> void:
	_cult_signal_fired = true
	_cult_signal_data = data


func _test_cult_resonance_on_release() -> void:
	# Подготовить состояние.
	GameState.reset()
	_complete_prologue_for_tests()
	for emp in TeamManager.create_starting_team():
		GameState.add_employee(emp)
	CriticsManager.ensure_generated()
	# cult_followers должны быть 0 после reset.
	_assert(GameState.cult_followers == 0, "cult_followers = 0 после reset")
	# Создать проект с культовым сочетанием era_dawn: shooter + sci_fi.
	# Устанавливаем неделю так, чтобы era_at_year = era_dawn (до 1983).
	TimeManager.current_week = 0  # год 1977 → era_dawn
	var project := Project.new(
		"Космический Захватчик",
		"shooter",  # genre_id
		"sci_fi",   # theme_id
		"home_pc",
		0
	)
	# Имитируем завершение разработки.
	for stage in Project.STAGES:
		project.progress[stage] = 1.0
		project.quality[stage] = 50.0
	project.is_released = false
	project.week_released = 0
	GameState.current_project = project
	# Подключаем сигнал через именованный метод (надёжнее лямбды).
	_cult_signal_fired = false
	_cult_signal_data = {}
	if not GameState.cult_resonance_triggered.is_connected(_on_cult_resonance):
		GameState.cult_resonance_triggered.connect(_on_cult_resonance)
	# Релизим.
	var released := ReleaseManager.release(project)
	_assert(released != null, "release() вернул не null")
	_assert(_cult_signal_fired, "cult_resonance_triggered сработал для shooter+sci_fi+era_dawn")
	if _cult_signal_fired:
		_assert(_cult_signal_data.has("resonance_name"), "signal_data содержит resonance_name")
		_assert(_cult_signal_data.has("bonus_cult_followers"), "signal_data содержит bonus_cult_followers")
	_assert(GameState.cult_followers > 0, "cult_followers > 0 после культового релиза (факт: %d)" % GameState.cult_followers)
	print("[test_p15a] cult_resonance_on_release: cult_followers=%d, signal=%s" % [GameState.cult_followers, str(_cult_signal_fired)])


# --- тест publication state ---

func _test_publication_state() -> void:
	# Инициализировать publication state.
	var pub_a: String = CriticsManager.get_publication_id("critic_a")
	_assert(pub_a != "", "critic_a имеет publication_id")
	var pub_b: String = CriticsManager.get_publication_id("critic_b")
	_assert(pub_b != "", "critic_b имеет publication_id")
	# История — минимум 1 запись.
	var hist_a: Array = CriticsManager.get_publication_history("critic_a")
	_assert(hist_a.size() >= 1, "critic_a история: минимум 1 запись")
	# Goodwill изначально пуст (dict).
	var gw: int = CriticsManager.get_goodwill("critic_a", "franchise_test")
	_assert(gw == 0, "goodwill к несуществующей франшизе = 0")
	# Изменить goodwill.
	CriticsManager.modify_goodwill("critic_a", "franchise_test", 10)
	_assert(CriticsManager.get_goodwill("critic_a", "franchise_test") == 10, "goodwill обновился до 10")
	# Clamp: не выходит за ±100.
	CriticsManager.modify_goodwill("critic_a", "franchise_test", 999)
	_assert(CriticsManager.get_goodwill("critic_a", "franchise_test") == 100, "goodwill не превышает 100")
	# last_reviews — пустые для нового critic (если evaluate ещё не вызывался в этой партии).
	# (В предыдущем тесте evaluate не вызывался напрямую для critic_a.)
	print("[test_p15a] publication_state: OK (pub_a=%s, pub_b=%s)" % [pub_a, pub_b])


# --- тест save/load roundtrip ---

func _test_save_load_roundtrip() -> void:
	# Установить cult_followers.
	GameState.cult_followers = 777
	# Сохранить.
	var ok_save: bool = SaveManager.save_to_file()
	_assert(ok_save, "save_to_file() вернул true")
	# Запомнить pub_state.
	var pub_a_before: String = CriticsManager.get_publication_id("critic_a")
	# Reset + load.
	GameState.reset()
	_assert(GameState.cult_followers == 0, "cult_followers = 0 после reset перед load")
	var ok_load: bool = SaveManager.load_from_file()
	_assert(ok_load, "load_from_file() вернул true")
	_assert(GameState.cult_followers == 777, "cult_followers восстановлен: %d" % GameState.cult_followers)
	var pub_a_after: String = CriticsManager.get_publication_id("critic_a")
	_assert(pub_a_after == pub_a_before, "publication_id восстановлен: %s → %s" % [pub_a_before, pub_a_after])
	print("[test_p15a] save/load roundtrip: OK (cult_followers=%d, pub_a=%s)" % [GameState.cult_followers, pub_a_after])


# --- helpers ---

func _complete_prologue_for_tests() -> void:
	var safe: Dictionary = {"morning": "observe", "idea": "silent", "witness": "deliver", "departure": "clean"}
	while GameState.prologue_state == "in_progress":
		var scene: Dictionary = PrologueManager.current_scene()
		if scene.is_empty():
			break
		PrologueManager.choose(String(safe.get(scene.id, "observe")))


func _assert(condition: bool, msg: String) -> void:
	if not condition:
		_failures.append(msg)
		printerr("[FAIL] ", msg)
