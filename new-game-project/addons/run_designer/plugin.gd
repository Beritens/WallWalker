@tool
extends EditorPlugin
## Lets you drag a step's landing marker in the 2D view while a PerfectRun or
## one of its RunSteps is selected. The landing point stays where the flight
## puts it, so dragging slides the block along its own surface under it.

var _run: PerfectRun
var _drag := -1
var _drag_from := 0.0
var _drag_start := Vector2.ZERO


func _handles(object: Object) -> bool:
	return object is PerfectRun or object is RunStep


func _edit(object: Object) -> void:
	if object is PerfectRun:
		_run = object
	elif object is RunStep:
		_run = (object as RunStep).get_parent() as PerfectRun
	else:
		_run = null
	_drag = -1


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if _run == null or not is_instance_valid(_run):
		return false
	var to_world := EditorInterface.get_editor_viewport_2d().global_canvas_transform.affine_inverse()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var world: Vector2 = to_world * event.position
		if event.pressed:
			var zoom := to_world.get_scale().x
			var index := _run.pick_landing(world, 18.0 * zoom)
			if index < 0:
				return false
			_drag = index
			_drag_from = _run.get_steps()[index].landing_spot
			_drag_start = world
			return true
		if _drag >= 0:
			var step := _run.get_steps()[_drag]
			var ur := get_undo_redo()
			ur.create_action("Move landing spot")
			ur.add_do_property(step, "landing_spot", step.landing_spot)
			ur.add_undo_property(step, "landing_spot", _drag_from)
			ur.commit_action(false)
			_drag = -1
			return true

	if event is InputEventMouseMotion and _drag >= 0:
		var world: Vector2 = to_world * event.position
		var step := _run.get_steps()[_drag]
		step.landing_spot = _run.dragged_spot(_drag, _drag_from, world - _drag_start)
		return true
	return false
