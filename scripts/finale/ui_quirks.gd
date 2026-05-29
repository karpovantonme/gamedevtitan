class_name UiQuirks
extends Node

# Проход 21 / A4 — Слой 2 «Ломка UI».
# UiQuirks — оркестратор «странных вещей в UI» когда финал в LAYER_2_BROKEN.
#
# Активируется при `GameState.finale_layer_changed → LAYER_2_BROKEN`. Запускает
# несколько Timer-ов, каждый из которых раз в N секунд применяет один маленький
# quirk (сдвиг панели, мерцание числа, размен иконок, тултип-перепутанный текст,
# Settings-кнопка показывает «здесь должно быть что-то» и т.п.). Каждый quirk
# увеличивает GameState.ui_manipulations_count и GameState.broke_ui_count —
# это влияет на choose_ending (BREAKER при broke >= 5).
#
# Установка: UiQuirks.ensure_installed() — идемпотентный self-bootstrap. Любой
# узел/manager может позвать, я создаю singleton под /root/UiQuirks.
#
# Тема финала: при входе LAYER_2_BROKEN — `get_tree().root.theme = finale.tres`
# (резервная копия старой темы хранится, восстанавливается на NORMAL/ENDING_DONE).

const SINGLETON_NAME := "UiQuirks"
const FINALE_THEME_PATH := "res://theme/finale.tres"

# Preload — headless не индексирует class_name без редактора.
const _ButtonSwapScript := preload("res://scripts/finale/button_swap_manipulator.gd")
const _FinaleStateScript := preload("res://scripts/finale/finale_state.gd")

# Список «странных вещей». 7 реализованных квирков.
#  Q1: сдвиг случайной панели на 5px (раз в ~12s).
#  Q2: random_swap кнопок (через ButtonSwapManipulator, раз в ~40s).
#  Q3: цифра денег (Label с group="hud_money") мигает другим числом 0.5s (раз в ~20s).
#  Q4: цвет фона «плывёт» — модулируем CanvasModulate или get_tree().root.modulate на 0.6s (раз в ~30s).
#  Q5: тултип одного Control'а раз в ~25s заменяется на чужой текст.
#  Q6: уведомление мини-«здесь должно быть что-то» (через notification_injector если есть).
#  Q7: автоматическая «само-нажатая» кнопка если Свобода воли < 50 (управляется settings_modal).
#
# Каждый Timer пересчитывает свой интервал случайно в диапазоне [min, max].

var _timers: Dictionary = {}       # quirk_id → Timer
var _intervals: Dictionary = {
	"panel_shift":    [10.0, 16.0],
	"button_swap":    [30.0, 60.0],
	"money_blink":    [16.0, 26.0],
	"bg_drift":       [22.0, 38.0],
	"tooltip_swap":   [20.0, 32.0],
	"settings_ghost": [42.0, 70.0],
}
var _original_root_theme: Theme = null
var _finale_theme_applied: bool = false
var _last_money_text: String = ""
var _ghost_tooltip_owner: Control = null
var _ghost_tooltip_original: String = ""


# Идемпотентный bootstrap — создаёт singleton и подписывается на сигналы.
# Можно вызывать сколь угодно раз — повторные обращения no-op.
static func ensure_installed() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	var tree: SceneTree = loop as SceneTree
	if tree.root == null:
		return null
	var existing: Node = tree.root.get_node_or_null(SINGLETON_NAME)
	if existing != null:
		return existing
	# Создаём через load чтобы избежать ссылки на class_name UiQuirks внутри
	# тела файла (headless парсер ещё не зарегистрировал собственный class_name).
	var self_script: Script = load("res://scripts/finale/ui_quirks.gd")
	var inst: Node = self_script.new()
	inst.name = SINGLETON_NAME
	tree.root.add_child(inst)
	return inst


func _ready() -> void:
	# Подписка на смену слоя финала (autoload GameState).
	if GameState.has_signal("finale_layer_changed"):
		if not GameState.finale_layer_changed.is_connected(_on_finale_layer_changed):
			GameState.finale_layer_changed.connect(_on_finale_layer_changed)
	# Если уже в LAYER_2_BROKEN (загрузка сейва) — стартуем сразу.
	var cur: int = int(GameState.get("finale_layer"))
	if cur == _FinaleStateScript.FinaleState.LAYER_2_BROKEN \
			or cur == _FinaleStateScript.FinaleState.LAYER_3_META:
		_activate()


func _on_finale_layer_changed(new_layer: int) -> void:
	if new_layer == _FinaleStateScript.FinaleState.LAYER_2_BROKEN \
			or new_layer == _FinaleStateScript.FinaleState.LAYER_3_META:
		_activate()
	else:
		_deactivate()


func _activate() -> void:
	if not _timers.is_empty():
		return  # уже активны
	_apply_finale_theme()
	for quirk_id in _intervals.keys():
		var t := Timer.new()
		t.one_shot = false
		t.autostart = true
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var rng_range: Array = _intervals[quirk_id]
		var lo: float = float(rng_range[0])
		var hi: float = float(rng_range[1])
		t.wait_time = rng.randf_range(lo, hi)
		t.timeout.connect(_make_quirk_handler(quirk_id, lo, hi))
		add_child(t)
		_timers[quirk_id] = t


func _deactivate() -> void:
	for t in _timers.values():
		if t != null and is_instance_valid(t):
			t.stop()
			t.queue_free()
	_timers.clear()
	_restore_root_theme()
	_restore_ghost_tooltip()


# Возвращает Callable, который вызовет нужный квирк и переставит интервал.
func _make_quirk_handler(quirk_id: String, lo: float, hi: float) -> Callable:
	return func() -> void:
		_run_quirk(quirk_id)
		var t: Timer = _timers.get(quirk_id, null)
		if t != null and is_instance_valid(t):
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			t.wait_time = rng.randf_range(lo, hi)


func _run_quirk(quirk_id: String) -> void:
	match quirk_id:
		"panel_shift":     _q_panel_shift()
		"button_swap":     _q_button_swap()
		"money_blink":     _q_money_blink()
		"bg_drift":        _q_bg_drift()
		"tooltip_swap":    _q_tooltip_swap()
		"settings_ghost": _q_settings_ghost()


# === Реализация квирков ===

# Q1: сдвиг случайной видимой панели/PanelContainer-а на 5px по X.
func _q_panel_shift() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var panels: Array[Control] = []
	_collect_panels(hud, panels, 0, 4)
	if panels.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var p: Control = panels[rng.randi_range(0, panels.size() - 1)]
	if p.get_parent() is Container:
		return  # Container перетрёт — нет смысла
	var orig: Vector2 = p.position
	var dx: float = 5.0 if rng.randf() > 0.5 else -5.0
	var tw: Tween = p.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", orig + Vector2(dx, 0), 0.25)
	tw.tween_interval(2.5)
	tw.tween_property(p, "position", orig, 0.4)
	_bump_counters()


# Q2: random_swap кнопок через ButtonSwapManipulator.
func _q_button_swap() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	_ButtonSwapScript.random_swap_in_panel(hud)
	# Счётчики уже бумпнуты внутри swap_buttons → _bump_counters.


# Q3: цифра денег. Ищем по группе "hud_money" (если она есть) или Label с
# текстом начинающимся на цифру/$ — мигаем чужим числом 0.5s, потом возвращаем.
func _q_money_blink() -> void:
	var money_lbl: Label = _find_money_label()
	if money_lbl == null:
		return
	if _last_money_text.is_empty():
		_last_money_text = money_lbl.text
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var fake_amount: int = rng.randi_range(0, 9999999)
	var orig_text: String = money_lbl.text
	money_lbl.text = "$%s" % str(fake_amount)
	var tw: Tween = money_lbl.create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		if is_instance_valid(money_lbl):
			money_lbl.text = orig_text)
	_bump_counters()


# Q4: цвет фона «плывёт» — модулируем root.modulate ненадолго в тёплый розово-голубой.
func _q_bg_drift() -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return
	var root: Window = (loop as SceneTree).root
	if root == null:
		return
	# Через CanvasLayer на root.modulate не действует — обрабатываем через
	# наложение полупрозрачного ColorRect поверх UI.
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var rect := ColorRect.new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var hue: float = rng.randf()
	rect.color = Color.from_hsv(hue, 0.35, 0.95, 0.12)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(rect)
	var tw: Tween = rect.create_tween()
	tw.tween_property(rect, "modulate:a", 0.0, 2.0).from(1.0)
	tw.tween_callback(func() -> void:
		if is_instance_valid(rect):
			rect.queue_free())
	_bump_counters()


# Q5: tooltip swap — найти случайный Control с непустым tooltip и заменить его
# на чужой текст на ~10 секунд. Восстанавливаем в _restore_ghost_tooltip.
func _q_tooltip_swap() -> void:
	# Сначала восстановим прошлый, если ещё висит.
	_restore_ghost_tooltip()
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var controls: Array[Control] = []
	_collect_controls_with_tooltip(hud, controls, 0, 5)
	if controls.size() < 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var owner_idx: int = rng.randi_range(0, controls.size() - 1)
	var donor_idx: int = rng.randi_range(0, controls.size() - 1)
	if donor_idx == owner_idx:
		donor_idx = (owner_idx + 1) % controls.size()
	_ghost_tooltip_owner = controls[owner_idx]
	_ghost_tooltip_original = _ghost_tooltip_owner.tooltip_text
	_ghost_tooltip_owner.tooltip_text = controls[donor_idx].tooltip_text
	# Через 10 секунд вернём.
	var tw: Tween = _ghost_tooltip_owner.create_tween()
	tw.tween_interval(10.0)
	tw.tween_callback(_restore_ghost_tooltip)
	_bump_counters()


# Q6: «settings_ghost» — спавним маленький Control с текстом «Здесь должно
# быть что-то» поверх HUD на 3 секунды. Это placeholder для пункта «кнопка
# Settings вместо меню открывает Control с надписью» (полноценный hook будет
# в реальном settings-флоу через settings_modal._open() override — но пока
# показываем как floating-toast).
func _q_settings_ghost() -> void:
	var hud: Control = _find_active_hud()
	if hud == null:
		return
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = "Здесь должно быть что-то"
	label.add_theme_color_override("font_color", Color(0.96, 0.078, 0.94, 1))
	panel.add_child(label)
	hud.add_child(panel)
	panel.position = Vector2(hud.size.x * 0.5 - 100, hud.size.y * 0.5 - 16)
	panel.modulate = Color(1, 1, 1, 0)
	var tw: Tween = panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.3)
	tw.tween_interval(2.4)
	tw.tween_property(panel, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func() -> void:
		if is_instance_valid(panel):
			panel.queue_free())
	_bump_counters()


# === Тема ===

func _apply_finale_theme() -> void:
	if _finale_theme_applied:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	if not ResourceLoader.exists(FINALE_THEME_PATH):
		return
	var finale_theme := load(FINALE_THEME_PATH) as Theme
	if finale_theme == null:
		return
	_original_root_theme = tree.root.theme
	tree.root.theme = finale_theme
	_finale_theme_applied = true


func _restore_root_theme() -> void:
	if not _finale_theme_applied:
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		_finale_theme_applied = false
		return
	tree.root.theme = _original_root_theme
	_original_root_theme = null
	_finale_theme_applied = false


# === Хелперы поиска ===

# Находим «активный HUD» — обычно главный экран фазы 0 (phase_0_ui). Стратегия:
# проходимся по детям /root и берём первый Control, у которого видимый размер.
func _find_active_hud() -> Control:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	# Перебираем детей root, ищем главную сцену (main.tscn → один Node-корень).
	for child in tree.root.get_children():
		if child is Control and (child as Control).visible:
			return child as Control
		# main.tscn может быть Node2D / Node — спускаемся на уровень.
		for sub in child.get_children():
			if sub is Control and (sub as Control).visible:
				return sub as Control
	return null


func _collect_panels(node: Node, acc: Array[Control], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is PanelContainer or child is Panel:
			if (child as Control).visible:
				acc.append(child as Control)
		if child is Node:
			_collect_panels(child, acc, depth + 1, max_depth)


func _collect_controls_with_tooltip(node: Node, acc: Array[Control], depth: int, max_depth: int) -> void:
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is Control:
			var c: Control = child as Control
			if not c.tooltip_text.is_empty() and c.visible:
				acc.append(c)
		if child is Node:
			_collect_controls_with_tooltip(child, acc, depth + 1, max_depth)


func _find_money_label() -> Label:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	# Группа «hud_money» — кто хочет, пусть метит. Если пусто — fallback по тексту.
	var grp: Array = tree.get_nodes_in_group("hud_money")
	for n in grp:
		if n is Label and (n as Label).visible:
			return n as Label
	# Fallback — обходим HUD ищем Label содержащий "$".
	var hud: Control = _find_active_hud()
	if hud == null:
		return null
	return _find_label_with_dollar(hud, 0, 6)


func _find_label_with_dollar(node: Node, depth: int, max_depth: int) -> Label:
	if depth > max_depth:
		return null
	for child in node.get_children():
		if child is Label:
			var l: Label = child as Label
			if l.visible and l.text.contains("$"):
				return l
		var r: Label = _find_label_with_dollar(child, depth + 1, max_depth)
		if r != null:
			return r
	return null


func _restore_ghost_tooltip() -> void:
	if _ghost_tooltip_owner != null and is_instance_valid(_ghost_tooltip_owner):
		_ghost_tooltip_owner.tooltip_text = _ghost_tooltip_original
	_ghost_tooltip_owner = null
	_ghost_tooltip_original = ""


# Счётчики (как в ButtonSwapManipulator — defensive set/get на случай если A1
# ещё не докатил поля).
func _bump_counters() -> void:
	var ui_m: int = int(GameState.get("ui_manipulations_count"))
	var broke: int = int(GameState.get("broke_ui_count"))
	GameState.set("ui_manipulations_count", ui_m + 1)
	GameState.set("broke_ui_count", broke + 1)
