class_name JumpBurst
extends Node2D
## One-shot shockwave drawn on the ground where a fast jump pushed off: a
## half ring opening away from the surface, a flat shock line along it and
## speed lines kicked back off the surface (never into the wall).
## Animates in real time, so it bursts open during hitstop.

var power := 0.0
var dir := Vector2.UP          # jump direction
var normal := Vector2.UP       # surface normal at the push-off point
var color := Color.WHITE
var lifetime := 0.4

var _start := 0.0
var _lines: Array[Vector3] = []  # x: angle, y: length factor, z: speed factor


static func spawn(parent: Node, pos: Vector2, dir_: Vector2, normal_: Vector2, power_: float, color_: Color) -> JumpBurst:
	var b := JumpBurst.new()
	b.power = power_
	b.dir = dir_.normalized()
	b.normal = normal_.normalized()
	b.color = color_
	b.lifetime = lerpf(0.3, 0.5, power_)
	b.z_index = 50
	parent.add_child(b)
	b.global_position = pos
	return b


func _ready() -> void:
	_start = Juice.now()
	var count := int(lerpf(6.0, 18.0, power))
	var back := (-dir).angle()
	for i in count:
		var d := Vector2.from_angle(back + randf_range(-0.9, 0.9))
		# Lines pointing into the ground bounce off it instead.
		if d.dot(normal) < 0.0:
			d -= 2.0 * d.dot(normal) * normal
		var a := (d + normal * 0.15).angle()
		_lines.append(Vector3(a, randf_range(0.5, 1.0), randf_range(0.7, 1.3)))


func _process(_delta: float) -> void:
	if Juice.now() - _start >= lifetime:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := clampf((Juice.now() - _start) / lifetime, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - k, 3.0)
	var alpha := 1.0 - k * k
	var c := Color(color, alpha)

	# Half ring, opening away from the surface
	var radius := lerpf(8.0, 55.0 + 110.0 * power, ease_out)
	var width := lerpf(3.0 + 7.0 * power, 0.5, k)
	var up := normal.angle()
	draw_arc(Vector2.ZERO, radius, up - PI * 0.5, up + PI * 0.5, 32, c, width, true)

	# Flat shock along the surface
	var tangent := normal.orthogonal()
	var half := lerpf(10.0, 70.0 + 160.0 * power, ease_out)
	var shock_w := lerpf(4.0 + 6.0 * power, 0.5, k)
	draw_line(-tangent * half, tangent * half, c, shock_w, true)

	# Speed lines behind the jump
	for l in _lines:
		var d := Vector2.from_angle(l.x)
		var inner := lerpf(12.0, 90.0 + 140.0 * power, ease_out * l.z)
		var length := (25.0 + 70.0 * power) * l.y * (1.0 - k)
		draw_line(d * inner, d * (inner + length), c, 2.0 + 2.0 * power, true)
