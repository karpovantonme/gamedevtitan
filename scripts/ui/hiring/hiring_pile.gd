class_name HiringPile
extends Control

const DraggableCandidateCardScript := preload("res://scripts/ui/hiring/draggable_candidate_card.gd")

# Stack of hiring candidate cards.
# The top 3-5 cards render fully (offset for the stack effect); the rest are
# stubs at the bottom. Hiring (via DnD or button) removes a card and the next
# one surfaces.
#
# Usage:
#   var pile := HiringPile.new()
#   pile.candidate_hired.connect(_on_candidate_hired)
#   pile.refresh()   # call after team changes

signal candidate_hired(candidate_id: String)

# Max number of cards rendered fully.
const MAX_VISIBLE_FULL: int = 5
# Stack offset: each subsequent card shifts down and right.
const STACK_OFFSET_Y: float = 6.0
const STACK_OFFSET_X: float = 3.0
# Fixed card dimensions used for stack layout.
const CARD_HEIGHT: float = 130.0
const CARD_WIDTH: float = 240.0


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH + MAX_VISIBLE_FULL * STACK_OFFSET_X,
								  CARD_HEIGHT + MAX_VISIBLE_FULL * STACK_OFFSET_Y + 20.0)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	refresh()


# Rebuild the card list from HiringManager.candidates().
func refresh() -> void:
	for child in get_children():
		child.queue_free()
	var all_candidates: Array = HiringManager.candidates()
	var available: Array = []
	for c in all_candidates:
		var id_value: String = String(c.get("id", ""))
		if not HiringManager.is_already_hired(id_value):
			available.append(c)
	if available.is_empty():
		_show_empty_state()
		return
	# Bottom-to-top order: bottom cards are added first (lower z), the top
	# card (index 0) is added last so it draws above the rest.
	var count: int = available.size()
	for i in range(count - 1, -1, -1):
		var candidate: Dictionary = available[i]
		# Beyond MAX_VISIBLE_FULL — render as a decorative stub frame only.
		var is_full_card: bool = i < MAX_VISIBLE_FULL
		if is_full_card:
			var card: Node = DraggableCandidateCardScript.new()
			# candidate_data and setup() come from DraggableCandidateCard (duck-typed).
			card.set("candidate_data", candidate)
			card.call("setup", candidate)
			(card as Control).custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
			(card as Control).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			# Stack position: top card (i=0) stays at origin; subsequent
			# cards shift down and right.
			(card as Control).position = Vector2(float(i) * STACK_OFFSET_X, float(i) * STACK_OFFSET_Y)
			(card as Control).z_index = MAX_VISIBLE_FULL - i  # top card draws highest
			card.connect("hire_requested", _on_card_hire_requested)
			add_child(card)
		else:
			var stub := _build_stub(i)
			stub.position = Vector2(float(i) * STACK_OFFSET_X, float(i) * STACK_OFFSET_Y)
			stub.z_index = MAX_VISIBLE_FULL - i
			add_child(stub)


func _build_stub(idx: int) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	var sb := StyleBoxFlat.new()
	# Slightly darker with depth.
	var darkness: float = clampf(float(idx - MAX_VISIBLE_FULL) * 0.015, 0.0, 0.10)
	sb.bg_color = Color(0.92 - darkness, 0.89 - darkness, 0.80 - darkness)
	sb.border_color = Color(0.35, 0.28, 0.18, 0.60)
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _show_empty_state() -> void:
	var lbl := Label.new()
	lbl.text = "Нет доступных кандидатов"
	lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(lbl)


func _on_card_hire_requested(candidate_id: String) -> void:
	var emp: Employee = HiringManager.hire(candidate_id)
	if emp != null:
		emit_signal("candidate_hired", candidate_id)
		# Rebuild the stack: the hired candidate is now gone from the pool.
		_animate_top_card_exit(candidate_id)


func _animate_top_card_exit(hired_id: String) -> void:
	# Locate the card with this id and animate it sliding right with fade.
	for child in get_children():
		if child.get_script() == DraggableCandidateCardScript:
			var card: Control = child as Control
			# Duck-typed access to candidate_data via get().
			var card_data: Dictionary = card.get("candidate_data") as Dictionary
			var card_id: String = String(card_data.get("id", "")) if card_data != null else ""
			if card_id == hired_id:
				var tw := card.create_tween()
				tw.tween_property(card, "position:x", card.position.x + 120.0, 0.25)
				tw.parallel().tween_property(card, "modulate:a", 0.0, 0.20)
				tw.tween_callback(refresh)
				return
	# Card already gone (DnD path removed it) — just refresh.
	refresh()
