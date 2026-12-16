extends Node
## Headless regression test: bunny-hopping must not depend on render framerate.
##
## Builds a small arena (a steep ramp down to the left that runs out into a
## long flat floor), drops the real player prefab onto the ramp and lets a bot
## bunny-hop: it presses jump a fixed number of physics ticks after every
## landing. The bot acts purely in physics ticks, so with framerate-independent
## game code the result must be the same at any render framerate.
##
## Run via tests/run_bhop_framerate_test.sh, which runs this scene with
## several --fixed-fps values and compares the printed RESULT lines.

const PLAYER_SCENE := preload("res://scenes/player.tscn")

const SIM_TICKS := 600                 # 10 s of 60 Hz physics
const GROUND_TICKS_BEFORE_JUMP := 2    # how long the bot stays on the ground per hop
const PATH_OFFSET := 35.0              # same as custom_ground.tscn's offset_distance

# Ramp: high on the right, runs down-left into a long flat floor.
const GROUND_POLYGON := [
	Vector2(1500, -1200),   # top of the ramp
	Vector2(1700, -1200),
	Vector2(1700, 400),
	Vector2(-60000, 400),
	Vector2(-60000, 0),
	Vector2(0, 0),          # bottom of the ramp
]
const PLAYER_START := Vector2(1000, -1600)  # above the middle of the ramp

var follow: FollowHandler
var body: CharacterBody2D
var tick := 0
var ground_ticks := 0
var hops := 0
var max_speed := 0.0

# Render smoothness while walking: the camera follows the rig's "player" node,
# so that node must move every rendered frame, not only on physics ticks.
var main: Node2D
var last_main_pos := Vector2.INF
var ground_frames := 0
var ground_still_frames := 0


func _ready() -> void:
	# Run before every gameplay node in the same physics tick, so a jump pressed
	# here is seen as "just pressed" by Movement in this tick.
	process_physics_priority = -1000
	# Hitstop lasts real time, and physics keeps ticking (with delta 0) while
	# frozen, so it would eat this tick-counted simulation. Not what we measure.
	Juice.enabled = false
	add_child(_build_ground(PackedVector2Array(GROUND_POLYGON)))

	var player := PLAYER_SCENE.instantiate()
	add_child(player)
	follow = player.get_node("FollowHandler")
	body = player.get_node("PlayerObject")
	body.global_position = PLAYER_START
	main = player.find_children("*", "Node2D", true, false).filter(
		func(n): return n.is_in_group("player"))[0]
	# Measure after the rig has placed the body for this frame.
	process_priority = 1000


## Mirrors the node layout of custom_ground.tscn that FollowHandler expects:
## Path2D (surface) -> StaticBody2D (collider) + Path2D (offset walking path).
func _build_ground(polygon: PackedVector2Array) -> Node2D:
	var ground := Path2D.new()
	ground.add_to_group("walkable")
	ground.curve = _closed_curve(polygon)

	var walk_path := Path2D.new()
	walk_path.name = "Path2D"
	walk_path.add_to_group("path")
	walk_path.curve = _closed_curve(
		Geometry2D.offset_polygon(polygon, PATH_OFFSET, Geometry2D.JOIN_ROUND)[0])
	ground.add_child(walk_path)

	var static_body := StaticBody2D.new()
	static_body.add_to_group("walkable")
	var shape := CollisionPolygon2D.new()
	shape.polygon = polygon
	static_body.add_child(shape)
	ground.add_child(static_body)
	return ground


func _closed_curve(points: PackedVector2Array) -> Curve2D:
	var curve := Curve2D.new()
	for p in points:
		curve.add_point(p)
	curve.add_point(points[0])
	return curve


func _process(_delta: float) -> void:
	var pos := main.global_position
	if follow.is_attached() and last_main_pos != Vector2.INF:
		ground_frames += 1
		if pos.distance_to(last_main_pos) < 0.01:
			ground_still_frames += 1
	last_main_pos = pos if follow.is_attached() else Vector2.INF


func _physics_process(_delta: float) -> void:
	Input.action_release("jump")
	tick += 1

	if follow.is_attached():
		ground_ticks += 1
		if ground_ticks > GROUND_TICKS_BEFORE_JUMP:
			Input.action_press("jump")
			hops += 1
			ground_ticks = 0
	else:
		ground_ticks = 0

	max_speed = max(max_speed, follow.currentSpeed)
	if OS.has_environment("BHOP_TRACE") and tick % 5 == 0:
		print("T %d pos=%s att=%s spd=%.0f dir=%.0f vel=%s" % [tick, body.global_position.round(), follow.is_attached(), follow.currentSpeed, follow.direction, body.velocity.round()])

	if tick >= SIM_TICKS:
		print("RESULT x=%.1f y=%.1f hops=%d max_path_speed=%.1f final_path_speed=%.1f ground_still=%.3f" % [
			body.global_position.x, body.global_position.y, hops, max_speed, follow.currentSpeed,
			float(ground_still_frames) / max(ground_frames, 1)])
		get_tree().quit()
