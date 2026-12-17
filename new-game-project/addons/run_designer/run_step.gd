@tool
@icon("res://addons/run_designer/step_icon.svg")
class_name RunStep
extends Node2D
## One block of a PerfectRun: the flight onto the block, where on the block
## the player lands, and how long they stay on it.
##
## Put the ground block (a custom_ground instance) as a child of this node.
## The PerfectRun moves that block so the landing happens exactly where and
## when this step says. You edit the block's shape and (unless "Align To
## Arrival" is on) its rotation; its position belongs to the run.

## Seconds in the air before landing on this block (for the first step: the
## fall from the player's start position). Rounded to physics ticks.
@export_range(0.0, 3.0, 0.0001, "or_greater", "suffix:s") var air_time := 0.8:
	set(v): air_time = v; _changed()
## Where on the block the player lands, as a fraction of the block outline
## (0 = the curve's first point, going round in the curve's direction).
## You can also drag the landing marker in the 2D view with the PerfectRun
## or this step selected.
@export_range(0.0, 1.0, 0.0001) var landing_spot := 0.15:
	set(v): landing_spot = v; _changed()
## Seconds on the block before jumping. 0 = bunny hop (jump the tick after
## landing, like holding the jump buffer). The last step's ground time is how
## long the run continues after the final landing.
@export_range(0.0, 5.0, 0.0001, "or_greater", "suffix:s") var ground_time := 0.0:
	set(v): ground_time = v; _changed()
## Turn presses, in seconds after landing. Each flips the walking direction
## and resets speed to the base speed (like the turn key).
@export var turn_times: PackedFloat32Array:
	set(v): turn_times = v; _changed()
## Rotate the block with the flight arriving at it, so the angle between the
## flight and the block stays the same when the flight changes. When you turn
## it on, the block's current angle to the flight is kept.
@export var align_to_arrival := false:
	set(v):
		if v and not align_to_arrival and is_node_ready():
			capture_align = true
		align_to_arrival = v
		_changed()
## Block rotation relative to the arrival direction (used with Align To Arrival).
@export_range(-180.0, 180.0, 0.1, "radians_as_degrees") var align_angle := 0.0:
	set(v): align_angle = v; _changed()

## Set by the PerfectRun after each solve.
var problem := "":
	set(v):
		if v != problem:
			problem = v
			update_configuration_warnings()
var capture_align := false


func get_block() -> Path2D:
	for child in get_children():
		if RunSimulator.is_ground(child):
			return child
	return null


func _get_configuration_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	if get_block() == null:
		out.append("Needs a ground block (custom_ground instance) as a child.")
	if not get_parent() is PerfectRun:
		out.append("Must be a child of a PerfectRun.")
	if problem != "":
		out.append(problem)
	return out


func _changed() -> void:
	var run := get_parent() as PerfectRun
	if run:
		run.request_update()
