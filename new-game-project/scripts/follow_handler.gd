extends Node
class_name FollowHandler

@export var source: Node
@export var attach_signal: StringName

@export var pathFollow: PathFollow2D

var attached = false

var jump_vel := Vector2.RIGHT
const JUMP_VELOCITY = -400.0

@export var pathFollowSpeed: float = 10.0
@export var slowdownSmoothing: float = 0.5
var currentSpeed:float = 10.0
@export var body: CharacterBody2D


var direction = -1.0

#var jump_vector = Vector2.UP



# listen to collistion signal
# get path of collider
# get closest position value
# set path follower value
# move path follower to children of path

# update

# move path follower


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if source == null or not source.has_signal(attach_signal):
			return
	
	source.connect(attach_signal, _on_attach)


# Runs on the fixed physics tick (not _process) so the speed the player keeps
# between landing and jumping doesn't depend on the render framerate.
# Landing (CollisionHandler) and jumping (Movement) happen in _physics_process,
# so the decay in between must be counted in physics ticks too.
func _physics_process(delta: float) -> void:
	if Input.is_action_just_pressed("move_right") or Input.is_action_just_pressed("move_left"):
		direction *= -1.0
		currentSpeed = pathFollowSpeed
	if attached:
		# Exact integration of exponential decay toward pathFollowSpeed:
		# v(t) = target + (v0 - target) * e^(-k t)
		var decay := exp(-slowdownSmoothing * delta)
		var excess := currentSpeed - pathFollowSpeed
		var distance := pathFollowSpeed * delta
		if slowdownSmoothing > 0.0:
			distance += excess * (1.0 - decay) / slowdownSmoothing
		else:
			distance += excess * delta
		_last_step = direction * distance
		pathFollow.progress += _last_step
		currentSpeed = pathFollowSpeed + excess * decay
	else:
		_last_step = 0.0


## Progress moved during the last physics tick, used to draw between ticks.
var _last_step := 0.0

## pathFollow.progress interpolated to the current render frame. pathFollow
## itself only moves on physics ticks, so visuals that follow it (and the
## camera) would stutter on screens faster than the physics rate.
## Not wrapped: sample with fposmod(progress, curve length).
func get_render_progress() -> float:
	return pathFollow.progress - _last_step * (1.0 - Engine.get_physics_interpolation_fraction())


## Global transform of pathFollow at the interpolated render-frame progress.
func get_render_transform() -> Transform2D:
	var path := pathFollow.get_parent() as Path2D
	var length := path.curve.get_baked_length()
	if length <= 0.0:
		return pathFollow.global_transform
	var progress := fposmod(get_render_progress(), length)
	return path.global_transform * path.curve.sample_baked_with_rotation(progress, pathFollow.cubic_interp)

func _on_attach(collider: Object, vel: Vector2, pos: Vector2) -> void:
	
	
	
	var path = collider.get_parent().get_node("Path2D") as Path2D
	var groundPath = path.get_parent() as Path2D
	var local_point = path.to_local(body.global_position)
	var progress = path.curve.get_closest_offset(local_point)
	
	var local_ground_point = groundPath.to_local(pos)
	var groundProgress = groundPath.curve.get_closest_offset(local_ground_point)
	
	pathFollow.reparent(groundPath)
	pathFollow.progress = groundProgress
	
	
	var right = pathFollow.global_transform.x.normalized()
	

	
	pathFollow.reparent(path)
	pathFollow.progress = progress
	_last_step = 0.0
	
	
	
	
	
	var dir = jump_vel.normalized()
	
	var speed = right.dot(vel)
	currentSpeed = max(pathFollowSpeed, abs(speed))
	
	
	#if dir.dot(vel.normalized()) < -0.0:
		#dir = vel.normalized()

	if currentSpeed > 400.0:
		dir = vel.normalized() 
		
	
	var dot = right.dot(-dir)
	 
	
	if dot < 0.0:
		direction = 1.0
	else:
		direction = -1.0
	

	attached = true  
	
func is_attached() -> bool:
	return attached
	
func detach(dir: Vector2) -> void:

	jump_vel = dir
	attached = false
