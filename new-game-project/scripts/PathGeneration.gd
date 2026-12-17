@tool
extends Path2D

var _update_pending := false

@export var offset_distance: float = 32.0:
	set(value):
		offset_distance = value
		_request_update()

var path: Path2D
var _curve: Curve2D

var polygon2d: Polygon2D

var points: PackedVector2Array



func _ready() -> void:
	polygon2d = $"../Polygon2D" as Polygon2D
	_update_pending = true
	var new_points := polygon2d.polygon
	points = new_points
	_rebuild()

func _validate_property(property: Dictionary) -> void:
	if property.name == "curve":
		property.usage &= ~PROPERTY_USAGE_STORAGE

func _process(_delta: float) -> void:
	set_process(Engine.is_editor_hint())
	
	if not is_instance_valid(polygon2d):
		return

	var new_points := polygon2d.polygon
	if points != new_points:
		points = new_points
		_request_update()
	

func _request_update() -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
		
	if _update_pending:
		return
	
	_update_pending = true
	_rebuild.call_deferred()

func _rebuild() -> void:
	_update_pending = false
	if not is_inside_tree():
		return
	curve = GroundGeometry.walk_curve(points, offset_distance)
