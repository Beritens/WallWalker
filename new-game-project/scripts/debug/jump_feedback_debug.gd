class_name JumpFeedbackDebug
extends CanvasLayer
## In-game tuning panel for SpeedFeedback (debug builds only). F1 toggles it.
## Sliders change the values live; "Print values" writes them to the output
## so they can be copied into the SpeedFeedback node in player.tscn.

const TOGGLE_KEY := KEY_F1

var feedback: SpeedFeedback
var _panel: PanelContainer
var _stats: Label
var _threshold: Label


func _init(feedback_: SpeedFeedback) -> void:
	feedback = feedback_
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	_panel.custom_minimum_size = Vector2(320, 0)
	_panel.visible = false
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "Jump feedback  (F1)"
	box.add_child(title)

	_add_slider(box, "perfect_window", 0.0, 0.15, 0.001,
			"Perfect hop: pressed within %.3f s of landing")
	_add_slider(box, "impact_power", 0.0, 1.0, 0.01,
			"Impact frame from power ≥ %.2f")

	_threshold = Label.new()
	box.add_child(_threshold)
	box.add_child(HSeparator.new())
	_stats = Label.new()
	box.add_child(_stats)

	var print_button := Button.new()
	print_button.text = "Print values"
	print_button.focus_mode = Control.FOCUS_NONE
	print_button.pressed.connect(_print_values)
	box.add_child(print_button)


func _add_slider(box: VBoxContainer, property: StringName, min_v: float, max_v: float, step: float, fmt: String) -> void:
	var label := Label.new()
	box.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = feedback.get(property)
	slider.focus_mode = Control.FOCUS_NONE
	box.add_child(slider)
	var update := func(v: float) -> void:
		var value: Variant = int(v) if step >= 1.0 else v
		feedback.set(property, value)
		label.text = fmt % value
	slider.value_changed.connect(update)
	update.call(slider.value)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY:
		_panel.visible = not _panel.visible
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not _panel.visible:
		return
	var needed := lerpf(feedback.min_speed, feedback.max_speed, feedback.impact_power)
	_threshold.text = "Perfect hops need speed ≥ %d for an impact frame\n(perfect window ≈ %d frames)" % [
			int(needed), roundi(feedback.perfect_window * Engine.physics_ticks_per_second)]
	var j := feedback.last_jump
	var timing := "PERFECT" if j.perfect else "not perfect"
	_stats.text = "Last jump: speed %d  power %.2f\ntiming %s (%d ms off)\n%s" % [
			int(j.speed), j.power, timing, roundi(j.timing * 1000.0),
			"IMPACT FRAME" if j.impact else ("no impact" if j.power > 0.0 else "too slow for feedback")]


func _print_values() -> void:
	print("SpeedFeedback: perfect_window = %.3f, impact_power = %.2f" % [
			feedback.perfect_window, feedback.impact_power])
