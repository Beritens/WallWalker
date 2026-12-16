extends Node2D

#ik left
#ik right

# get progress
# start and 3nd position of feet
# lerp function: y = max(min(1, 2(x mod 1)), 0) and y = max(min(1, 2((0.5+x) mod 1)), 0)
# at undefined position set new lerp targets
# lerp function also determins height (offset along normal vector)

var path: Path2D
var groundPath: Path2D

var currL: Vector2
var currR: Vector2
var targetL: Vector2
var targetR: Vector2

var currLRot: float
var currRRot: float
var targetLRot: float
var targetRRot: float

var lerpLOld: float
var lerpROld: float

# distance actually walked (always increasing, independent of walk direction)
var walked: float
var lastProgress: float
var walkDir := 1.0

@export var ikR: Node2D
@export var ikL: Node2D

@export var attach_source: Node
@export var attach_signal: StringName

@export var progress_source: Node
@export var progress_signal: StringName


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	attach_source.connect(attach_signal, _on_path_change)
	progress_source.connect(progress_signal, _on_progress_change)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
#todo fix end of path not looping (foot getting stuck)
func get_position_at_progress(p: float) -> Vector2:
	var t := path.curve.sample_baked_with_rotation(p)
	# lokal (path) -> global -> lokal (groundPath)
	var on_ground_local := groundPath.to_local(path.to_global(t.origin))
	var closest := groundPath.curve.get_closest_point(on_ground_local)
	return groundPath.to_global(closest)  # globale Position

func get_normal(p: float) -> Vector2:
	var t := path.curve.sample_baked_with_rotation(p)
	var on_ground_local := groundPath.to_local(path.to_global(t.origin))
	var off := groundPath.curve.get_closest_offset(on_ground_local)
	var gt := groundPath.curve.sample_baked_with_rotation(off)
	# Richtung (kein Punkt) -> nur Basis transformieren, ohne Translation
	return groundPath.global_transform.basis_xform(gt.y).normalized()
	
func get_rotation_at(p: float) -> float:
	var t := path.curve.sample_baked_with_rotation(p)
	var on_ground_local := groundPath.to_local(path.to_global(t.origin))
	var off := groundPath.curve.get_closest_offset(on_ground_local)
	var gt := groundPath.curve.sample_baked_with_rotation(off)
	# lokale Transform -> globale Transform, dann Winkel auslesen
	return (groundPath.global_transform * gt).get_rotation()

func _on_progress_change(progress: float) -> void:
	var length := path.curve.get_baked_length()
	var d := progress - lastProgress
	# handle wrap-around at the path seam
	if d > length * 0.5:
		d -= length
	elif d < -length * 0.5:
		d += length
	lastProgress = progress
	if d != 0.0:
		walkDir = signf(d)
	walked += absf(d)
	
	var lerpR = max(0.0, fmod(0.02*walked, 2.0)-1.0)
	var lerpL = max(0.0, fmod(0.02*walked-1.0, 2.0)-1.0)
	
	var ahead := fposmod(progress + 120.0 * walkDir, length)
	
	if(lerpROld > lerpR):
		currR = targetR
		currRRot = targetRRot
		targetR = get_position_at_progress(ahead)
		targetRRot = get_rotation_at(ahead)
		
	if(lerpLOld > lerpL):
		currL = targetL
		currLRot = targetLRot
		targetL = get_position_at_progress(ahead)
		targetLRot = get_rotation_at(ahead)
	
	lerpROld = lerpR
	lerpLOld = lerpL
	
	
	
	ikR.global_position = lerp(currR, targetR, lerpR)
	ikL.global_position = lerp(currL, targetL, lerpL)
	ikR.global_rotation = lerp_angle(currRRot, targetRRot, lerpR)
	ikL.global_rotation = lerp_angle(currLRot, targetLRot, lerpL)
	
	var heightR = 20 * sqrt(1 - (2 * lerpR - 1) * (2 * lerpR - 1))
	var heightL = 20 * sqrt(1 - (2 * lerpL - 1) * (2 * lerpL - 1))
	
	ikR.global_position -= ikR.global_transform.y * heightR
	ikL.global_position -= ikL.global_transform.y * heightL
	
	
	
	
		
		

func _on_path_change(path_: Path2D, p: float) -> void:
	path = path_
	groundPath = path_.get_parent()
	lastProgress = p
	walked = 0.0
	
	lerpLOld = 1000000000.0
	lerpROld = 1000000000.0
	targetL = get_position_at_progress(p)
	targetR = get_position_at_progress(p)
	currL = get_position_at_progress(p)
	currR = get_position_at_progress(p)
