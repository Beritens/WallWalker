@tool
extends Polygon2D

var path: Path2D
var _curve: Curve2D

@export_range(0.1, 1000.0, 0.1, "or_greater")
var resolution: float = 10.0:
	set(value):
		resolution = maxf(value, 0.1)
		if is_node_ready():
			_on_parent_points_change()


func _ready() -> void:
	path = get_parent() as Path2D
	_sync_curve()
	_on_parent_points_change()
	
func _validate_property(property: Dictionary) -> void:
	if property.name == "polygon":
		property.usage &= ~PROPERTY_USAGE_STORAGE

func _process(_delta: float) -> void:
	# Also handle replacing or clearing the entire Curve2D resource.
	_sync_curve()
	
func _sync_curve() -> void:
	var current_curve: Curve2D = path.curve if path != null else null

	if current_curve == _curve:
		return

	if _curve != null:
		_curve.changed.disconnect(_on_parent_points_change)

	_curve = current_curve

	if _curve != null:
		_curve.changed.connect(_on_parent_points_change)

	_on_parent_points_change()


func _on_parent_points_change() -> void:
	polygon = GroundGeometry.sample_polygon(_curve, resolution)
