class_name SpeedFeedback
extends Node
## Makes fast jumps hit hard.
##
## Every jump gets a "power" (0..1) from the speed the player keeps into it
## (min_speed..max_speed). Power scales hitstop, camera shake/kick, zoom punch,
## a shockwave, the jump sound and, at high power, a full-screen impact frame.
## Hitstop and the impact frame only happen on perfect hops: jump pressed
## within perfect_window of the landing.

@export var follow_handler: FollowHandler
@export var movement: MovementComponent
@export var body: CharacterBody2D
@export var visual: Node2D             ## Interpolated body visual, for a smooth trail.
@export var player_sounds: PlayerSounds

@export_group("Speed")
@export var min_speed := 520.0          ## Jumps slower than this get no extra feedback (walk speed is 400).
@export var max_speed := 1500.0         ## Feedback is at full strength from this speed.

@export_group("Perfect hop")
@export var perfect_window := 0.05      ## Max seconds between landing and jump press for a perfect hop.

@export_group("Hitstop")
@export var hitstop_min := 0.025
@export var hitstop_max := 0.12

@export_group("Camera")
@export var shake_min := 0.25
@export var shake_max := 0.8
@export var kick := 22.0                ## Camera jolt opposite to the jump (world px).
@export var zoom_punch := 0.1

@export_group("Impact frame")
@export var impact_power := 1.615        ## Power from which the screen flashes two-tone.

@export_group("Trail")
@export var trail_time := 0.22          ## How long trail points live (game time).
@export var trail_width := 16.0

const COLOR_LOW := Color(0.62, 0.92, 1.0)
const COLOR_MID := Color(1.0, 0.86, 0.32)
const COLOR_HIGH := Color(1.0, 0.33, 0.45)

var _air_power := 0.0
## Stats of the most recent jump, for the debug panel.
var last_jump := {speed = 0.0, power = 0.0, timing = 0.0, perfect = false, impact = false}

var _trail: Line2D
var _trail_gradient := Gradient.new()
var _trail_times: PackedFloat32Array = []
var _game_time := 0.0


func _ready() -> void:
	movement.jumped.connect(_on_jumped)

	_trail = Line2D.new()
	_trail.top_level = true
	_trail.z_index = -1
	_trail.joint_mode = Line2D.LINE_JOINT_ROUND
	_trail.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_trail.end_cap_mode = Line2D.LINE_CAP_ROUND
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(1.0, 1.0))
	_trail.width_curve = curve
	_trail.gradient = _trail_gradient
	add_child(_trail)

	if OS.is_debug_build():
		add_child(JumpFeedbackDebug.new(self))


## Closest point on the surface the player is pushing off. The player walks on
## a path offset from the ground, so its own position floats above it.
func _ground_point(from: Vector2, normal: Vector2) -> Vector2:
	var walk_path := follow_handler.pathFollow.get_parent()
	var ground := walk_path.get_parent() as Path2D if walk_path != null else null
	if ground == null or ground.curve == null:
		return from - normal * 35.0
	var local := ground.to_local(from)
	return ground.to_global(ground.curve.get_closest_point(local))


func power_color(power: float) -> Color:
	if power < 0.5:
		return COLOR_LOW.lerp(COLOR_MID, power * 2.0)
	return COLOR_MID.lerp(COLOR_HIGH, (power - 0.5) * 2.0)


func _on_jumped(velocity: Vector2, speed: float, normal: Vector2, timing_error: float) -> void:
	var speed_t := inverse_lerp(min_speed, max_speed, speed)
	var perfect := timing_error <= perfect_window + 0.0001
	if speed_t <= 0.0:
		_air_power = 0.0
		last_jump = {speed = speed, power = 0.0, timing = timing_error, perfect = perfect, impact = false}
		return

	var power := clampf(speed_t, 0.0, 1.0)
	_air_power = power
	var impact := perfect and power >= impact_power
	last_jump = {speed = speed, power = power, timing = timing_error, perfect = perfect, impact = impact}
	var dir := velocity.normalized()
	var pos := _ground_point(body.global_position, normal)
	var color := power_color(power)

	var freeze := 0.0
	if perfect:
		freeze = lerpf(hitstop_min, hitstop_max, pow(power, 1.3))
		Juice.hitstop(freeze)
	Juice.shake(lerpf(shake_min, shake_max, power), -dir * kick * (0.5 + power))
	Juice.zoom_punch(zoom_punch * (0.3 + 0.7 * power))
	if impact:
		Juice.impact_frame(pos, dir, freeze + 0.03, 1.0, 0.004 + 0.006 * power)
	else:
		Juice.impact_frame(pos, dir, freeze + 0.08, 0.0, 0.003 + 0.008 * power)

	JumpBurst.spawn(get_tree().current_scene, pos, dir, normal, power, color)

	# Layered jump sound: a low thump for weight, plus a bright layer that rises with speed.
	player_sounds.play_jump_sound(lerpf(0.75, 0.5, power), 4.0 * power)
	player_sounds.play_jump_sound(lerpf(1.0, 1.5, power), -4.0)


func _process(delta: float) -> void:
	_game_time += delta
	var airborne := not follow_handler.is_attached()

	# Drop expired points (game time, so the trail freezes during hitstop).
	while _trail_times.size() > 0 and _game_time - _trail_times[0] > trail_time:
		_trail.remove_point(0)
		_trail_times.remove_at(0)

	if airborne and _air_power > 0.0:
		var p := visual.global_position
		var count := _trail.get_point_count()
		if count == 0 or _trail.get_point_position(count - 1).distance_to(p) > 4.0:
			_trail.add_point(p)
			_trail_times.append(_game_time)

	var c := power_color(_air_power)
	_trail_gradient.set_color(0, Color(c, 0.0))
	_trail_gradient.set_color(1, Color(c, 0.75))
	_trail.width = trail_width * (0.4 + _air_power)
