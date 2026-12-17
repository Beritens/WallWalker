extends Node
## Plays a PerfectRun in the real game and compares it with the prediction.
##
## Loads a level that has a PerfectRun, asks it for the predicted run (blocks
## stay where they are saved), then presses jump/turn on exactly the planned
## physics ticks and records every landing and jump of the real player.
## Passes when each landing happens on the same block, on the same tick, at
## the same place and speed.
##
## godot --headless --path . res://tests/run_replay_test.tscn
## RUN_LEVEL=res://scenes/other.tscn picks another level.
## RUN_MUTATE=1 first edits the demo (longer slanted block, other landing
## spot, longer stay, a block aligned to its flight) and lets the PerfectRun re-place everything,
## to check that re-placing keeps the run working in the game.

const DEFAULT_LEVEL := "res://scenes/run_demo.tscn"
const POS_TOLERANCE := 1.0
const SPEED_TOLERANCE := 1.0

var plan: Dictionary
var follow: FollowHandler
var body: CharacterBody2D
## Frames of this node. The level is added in _ready, so the player's first
## physics tick is frame 2: player tick = frame - 1. A press made in frame f
## is seen by the player in frame f + 1, i.e. on player tick f, so pressing
## in frame J makes the player jump on its tick J, as planned.
var tick := 0
var lands: Array[Dictionary] = []
var jumps: Array[Dictionary] = []
var died := ""


func _ready() -> void:
	# Run before the player's nodes so presses count as "just pressed" this tick.
	process_physics_priority = -1000
	Juice.enabled = false
	var path := OS.get_environment("RUN_LEVEL") if OS.has_environment("RUN_LEVEL") else DEFAULT_LEVEL
	if OS.has_environment("RUN_MUTATE"):
		path = _mutated_copy(path)
	var level := (load(path) as PackedScene).instantiate()
	add_child(level)

	var run: PerfectRun = null
	for node in level.find_children("*", "", true, false):
		if node is PerfectRun:
			run = node
	plan = run.compute(false)

	var player := run._get_player()
	follow = player.get_node("FollowHandler")
	body = player.get_node("PlayerObject")
	var collision: CollisionHandler = body.get_node("CollisionHandler")
	# Connected after FollowHandler/Movement, so their attach already ran.
	collision.hit_walkable.connect(_on_land)
	collision.hit_death.connect(func(c): died = "%s at tick %d" % [c.get_parent().name, tick - 1])
	body.get_node("Movement").jumped.connect(_on_jump)
	body.get_node("DeathHandler").queue_free()


## Like editing in the editor and saving: change blocks, re-place them, save.
## (Blocks only build their collision/walking line when loaded.)
func _mutated_copy(path: String) -> String:
	var level := (load(path) as PackedScene).instantiate()
	add_child(level)
	var run: PerfectRun = null
	for node in level.find_children("*", "", true, false):
		if node is PerfectRun:
			run = node
	_mutate(run)
	run.compute(true)
	var packed := PackedScene.new()
	packed.pack(level)
	var out := "user://run_replay_mutated.tscn"
	ResourceSaver.save(packed, out)
	remove_child(level)
	level.free()
	return out


func _mutate(run: PerfectRun) -> void:
	var steps := run.get_steps()
	var wide := steps[1].get_block()
	wide.curve = wide.curve.duplicate()
	wide.curve.set_point_position(1, Vector2(340, -15))  # longer, slanted top
	steps[3].landing_spot = 0.04
	steps[4].ground_time = 0.45
	steps[5].align_to_arrival = true
	steps[5].align_angle = deg_to_rad(15.0)


func _physics_process(_delta: float) -> void:
	Input.action_release("jump")
	Input.action_release("turn")
	tick += 1
	if plan.jump_ticks.has(tick):
		Input.action_press("jump")
	if plan.turn_ticks.has(tick):
		Input.action_press("turn")
	if tick > plan.end_tick or died != "":
		_report()


func _on_land(collider: Object, _vel: Vector2, _pos: Vector2) -> void:
	lands.append({"tick": tick - 1, "node": collider.get_parent(), "pos": body.global_position,
		"progress": follow.pathFollow.progress, "speed": follow.currentSpeed, "direction": follow.direction})


func _on_jump(velocity: Vector2, _speed: float, _normal: Vector2, _timing: float) -> void:
	jumps.append({"tick": tick - 1, "pos": body.global_position, "vel": velocity})


func _report() -> void:
	set_physics_process(false)
	var predicted_lands: Array = plan.events.filter(func(e): return e.type == "land")
	var predicted_jumps: Array = plan.events.filter(func(e): return e.type == "jump")
	var ok := predicted_lands.size() == lands.size() and predicted_jumps.size() == jumps.size() and died == ""
	var worst_pos := 0.0
	var worst_speed := 0.0
	print("landing  block            tick sim/game   pos error   speed sim/game")
	for i in maxi(predicted_lands.size(), lands.size()):
		if i >= predicted_lands.size() or i >= lands.size():
			print("  #%d only in %s" % [i + 1, "game" if i >= predicted_lands.size() else "prediction"])
			ok = false
			continue
		var p: Dictionary = predicted_lands[i]
		var g: Dictionary = lands[i]
		var pos_err: float = (p.pos as Vector2).distance_to(g.pos)
		var speed_err: float = absf(p.speed - g.speed)
		worst_pos = maxf(worst_pos, pos_err)
		worst_speed = maxf(worst_speed, speed_err)
		var same: bool = p.solid.node == g.node and p.tick == g.tick and p.direction == g.direction \
			and pos_err <= POS_TOLERANCE and speed_err <= SPEED_TOLERANCE
		ok = ok and same
		print("  #%d %s %-14s %4d/%-4d  %8.3f px   %7.2f/%-7.2f%s" % [i + 1, " " if same else "!",
			p.solid.node.get_parent().name, p.tick, g.tick, pos_err, p.speed, g.speed, "" if same else "  <-- differs"])
	for i in mini(predicted_jumps.size(), jumps.size()):
		var p: Dictionary = predicted_jumps[i]
		var g: Dictionary = jumps[i]
		var vel_err: float = (p.vel as Vector2).distance_to(g.vel)
		if p.tick != g.tick or vel_err > SPEED_TOLERANCE:
			print("  jump #%d differs: tick %d/%d, velocity %s/%s" % [i + 1, p.tick, g.tick, p.vel, g.vel])
			ok = false
	if died != "":
		print("  died on ", died)
	for i in plan.steps.size():
		if plan.steps[i].problem != "":
			print("  plan problem, step %d: %s" % [i + 1, plan.steps[i].problem])
		if plan.steps[i].has("warning"):
			print("  plan warning, step %d: %s" % [i + 1, plan.steps[i].warning])
	print("RESULT %s landings=%d worst_pos=%.3fpx worst_speed=%.3f" % [
		"PASS" if ok else "FAIL", lands.size(), worst_pos, worst_speed])
	get_tree().quit()
