@tool
class_name RunSimulator
extends RefCounted
## Tick-exact mirror of the player's movement, without physics nodes, so the
## level tool can predict a run inside the editor.
##
## Mirrors, in the order the game runs them each physics tick:
##   scripts/movement.gd          (air: gravity + move_and_slide, ground: follow + jump)
##   scripts/collision_handler.gd (attach to a new walkable, death)
##   scripts/follow_handler.gd    (landing speed/direction, turn, speed decay)
## When those scripts change, change this too. tests/run_replay_test.gd plays
## a run in the real game and compares it with this.

## follow_handler.gd: above this landing speed the direction follows the
## velocity instead of the jump direction.
const FAST_LANDING_SPEED := 400.0

var dt := 1.0 / 60.0
var gravity := Vector2(0, 980)
var base_speed := 400.0
var smoothing := 0.65
var jump_velocity := -400.0
var jump_buffer_time := 0.12
var radius := 28.0
## CharacterBody2D.safe_margin: the body counts as touching within
## radius + safe_margin.
var safe_margin := 0.08
## FollowHandler.currentSpeed before the first landing.
var start_speed := 10.0


## A solid the player can hit: a ground block (walkable, has a walking line)
## or a death body.
class Solid:
	var node: Node
	var death := false
	var curve: Curve2D          ## ground curve, block-local
	var walk: Curve2D           ## walking line, block-local
	var walk_length := 0.0
	var local_polygon: PackedVector2Array
	var xform := Transform2D.IDENTITY
	var polygon: PackedVector2Array  ## global
	var bounds: Rect2

	func set_xform(t: Transform2D) -> void:
		xform = t
		polygon = t * local_polygon
		bounds = Rect2(polygon[0], Vector2.ZERO) if polygon.size() > 0 else Rect2()
		for p in polygon:
			bounds = bounds.expand(p)

	func walk_transform(progress: float) -> Transform2D:
		return xform * walk.sample_baked_with_rotation(fposmod(progress, walk_length), true)

	func ground_length() -> float:
		return curve.get_baked_length()


## Everything that changes per tick. Mirrors the fields of the player scripts.
class State:
	var tick := 0
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var attached := false
	var current: Solid = null   ## CollisionHandler.current (not collidable)
	var on: Solid = null        ## block the PathFollow2D is on
	var progress := 0.0
	var speed := 10.0
	var direction := -1.0
	var jump_vel := Vector2.RIGHT
	var last_vel := Vector2.ZERO
	var jump_buffer := 0.0
	var dead := false

	func copy() -> State:
		var s := State.new()
		s.tick = tick; s.pos = pos; s.vel = vel; s.attached = attached
		s.current = current; s.on = on; s.progress = progress; s.speed = speed
		s.direction = direction; s.jump_vel = jump_vel; s.last_vel = last_vel
		s.jump_buffer = jump_buffer; s.dead = dead
		return s


## Reads gravity and tick rate from the project and the movement tuning from
## the player instance (falls back to the script defaults).
static func for_player(player: Node) -> RunSimulator:
	var sim := RunSimulator.new()
	sim.dt = 1.0 / float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	sim.gravity = float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0)) \
		* (ProjectSettings.get_setting("physics/2d/default_gravity_vector", Vector2.DOWN) as Vector2)
	# Read the constant without compiling movement.gd's dependencies (autoloads).
	var movement_script := load("res://scripts/movement.gd") as Script
	sim.jump_velocity = movement_script.get_script_constant_map().get("JUMP_VELOCITY", sim.jump_velocity)
	if player == null:
		return sim
	var follow := player.get_node_or_null("FollowHandler")
	if follow:
		sim.base_speed = _get_or(follow, "pathFollowSpeed", sim.base_speed)
		sim.smoothing = _get_or(follow, "slowdownSmoothing", sim.smoothing)
	var movement := player.get_node_or_null("PlayerObject/Movement")
	if movement:
		sim.jump_buffer_time = _get_or(movement, "jump_buffer_time", sim.jump_buffer_time)
	var body := player.get_node_or_null("PlayerObject") as CharacterBody2D
	if body:
		sim.safe_margin = body.safe_margin
	var shape := player.get_node_or_null("PlayerObject/CollisionShape2D") as CollisionShape2D
	if shape and shape.shape is CircleShape2D:
		sim.radius = (shape.shape as CircleShape2D).radius
	return sim


static func _get_or(node: Node, property: String, fallback: float) -> float:
	var value = node.get(property)
	return float(value) if value != null else fallback


## True for a custom_ground-style block: Path2D with a walking Path2D and a
## StaticBody2D child.
static func is_ground(node: Node) -> bool:
	return node is Path2D and (node as Path2D).curve != null \
		and node.get_node_or_null("Path2D") is Path2D and node.get_node_or_null("StaticBody2D") != null


## Builds the solid for a ground block exactly like the block builds itself
## (GroundGeometry), at the block's current global transform.
static func ground_from_node(block: Path2D) -> Solid:
	var s := Solid.new()
	s.node = block
	s.curve = block.curve
	var resolution := 10.0
	var offset := 35.0
	var polygon_node := block.get_node_or_null("Polygon2D")
	if polygon_node and polygon_node.get("resolution") != null:
		resolution = polygon_node.get("resolution")
	var walk_node := block.get_node_or_null("Path2D")
	if walk_node and walk_node.get("offset_distance") != null:
		offset = walk_node.get("offset_distance")
	s.local_polygon = GroundGeometry.sample_polygon(block.curve, resolution)
	s.walk = GroundGeometry.walk_curve(s.local_polygon, offset)
	s.walk_length = s.walk.get_baked_length()
	s.set_xform(block.global_transform)
	return s


## Solids for a death body (StaticBody2D in group "death").
static func deaths_from_node(body: Node) -> Array[Solid]:
	var out: Array[Solid] = []
	for child in body.get_children():
		var poly := PackedVector2Array()
		if child is CollisionShape2D and (child as CollisionShape2D).shape != null:
			var shape := (child as CollisionShape2D).shape
			if shape is RectangleShape2D:
				var h := (shape as RectangleShape2D).size / 2.0
				poly = PackedVector2Array([-h, Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)])
			elif shape is CircleShape2D:
				for i in 16:
					poly.append(Vector2.from_angle(TAU * i / 16.0) * (shape as CircleShape2D).radius)
			elif shape is ConvexPolygonShape2D:
				poly = (shape as ConvexPolygonShape2D).points
		elif child is CollisionPolygon2D:
			poly = (child as CollisionPolygon2D).polygon
		if poly.size() >= 2:
			var s := Solid.new()
			s.node = body
			s.death = true
			s.local_polygon = poly
			s.set_xform((child as Node2D).global_transform)
			out.append(s)
	return out


func spawn_state(pos: Vector2) -> State:
	var s := State.new()
	s.pos = pos
	s.speed = start_speed
	return s


## One physics tick. Returns events: {type: "land"|"jump"|"turn"|"death", ...}.
func step(s: State, press_jump: bool, press_turn: bool, solids: Array) -> Array[Dictionary]:
	s.tick += 1
	var events: Array[Dictionary] = []
	var pending: Array[Dictionary] = []

	# --- Movement._physics_process
	if not s.attached:
		if press_jump:
			s.jump_buffer = jump_buffer_time
		else:
			s.jump_buffer = maxf(0.0, s.jump_buffer - dt)
		s.vel += gravity * dt
		pending = _move_and_slide(s, solids)
	else:
		var target := s.on.walk_transform(s.progress).origin
		var hit := sweep(s.pos, target - s.pos, solids, s.current)
		if hit.is_empty():
			s.pos = target
		else:
			s.pos += (target - s.pos) * float(hit.t)
			pending.append(hit)
		if press_jump or s.jump_buffer > 0.0:
			s.jump_buffer = 0.0
			var t := s.on.walk_transform(s.progress)
			s.vel = t.x.normalized() * s.speed * s.direction + t.y.normalized() * jump_velocity
			s.jump_vel = s.vel
			s.attached = false
			s.current = null
			events.append({"type": "jump", "tick": s.tick, "pos": s.pos, "vel": s.vel,
				"solid": s.on, "speed": s.speed, "progress": s.progress})

	# --- CollisionHandler._physics_process
	for hit in pending:
		var solid: Solid = hit.solid
		if solid.death:
			s.dead = true
			events.append({"type": "death", "tick": s.tick, "pos": s.pos, "solid": solid})
		elif solid != s.current:
			s.current = solid
			_attach(s, solid, s.last_vel, hit.point)
			events.append({"type": "land", "tick": s.tick, "pos": s.pos, "solid": solid,
				"progress": s.progress, "speed": s.speed, "direction": s.direction,
				"frac": hit.t, "arrival": s.last_vel})
	s.last_vel = s.vel

	# --- FollowHandler._physics_process
	if s.attached and press_turn:
		s.direction *= -1.0
		s.speed = base_speed
		events.append({"type": "turn", "tick": s.tick, "pos": s.pos})
	if s.attached:
		var decay := exp(-smoothing * dt)
		var excess := s.speed - base_speed
		var distance := base_speed * dt
		if smoothing > 0.0:
			distance += excess * (1.0 - decay) / smoothing
		else:
			distance += excess * dt
		s.progress = fposmod(s.progress + s.direction * distance, s.on.walk_length)
		s.speed = base_speed + excess * decay
	return events


## FollowHandler._on_attach + Movement._on_attach.
func _attach(s: State, solid: Solid, vel: Vector2, contact: Vector2) -> void:
	var inv := solid.xform.affine_inverse()
	var progress := solid.walk.get_closest_offset(inv * s.pos)
	var ground_progress := solid.curve.get_closest_offset(inv * contact)
	var right := (solid.xform * solid.curve.sample_baked_with_rotation(ground_progress, true)).x.normalized()

	var dir := s.jump_vel.normalized()
	s.speed = maxf(base_speed, absf(right.dot(vel)))
	if s.speed > FAST_LANDING_SPEED:
		dir = vel.normalized()
	s.direction = 1.0 if right.dot(-dir) < 0.0 else -1.0
	s.on = solid
	s.progress = progress
	s.attached = true
	s.vel = Vector2.ZERO


## CharacterBody2D.move_and_slide (grounded, defaults: 4 slides, slide on
## ceiling, no floor snap in the air). Returns the collisions.
func _move_and_slide(s: State, solids: Array) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var motion := s.vel * dt
	for i in 4:
		var hit := sweep(s.pos, motion, solids, s.current)
		if hit.is_empty():
			s.pos += motion
			break
		s.pos += motion * float(hit.t)
		hits.append(hit)
		var remainder := motion * (1.0 - float(hit.t))
		var normal: Vector2 = hit.normal
		var slide := remainder.slide(normal)
		motion = slide if slide.dot(s.vel) > 0.0 else Vector2.ZERO
		s.vel = s.vel.slide(normal)
		if motion.is_zero_approx():
			break
	return hits


## Earliest contact of the player's circle moving from `from` by `motion`.
## Returns {} or {t, solid, point (on the surface), normal}.
func sweep(from: Vector2, motion: Vector2, solids: Array, exclude: Solid) -> Dictionary:
	var swept := Rect2(from, Vector2.ZERO).expand(from + motion).grow(radius + safe_margin + 1.0)
	var best_t := INF
	var best_solid: Solid = null
	var best_a := Vector2.ZERO
	var best_b := Vector2.ZERO
	for solid: Solid in solids:
		if solid == exclude or not swept.intersects(solid.bounds):
			continue
		var poly := solid.polygon
		var n := poly.size()
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if maxf(a.x, b.x) < swept.position.x or minf(a.x, b.x) > swept.end.x \
					or maxf(a.y, b.y) < swept.position.y or minf(a.y, b.y) > swept.end.y:
				continue
			var t := _segment_hit(from, motion, a, b)
			if t < best_t:
				best_t = t
				best_solid = solid
				best_a = a
				best_b = b
	if best_solid == null:
		return {}
	var center := from + motion * best_t
	var point := Geometry2D.get_closest_point_to_segment(center, best_a, best_b)
	return {"t": best_t, "solid": best_solid, "point": point, "normal": (center - point).normalized()}


## Closest the player's circle edge comes to any solid while moving from
## `from` by `motion`: {gap (px, can be negative), solid}. Used to warn about
## grazes, where a hair's difference decides whether the game counts a touch.
func closest_gap(from: Vector2, motion: Vector2, solids: Array, exclude: Solid) -> Dictionary:
	var swept := Rect2(from, Vector2.ZERO).expand(from + motion).grow(radius + 2.0)
	var best := INF
	var best_solid: Solid = null
	for solid: Solid in solids:
		if solid == exclude or not swept.intersects(solid.bounds):
			continue
		var poly := solid.polygon
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var pts := Geometry2D.get_closest_points_between_segments(from, from + motion, a, b)
			var d := pts[0].distance_to(pts[1]) - radius
			if d < best:
				best = d
				best_solid = solid
	return {"gap": best, "solid": best_solid}


func _segment_hit(c0: Vector2, m: Vector2, a: Vector2, b: Vector2) -> float:
	var radius := self.radius + safe_margin
	var closest := Geometry2D.get_closest_point_to_segment(c0, a, b)
	if c0.distance_to(closest) < radius - 0.01:
		# Already touching: only counts when moving into it.
		return 0.0 if m.dot(c0 - closest) < 0.0 else INF
	var ab := b - a
	var length := ab.length()
	var best := INF
	if length > 1e-6:
		var u := ab / length
		var normal := Vector2(-u.y, u.x)
		var d0 := (c0 - a).dot(normal)
		var mn := m.dot(normal)
		if absf(d0) >= radius and d0 * mn < 0.0:
			var t := (absf(d0) - radius) / absf(mn)
			if t <= 1.0:
				var along := (c0 + m * t - a).dot(u)
				if along >= 0.0 and along <= length:
					best = t
	return minf(best, minf(_point_hit(c0, m, a), _point_hit(c0, m, b)))


func _point_hit(c0: Vector2, m: Vector2, p: Vector2) -> float:
	var radius := self.radius + safe_margin
	var f := c0 - p
	var qa := m.dot(m)
	if qa < 1e-12:
		return INF
	var qb := 2.0 * m.dot(f)
	var qc := f.dot(f) - radius * radius
	if qc < 0.0:
		return INF
	var disc := qb * qb - 4.0 * qa * qc
	if disc < 0.0:
		return INF
	var t := (-qb - sqrt(disc)) / (2.0 * qa)
	return t if t >= 0.0 and t <= 1.0 else INF
