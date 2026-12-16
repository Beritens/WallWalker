class_name Juice
extends Node
## Global game-feel helpers: hitstop, camera shake/kick, zoom punch and
## full-screen impact frames. Call the static functions (Juice.hitstop(...));
## the first call creates the one Juice node under the scene root, so no
## autoload / project setting is needed.
##
## Hitstop freezes the world with Engine.time_scale = 0. This node keeps
## running and uses its own real-time clock, so the camera keeps shaking and
## the impact frame keeps playing while everything else stands still.

const IMPACT_SHADER := preload("res://shaders/impact_frame.gdshader")

## Turns all effects off (the bhop test does this).
static var enabled := true
static var _instance: Juice

@export var max_shake_offset := 30.0   ## Camera offset at full trauma (world px).
@export var shake_frequency := 30.0
@export var trauma_decay := 2.0        ## Trauma lost per second.
@export var kick_return := 12.0        ## How fast a directional kick springs back.
@export var zoom_return := 8.0

var _hitstop_until := 0.0
var _trauma := 0.0
var _kick := Vector2.ZERO
var _zoom_punch := 0.0
var _noise := FastNoiseLite.new()
var _last_time := 0.0

var _camera: Camera2D
var _written_zoom := Vector2.ZERO
var _base_zoom := Vector2.ONE

var _overlay: ColorRect
var _overlay_mat: ShaderMaterial
var _impact_start := 0.0
var _impact_end := 0.0
var _impact_strength := 0.0
var _impact_world_pos := Vector2.ZERO
var _impact_dir := Vector2.RIGHT
var _aberration := 0.0


## Real time in seconds; keeps running during hitstop.
static func now() -> float:
	return Time.get_ticks_usec() / 1_000_000.0


static func _get_instance() -> Juice:
	if not is_instance_valid(_instance):
		_instance = Juice.new()
		_instance.name = "Juice"
		var tree := Engine.get_main_loop() as SceneTree
		tree.root.add_child.call_deferred(_instance)
	return _instance


static func is_frozen() -> bool:
	return is_instance_valid(_instance) and _instance._hitstop_until > 0.0


## Freeze the world for `duration` real seconds.
static func hitstop(duration: float) -> void:
	if enabled and duration > 0.0:
		_get_instance()._hitstop(duration)


## trauma 0..1 (shake strength is trauma²). kick: instant camera offset that
## springs back, in world px.
static func shake(trauma: float, kick := Vector2.ZERO) -> void:
	if enabled:
		_get_instance()._shake(trauma, kick)


## Briefly zoom in by `amount` (0.1 = 10 %).
static func zoom_punch(amount: float) -> void:
	if enabled:
		_get_instance()._zoom_punch_to(amount)


## Two-tone inverted frame with speed lines around world_pos.
## strength 0 only does the chromatic split.
static func impact_frame(world_pos: Vector2, dir: Vector2, duration: float, strength: float, aberration := 0.006) -> void:
	if enabled:
		_get_instance()._impact_frame(world_pos, dir, duration, strength, aberration)


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# After PhantomCameraHost (priority 300) has placed the camera this frame.
	process_priority = 400
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0

	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = IMPACT_SHADER
	_overlay.material = _overlay_mat
	_overlay.visible = false
	layer.add_child(_overlay)
	_last_time = now()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _hitstop(duration: float) -> void:
	_hitstop_until = maxf(_hitstop_until, now() + duration)
	Engine.time_scale = 0.0


func _shake(trauma: float, kick := Vector2.ZERO) -> void:
	_trauma = clampf(maxf(_trauma, trauma), 0.0, 1.0)
	_kick += kick


func _zoom_punch_to(amount: float) -> void:
	_zoom_punch = maxf(_zoom_punch, amount)


func _impact_frame(world_pos: Vector2, dir: Vector2, duration: float, strength: float, aberration: float) -> void:
	var t := now()
	_impact_start = t
	_impact_end = t + maxf(duration, 0.001)
	_impact_strength = strength
	_impact_world_pos = world_pos
	_impact_dir = dir.normalized() if dir != Vector2.ZERO else Vector2.RIGHT
	_aberration = aberration
	_overlay_mat.set_shader_parameter("seed", randf() * 100.0)


func _process(_delta: float) -> void:
	var t := now()
	var dt := minf(t - _last_time, 0.1)
	_last_time = t

	if _hitstop_until > 0.0 and t >= _hitstop_until:
		_hitstop_until = 0.0
		Engine.time_scale = 1.0

	_update_camera(t, dt)
	_update_overlay(t)


func _update_camera(t: float, dt: float) -> void:
	_trauma = maxf(0.0, _trauma - trauma_decay * dt)
	_kick *= exp(-kick_return * dt)
	_zoom_punch *= exp(-zoom_return * dt)

	var cam := get_viewport().get_camera_2d()
	if cam != _camera:
		_camera = cam
		_written_zoom = Vector2.ZERO
	if cam == null:
		return

	# PhantomCamera writes zoom every frame; if it didn't, undo our own punch.
	if cam.zoom != _written_zoom:
		_base_zoom = cam.zoom

	var amount := _trauma * _trauma
	var wobble := Vector2(
		_noise.get_noise_2d(t * shake_frequency, 0.0),
		_noise.get_noise_2d(0.0, t * shake_frequency + 100.0)) * max_shake_offset * amount
	cam.offset = wobble + _kick
	cam.zoom = _base_zoom * (1.0 + _zoom_punch)
	_written_zoom = cam.zoom


func _update_overlay(t: float) -> void:
	if t >= _impact_end:
		_overlay.visible = false
		return
	var k := inverse_lerp(_impact_start, _impact_end, t)
	# Hold the full impact for the first half, then snap back quickly.
	var fade := 1.0 - smoothstep(0.55, 1.0, k)
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var screen_pos := vp.get_canvas_transform() * _impact_world_pos
	_overlay.visible = true
	_overlay_mat.set_shader_parameter("strength", _impact_strength * fade)
	_overlay_mat.set_shader_parameter("aberration", _aberration * fade)
	_overlay_mat.set_shader_parameter("center", screen_pos / size)
	_overlay_mat.set_shader_parameter("dir", _impact_dir)
	_overlay_mat.set_shader_parameter("aspect", size.x / size.y)
