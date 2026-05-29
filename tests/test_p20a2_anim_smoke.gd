extends Node

# P20-A2 smoke test — проверка что animation helpers компилируются и API работает.

const TweenHelpersScript := preload("res://scripts/animation/tween_helpers.gd")
const ContextAnimationsScript := preload("res://scripts/animation/context_animations.gd")
const ButtonAnimatorScript := preload("res://scripts/animation/button_animator.gd")


func _ready() -> void:
	print("[p20a2_smoke] starting...")
	var ok: bool = true
	# tscn-файлы существуют.
	if not ResourceLoader.exists("res://scenes/animation/studio_animations.tscn"):
		push_error("[p20a2_smoke] studio_animations.tscn missing")
		ok = false
	if not ResourceLoader.exists("res://assets/animation/confetti_particles.tscn"):
		push_error("[p20a2_smoke] confetti_particles.tscn missing")
		ok = false
	# ButtonAnimator — instantiate.
	var ba_instance: Node = ButtonAnimatorScript.new()
	if ba_instance == null:
		push_error("[p20a2_smoke] ButtonAnimator.new() returned null")
		ok = false
	# Static calls — если функции нет, парс падает (это и есть проверка).
	# ContextAnimations.play_release_celebration — реальный вызов.
	var parent := Control.new()
	parent.size = Vector2(400, 300)
	add_child(parent)
	ContextAnimations.play_release_celebration(parent, Color.RED)
	# TweenHelpers.slide_in_from_right — реальный вызов.
	var btn := Button.new()
	btn.size = Vector2(100, 40)
	btn.position = Vector2(50, 50)
	parent.add_child(btn)
	var tw: Tween = TweenHelpers.slide_in_from_right(btn, 0.3)
	if tw == null:
		push_error("[p20a2_smoke] slide_in_from_right returned null")
		ok = false
	# Confetti scene instantiate.
	var conf_scene: PackedScene = load("res://assets/animation/confetti_particles.tscn")
	if conf_scene == null:
		push_error("[p20a2_smoke] confetti_particles.tscn failed to load")
		ok = false
	else:
		var inst := conf_scene.instantiate()
		if not (inst is CPUParticles2D):
			push_error("[p20a2_smoke] confetti instance not CPUParticles2D")
			ok = false
		else:
			print("[p20a2_smoke] confetti scene -> CPUParticles2D OK")
	# studio_animations.tscn.
	var sa_scene: PackedScene = load("res://scenes/animation/studio_animations.tscn")
	if sa_scene == null:
		push_error("[p20a2_smoke] studio_animations.tscn failed to load")
		ok = false
	else:
		var sa_inst := sa_scene.instantiate()
		var ap: AnimationPlayer = sa_inst.get_node_or_null("AnimationPlayer")
		if ap == null:
			push_error("[p20a2_smoke] studio_animations.tscn missing AnimationPlayer")
			ok = false
		else:
			var libs: Array = ap.get_animation_library_list()
			print("[p20a2_smoke] studio_animations AnimationPlayer libraries: ", libs)
	# bounce_landing — реальный вызов на отдельной node.
	var btn2 := Button.new()
	btn2.size = Vector2(60, 60)
	btn2.position = Vector2(100, 100)
	parent.add_child(btn2)
	var tw2: Tween = TweenHelpers.bounce_landing(btn2, Vector2(200, 100))
	if tw2 == null:
		push_error("[p20a2_smoke] bounce_landing returned null")
		ok = false
	# pulse_button.
	var btn3 := Button.new()
	btn3.size = Vector2(50, 30)
	parent.add_child(btn3)
	var tw3: Tween = TweenHelpers.pulse_button(btn3)
	if tw3 == null:
		push_error("[p20a2_smoke] pulse_button returned null")
		ok = false
	# play_burnout_desaturate.
	var dummy := Control.new()
	dummy.size = Vector2(40, 40)
	parent.add_child(dummy)
	var tw4: Tween = ContextAnimations.play_burnout_desaturate(dummy)
	if tw4 == null:
		push_error("[p20a2_smoke] play_burnout_desaturate returned null")
		ok = false
	# play_competitor_slide.
	var card_ctrl: Control = ContextAnimations.play_competitor_slide(parent, {"title": "Test", "rating": 75})
	if card_ctrl == null:
		push_error("[p20a2_smoke] play_competitor_slide returned null")
		ok = false
	if ok:
		print("[p20a2_smoke] ALL OK")
	else:
		print("[p20a2_smoke] FAIL")
	get_tree().quit()
