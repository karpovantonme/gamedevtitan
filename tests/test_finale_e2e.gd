extends Node

# Finale ending-scene e2e. Run: Godot --headless --path . -- --finale-e2e
#
# Instantiates every one of the six ending scenes with a minimal prepared
# GameState, drives its beats to the final one (synthetic _process deltas or
# direct phase calls), and asserts the chain the component tests never saw:
#
#   1. GameState.narrator_reactions_count grew — react() really fired from
#      the scene (the 2026-06 audit found all six scenes guarded by an
#      always-false Engine.has_singleton check: voice could not play at all).
#   2. No visible Label / RichTextLabel / LineEdit placeholder contains
#      "[TODO" — draft markers must never reach the player.
#   3. Architect: the legacy shelf renders exactly one GameCover per real
#      released game (no fake "Игра N" placeholders).
#   4. The scene completes through FinaleManager.complete_ending —
#      finale_layer lands on ENDING_DONE.
#
# Plus a wiring invariant: every end_* key in Narrator.REACTION_MAP whose
# voice clip exists on disk is referenced by at least one scene script —
# catches "recorded but never wired".

const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

const ENDING_SCENE_DIR: String = "res://scenes/finale/endings"
const FINALE_SCRIPTS_DIR: String = "res://scripts/finale"

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_cover_key_wiring_invariant()
	await _cover_architect()
	await _cover_sleepy()
	await _cover_greedy()
	await _cover_burned()
	await _cover_breaker()
	await _cover_tranquility()

	if _failures.is_empty():
		print("[finale-e2e] OK — 6 endings: react fires, no TODO on screen, shelf honest, ENDING_DONE reached")
		get_tree().quit(0)
	else:
		printerr("[finale-e2e] FAILED with %d failure(s):" % _failures.size())
		for f in _failures:
			printerr("  - %s" % f)
		get_tree().quit(1)


# --- Per-ending drivers -----------------------------------------------------

func _cover_architect() -> void:
	_prepare_state()
	# Four real releases — the shelf must show exactly these, not placeholders.
	GameState.released_games.clear()
	GameState.released_games.append(ReleasedGame.new("Космокурьер", "rpg", "fantasy", "home_pc", 88, 120000.0, 50))
	GameState.released_games.append(ReleasedGame.new("Лесопилка", "strategy", "military", "home_pc", 74, 90000.0, 120))
	GameState.released_games.append(ReleasedGame.new("Тихий дом", "adventure", "fairytale", "home_console_a", 91, 300000.0, 200))
	GameState.released_games.append(ReleasedGame.new("Сёрфер", "platformer", "sci_fi", "advanced_pc", 69, 45000.0, 260))

	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("architect")
	if scene == null:
		return
	# _ready fired beat 1; force the remaining phases (the timer compare uses
	# _delay_for_phase, so a huge timer advances exactly one phase per call).
	for _i in range(4):
		scene._sequence_timer = 9999.0
		scene._advance_sequence()

	_assert(int(GameState.narrator_reactions_count) > before,
		"architect: narrator_reactions_count must grow (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "architect")

	var gallery: Node = scene.get_node_or_null("VBox/ScrollContainer/Gallery")
	if gallery == null:
		_assert(false, "architect: gallery node missing")
	else:
		var covers: int = 0
		for child in gallery.get_children():
			if child is GameCover:
				covers += 1
		_assert(covers == GameState.released_games.size(),
			"architect: shelf must show %d real covers, got %d" % [GameState.released_games.size(), covers])
		_assert(covers == gallery.get_child_count(),
			"architect: shelf must contain only GameCover nodes (children=%d covers=%d)" % [gallery.get_child_count(), covers])

	_assert_ending_done("architect")
	await _teardown(scene)


func _cover_sleepy() -> void:
	_prepare_state()
	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("sleepy")
	if scene == null:
		return
	# One synthetic delta past every timing fires all three beats and the finish.
	scene._process(10000.0)
	_assert(int(GameState.narrator_reactions_count) > before,
		"sleepy: narrator_reactions_count must grow (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "sleepy")
	_assert_ending_done("sleepy")
	await _teardown(scene)


func _cover_greedy() -> void:
	_prepare_state()
	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("greedy")
	if scene == null:
		return
	scene._process(10000.0)
	_assert(int(GameState.narrator_reactions_count) > before,
		"greedy: narrator_reactions_count must grow (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "greedy")
	# Completion is gated on the sand mini-game — finish it directly.
	scene._on_sand_minigame_finished()
	_assert_ending_done("greedy")
	await _teardown(scene)


func _cover_burned() -> void:
	_prepare_state()
	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("burned")
	if scene == null:
		return
	# Intro and question are tween-scheduled — call the phases directly.
	scene._play_step_intro()
	scene._play_step_question()
	scene._on_answer_yes()
	_assert(int(GameState.narrator_reactions_count) >= before + 3,
		"burned: three beats must react (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "burned")
	scene._on_finish()
	_assert_ending_done("burned")
	await _teardown(scene)


func _cover_breaker() -> void:
	_prepare_state()
	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("breaker")
	if scene == null:
		return
	scene._play_step_1()
	scene._play_step_2()
	scene._on_set_false()
	_assert(int(GameState.narrator_reactions_count) >= before + 3,
		"breaker: three beats must react (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "breaker")
	scene._on_finish()
	_assert_ending_done("breaker")
	await _teardown(scene)


func _cover_tranquility() -> void:
	_prepare_state()
	var before: int = int(GameState.narrator_reactions_count)
	var scene: Control = _instantiate("tranquility")
	if scene == null:
		return
	scene._process(10000.0)
	_assert(int(GameState.narrator_reactions_count) >= before + 2,
		"tranquility: both voiced beats must react (before=%d after=%d)" % [before, GameState.narrator_reactions_count])
	_check_no_todo(scene, "tranquility")
	# _trigger_finish defers _on_finish through a tween — call it directly.
	scene._on_finish()
	_assert_ending_done("tranquility")
	await _teardown(scene)


# --- Shared helpers ----------------------------------------------------------

func _prepare_state() -> void:
	FinaleManager.reset_finale()


func _instantiate(name: String) -> Control:
	var path: String = "%s/%s.tscn" % [ENDING_SCENE_DIR, name]
	var packed: PackedScene = load(path)
	if packed == null:
		_assert(false, "%s: scene failed to load (%s)" % [name, path])
		return null
	var scene: Control = packed.instantiate()
	add_child(scene)
	return scene


func _teardown(scene: Node) -> void:
	remove_child(scene)
	scene.queue_free()
	await get_tree().process_frame


func _assert_ending_done(name: String) -> void:
	_assert(int(GameState.finale_layer) == FinaleStateConst.FinaleState.ENDING_DONE,
		"%s: finale_layer must be ENDING_DONE after completion, got %d" % [name, GameState.finale_layer])


# Walks the scene for player-visible text and fails on any draft marker.
func _check_no_todo(root: Node, ending_name: String) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if node is Control and not (node as Control).is_visible_in_tree():
			continue
		var texts: Array[String] = []
		if node is Label:
			texts.append((node as Label).text)
		elif node is RichTextLabel:
			texts.append((node as RichTextLabel).text)
		elif node is LineEdit:
			texts.append((node as LineEdit).text)
			texts.append((node as LineEdit).placeholder_text)
		for t in texts:
			_assert(t.find("[TODO") == -1,
				"%s: draft marker on player-visible node %s: '%s'" % [ending_name, node.get_path(), t.substr(0, 60)])


# Every end_* key with a recorded clip must be referenced by a finale scene
# script — "recorded but never wired" fails here, not in Anton's headphones.
func _cover_key_wiring_invariant() -> void:
	var sources: Array[String] = []
	_collect_gd_sources(FINALE_SCRIPTS_DIR, sources)
	_assert(sources.size() >= 6, "wiring: expected finale scripts, found %d" % sources.size())
	var checked: int = 0
	for key in Narrator.REACTION_MAP.keys():
		var key_str: String = String(key)
		if not key_str.begins_with("end_"):
			continue
		var clip: String = String((Narrator.REACTION_MAP[key] as Dictionary).get("voice_clip", ""))
		if clip == "" or not ResourceLoader.exists("res://assets/voice/%s.ogg" % clip):
			continue
		checked += 1
		var wired: bool = false
		for src in sources:
			if src.find("\"%s\"" % key_str) != -1:
				wired = true
				break
		_assert(wired, "wiring: key '%s' has a recorded clip but no scene calls it" % key_str)
	_assert(checked >= 16, "wiring: expected >= 16 recorded ending keys, found %d" % checked)
	print("[finale-e2e] key wiring OK — %d recorded ending keys all referenced by scenes" % checked)


# Concatenated non-comment source of every .gd under dir (narrator.gd itself
# excluded — the map definition must not satisfy its own invariant).
func _collect_gd_sources(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		var full: String = dir_path + "/" + entry
		if dir.current_is_dir():
			if not entry.begins_with("."):
				_collect_gd_sources(full, out)
		elif entry.ends_with(".gd") and entry != "narrator.gd":
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				var code_lines: PackedStringArray = PackedStringArray()
				while not f.eof_reached():
					var line: String = f.get_line()
					if not line.strip_edges().begins_with("#"):
						code_lines.append(line)
				out.append("\n".join(code_lines))
		entry = dir.get_next()
	dir.list_dir_end()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[finale-e2e] ASSERT FAILED: %s" % msg)
