class_name Layer0Publication
extends RefCounted

# Layer 0 mystical publication.
#
# Renders one anonymous "Journal That Belongs To No One" article into the
# notification toast stream when the finale enters LAYER_0_BLEEDING. The pool
# lives in data/finale/layer_0_publication.json (articles array).
#
# Selection is deterministic via GameState.events_rng so headless seeds replay
# identically. Voice clip is empty by default — these articles are written, not
# spoken. Falls through silently if the JSON is missing or unparsable.
#
# Called from FinaleManager._set_layer on the transition into Layer 0.

const JSON_PATH: String = "res://data/finale/layer_0_publication.json"

# Slightly longer than the regular Narrator toast so the player has time to
# read a publication-style paragraph.
const TOAST_DURATION_SEC: float = 9.0


# Reads the publication JSON, picks one article deterministically, and pushes
# it through NotificationInjector. No-ops if the file or autoload is missing.
static func load_and_show() -> void:
	if not FileAccess.file_exists(JSON_PATH):
		push_warning("[Layer0Publication] file not found: %s" % JSON_PATH)
		return
	var file := FileAccess.open(JSON_PATH, FileAccess.READ)
	if file == null:
		return
	var raw: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[Layer0Publication] JSON root is not a dictionary")
		return
	var data: Dictionary = parsed
	var articles_raw: Variant = data.get("articles", [])
	if typeof(articles_raw) != TYPE_ARRAY:
		return
	var articles: Array = articles_raw
	if articles.is_empty():
		return
	# Deterministic pick via events_rng — same seed picks the same article.
	# Guard for headless harnesses that may not have events_rng wired yet.
	var idx: int = 0
	if "events_rng" in GameState and GameState.events_rng != null:
		idx = int(GameState.events_rng.randi()) % articles.size()
	else:
		idx = randi() % articles.size()
	if idx < 0:
		idx = -idx
	var article: Variant = articles[idx]
	var text: String = ""
	if typeof(article) == TYPE_DICTIONARY:
		text = String((article as Dictionary).get("text", ""))
	elif typeof(article) == TYPE_STRING:
		text = String(article)
	if text == "":
		return
	# Prefix the publication title so the player feels the source ("anonymous
	# journal speaking"), not just another narrator line.
	var title: String = String(data.get("title", ""))
	var rendered: String = "%s\n%s" % [title, text] if title != "" else text
	if Engine.get_main_loop() == null:
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var injector: Node = tree.root.get_node_or_null("NotificationInjector")
	if injector == null or not injector.has_method("inject_notification"):
		return
	# No voice clip — the publication is mystical text, not a Narrator beat.
	# is_narrator=true so the line clears the in-finale toast gate (FeedbackLayer
	# suppresses gameplay toasts once the layered finale is active).
	injector.call("inject_notification", rendered, "", TOAST_DURATION_SEC, true)
