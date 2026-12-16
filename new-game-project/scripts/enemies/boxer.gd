class_name Boxer
extends Node2D


@export var direction:= 1.0
@export var mainBody: MoveAlongClosestPath

@export var targetL: Node2D

@export var targetR: Node2D

@export_group("Destruction")
## Area on the body; touching it from behind destroys the boxer.
@export var body_hitbox: Area2D
## Visual parts that become debris (each flies off on its own).
@export var parts: Array[Node2D] = []
## Player counts as "behind" when its x in MainBody space (forward = +x) is below this.
@export var back_threshold := -12.0
@export var break_sound: AudioStream
@export var break_db := 0.0
## Debris velocity along the walking direction (min, max).
@export var debris_forward_speed := Vector2(150.0, 350.0)
## Debris velocity away from the ground it walked on (min, max).
@export var debris_up_speed := Vector2(150.0, 320.0)
@export var debris_spin := 12.0
@export var debris_lifetime := 2.5
@export var particle_color := Color(0.68, 0.36, 0.45, 1)

var _destroyed := false

func _ready() -> void:
	mainBody.direction = direction
	mainBody.scale.x = direction

	targetL.scale.x = direction
	targetR.scale.x = direction

	if body_hitbox:
		body_hitbox.body_entered.connect(_on_body_hitbox_entered)

func _on_body_hitbox_entered(body: Node2D) -> void:
	if _destroyed or not body.is_in_group("playerBody"):
		return
	# MainBody is flipped by direction, so local +x is always "forward".
	if mainBody.to_local(body.global_position).x < back_threshold:
		# Defer: we're inside a physics callback, can't add bodies right now.
		destroy.call_deferred(body)

func destroy(player: Node2D = null) -> void:
	if _destroyed:
		return
	_destroyed = true

	var world := get_parent()
	var forward := mainBody.global_transform.x.normalized()
	var up := -mainBody.global_transform.y.normalized()
	var center := mainBody.global_position + up * 20.0

	if break_sound:
		SoundEffectPlayer.play_audio(break_sound, break_db)

	_spawn_particles(world, center, forward, up)

	for part in parts:
		if is_instance_valid(part):
			_make_debris(world, part, forward, up, player)

	queue_free()

func _make_debris(world: Node, part: Node2D, forward: Vector2, up: Vector2, player: Node2D) -> void:
	var rb := RigidBody2D.new()
	rb.collision_layer = 0
	rb.collision_mask = 1
	rb.global_transform = part.global_transform
	world.add_child(rb)

	# Shape + center of mass around the drawn lines, so parts spin around their middle.
	var rect := _local_bounds(part)
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = clampf(minf(rect.size.x, rect.size.y) * 0.5, 3.0, 14.0)
	shape.shape = circle
	shape.position = rect.get_center()
	rb.add_child(shape)
	rb.center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM
	rb.center_of_mass = rect.get_center()

	var mat := PhysicsMaterial.new()
	mat.bounce = 0.35
	mat.friction = 0.8
	rb.physics_material_override = mat

	if player is PhysicsBody2D:
		rb.add_collision_exception_with(player)

	part.reparent(rb, true)

	rb.linear_velocity = forward * randf_range(debris_forward_speed.x, debris_forward_speed.y) \
		+ up * randf_range(debris_up_speed.x, debris_up_speed.y) \
		+ Vector2(randf_range(-60.0, 60.0), randf_range(-60.0, 60.0))
	rb.angular_velocity = randf_range(-debris_spin, debris_spin)

	var tween := rb.create_tween()
	tween.tween_interval(debris_lifetime)
	tween.tween_property(rb, "modulate:a", 0.0, 0.6)
	tween.tween_callback(rb.queue_free)

func _local_bounds(part: Node2D) -> Rect2:
	var rect := Rect2()
	var first := true
	for line in part.find_children("*", "Line2D", true, false):
		var xf: Transform2D = part.global_transform.affine_inverse() * (line as Line2D).global_transform
		for p in (line as Line2D).points:
			var lp := xf * p
			if first:
				rect = Rect2(lp, Vector2.ZERO)
				first = false
			else:
				rect = rect.expand(lp)
	return rect

func _spawn_particles(world: Node, pos: Vector2, forward: Vector2, up: Vector2) -> void:
	var p := CPUParticles2D.new()
	p.global_position = pos
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 40
	p.lifetime = 0.8
	p.direction = (forward + up).normalized()
	p.spread = 70.0
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 380.0
	p.gravity = Vector2(0, 600)
	p.damping_min = 40.0
	p.damping_max = 120.0
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 5.0
	var fade := Gradient.new()
	fade.set_color(0, particle_color)
	fade.set_color(1, Color(particle_color, 0.0))
	p.color_ramp = fade
	world.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
