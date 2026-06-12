extends Node

# P39 snapshot-run injector — frames that need prepared state (toasts, finale
# path, ending scenes, marketing picker, tutorial step, release media).
# Static frames (first frame, hiring drawer, eras, hardware lab, main menu)
# are captured with the existing dev flags instead.
#
# Run (graphical, not headless):
#   Godot --path . -- --p39 <frame>
#
# Frames: toasts | toasts-folder | finale-recap | finale-layers |
#         ending-architect | ending-tranquility | marketing-picker |
#         tutorial-step | release-print | release-web | release-stream
#
# PNGs land in the vault (PO reviews from Cowork — /tmp is invisible there,
# see CLAUDE.md lesson 32).

const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

const OUT_DIR: String = "/Users/antonkarpov/Vaults/MEDIATiger/GameDev/screens/p39"


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var frame: String = _frame_arg()
	print("=== P39 injector: frame=%s ===" % frame)
	await _wait(0.4)
	if GameState.prologue_state == "in_progress":
		PrologueManager.force_complete()
		GameState.dev_skip_to_main_ui.emit()
	if frame == "room-dump":
		await _frame_room_dump()
		print("=== P39 injector: frame=%s done ===" % frame)
		get_tree().quit(0)
		return
	await _wait(1.2)
	match frame:
		"toasts":            await _frame_toasts()
		"toasts-folder":     await _frame_toasts_folder()
		"finale-recap":      await _frame_finale_recap()
		"finale-layers":     await _frame_finale_layers()
		"ending-architect":  await _frame_ending_architect()
		"ending-tranquility": await _frame_ending_tranquility()
		"marketing-picker":  await _frame_marketing_picker()
		"tutorial-step":     await _frame_tutorial_step()
		"release-print":     await _frame_release("era_dawn", "21-release-print")
		"release-web":       await _frame_release("era_cd", "22-release-web")
		"release-stream":    await _frame_release("era_modern", "23-release-stream")
		_:
			printerr("[P39] unknown frame '%s'" % frame)
			get_tree().quit(1)
			return
	print("=== P39 injector: frame=%s done ===" % frame)
	get_tree().quit(0)


# --- Frames -------------------------------------------------------------------

# Diagnostic: dump every Control under StudioRoom with its global rect —
# identifies mystery nodes seen on snapshots (e.g. the white sheet near the
# first desk). Dev-only frame, not part of the P39 deliverable.
func _frame_room_dump() -> void:
	await _wait(1.5)
	var rooms: Array = []
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n.get_class() == "Control" or n is Control:
			var script_path: String = String(n.get_script().resource_path if n.get_script() != null else "")
			if script_path.contains("studio_scene/studio_scene"):
				rooms.append(n)
	print("[P39 dump] tree.paused=%s team=%d" % [str(get_tree().paused), GameState.team.size()])
	for room in rooms:
		print("[P39 dump] room=%s global=%s size=%s" % [room.name, str((room as Control).global_position), str((room as Control).size)])
		# Registry scene: dump every RoomObject — this IS the room inventory,
		# nothing draws outside it (the old _avatars dict died with the legacy room).
		if "_registry" in room:
			var registry: RoomRegistry = room.get("_registry")
			if registry != null:
				for obj in registry.all_objects():
					var extra: String = ""
					if obj.type == "person":
						extra = " emp=%s reveal=%.2f pose=%s" % [
							obj.employee_id, float(obj.anim.get("reveal", -1.0)),
							String(obj.anim.get("pose", "?"))]
					print("[P39 dump]   %s/%s tile=%s band=%d%s" % [
						obj.type, obj.slot, str(obj.tile), obj.band, extra])
		for c in (room as Node).get_children():
			if c is Control:
				var ctrl := c as Control
				print("[P39 dump]   %s(%s) script=%s pos=%s size=%s visible=%s mod.a=%.2f" % [
					ctrl.name, ctrl.get_class(),
					String(ctrl.get_script().resource_path).get_file() if ctrl.get_script() != null else "-",
					str(ctrl.global_position), str(ctrl.size), str(ctrl.visible), ctrl.modulate.a,
				])
			elif c is Node2D:
				print("[P39 dump]   %s(%s) pos=%s" % [c.name, c.get_class(), str((c as Node2D).global_position)])
	_snap("99-room-dump")


func _frame_toasts() -> void:
	Feedback.toast("Ретро-волна: игроки вспомнили «Космокурьер»", "info")
	Feedback.toast("Лена закончила обучение — вернулась в строй", "info")
	Feedback.toast("Журнал «Пиксель» просит интервью", "info")
	await _wait(0.8)
	_snap("03-toasts")


func _frame_toasts_folder() -> void:
	for i in range(7):
		Feedback.toast("Событие недели №%d — студия живёт своей жизнью" % (i + 1), "info")
		await _wait(0.15)
	await _wait(0.9)
	_snap("03b-toast-folder")


func _frame_finale_recap() -> void:
	# Loaded-into-finale bridge: the recap card shows only when the session
	# came from a save that was already mid-finale. _refresh_modes is what
	# flips the UI into finale mode — in production it runs from the choice
	# flow, here we call it explicitly after forcing the layer.
	# Let the prologue-skip finalize chain (its own deferred _refresh_modes)
	# settle first, otherwise it rebuilds the maze card over the bridge.
	await _wait(2.5)
	if "session_loaded_save" in GameState:
		GameState.session_loaded_save = true
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_1_VOICE
	var ui: Node = _phase_ui()
	if ui != null and ui.has_method("_refresh_modes"):
		ui.call("_refresh_modes")
	await _wait(4.0)
	print("[P39] recap debug: shown=%s wrap_visible=%s wrap_children=%d" % [
		str(ui.get("_finale_recap_shown")),
		str((ui.get("_finale_panel_wrap") as Control).visible if ui.get("_finale_panel_wrap") != null else "null"),
		(ui.get("_finale_panel_wrap") as Control).get_child_count() if ui.get("_finale_panel_wrap") != null else -1,
	])
	_snap("12-finale-recap")


func _frame_finale_layers() -> void:
	# Walk the real progression chain so every layer-entry hook (dim overlay,
	# typewriter beat, narrator voice) fires exactly as in the game. The
	# console log of this run doubles as the finale-path narrator trace.
	var ui: Node = _phase_ui()
	FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_0_BLEEDING)
	await _wait(2.0)
	FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_1_VOICE)
	_refresh_ui(ui)
	await _wait(4.0)
	_snap("13-finale-layer1")
	FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_2_BROKEN)
	_refresh_ui(ui)
	await _wait(4.0)
	_snap("14-finale-layer2")
	FinaleManager.progress_to_layer(FinaleStateConst.FinaleState.LAYER_3_META)
	_refresh_ui(ui)
	await _wait(4.0)
	_snap("15-finale-layer3")


func _refresh_ui(ui: Node) -> void:
	if ui != null and ui.has_method("_refresh_modes"):
		ui.call("_refresh_modes")


func _frame_ending_architect() -> void:
	# Real games on the shelf — the frame must show the player's library,
	# not placeholders.
	GameState.released_games.clear()
	GameState.released_games.append(ReleasedGame.new("Космокурьер", "rpg", "fantasy", "home_pc", 88, 120000.0, 50))
	GameState.released_games.append(ReleasedGame.new("Лесопилка", "strategy", "military", "home_pc", 74, 90000.0, 120))
	GameState.released_games.append(ReleasedGame.new("Тихий дом", "adventure", "fairytale", "home_console_a", 91, 300000.0, 200))
	GameState.released_games.append(ReleasedGame.new("Сёрфер", "platformer", "sci_fi", "advanced_pc", 69, 45000.0, 260))
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_3_META
	FinaleManager.play_ending(FinaleStateConst.Ending.ARCHITECT)
	await _wait(6.0)
	_snap("16-ending-architect")
	# Let the whole voiced sequence play out — the console log proves every
	# beat fired and how long each clip ran (the ears part stays with Anton).
	await _wait(50.0)


func _frame_ending_tranquility() -> void:
	GameState.finale_layer = FinaleStateConst.FinaleState.LAYER_3_META
	FinaleManager.play_ending(FinaleStateConst.Ending.TRANQUILITY)
	# First beat lands at ~6 s — capture just after it.
	await _wait(8.0)
	_snap("17-ending-tranquility")


func _frame_marketing_picker() -> void:
	var ui: Node = _phase_ui()
	if ui == null or not ui.has_method("_open_marketing_picker"):
		printerr("[P39] phase_0_ui or _open_marketing_picker missing")
		get_tree().quit(1)
		return
	var project: Project = _make_finished_project()
	ui.call("_open_marketing_picker", project)
	await _wait(1.5)
	_snap("19-marketing-picker")


func _frame_tutorial_step() -> void:
	var ui: Node = _phase_ui()
	if ui == null:
		printerr("[P39] phase_0_ui missing")
		get_tree().quit(1)
		return
	# Settings on a dev machine usually have tutorial_seen=true, so the
	# normal entry point refuses to start — drive the tour directly with the
	# same step copy the real tour uses.
	var tour: CanvasLayer = load("res://scripts/ui/onboarding_tour.gd").new()
	ui.add_child(tour)
	tour.call("start", [{
		"target": ui.get("_hud_new_project_btn"),
		"fallback_anchor": "top",
		"title": "Подача проекта",
		"text": "Жанр, тема, консоль — и ползунки фокуса. Чем выше фокус на грани, тем сильнее она станет в игре.",
	}])
	await _wait(1.2)
	_snap("20-tutorial-step")


func _frame_release(era_id: String, shot_name: String) -> void:
	_jump_to_era(era_id)
	await _wait(1.0)
	var ui: Node = _phase_ui()
	if ui == null or not ui.has_method("_show_release_modal"):
		printerr("[P39] phase_0_ui or _show_release_modal missing")
		get_tree().quit(1)
		return
	var project: Project = _make_finished_project()
	var rg := ReleasedGame.new(project.title, project.genre_id, project.theme_id, project.console_id, 81, 64000.0, TimeManager.current_week)
	rg.sales_units = 152000
	var effects: Dictionary = {
		"rep_delta": 9.0,
		"fan_delta": 320.0,
		"hype_at_release": 44.0,
		"prestige_delta": 2.0,
	}
	ui.call("_show_release_modal", rg, project, effects)
	# Full beat reveal before the shot (same wait as the p2s4 injector).
	await _wait(4.0)
	_snap(shot_name)


# --- Helpers ------------------------------------------------------------------

func _frame_arg() -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = args.find("--p39")
	if i >= 0 and i + 1 < args.size():
		return String(args[i + 1])
	return ""


func _make_finished_project() -> Project:
	var project := Project.new(
		"Космическая Карамель",
		"adventure",
		"sci_fi",
		"home_pc",
		1,
		{"design": 0.4, "code": 0.3, "art": 0.2, "sound": 0.1},
		""
	)
	for s in Project.STAGES:
		project.progress[s] = 1.0
		project.quality[s] = 60.0
	return project


func _jump_to_era(era_id: String) -> void:
	var year: int = 1977
	match era_id:
		"era_dawn":   year = 1977
		"era_8bit":   year = 1985
		"era_16bit":  year = 1992
		"era_cd":     year = 1998
		"era_online": year = 2007
		"era_modern": year = 2018
		"era_future": year = 2028
	TimeManager.pause()
	TimeManager.current_week = (year - TimeManager.START_YEAR) * TimeManager.WEEKS_PER_YEAR
	TimeManager.tick.emit(TimeManager.current_week)


func _phase_ui() -> Node:
	var nodes: Array = get_tree().get_nodes_in_group("phase_ui")
	if not nodes.is_empty():
		return nodes[0]
	# Fallback: scan two levels under root (same as the p2s4 injector).
	for child in get_tree().root.get_children():
		if child.has_method("_show_release_modal"):
			return child
		for grandchild in child.get_children():
			if grandchild.has_method("_show_release_modal"):
				return grandchild
	return null


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _snap(name: String) -> void:
	var dir: String = OUT_DIR
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var path: String = "%s/%s.png" % [dir, name]
	var vp: Viewport = get_viewport()
	if vp == null:
		printerr("[P39] no viewport")
		return
	var img: Image = vp.get_texture().get_image()
	if img == null:
		printerr("[P39] get_image() returned null")
		return
	var err: int = img.save_png(path)
	if err == OK:
		print("[P39] snapshot → %s" % path)
	else:
		printerr("[P39] save_png failed err=%d path=%s" % [err, path])
