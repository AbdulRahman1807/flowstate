extends SceneTree

# Guards falling off Track_Circuit now that it has no recovery floor (017 decision 1):
#   A. nothing solid beside the lane or in the corridor gap
#   B. every checkpoint respawn faces along the track and lands back on the deck
#   C. rolling off BEFORE the run starts or AFTER it finishes also recovers (no endless fall)
#   D. a respawn clears a half-finished air trick (falling must not pay out as a trick)
#   E. a ghost of a run that included falls reproduces that run
# Run: Godot --headless --fixed-fps 60 --path <project> --script res://scripts/tests/_CircuitFallProbe.gd

const SETTLE := 75            # frames for a respawned car to drop onto the deck
const REC := 300              # frames recorded for the ghost comparison
const GAP_CP := 4              # the checkpoint after the broken corridor
const PAD_AND_GAP := 104.0    # last slab (24 + 52) + gap (28) between the last gap's edge and that checkpoint

var _rm
var _veh
var _cps: Array = []
var _f := 0
var _phase := "B"
var _t := 0
var _cp := 0
var _ok := true
var _respawns := 0
var _track: Array[Vector3] = []
var _max_err := 0.0


func _initialize() -> void:
	var scene: Node = (load("res://scenes/Track_Circuit.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	_rm = scene.get_node("RunManager")
	_veh = scene.get_node("Vehicle")
	_rm.on_respawn.connect(func() -> void: _respawns += 1)
	print("=== Circuit Fall Probe ===")


func _physics_process(_dt: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	if _f == 4:
		_cps = get_nodes_in_group("checkpoints")
		_cps.sort_custom(func(a, b) -> bool: return a.get_meta("checkpoint_index") < b.get_meta("checkpoint_index"))
		_test_void()
		_drop_off()                       # C (READY): falls before any run has begun
		_phase = "C1"
		return false
	_t += 1
	match _phase:
		"C1":
			if _t == 60:
				_check(_respawns > 0 and _veh.global_position.y > -10.0, "C: fall before the start recovers")
				_rm._begin_run()
				_enter_cp()
				_phase = "B"
		"B":
			if _t == SETTLE:
				var fwd: Vector3 = -_veh.global_basis.z
				var along: float = fwd.dot(-_cps[_cp].global_basis.z)
				_check(along > 0.95 and _veh.is_grounded() and _veh.global_position.y > 0.0,
					"B: checkpoint %d respawn on deck, facing the track (dot %.2f, y %.1f)" % [_cp, along, _veh.global_position.y])
				_cp += 1
				if _cp < _cps.size():
					_enter_cp()
				else:
					_veh._trick_rotation_accum = 200.0
					_rm._respawn()
					_check(_veh.get_trick_rotation() == 0.0, "D: respawn clears the air trick")
					_rm._finish_run()
					_respawns = 0
					_drop_off()
					_phase = "C2"
		"C2":
			if _t == 60:
				_check(_respawns > 0 and _veh.global_position.y > -10.0, "C: fall after the finish recovers")
				_start_ghost_run()
		"REC":
			_track.append(_veh.global_position)
			if _t == REC:
				Input.action_release("accelerate")
				_check(_respawns > 0, "E: recorded run included a fall (%d)" % _respawns)
				_rm._has_best = false            # race the run just driven, not the finish above
				_rm._restart()
				_veh.collision_layer = 0         # the parked player must not block the ghost
				_t = 0
				_phase = "GHOST"
		"GHOST":
			var g = _rm._ghost
			if not _rm._last_replay.respawns.has(_t):   # the ghost teleports one frame after the player did
				_max_err = maxf(_max_err, g.global_position.distance_to(_track[_t - 1]))
			if _t == REC - 1:
				_check(_max_err < 0.5, "E: ghost reproduces the run through the fall (max error %.3f m)" % _max_err)
				print("PASS" if _ok else "FAILED")
				print("=== done ===")
				quit(0 if _ok else 1)
				return true
	return false


func _test_void() -> void:
	var c4: Transform3D = _cps[GAP_CP].global_transform
	var gap: Vector3 = c4.origin + c4.basis.z * (PAD_AND_GAP - 14.0)
	var c0: Transform3D = _cps[0].global_transform
	_check(not _solid_below(gap), "A: the corridor gap is open")
	_check(not _solid_below(c0.origin + c0.basis.x * 20.0), "A: nothing solid beside the lane")


func _solid_below(p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 500.0)
	return not root.world_3d.direct_space_state.intersect_ray(q).is_empty()


# Drive the real checkpoint callback, then fall.
func _enter_cp() -> void:
	_rm._on_checkpoint_entered(_veh, _cp, _cps[_cp])
	_drop_off()


func _drop_off() -> void:
	_veh.global_position = Vector3(-60.0, -9.9, 0.0)
	_veh.set_vehicle_velocity(Vector3.DOWN * 20.0)
	_t = 0


# Restart 20 m before that gap and hold throttle: the car drives off the edge and falls.
func _start_ghost_run() -> void:
	var c: Transform3D = _cps[GAP_CP].global_transform
	_rm._start_xform = Transform3D(c.basis, c.origin + c.basis.z * (PAD_AND_GAP + 20.0) - Vector3.UP * 2.5)
	_respawns = 0
	_rm._restart()
	Input.action_press("accelerate", 1.0)
	_t = 0
	_phase = "REC"


func _check(cond: bool, msg: String) -> void:
	print("  %s : %s" % ["ok " if cond else "FAIL", msg])
	if not cond:
		_ok = false
