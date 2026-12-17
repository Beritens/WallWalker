@tool
@icon("res://addons/run_designer/run_icon.svg")
class_name PerfectRun
extends Node2D
## Builds a level around a "perfect run".
##
## Children are RunSteps, in run order, each holding one ground block. The run
## starts with the player (see `player`) falling from where it stands. For
## every step the block is moved (and optionally rotated) so the player,
## following the step timings, lands on the step's landing spot exactly at
## the planned tick. Change a block's shape, a time or a spot, and every block
## after it is re-placed.
##
## The prediction uses RunSimulator, a tick-exact copy of the player's
## movement code; tests/run_replay_test.gd checks it against the real game.

## The player instance. The run starts with it falling from its position.
## Empty = the first node named "Player" in the scene.
@export var player: Node2D:
	set(v): player = v; request_update()
## Re-place blocks while you edit. Off = only on "Recompute".
@export var live_update := true
## Draw the predicted run while the game runs too.
@export var show_in_game := false

@export_tool_button("Add Step", "Add") var add_step_button: Callable = add_step
@export_tool_button("Recompute", "Reload") var recompute_button: Callable = recompute

## Last prediction (see _validate for the fields).
var result: Dictionary = {}

## Within this many px of touching (beyond Godot's own margin), a flight
## counts as a graze: too close to call, warn.
const GRAZE_BAND := 0.25
## Largest correction along the block's surface per solver round (px).
const MAX_SURFACE_STEP := 60.0

var _dirty := true
var _signature := 0
var _written: Dictionary = {}  # block instance id -> Transform2D this node set
var _overlay: Node2D


func _ready() -> void:
	_overlay = Node2D.new()
	_overlay.top_level = true
	_overlay.z_as_relative = false
	_overlay.z_index = 100
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay, false, INTERNAL_MODE_FRONT)
	if not Engine.is_editor_hint():
		set_process(false)
		if show_in_game:
			compute(false)


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	if live_update and (_dirty or _compute_signature() != _signature):
		recompute()


func request_update() -> void:
	_dirty = true


func recompute() -> void:
	compute(Engine.is_editor_hint())
	_dirty = false
	_signature = _compute_signature()


func get_steps() -> Array[RunStep]:
	var out: Array[RunStep] = []
	for child in get_children():
		if child is RunStep:
			out.append(child)
	return out


## Predicts the run. With `place`, first moves every step's block so the run
## lands as planned. Returns (and stores in `result`) the prediction:
##   trajectory/speeds: body position and speed every tick
##   events: land/jump/turn/death events from RunSimulator
##   steps: per step {T, J, land, jump, spot, problem, ...}
##   jump_ticks/turn_ticks: tick -> true (the input to replay the run)
##   end_tick, dt
func compute(place: bool) -> Dictionary:
	result = {}
	var p := _get_player()
	var steps := get_steps()
	if p == null or steps.is_empty():
		_overlay_redraw()
		return result
	var sim := RunSimulator.for_player(p)
	var spawn := _spawn_position(p)
	var sched := _schedule(sim, steps)
	if place:
		_place_all(sim, sched, steps, spawn)
	result = _validate(sim, sched, steps, spawn)
	_overlay_redraw()
	return result


## Absolute ticks: T = landing, J = jump, turns, from the step durations.
func _schedule(sim: RunSimulator, steps: Array[RunStep]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tick := 0
	for step in steps:
		var land := tick + maxi(1, roundi(step.air_time / sim.dt))
		var jump := land + maxi(1, roundi(step.ground_time / sim.dt))
		var turns := {}
		for t in step.turn_times:
			var k := land + roundi(t / sim.dt)
			if k >= land and k < jump:
				turns[k] = true
		out.append({"T": land, "J": jump, "turns": turns})
		tick = jump
	return out


# --- Placement --------------------------------------------------------------

func _place_all(sim: RunSimulator, sched: Array[Dictionary], steps: Array[RunStep], spawn: Vector2) -> void:
	var state := sim.spawn_state(spawn)
	for i in steps.size():
		var step := steps[i]
		var block := step.get_block()
		if block == null:
			step.problem = "No ground block child."
			return
		var solid := RunSimulator.ground_from_node(block)
		if solid.walk_length <= 0.0:
			step.problem = "Block shape is degenerate."
			return
		var xform := _solve_block(sim, state, solid, step, block, sched[i].T)
		block.global_transform = xform
		solid.set_xform(xform)
		_written[block.get_instance_id()] = block.global_transform
		if i == steps.size() - 1:
			return
		# Land and walk on this block alone to get the next jump.
		var jump_tick: int = sched[i].J
		while state.tick < jump_tick and not state.dead:
			sim.step(state, state.tick + 1 == jump_tick, sched[i].turns.has(state.tick + 1), [solid])


## Transform for `block` so the player, flying from `state`, touches it in
## the middle of tick T and attaches at the step's landing spot.
func _solve_block(sim: RunSimulator, state: RunSimulator.State, solid: RunSimulator.Solid,
		step: RunStep, block: Path2D, land_tick: int) -> Transform2D:
	var free := state.copy()
	while free.tick < land_tick:
		sim.step(free, false, false, [])
	var arrival := free.vel

	var rot := block.global_rotation
	var scale_ := block.global_scale
	if step.align_to_arrival and arrival != Vector2.ZERO:
		if step.capture_align:
			step.capture_align = false
			step.align_angle = wrapf(rot - arrival.angle(), -PI, PI)
		rot = arrival.angle() + step.align_angle
	var basis := Transform2D(rot, scale_, 0.0, Vector2.ZERO)

	var p_spot := _spot_progress(solid, step)
	var w := solid.walk.sample_baked_with_rotation(p_spot, true)
	var pos := free.pos - basis.basis_xform(w.origin)
	var tangent := basis.basis_xform(w.x).normalized()
	var along := arrival.normalized() if arrival != Vector2.ZERO else Vector2.DOWN

	# Search over the whole flight, so an earlier touch (a corner sticking
	# into the arc) is seen too.
	var pre := state.copy()
	var target := float(land_tick) - 0.5
	var reach := arrival.length() * sim.dt * 6.0 + 60.0
	# Alternate: fix the touch time by sliding along the flight, then fix the
	# landing spot by sliding along the surface. Keep the best attempt: when
	# another part of the block is in the flight's way there is no exact fit.
	var best_pos := pos
	var best_score := INF
	for round in 6:
		pos = _fit_contact_time(sim, pre, solid, rot, scale_, pos, along, target, reach, land_tick + 8)
		var land := _first_landing(sim, pre, solid, Transform2D(rot, scale_, 0.0, pos), land_tick + 8)
		if land.is_empty():
			break
		var err := _wrap(float(land.progress) - p_spot, solid.walk_length)
		var score := absf(land.tick - land_tick) * 1000.0 + absf(err)
		if score < best_score:
			best_score = score
			best_pos = pos
		if absf(err) < 0.05:
			break
		pos += tangent * clampf(err, -MAX_SURFACE_STEP, MAX_SURFACE_STEP)
	return Transform2D(rot, scale_, 0.0, best_pos)


## Slides the block along the flight direction until the first touch happens
## at `target` (in ticks, fractional).
func _fit_contact_time(sim: RunSimulator, pre: RunSimulator.State, solid: RunSimulator.Solid,
		rot: float, scale_: Vector2, pos: Vector2, along: Vector2, target: float, reach: float,
		max_tick: int) -> Vector2:
	var lo := -reach
	var hi := reach
	if _contact_time(sim, pre, solid, Transform2D(rot, scale_, 0.0, pos + along * lo), max_tick) > target \
			or _contact_time(sim, pre, solid, Transform2D(rot, scale_, 0.0, pos + along * hi), max_tick) < target:
		return pos
	for i in 24:
		var mid := (lo + hi) * 0.5
		if _contact_time(sim, pre, solid, Transform2D(rot, scale_, 0.0, pos + along * mid), max_tick) < target:
			lo = mid
		else:
			hi = mid
	return pos + along * (lo + hi) * 0.5


func _contact_time(sim: RunSimulator, pre: RunSimulator.State, solid: RunSimulator.Solid,
		xform: Transform2D, max_tick: int) -> float:
	var land := _first_landing(sim, pre, solid, xform, max_tick)
	# Overlapping the player before the search window = touched too early.
	if Geometry2D.is_point_in_polygon(pre.pos, solid.polygon) \
			or _min_distance(pre.pos, solid.polygon) < sim.radius + sim.safe_margin:
		return -INF
	if land.is_empty():
		return INF
	return float(land.tick) - 1.0 + float(land.frac)


func _first_landing(sim: RunSimulator, pre: RunSimulator.State, solid: RunSimulator.Solid,
		xform: Transform2D, max_tick: int) -> Dictionary:
	solid.set_xform(xform)
	var s := pre.copy()
	while s.tick < max_tick:
		for e in sim.step(s, false, false, [solid]):
			if e.type == "land":
				return e
	return {}


static func _describe(node: Node) -> String:
	return "%s/%s" % [node.get_parent().name, node.name] if node.get_parent() is RunStep else String(node.name)


static func _min_distance(p: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for i in polygon.size():
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, polygon[i], polygon[(i + 1) % polygon.size()])))
	return best


func _spot_progress(solid: RunSimulator.Solid, step: RunStep) -> float:
	var length := solid.curve.get_baked_length()
	return solid.walk.get_closest_offset(solid.curve.sample_baked(step.landing_spot * length, true))


static func _wrap(d: float, length: float) -> float:
	return fposmod(d + length * 0.5, length) - length * 0.5


# --- Prediction ---------------------------------------------------------------

func _validate(sim: RunSimulator, sched: Array[Dictionary], steps: Array[RunStep], spawn: Vector2) -> Dictionary:
	var solids := _collect_solids()
	var by_node := {}
	for solid in solids:
		if not solid.death:
			by_node[solid.node] = solid

	var jump_ticks := {}
	var turn_ticks := {}
	for i in steps.size():
		if i < steps.size() - 1:
			jump_ticks[sched[i].J] = true
		turn_ticks.merge(sched[i].turns)
	var end_tick: int = sched[-1].J

	var s := sim.spawn_state(spawn)
	var trajectory := PackedVector2Array([spawn])
	var speeds := PackedFloat32Array([0.0])
	var events: Array[Dictionary] = []
	var grazes: Array[Dictionary] = []
	while s.tick < end_tick and not s.dead:
		if not s.attached:
			var motion := (s.vel + sim.gravity * sim.dt) * sim.dt
			var near := sim.closest_gap(s.pos, motion, solids, s.current)
			if near.solid and absf(near.gap - sim.safe_margin) < GRAZE_BAND:
				grazes.append({"tick": s.tick + 1, "solid": near.solid, "gap": near.gap})
		events.append_array(sim.step(s, jump_ticks.has(s.tick + 1), turn_ticks.has(s.tick + 1), solids))
		trajectory.append(s.pos)
		speeds.append(s.speed if s.attached else s.vel.length())

	var lands := events.filter(func(e): return e.type == "land")
	var jumps := events.filter(func(e): return e.type == "jump")
	var deaths := events.filter(func(e): return e.type == "death")
	var infos: Array[Dictionary] = []
	var broken := ""
	for i in steps.size():
		var step := steps[i]
		var block := step.get_block()
		var info := {"T": sched[i].T, "J": sched[i].J, "turns": sched[i].turns.keys(),
			"land": {}, "jump": {}, "problem": ""}
		var solid: RunSimulator.Solid = by_node.get(block)
		if solid:
			var length := solid.curve.get_baked_length()
			var g := solid.xform * solid.curve.sample_baked_with_rotation(step.landing_spot * length, true)
			info.spot_progress = _spot_progress(solid, step)
			info.spot = solid.walk_transform(info.spot_progress).origin
			info.spot_tangent = g.x.normalized()
			info.ground_length = length
		if broken != "":
			info.problem = broken
		elif i >= lands.size():
			info.problem = "Never lands here (%s)." % (
				"dies on %s at %.2fs" % [_describe(deaths[0].solid.node), deaths[0].tick * sim.dt] if deaths
				else "the flight hits nothing")
		else:
			var land: Dictionary = lands[i]
			info.land = land
			if land.solid != solid:
				info.problem = "Lands on %s at %.2fs instead (flight blocked?)." % [_describe(land.solid.node), land.tick * sim.dt]
			elif land.tick != sched[i].T:
				var miss := _wrap(land.progress - info.get("spot_progress", land.progress), solid.walk_length)
				info.problem = "Touches this block at %.3fs, planned %.3fs, %.0f px %s the landing spot%s." % [
					land.tick * sim.dt, sched[i].T * sim.dt, absf(miss), "before" if miss < 0.0 else "after",
					" (another part of the block is in the flight's way: move the spot or reshape)" if absf(miss) > 20.0 else ""]
			elif info.has("spot_progress") and absf(_wrap(land.progress - info.spot_progress, solid.walk_length)) > 2.0:
				info.miss = _wrap(land.progress - info.spot_progress, solid.walk_length)
				info.problem = "Lands %.0f px from the spot." % absf(info.miss)
		if i < steps.size() - 1 and info.problem == "":
			var jump_index := jumps.find_custom(func(e): return e.tick == sched[i].J)
			if jump_index >= 0:
				info.jump = jumps[jump_index]
		var t0: int = sched[i - 1].J if i > 0 else 0
		for g in grazes:
			if g.tick > t0 and g.tick <= sched[i].T + 1 and info.problem == "":
				info.warning = "Flight grazes %s at %.2fs (%.2f px): the game may or may not count it as a touch. Give it a few px of room." % [
					_describe(g.solid.node), g.tick * sim.dt, g.gap]
				break
		var off_plan: bool = not info.land or info.land.solid != solid or info.land.tick != sched[i].T
		if off_plan and broken == "":
			broken = "Run broken at step %d." % (i + 1)
		step.problem = info.problem if info.problem != "" else info.get("warning", "")
		infos.append(info)

	return {"trajectory": trajectory, "speeds": speeds, "events": events, "steps": infos,
		"jump_ticks": jump_ticks, "turn_ticks": turn_ticks, "end_tick": end_tick,
		"dt": sim.dt, "base_speed": sim.base_speed, "dead": deaths[0] if deaths else {}}


func _collect_solids() -> Array[RunSimulator.Solid]:
	var out: Array[RunSimulator.Solid] = []
	for node in _scene_nodes():
		if RunSimulator.is_ground(node):
			out.append(RunSimulator.ground_from_node(node))
		elif node is CollisionObject2D and node.is_in_group("death"):
			out.append_array(RunSimulator.deaths_from_node(node))
	return out


func _scene_nodes() -> Array[Node]:
	var root := _scene_root()
	var out: Array[Node] = []
	if root:
		out.append(root)
		out.append_array(root.find_children("*", "", true, false))
	return out


func _scene_root() -> Node:
	if Engine.is_editor_hint() and is_inside_tree():
		return get_tree().edited_scene_root
	return owner if owner else self


func _get_player() -> Node2D:
	if player:
		return player
	var root := _scene_root()
	return root.find_child("Player", true, false) as Node2D if root else null


func _spawn_position(p: Node2D) -> Vector2:
	var body := p.get_node_or_null("PlayerObject") as Node2D
	return body.global_position if body else p.global_position


func _compute_signature() -> int:
	var parts := []
	var p := _get_player()
	parts.append(_spawn_position(p) if p else null)
	for step in get_steps():
		parts.append([step.air_time, step.landing_spot, step.ground_time, step.turn_times,
			step.align_to_arrival, step.align_angle, step.get_block()])
	for node in _scene_nodes():
		if RunSimulator.is_ground(node):
			var curve := (node as Path2D).curve
			var pts := PackedVector2Array()
			for i in curve.point_count:
				pts.append(curve.get_point_position(i))
				pts.append(curve.get_point_in(i))
				pts.append(curve.get_point_out(i))
			parts.append(pts)
			parts.append(node.get_node("Polygon2D").get("resolution"))
			parts.append(node.get_node("Path2D").get("offset_distance"))
			var t := (node as Node2D).global_transform
			var written = _written.get(node.get_instance_id())
			parts.append(t if written == null else [written == t, t.get_rotation(), t.get_scale()])
		elif node is CollisionObject2D and node.is_in_group("death"):
			parts.append((node as Node2D).global_transform)
	return hash(parts)


# --- Editing helpers (used by the editor plugin) -----------------------------

## Index of the step whose landing marker is within `radius` of `world`, or -1.
func pick_landing(world: Vector2, radius: float) -> int:
	var best := -1
	var best_d := radius
	var infos: Array = result.get("steps", [])
	for i in infos.size():
		if infos[i].has("spot") and world.distance_to(infos[i].spot) < best_d:
			best_d = world.distance_to(infos[i].spot)
			best = i
	return best


## Dragging the landing marker by `delta` (world) slides the block along its
## surface under the fixed landing point: returns the new landing_spot.
func dragged_spot(index: int, from_spot: float, delta: Vector2) -> float:
	var info: Dictionary = result.steps[index]
	return fposmod(from_spot - delta.dot(info.spot_tangent) / info.ground_length, 1.0)


func add_step() -> void:
	var root := _scene_root()
	var steps := get_steps()
	var step := RunStep.new()
	step.name = "Step%d" % (steps.size() + 1)
	if not steps.is_empty():
		var last := steps[-1]
		step.air_time = last.air_time
		step.ground_time = last.ground_time
		step.landing_spot = last.landing_spot
	var block := (load("res://scenes/custom_ground.tscn") as PackedScene).instantiate() as Path2D
	block.name = "Block"
	var curve := Curve2D.new()
	for pt in [Vector2(0, 0), Vector2(300, 0), Vector2(300, 150), Vector2(0, 150), Vector2(0, 0)]:
		curve.add_point(pt)
	block.curve = curve
	if not steps.is_empty() and steps[-1].get_block():
		block.global_rotation = steps[-1].get_block().global_rotation
	add_child(step, true)
	step.owner = root
	step.add_child(block, true)
	block.owner = root
	request_update()


# --- Drawing -----------------------------------------------------------------

func _overlay_redraw() -> void:
	if _overlay:
		_overlay.visible = Engine.is_editor_hint() or show_in_game
		_overlay.queue_redraw()


func _draw_overlay() -> void:
	if result.is_empty():
		return
	var o := _overlay
	var font := ThemeDB.fallback_font
	var dt: float = result.dt
	var base: float = result.base_speed
	var traj: PackedVector2Array = result.trajectory
	var speeds: PackedFloat32Array = result.speeds
	for i in range(1, traj.size()):
		var h := clampf((speeds[i] - base) / 600.0, 0.0, 1.0)
		o.draw_line(traj[i - 1], traj[i], Color(1.0, 0.92 - 0.55 * h, 0.35 - 0.35 * h, 0.9), 4.0)
		if i % 10 == 0:
			o.draw_circle(traj[i], 3.0, Color(1, 1, 1, 0.6))

	for e in result.events:
		if e.type == "turn":
			_label(o, font, e.pos + Vector2(-20, 52), "turn %.2fs" % (e.tick * dt), Color(0.7, 0.85, 1))
			o.draw_arc(e.pos, 16.0, 0.3, TAU - 0.3, 16, Color(0.7, 0.85, 1), 3.0)

	var infos: Array = result.steps
	for i in infos.size():
		var info: Dictionary = infos[i]
		var bad: bool = info.problem != ""
		var col := Color(1, 0.35, 0.35) if bad else Color(0.45, 1, 0.6)
		if info.has("spot"):
			o.draw_arc(info.spot, 14.0, 0.0, TAU, 24, Color(0.3, 0.9, 1), 3.0)
			o.draw_line(info.spot - info.spot_tangent * 26.0, info.spot + info.spot_tangent * 26.0, Color(0.3, 0.9, 1, 0.7), 2.0)
		var anchor: Vector2 = info.land.pos if info.land else info.get("spot", Vector2.ZERO)
		if info.land:
			o.draw_circle(info.land.pos, 8.0, col)
		var text := "%d  land %.2fs  %d px/s" % [i + 1, info.T * dt, info.land.speed if info.land else 0]
		_label(o, font, anchor + Vector2(-40, -48), text, col)
		if bad:
			_label(o, font, anchor + Vector2(-40, -78), info.problem, col)
		elif info.has("warning"):
			_label(o, font, anchor + Vector2(-40, -78), info.warning, Color(1, 0.7, 0.2))
		if info.jump:
			var j: Dictionary = info.jump
			o.draw_line(j.pos, j.pos + (j.vel as Vector2) * 0.12, Color(1, 0.8, 0.3), 3.0)
			_label(o, font, j.pos + Vector2(10, 30), "jump %.2fs  %d" % [j.tick * dt, j.speed], Color(1, 0.8, 0.3))
	if result.dead:
		var d: Vector2 = result.dead.pos
		o.draw_line(d + Vector2(-16, -16), d + Vector2(16, 16), Color.RED, 5.0)
		o.draw_line(d + Vector2(-16, 16), d + Vector2(16, -16), Color.RED, 5.0)


func _label(o: Node2D, font: Font, pos: Vector2, text: String, color: Color) -> void:
	o.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color(0, 0, 0, 0.8))
	o.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, color)
