extends Node

# Проход 2 / Этап 0 — визуальный канал.
# Сохраняет PNG-снимок текущего экрана средствами самого Godot, без
# зависимости от MCP capture_screenshot (он подвёл в Проходе 1, см.
# CLAUDE.md уроки 21-24).
#
# Использование:
#   1. Хоткей F12 — мгновенный снимок в /tmp/gdt-snap-<timestamp>.png.
#   2. CLI флаг при запуске: `Godot --path . -- --snapshot <delay> <path>`
#      → через `delay` секунд после старта сохраняет снимок в `path`.
#      Если path не указан — `/tmp/gdt-snap-<timestamp>.png`.
#      Если delay не указан — 2.0 секунды.
#   3. CLI флаг `--snapshot-quit` (в комбо с `--snapshot`) — после снимка
#      выходит из игры. Удобно для programmatic-захвата из shell.
#
# Применять каждый UI-блок: Прораб запустил `--snapshot 3 /tmp/p1.png`,
# дождался файла, открыл, посмотрел не поехало ли. Это и есть «визуальный
# канал работает».


const DEFAULT_DIR: String = "/tmp"
const DEFAULT_PREFIX: String = "gdt-snap"

var _quit_after_snap: bool = false


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_maybe_schedule_snapshot(args)


func _maybe_schedule_snapshot(args: PackedStringArray) -> void:
	# Сканируем args. `--snapshot` принимает 2 опциональных аргумента:
	# delay (float) и path (string). Оба позиционные сразу после флага.
	# `--snapshot-quit` — флаг без аргументов, дополнительный к `--snapshot`.
	if "--snapshot-quit" in args:
		_quit_after_snap = true
	var i: int = 0
	while i < args.size():
		var a: String = String(args[i])
		if a == "--snapshot":
			var delay: float = 2.0
			var path: String = _default_path()
			if i + 1 < args.size() and not String(args[i + 1]).begins_with("--"):
				delay = max(0.1, String(args[i + 1]).to_float())
				if i + 2 < args.size() and not String(args[i + 2]).begins_with("--"):
					path = String(args[i + 2])
			_schedule(delay, path)
			return
		i += 1


func _schedule(delay: float, path: String) -> void:
	var t: SceneTreeTimer = get_tree().create_timer(delay)
	t.timeout.connect(func():
		_take(path)
		if _quit_after_snap:
			get_tree().quit())


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.keycode == KEY_F12:
			_take(_default_path())


func _take(path: String) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[Snapshot] no viewport — ignoring")
		return
	var tex: ViewportTexture = vp.get_texture()
	if tex == null:
		printerr("[Snapshot] no viewport texture — ignoring")
		return
	var img: Image = tex.get_image()
	if img == null:
		printerr("[Snapshot] get_image returned null — ignoring")
		return
	var dir: String = path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var mk: int = DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			printerr("[Snapshot] failed to create dir %s (err=%d)" % [dir, mk])
			return
	var err: int = img.save_png(path)
	if err != OK:
		printerr("[Snapshot] save_png failed: err=%d path=%s" % [err, path])
		return
	print("[Snapshot] saved → %s (size %dx%d)" % [path, img.get_width(), img.get_height()])


func _default_path() -> String:
	var ts: String = Time.get_datetime_string_from_system().replace(":", "-")
	return "%s/%s-%s.png" % [DEFAULT_DIR, DEFAULT_PREFIX, ts]
