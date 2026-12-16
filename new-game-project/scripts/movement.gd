class_name MovementComponent
extends Node

@onready var body: CharacterBody2D = get_parent()
@export var followHandler: FollowHandler
@export var target: PathFollow2D

@onready var sprite: Node2D = $"../Art"


const SPEED = 300.0
const JUMP_VELOCITY = -400.0

## A jump pressed up to this many seconds before landing still happens,
## right on the landing tick. Makes bunny hops less frame-perfect.
@export var jump_buffer_time := 0.12

@export var source: Node
@export var attach_signal: StringName
var attached := false
var _jump_buffer := 0.0  # seconds left on a jump pressed in the air
var _press_age := 0.0    # seconds since that air press
var _ground_time := 0.0  # seconds attached before this tick

@onready var playerSounds: PlayerSounds = $"../../Visuals/PlayerSounds"

signal detach(dir:Vector2)
signal collision_detected(collision: KinematicCollision2D)
## A real jump off a surface (not a push). speed is the path speed kept into
## the jump, normal points away from the surface.
## timing_error: how far the press was from the landing, in seconds. 0 means
## pressed on the landing tick (buffered) or on the first tick on the ground.
signal jumped(velocity: Vector2, speed: float, normal: Vector2, timing_error: float)

# if no path follower:
# freefall: add gravity, move with velocity

# if path follower:
# move to follower position

#jump:
# get follower rotation
# set velocity based on folower speed and normal (just add the vectors)

func _ready() -> void:
	if source == null or not source.has_signal(attach_signal):
			return
	
	source.connect(attach_signal, _on_attach)


func _physics_process(delta: float) -> void:
	# Add the gravity.
	#if not is_on_floor():
	
	if !followHandler.is_attached():
		if Input.is_action_just_pressed("jump"):
			_jump_buffer = jump_buffer_time
			_press_age = 0.0
		else:
			_jump_buffer = maxf(0.0, _jump_buffer - delta)
			_press_age += delta
		body.velocity += body.get_gravity() * delta
		body.move_and_slide()
		for i in range(body.get_slide_collision_count()):
			collision_detected.emit(body.get_slide_collision(i))
		return
		
		
	var target_position = target.global_position
	var collision := body.move_and_collide(target_position - body.global_position)
	if collision:
		collision_detected.emit(collision)
	
	sprite.rotation = target.rotation
	
	
	#body.global_position = target_position

	# Handle jump.
	var pressed_now := Input.is_action_just_pressed("jump")
	if not pressed_now and _jump_buffer <= 0.0:
		_ground_time += delta
	else:
		var timing_error := _ground_time if pressed_now else _press_age
		_jump_buffer = 0.0
		playerSounds.play_jump_sound()
		
		
		var right = target.global_transform.x.normalized()
		var up = target.global_transform.y.normalized()
		
		body.velocity = Vector2.ZERO
		body.velocity += right * followHandler.currentSpeed * followHandler.direction
		body.velocity += up * JUMP_VELOCITY
		followHandler.detach(body.velocity)
		detach.emit(body.velocity)
		attached = false
		jumped.emit(body.velocity, followHandler.currentSpeed, -up, timing_error)
	



	# Get the input direction and handle the movement/deceleration.
	# As good practice, you should replace UI actions with custom gameplay actions.
	#var direction := Input.get_axis("move_left", "move_right")
	#if direction:
		#body.velocity.x = direction * SPEED
	#else:
		#body.velocity.x = move_toward(body.velocity.x, 0, SPEED)
		#
#func _physics_process(delta: float) -> void:
	## Add the gravity.
	##if not is_on_floor():
	#body.velocity += body.get_gravity() * delta
#
	## Handle jump.
	#if Input.is_action_just_pressed("jump"):
		#body.velocity.y = JUMP_VELOCITY
#
	## Get the input direction and handle the movement/deceleration.
	## As good practice, you should replace UI actions with custom gameplay actions.
	#var direction := Input.get_axis("move_left", "move_right")
	#if direction:
		#body.velocity.x = direction * SPEED
	#else:
		#body.velocity.x = move_toward(body.velocity.x, 0, SPEED)

	
	#body.move_and_slide()
	
func _on_attach(collider: Object, vel: Vector2, pos: Vector2) -> void:
	body.velocity = Vector2.ZERO
	_ground_time = 0.0
	attached = true
	
func push(vec: Vector2) -> void:
	if attached:
		followHandler.detach(vec)
		detach.emit(vec)
	body.velocity = vec
