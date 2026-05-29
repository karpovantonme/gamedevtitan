extends Node

# Проход 21 / A5 — Слой 3 Мета (autoload).
#
# Что делает:
#   1. OS API (этично, в рамках шейпинга, раздел 9):
#      - День недели (Time.get_datetime_dict_from_system → русифицированная карта)
#      - Размер окна (DisplayServer.window_get_size)
#      - Имя процессора (OS.get_processor_name)
#      - Сколько дней прошло с прошлого quit (GameState.last_quit_timestamp;
#        A1 пишет при WM_CLOSE)
#   2. NOTIFICATION_WM_CLOSE_REQUEST в Слое 3 — 3 попытки:
#      - попытка 1 → Narrator.react("meta_close_1"), окно НЕ закрывается
#      - попытка 2 → Narrator.react("meta_close_2"), окно НЕ закрывается
#      - попытка 3 → пишем last_quit_timestamp, save_to_file, quit
#      ВНЕ Слоя 3 — обработчик не вмешивается (SaveManager делает автосейв
#      по-старому). Гард для SaveManager (решение PO #3) — он сам проверяет
#      FinaleManager.is_finale_active() и уступает в Слое 3.
#   3. clear_save двойное подтверждение (решение PO #4) — два диалога,
#      доступно ТОЛЬКО в Слое 3. После второго «Да» → SaveManager.clear_save()
#      + play_ending(SLEEPY) (концовку «Стёртая память» не строим в P21).
#   4. Периодические meta-реплики в LAYER_3: каждые 2-3 минуты случайная
#      реакция из {meta_weekday, meta_window, meta_processor}.
#   5. meta_returned — при старте сессии, если в Слое 3 и last_quit_timestamp>0
#      → Narrator.react("meta_returned").
#   6. meta_idle_30 → ENDING.TRANQUILITY когда finale_idle_seconds >= 30*60.
#   7. apply_distortion_shader — навешивает finale_distortion.gdshader как
#      ColorRect-overlay на корневой CanvasLayer.
#
# Этика (шейпинг финала, раздел 9):
#   - НИКАКИХ файлов вне user://save.json.
#   - НИКАКИХ браузеров.
#   - НИКАКИХ системных уведомлений вне игры.
#   - НИКАКОГО чтения email/имени/путей.
#   - Только: процессор, размер окна, дата/время, наш save.
#
# Подключение:
#   project.godot autoload (A1 регистрирует строкой:
#   `MetaLayer="*res://scripts/finale/meta_layer.gd"`).
#
# Зависимости от других потоков:
#   - GameState поля finale_layer, finale_ending, finale_idle_seconds,
#     last_quit_timestamp (A1 добавляет).
#   - Сигнал GameState.finale_layer_changed (A1).
#   - Narrator.react(reaction_key) (A3 создаёт scripts/finale/narrator.gd).
#   - FinaleManager.is_in_layer_3(), is_finale_active(), play_ending(int),
#     FinaleStateConst.FinaleState.LAYER_3_META,
#     FinaleStateConst.Ending.SLEEPY (A1 готовит).

# === Состояние ===

# WM_CLOSE счётчик — 3 попытки в Слое 3.
var _close_attempts: int = 0

# Флаг pending для двойного подтверждения clear_save.
# false → первый клик показывает первый модал; true → второй клик показывает
# финальный модал и при подтверждении удаляет save.
var _clear_save_pending: bool = false

# Активирован ли шейдер искажения.
var _distortion_active: bool = false
var _distortion_overlay: ColorRect = null
var _distortion_canvas_layer: CanvasLayer = null
var _distortion_shader_path: String = "res://scripts/finale/shaders/finale_distortion.gdshader"

# Timer для периодических meta-реплик (активен только в LAYER_3).
var _meta_timer: Timer = null

# Случайные ключи для периодики (без meta_returned/meta_idle_30 — они по триггеру).
const META_PERIODIC_KEYS: Array[String] = ["meta_weekday", "meta_window", "meta_processor"]
const META_PERIODIC_MIN_SEC: float = 120.0  # 2 мин
const META_PERIODIC_MAX_SEC: float = 180.0  # 3 мин

# Порог idle для скрытой концовки Спокойствие (см. шейпинг 4.7).
const TRANQUILITY_IDLE_SECONDS: float = 30.0 * 60.0  # 30 минут

# Триггер meta_returned: разница в днях между last_quit и now.
# Сообщаем только если игрок реально отсутствовал >= 1 час (3600 сек),
# чтобы перезапуск в течение игры не триггерил «я ждал тебя».
const META_RETURNED_MIN_GAP_SEC: int = 3600

# Чтобы meta_returned сработал один раз на сессию.
var _meta_returned_emitted: bool = false

# Чтобы meta_idle_30 / TRANQUILITY сработал один раз на финал.
var _tranquility_triggered: bool = false

# Русифицированные дни недели для get_system_weekday.
const WEEKDAY_RU: Array[String] = [
	"воскресенье", "понедельник", "вторник", "среда",
	"четверг", "пятница", "суббота"
]

# === Зеркало enum'ов FinaleStateConst (синхронизировать при изменении finale_state.gd!) ===
# Используется как fallback и для слабой связности parse-time: ClassDB.class_exists
# не помогает в parse-context (это runtime API), а прямое обращение
# `FinaleStateConst.X` ломает parse при cascading-ошибках в зависимых файлах.
# Поэтому держим зеркало здесь — числа должны точно соответствовать.
const _LAYER_3_META: int = 4              # FinaleStateConst.FinaleState.LAYER_3_META
const _ENDING_ARCHITECT: int = 0          # FinaleStateConst.Ending.ARCHITECT
const _ENDING_GREEDY: int = 1
const _ENDING_SLEEPY: int = 2
const _ENDING_BURNED: int = 3
const _ENDING_BREAKER: int = 4
const _ENDING_TRANQUILITY: int = 5

# Путь к скрипту FinaleManager (для runtime load — обход parse-time class_name).
const _FINALE_MANAGER_PATH: String = "res://scripts/managers/finale_manager.gd"


# === Lifecycle ===

func _ready() -> void:
	# Перехватываем закрытие окна сами (не auto-accept). Нам нужно решить:
	# вмешиваться (Слой 3) или пропустить событие дальше (SaveManager autosave).
	get_tree().auto_accept_quit = false

	# Слушаем смену слоя — стартуем/останавливаем Timer периодики, проверяем
	# meta_returned при входе в Слой 3.
	if GameState.has_signal("finale_layer_changed"):
		var sig: Signal = GameState.finale_layer_changed
		if not sig.is_connected(_on_finale_layer_changed):
			sig.connect(_on_finale_layer_changed)

	# P21 / B1 — E3: ползунок «Реальность» → шейдер искажения.
	# settings_modal пишет GameState.finale_reality_value = X, setter эмитит сигнал.
	if GameState.has_signal("finale_reality_changed"):
		GameState.finale_reality_changed.connect(_on_reality_changed)

	# Timer для периодических реплик. Активируется только при входе в Слой 3.
	_meta_timer = Timer.new()
	_meta_timer.one_shot = true
	_meta_timer.timeout.connect(_on_meta_timer_timeout)
	add_child(_meta_timer)

	# Если игра загружается уже в Слое 3 (миграция сейва) — стартуем.
	if _is_layer_3_now():
		_activate_layer_3_systems()


func _process(delta: float) -> void:
	# Слежение за idle для скрытой концовки.
	# finale_idle_seconds — поле в GameState (A1 добавляет, Narrator может
	# дополнительно инкрементить при отсутствии реакций).
	if _tranquility_triggered:
		return
	if not _is_layer_3_now():
		return
	if not _has_gs_field("finale_idle_seconds"):
		return
	var idle_sec: float = float(GameState.get("finale_idle_seconds"))
	if idle_sec >= TRANQUILITY_IDLE_SECONDS:
		_trigger_tranquility()


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if not _is_layer_3_now():
		# Вне Слоя 3 — пропускаем дальше. SaveManager сам _notification
		# обработает (его автосейв сработает) и потом get_tree().quit().
		_quit_normally()
		return
	_handle_close_attempt()


# === Public API (вызывается извне) ===

# Системные API (этично, см. шейпинг 9).
# Возвращает день недели на русском по системному календарю.
func get_system_weekday() -> String:
	var dict: Dictionary = Time.get_datetime_dict_from_system()
	var w: int = int(dict.get("weekday", 0))  # 0 = воскресенье в Godot.
	if w < 0 or w >= WEEKDAY_RU.size():
		return "сегодня"
	return WEEKDAY_RU[w]


# Возвращает час (0..23) — для подстановки в реплику meta_weekday.
func get_system_hour() -> int:
	var dict: Dictionary = Time.get_datetime_dict_from_system()
	return int(dict.get("hour", 0))


# Возвращает текущий размер окна. Vector2i.
func get_window_size() -> Vector2i:
	return DisplayServer.window_get_size()


# Возвращает имя процессора (или fallback).
func get_processor_name() -> String:
	var pname: String = ""
	# OS.get_processor_name() — публичная инфа, разрешено шейпингом 8.4 / 9.
	if OS.has_method("get_processor_name"):
		pname = OS.get_processor_name()
	if pname.is_empty():
		return "процессор"
	return pname


# Сколько дней прошло с прошлого закрытия игры. Опирается на
# GameState.last_quit_timestamp (Unix-секунды, A1 пишет при quit).
# Возвращает 0 если нет данных или разница меньше дня.
func get_days_since_last_quit() -> int:
	if not _has_gs_field("last_quit_timestamp"):
		return 0
	var ts: int = int(GameState.get("last_quit_timestamp"))
	if ts <= 0:
		return 0
	var now: int = int(Time.get_unix_time_from_system())
	var delta: int = now - ts
	if delta < 86400:
		return 0
	return int(delta / 86400)


# Возвращает Dictionary с готовыми подстановками для плейбука голоса
# (раздел 3 ⟦подстановка⟧). Используется narrator'ом при озвучке meta-реплик.
func get_meta_substitutions() -> Dictionary:
	var size: Vector2i = get_window_size()
	return {
		"weekday": get_system_weekday(),
		"hour": get_system_hour(),
		"window_w": size.x,
		"window_h": size.y,
		"window_str": "%d×%d" % [size.x, size.y],
		"processor": get_processor_name(),
		"days_since_quit": get_days_since_last_quit(),
	}


# Запрос на стирание сейва. ОБЯЗАТЕЛЬНО двойное подтверждение и доступно
# только в Слое 3 (решение PO #4). Не вызывает SaveManager.clear_save
# напрямую — сначала модал, потом ещё модал.
func request_clear_save() -> void:
	if not _is_layer_3_now():
		push_warning("[MetaLayer] request_clear_save вне Слоя 3 — отклонён")
		return
	if not _clear_save_pending:
		_clear_save_pending = true
		_show_first_clear_save_modal()
	else:
		_show_second_clear_save_modal()


# Сбросить флаг pending (например, по ESC из модала).
func cancel_clear_save() -> void:
	_clear_save_pending = false


# Активировать шейдер искажения. Можно с разной intensity.
# intensity: 0.0..1.0 (0 — нет эффекта, 1 — максимум).
func apply_distortion_shader(intensity: float = 0.5) -> void:
	if _distortion_active and _distortion_overlay != null:
		_set_distortion_intensity(intensity)
		return

	var shader_res: Shader = load(_distortion_shader_path) as Shader
	if shader_res == null:
		push_warning("[MetaLayer] не загрузился шейдер %s" % _distortion_shader_path)
		return

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader_res
	mat.set_shader_parameter("intensity", clamp(intensity, 0.0, 1.0))

	var rect: ColorRect = ColorRect.new()
	rect.name = "FinaleDistortionOverlay"
	rect.color = Color(1, 1, 1, 1)
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)

	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "FinaleDistortionLayer"
	# layer = 100 — поверх большинства UI, под debug overlay (если он 1000+).
	layer.layer = 100
	layer.add_child(rect)

	# Кладём в корень дерева — пережёвывает любую смену сцен (через get_tree().root).
	get_tree().root.add_child.call_deferred(layer)

	_distortion_canvas_layer = layer
	_distortion_overlay = rect
	_distortion_active = true


# Снять шейдер искажения (при выходе из Слоя 3 / reset_finale).
func remove_distortion_shader() -> void:
	if _distortion_canvas_layer != null and is_instance_valid(_distortion_canvas_layer):
		_distortion_canvas_layer.queue_free()
	_distortion_canvas_layer = null
	_distortion_overlay = null
	_distortion_active = false


# Меняет intensity на лету (для ползунка «Реальность» из A4).
func _set_distortion_intensity(intensity: float) -> void:
	if _distortion_overlay == null:
		return
	var mat: ShaderMaterial = _distortion_overlay.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("intensity", clamp(intensity, 0.0, 1.0))


# === P21 / B1 — E3: Reality slider → distortion shader ===

# Handler для GameState.finale_reality_changed(value: float).
# value 0..100: при 100 нет искажения, при 0 — максимальное.
func _on_reality_changed(value: float) -> void:
	var intensity: float = clampf((100.0 - value) / 100.0, 0.0, 1.0)
	if intensity > 0.01:
		apply_distortion_shader(intensity)
	else:
		remove_distortion_shader()


# === WM_CLOSE 3-попытки ===

func _handle_close_attempt() -> void:
	_close_attempts += 1
	if _close_attempts == 1:
		_react_safe("meta_close_1")
		# Поглощаем — не закрываем. auto_accept_quit уже false с _ready.
		return
	if _close_attempts == 2:
		_react_safe("meta_close_2")
		return
	# Третья попытка — пишем timestamp, сохраняем, выходим.
	if _has_gs_field("last_quit_timestamp"):
		GameState.set("last_quit_timestamp", int(Time.get_unix_time_from_system()))
	_save_via_save_manager()
	get_tree().quit()


# Нормальный quit — для случаев вне Слоя 3 (вне финала или в раннем слое).
# SaveManager у себя в _notification сделает autosave если нужно. Просто quit.
func _quit_normally() -> void:
	# Даём SaveManager на всякий случай шанс отработать автосейв.
	_save_via_save_manager()
	get_tree().quit()


# Безопасный вызов SaveManager.save_to_file (autoload может отсутствовать в тестах).
func _save_via_save_manager() -> void:
	var sm: Node = get_tree().root.get_node_or_null("SaveManager")
	if sm == null:
		return
	if sm.has_method("save_to_file"):
		sm.call("save_to_file")


# === clear_save двойное подтверждение ===

func _show_first_clear_save_modal() -> void:
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.title = "Стереть память?"
	dlg.dialog_text = "Это удалит сохранение. Подумай ещё раз."
	dlg.ok_button_text = "Стереть"
	dlg.cancel_button_text = "Отмена"
	dlg.confirmed.connect(_on_first_clear_save_confirmed)
	dlg.canceled.connect(cancel_clear_save)
	dlg.close_requested.connect(cancel_clear_save)
	# Авто-очистка после закрытия.
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()


func _on_first_clear_save_confirmed() -> void:
	# Первый раз подтвердил — _clear_save_pending уже true.
	# Сразу зовём request_clear_save() ещё раз — он покажет второй модал.
	if not _is_layer_3_now():
		_clear_save_pending = false
		return
	_show_second_clear_save_modal()


func _show_second_clear_save_modal() -> void:
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.title = "Точно стереть?"
	dlg.dialog_text = "Последнее предупреждение. Сохранение исчезнет навсегда."
	dlg.ok_button_text = "Да, стереть"
	dlg.cancel_button_text = "Не надо"
	dlg.confirmed.connect(_on_clear_save_confirmed_twice)
	dlg.canceled.connect(cancel_clear_save)
	dlg.close_requested.connect(cancel_clear_save)
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()


func _on_clear_save_confirmed_twice() -> void:
	if not _is_layer_3_now():
		_clear_save_pending = false
		return
	# Реально удаляем сохранение (безопасно — autoload может отсутствовать в тестах).
	var sm: Node = get_tree().root.get_node_or_null("SaveManager")
	if sm != null and sm.has_method("clear_save"):
		sm.call("clear_save")
	_clear_save_pending = false
	# Концовку «Стёртая память» не строим в P21 (см. кикоф A5 #5 / решение PO #4).
	# Ставим флаг и ведём к ближайшей — Sleepy.
	_play_ending_safe("SLEEPY")


# === Перидическая meta-озвучка / реакция на смену слоя ===

func _on_finale_layer_changed(new_layer: int) -> void:
	if new_layer == _LAYER_3_META:
		_activate_layer_3_systems()
	else:
		_deactivate_layer_3_systems()


func _activate_layer_3_systems() -> void:
	# meta_returned — один раз за сессию, если игрок реально отсутствовал.
	if not _meta_returned_emitted:
		var ts_field_present: bool = _has_gs_field("last_quit_timestamp")
		if ts_field_present:
			var ts: int = int(GameState.get("last_quit_timestamp"))
			if ts > 0:
				var gap: int = int(Time.get_unix_time_from_system()) - ts
				if gap >= META_RETURNED_MIN_GAP_SEC:
					_react_safe("meta_returned")
					_meta_returned_emitted = true

	# Активируем шейдер искажения (если ещё не активен).
	apply_distortion_shader(0.5)

	# Запускаем периодический Timer.
	_schedule_next_meta_periodic()


func _deactivate_layer_3_systems() -> void:
	if _meta_timer != null and not _meta_timer.is_stopped():
		_meta_timer.stop()
	remove_distortion_shader()


func _schedule_next_meta_periodic() -> void:
	if _meta_timer == null:
		return
	var t: float = randf_range(META_PERIODIC_MIN_SEC, META_PERIODIC_MAX_SEC)
	_meta_timer.start(t)


func _on_meta_timer_timeout() -> void:
	if not _is_layer_3_now():
		return
	if META_PERIODIC_KEYS.is_empty():
		return
	var key: String = META_PERIODIC_KEYS[randi() % META_PERIODIC_KEYS.size()]
	_react_safe(key)
	_schedule_next_meta_periodic()


func _trigger_tranquility() -> void:
	if _tranquility_triggered:
		return
	_tranquility_triggered = true
	_react_safe("meta_idle_30")
	_play_ending_safe("TRANQUILITY")


# === Хелперы (изоляция от того, что A1 ещё не доделал) ===

# Кеш на загруженный FinaleManager script (runtime load обходит parse-time
# class_name resolution — наш файл парсится даже если в finale_manager.gd
# есть ошибки).
var _finale_manager_script: GDScript = null


func _get_finale_manager() -> GDScript:
	if _finale_manager_script != null:
		return _finale_manager_script
	var res: Resource = load(_FINALE_MANAGER_PATH)
	if res is GDScript:
		_finale_manager_script = res
	return _finale_manager_script


func _is_layer_3_now() -> bool:
	# Сначала пробуем FinaleManager.is_in_layer_3 (если скрипт загружен).
	# Иначе fallback — сравниваем поле GameState.finale_layer напрямую.
	var fm: GDScript = _get_finale_manager()
	if fm != null and fm.has_method("is_in_layer_3"):
		return bool(fm.call("is_in_layer_3"))
	# Fallback: сравниваем поле напрямую.
	if not _has_gs_field("finale_layer"):
		return false
	return int(GameState.get("finale_layer")) == _LAYER_3_META


# Безопасный вызов Narrator.react(key). Narrator создаёт A3 как autoload.
# Если он ещё не подключён — push_warning и тихий no-op.
func _react_safe(key: String) -> void:
	var n: Node = get_tree().root.get_node_or_null("Narrator")
	if n == null:
		push_warning("[MetaLayer] Narrator node не найден, реакция '%s' пропущена" % key)
		return
	if n.has_method("react"):
		n.call("react", key)


# Безопасный вызов FinaleManager.play_ending по имени константы.
func _play_ending_safe(ending_name: String) -> void:
	var fm: GDScript = _get_finale_manager()
	if fm == null:
		push_warning("[MetaLayer] FinaleManager не загружен, play_ending(%s) пропущено" % ending_name)
		return
	var ending_id: int = _ending_name_to_id(ending_name)
	if fm.has_method("play_ending"):
		fm.call("play_ending", ending_id)


func _ending_name_to_id(ending_name: String) -> int:
	match ending_name:
		"ARCHITECT":   return _ENDING_ARCHITECT
		"GREEDY":      return _ENDING_GREEDY
		"SLEEPY":      return _ENDING_SLEEPY
		"BURNED":      return _ENDING_BURNED
		"BREAKER":     return _ENDING_BREAKER
		"TRANQUILITY": return _ENDING_TRANQUILITY
		_: return _ENDING_SLEEPY


# Проверка существования поля GameState. Защищает от parse-ordering ошибок,
# когда A5 уже загружен, а A1 ещё не добавил поле.
func _has_gs_field(field_name: String) -> bool:
	if GameState == null:
		return false
	# property_list проверка — самый надёжный способ.
	var props: Array = GameState.get_property_list()
	for p in props:
		if String(p.get("name", "")) == field_name:
			return true
	return false
