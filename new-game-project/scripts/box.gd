extends Area2D

@export var strength := 800.0

@export_group("Punch Animation")
## Node that gets thrust forward when punching (e.g. the Fist bone).
@export var fist: Node2D
@export var punch_distance := 40.0
@export var extend_time := 0.06
@export var retract_time := 0.2

@export_group("Punch Sound")
@export var punch_sound: AudioStream
@export var punch_db := 0.0

var _fist_rest: Vector2
var _punch_tween: Tween

func _ready() -> void:
	if fist:
		_fist_rest = fist.position

func _on_body_entered(body: Node2D) -> void:
	var direction = global_transform.x
	if body.is_in_group("playerBody"):
		var movement = body.get_node("Movement") as MovementComponent
		movement.push(direction * strength)
		_punch()

func _punch() -> void:
	if punch_sound:
		SoundEffectPlayer.play_audio(punch_sound, punch_db)
	if not fist:
		return
	if _punch_tween:
		_punch_tween.kill()
	# Fist is in the body's local space, which is already flipped by direction,
	# so +x is always "forward".
	var extended := _fist_rest + Vector2(punch_distance, 0)
	_punch_tween = create_tween()
	_punch_tween.tween_property(fist, "position", extended, extend_time) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_punch_tween.tween_property(fist, "position", _fist_rest, retract_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
