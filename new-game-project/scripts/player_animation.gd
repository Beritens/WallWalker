extends Node2D

@export var follow_handler: FollowHandler

@export var main: Node2D
@export var ikLeft: Node2D
@export var ikRight: Node2D


@export var mainFollow: PathFollow2D
@export var rightFollow: PathFollow2D
@export var leftFollow: PathFollow2D
@export var rightFollowTarget: PathFollow2D
@export var leftFollowTarget: PathFollow2D
@export var body: Node2D

@export var suctionCupLeft: Node2D
@export var suctionCupRight: Node2D
@export var ikEndLeft: PathFollow2D
@export var ikEndRight: PathFollow2D

@export var forwardFoot := 70.0
@export var backwardFoot := 40.0
@export var fooDistance:= 50.0

var groundPath: Path2D = null
var right_foot_active = true
var right_foot_was_active = true

@onready var _previous_body_position: Vector2 = body.global_position
@onready var _current_body_position: Vector2 = body.global_position
var _was_attached := false


@onready var playerSounds: PlayerSounds = $"PlayerSounds"


# This node runs after Movement in the player scene. Keep both physics poses
# so the render-frame rig (and the camera following main) can move between ticks.
func _physics_process(_delta: float) -> void:
	_previous_body_position = _current_body_position
	_current_body_position = body.global_position
	if _was_attached and not follow_handler.attached:
		# Start the jump at the same path position the walking rig was using.
		_previous_body_position = mainFollow.global_position
	_was_attached = follow_handler.attached


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if not follow_handler.attached:
		groundPath = null
		main.global_position = _previous_body_position.lerp(
			_current_body_position, Engine.get_physics_interpolation_fraction())
		
		
	else:
		
		
			
		# mainFollow only moves on physics ticks; draw at the interpolated
		# position so the body (and the camera following it) moves every frame.
		var render_transform := follow_handler.get_render_transform()
		var render_progress := follow_handler.get_render_progress()

		#main.global_rotation = mainFollow.global_rotation
		var rotation_weight := 1.0 - exp(-20.0 * delta)
		main.global_rotation = lerp_angle(main.global_rotation, render_transform.get_rotation(), rotation_weight)
		var new = false
		if(mainFollow.get_parent() != rightFollow.get_parent() or groundPath == null):
			new = true
			var path = mainFollow.get_parent()
			if path is Path2D:
				rightFollow.reparent(path)
				leftFollow.reparent(path)
				rightFollowTarget.reparent(path)
				leftFollowTarget.reparent(path)
			groundPath = mainFollow.get_parent().get_parent()
			
		
		rightFollowTarget.progress = render_progress + (forwardFoot if follow_handler.direction > 0.0 else -backwardFoot)
		leftFollowTarget.progress = render_progress + (-forwardFoot if follow_handler.direction < 0.0 else backwardFoot)
		
		if (rightFollow.global_position - rightFollowTarget.global_position).length() > fooDistance and not right_foot_active:
			right_foot_active = true
		elif (leftFollow.global_position - leftFollowTarget.global_position).length() > fooDistance and right_foot_active:
			right_foot_active = false
		
		
		
		var weight := 1.0 - exp(-0.99 * delta)
		var playSound = false
		if right_foot_active:
			if(not right_foot_was_active):
				leftFollow.progress = leftFollowTarget.progress
				playSound = true
			rightFollow.progress = _lerp_progress(rightFollow, rightFollowTarget.progress, weight)
		else:
			if(right_foot_was_active):
				rightFollow.progress = rightFollowTarget.progress
				#playSound = true
			leftFollow.progress = _lerp_progress(leftFollow, leftFollowTarget.progress, weight)
			
		right_foot_was_active = right_foot_active
		
		if(playSound):
			playerSounds.play_walk_sound()
		
		if(new):
			leftFollow.progress = leftFollowTarget.progress
			rightFollow.progress = rightFollowTarget.progress
		
		
		var global_positionR = rightFollow.global_position
		var global_positionL = leftFollow.global_position
		var normalR = rightFollow.global_transform.y
		var normalL = leftFollow.global_transform.y
		
		if(groundPath != null):
			var curve: Curve2D = groundPath.curve
			var local_point = groundPath.to_local(rightFollow.global_position)
			var progressR = curve.get_closest_offset(local_point)
			
			local_point = groundPath.to_local(leftFollow.global_position)
			var progressL = curve.get_closest_offset(local_point)
			
			var sampleR = groundPath.global_transform * curve.sample_baked_with_rotation(progressR)
			var sampleL = groundPath.global_transform * curve.sample_baked_with_rotation(progressL)
			global_positionR = sampleR.origin
			global_positionL = sampleL.origin
			
			normalR = sampleR.x.rotated(-PI / 2.0).normalized()
			normalL = sampleL.x.rotated(-PI / 2.0).normalized()
		
		
		main.global_position = render_transform.origin
		ikLeft.global_position = global_positionL + normalL * 10.0
		ikRight.global_position = global_positionR + normalR * 10.0
		
	_update_suction_cups.call_deferred()
	
		
# Lerp a PathFollow2D's progress toward a target. On a looping path, progress
# wraps at the seam, so move along the shortest way around instead of
# sweeping back across the whole path.
func _lerp_progress(follow: PathFollow2D, target: float, weight: float) -> float:
	var path := follow.get_parent() as Path2D
	if follow.loop and path != null and path.curve != null:
		var length := path.curve.get_baked_length()
		if length > 0.0:
			var diff := fposmod(target - follow.progress + length * 0.5, length) - length * 0.5
			return follow.progress + diff * weight
	return lerpf(follow.progress, target, weight)


func _update_suction_cups() -> void:
	ikEndLeft.progress_ratio = 1.0
	ikEndRight.progress_ratio = 1.0

	suctionCupLeft.global_position = ikEndLeft.global_position
	suctionCupRight.global_position = ikEndRight.global_position

	if follow_handler.attached:
		suctionCupLeft.global_rotation = leftFollow.global_rotation
		suctionCupRight.global_rotation = rightFollow.global_rotation
	else:
		suctionCupLeft.global_rotation = ikEndLeft.global_rotation - PI / 2.0
		suctionCupRight.global_rotation = ikEndRight.global_rotation - PI / 2.0


	
