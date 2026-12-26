extends SceneTree

# Entering a wall must not cost speed, and entering it faster must NOT launch the car higher:
# jump-off is the same bounded launch whether you entered at 20 or 50. Without the decoupling
# (cap tied to max_speed=50) the 50-entry launch is ~1.7x bigger and floaty. Run:
#   Godot --headless --script res://scripts/tests/_WallJumpCapProbe.gd

var _v: CharacterBody3D
var _gs
var _wr
var _phase := 0
var _t := 0
var _trial := 0
var _ride_speed_seen := 0.0
var _results := {}
var _cases := [20.0, 50.0]   # entry speeds

func _initialize() -> void:
	var world := Node3D.new(); root.add_child(world)
	_box(world, Vector3(200, 1, 200), Vector3(0, -0.65, -40))
	_box(world, Vector3(1, 18, 60), Vector3(-3.0, 9.0, -30))   # LEFT wall, normal +X
	_v = CharacterBody3D.new(); _v.set_script(load("res://scripts/vehicle/VehiclePhysics.gd")); _v.name = "Vehicle"
	var col := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.8; cap.height = 1.6; col.shape = cap
	_v.add_child(col)
	_child(_v, "VehicleController", Node, "res://scripts/vehicle/VehicleController.gd")
	_gs = _child(_v, "GravitySystem", Node3D, "res://scripts/vehicle/GravitySystem.gd")
	_wr = _child(_v, "WallRiding", Node, "res://scripts/vehicle/WallRiding.gd")
	_child(_v, "FlowSystem", Node, "res://scripts/systems/FlowSystem.gd")
	_child(_v, "WallSensor", Node, "res://scripts/vehicle/WallSensor.gd")
	_v.position = Vector3(0, 0.3, -2)
	world.add_child(_v)
	print("=== Wall Jump Cap Probe (climb limit=%.1f, hop=%.1f) ===" % [_wr.wall_climb_max, _wr.wall_jump_up_force])

func _physics_process(_dt: float) -> bool:
	match _phase:
		0:
			if _trial >= _cases.size():
				_verdict()
				return true
			_v.global_position = Vector3(0, 0.3, -2)
			_v.velocity = Vector3(0, 0, -_cases[_trial])
			_gs.force_airborne()
			_ride_speed_seen = 0.0
			_phase = 1; _t = 0
		1:
			_t += 1
			if _t >= 2:
				_wr._try_attach_to_wall()
				_phase = 2; _t = 0
		2:
			_t += 1
			_ride_speed_seen = maxf(_ride_speed_seen, _v.velocity.length())
			if _t >= 8:
				_wr.try_wall_detach(0.0, 0.0, 0.0)   # neutral jump-off
				_results[_cases[_trial]] = [_ride_speed_seen, _v.velocity.y]
				print("  entry=%4.1f  peak_ride_speed=%5.1f  jumpoff_up=%5.1f" % [_cases[_trial], _ride_speed_seen, _v.velocity.y])
				_trial += 1; _phase = 0
	return false

func _verdict() -> void:
	var slow = _results[20.0]
	var fast = _results[50.0]
	var kept: bool = slow[0] >= 19.5 and fast[0] >= 49.0
	var bounded: bool = absf(fast[1] - slow[1]) <= 0.5 and fast[1] <= _wr.wall_jump_up_force + 0.5
	print("=> speed_kept=%s  launch_height_independent_of_speed=%s  PASS=%s" % [kept, bounded, kept and bounded])
	print("=== done ===")

func _box(parent: Node, size: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new(); b.position = pos
	var s := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = size; s.shape = bx
	b.add_child(s); parent.add_child(b)

func _child(parent: Node, n: String, base, path: String):
	var node = base.new(); node.set_script(load(path)); node.name = n
	parent.add_child(node); return node
