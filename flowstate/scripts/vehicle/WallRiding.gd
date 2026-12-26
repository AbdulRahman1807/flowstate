class_name WallRiding
extends Node

@onready var gravity_system: GravitySystem = get_parent().get_node_or_null("GravitySystem")
@onready var vehicle_physics: VehiclePhysics = get_parent()
@onready var flow_system: FlowSystem = get_parent().get_node_or_null("FlowSystem")
@onready var wall_sensor: WallSensor = get_parent().get_node_or_null("WallSensor")

@export var wall_attach_min_speed: float = 5.0
@export var wall_jump_min_speed: float = 8.0
@export var wall_jump_force: float = 10.0
@export var wall_jump_up_force: float = 6.0
@export var wall_jump_forward_preserve: float = 1.0
# Directional jump-off: held inputs at the moment of jump shape the launch.
# Baseline (neutral steer) is deliberately small so leaving the wall flows UP + FORWARD off the
# surface with only enough perpendicular push to clear it — NOT a big sideways fling. Steering
# AWAY (perp_max) still gives a strong directional push-off; steering INTO (perp_min) barely peels.
@export var wall_jump_perp_min: float = 0.1       # perp push when steering INTO the wall (barely off)
@export var wall_jump_perp_max: float = 0.9       # perp push when steering AWAY from the wall (far off)
@export var wall_jump_forward_push: float = 3.0   # extra forward velocity added when holding accelerate (W)
@export var wall_jump_brake_min: float = 0.4      # launch velocity scale when fully braking (S)
# The ride: speed ALONG the wall is kept; up-and-down is separate and bounded. The car arcs up, sinks, and
# drops off onto the road by itself. Steering into the wall climbs, steering away comes down.
@export var wall_climb_min: float = 5.5           # upward speed the car gets when it takes the wall (m/s)
@export var wall_climb_max: float = 7.5           # fastest it can move up or down the wall
@export var wall_sink: float = 5.0                # pull back down the wall (m/s²)
@export var wall_climb_steer: float = 9.0         # climb / descend from full steering (m/s²)
@export var wall_facing_rate: float = 8.0         # how fast the nose turns to follow the path
@export var wall_release_height: float = 1.7      # sinking this close to the road ends the ride
@export var wall_release_push: float = 2.0        # nudge away from the wall as it ends
@export var wall_speed_decay: float = 0.5
@export var wall_detach_speed: float = 5.0
@export var boost_per_wall_second: float = 0.25   # boost charge earned per second riding
@export var boost_on_wall_jump: float = 0.2
@export var boost_on_wall_save: float = 0.4
@export var flow_per_second_on_wall: float = 1.2
@export var flow_on_wall_jump: float = 1.0
@export var flow_on_ceiling_transition: float = 1.0
@export var near_miss_speed_threshold: float = 6.0

# Wall SAVE / ricochet (verb #3 — "the save"): pressing the wall button while heading INTO a wall
# you can't ride deflects you off it preserving momentum, instead of crashing. Button-initiated
# (consistent with v2.0 — no auto-detection).
@export var wall_save_min_speed: float = 8.0       # need real speed to save (else it's just a stop)
@export var wall_save_min_approach: float = 0.6    # how head-on the wall must be to count as a save
@export var wall_save_range: float = 4.0           # save scan range (no sustain → not bound by wall_stick_range)
@export var wall_save_deflect: float = 1.0         # 0 = pinball reflect; 1 = skim along the wall (dead head-on pops up)
@export var wall_save_pop: float = 4.0             # small up impulse on a save
@export var flow_on_wall_save: float = 1.5         # Flow reward — the save is the payoff moment

signal on_wall_attach(entry_speed: float, wall_normal: Vector3)
signal on_wall_detach(ride_duration: float, exit_speed: float, reason: String)
signal on_wall_jump(speed_at_jump: float)
signal on_near_miss()
signal on_wall_save(speed: float, wall_normal: Vector3)   # verb #3 — deflected off a wall you'd have crashed into

var _is_wall_riding: bool = false
var _wall_ride_timer: float = 0.0
var _near_miss_triggered: bool = false
var _last_fail_log_ms: int = 0

func _ready() -> void:
	if gravity_system:
		gravity_system.on_state_changed.connect(_on_gravity_state_changed)

# Throttles attach-failure logs so the input buffer's per-frame retries don't spam the console.
func _log_fail(msg: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_fail_log_ms > 400:
		_last_fail_log_ms = now
		print(msg)

func _try_attach_to_wall() -> bool:
	if not is_instance_valid(gravity_system) or not is_instance_valid(vehicle_physics):
		_log_fail("[Wall] FAIL: node refs invalid")
		return false

	var current_speed := vehicle_physics.velocity.length()
	if current_speed < wall_attach_min_speed:
		_log_fail("[Wall] FAIL: speed %.1f < min %.1f" % [current_speed, wall_attach_min_speed])
		return false

	var state := gravity_system.get_state()
	if state == GravitySystem.AttachmentState.INVERTED:
		_log_fail("[Wall] FAIL: state is INVERTED")
		return false
	if state == GravitySystem.AttachmentState.WALL_LEFT or state == GravitySystem.AttachmentState.WALL_RIGHT:
		_log_fail("[Wall] FAIL: already on wall")
		return false

	var wall_normal := Vector3.ZERO
	if is_instance_valid(wall_sensor):
		var space_state := vehicle_physics.get_world_3d().direct_space_state
		wall_normal = wall_sensor.find_best_wall(
			vehicle_physics.global_position,
			vehicle_physics.velocity,
			space_state,
			[vehicle_physics.get_rid()]
		)

	if wall_normal == Vector3.ZERO:
		_log_fail("[Wall] FAIL: no wall in range (speed=%.1f range=%.1f)" % [current_speed, wall_sensor.max_wall_range if is_instance_valid(wall_sensor) else -1.0])
		return false

	if not gravity_system.request_wall_attach(wall_normal):
		_log_fail("[Wall] FAIL: gravity rejected attach (speed below min_attach_speed)")
		return false

	# Turn all the speed along the wall and add a bounded climb, so taking a wall never costs speed.
	var wall_up := _wall_up(wall_normal)
	var climb := clampf(vehicle_physics.velocity.dot(wall_up), wall_climb_min, wall_climb_max)
	vehicle_physics.velocity = _along_wall(wall_normal, wall_up) * current_speed + wall_up * climb

	_is_wall_riding = true
	_wall_ride_timer = 0.0
	_near_miss_triggered = false

	print("[Wall] ATTACHED: normal=(%.2f,%.2f,%.2f) speed=%.1f" % [wall_normal.x, wall_normal.y, wall_normal.z, current_speed])
	emit_signal("on_wall_attach", current_speed, wall_normal)
	return true

# steer / accel / brake are the player's held inputs at the moment of jump (-1..1, 0..1, 0..1).
# They shape the launch direction — see the directional-jump exports.
func try_wall_detach(steer: float = 0.0, accel: float = 0.0, brake: float = 0.0) -> bool:
	if not _is_wall_riding:
		return false
	if not is_instance_valid(gravity_system) or not is_instance_valid(vehicle_physics):
		return false

	_is_wall_riding = false  # set early so _on_gravity_state_changed guard fires when force_airborne() emits
	var current_speed := vehicle_physics.velocity.length()

	if current_speed >= wall_jump_min_speed:
		var wall_normal := gravity_system.get_surface_normal()
		var current_velocity := vehicle_physics.velocity

		# Forward launch = the horizontal part of the travel only, so the climb never turns into a
		# rocket straight up. The ONLY vertical in the launch is the up_force hop.
		var fwd_horiz := current_velocity - Vector3.UP * current_velocity.dot(Vector3.UP)
		var fwd_speed := fwd_horiz.length()
		fwd_horiz = fwd_horiz.normalized()

		# Directional jump-off. `side` flips the steer meaning by wall side so that, in both
		# cases, steering AWAY from the wall maximises the push-off and steering INTO it
		# minimises it. (WALL_LEFT: D=away; WALL_RIGHT: A=away.)
		var side := -1.0 if gravity_system.get_state() == GravitySystem.AttachmentState.WALL_LEFT else 1.0
		var steer_away := clampf(steer * side, -1.0, 1.0)                         # +1 away, -1 into wall
		var perp_scale := lerpf(wall_jump_perp_min, wall_jump_perp_max, (steer_away + 1.0) * 0.5)

		var perp := wall_normal * wall_jump_force * perp_scale                    # off-wall push (A/D)
		var up := Vector3.UP * wall_jump_up_force                                 # the ONLY vertical in the launch
		var forward := fwd_horiz * (fwd_speed * wall_jump_forward_preserve + wall_jump_forward_push * clampf(accel, 0.0, 1.0))  # horizontal; W adds forward

		# Brake (S) bleeds the whole launch down.
		var jump_vel := (perp + up + forward) * lerpf(1.0, wall_jump_brake_min, clampf(brake, 0.0, 1.0))
		vehicle_physics.velocity = jump_vel
		gravity_system.force_airborne()

		vehicle_physics.earn_boost_move(boost_on_wall_jump, "wall_jump")
		if is_instance_valid(flow_system):
			flow_system.increase(flow_on_wall_jump, "wall_jump")

		emit_signal("on_wall_jump", jump_vel.length())
	else:
		gravity_system.force_airborne()

	emit_signal("on_wall_detach", _wall_ride_timer, current_speed, "player_toggle")
	_is_wall_riding = false
	_wall_ride_timer = 0.0
	return true

# Wall SAVE / ricochet (verb #3). Called on the wall button when there's no ridable (glancing) wall
# but a wall we're heading INTO is in range. Deflects off it preserving momentum instead of crashing.
# Button-initiated → respects v2.0 (no auto-detection). Returns true if a save fired.
func _try_wall_save(steer: float = 0.0) -> bool:
	if not is_instance_valid(gravity_system) or not is_instance_valid(vehicle_physics) or not is_instance_valid(wall_sensor):
		return false
	if _is_wall_riding:
		return false
	var state := gravity_system.get_state()
	if state == GravitySystem.AttachmentState.WALL_LEFT or state == GravitySystem.AttachmentState.WALL_RIGHT or state == GravitySystem.AttachmentState.INVERTED:
		return false

	var speed := vehicle_physics.velocity.length()
	if speed < wall_save_min_speed:
		_log_fail("[Wall] SAVE FAIL: speed %.1f < min %.1f" % [speed, wall_save_min_speed])
		return false

	var space_state := vehicle_physics.get_world_3d().direct_space_state
	var normal := wall_sensor.find_wall_for_save(
		vehicle_physics.global_position, vehicle_physics.velocity, space_state,
		[vehicle_physics.get_rid()], wall_save_min_approach, wall_save_range)
	if normal == Vector3.ZERO:
		_log_fail("[Wall] SAVE FAIL: no oncoming wall in range")
		return false

	# Deflect off the wall: skim ALONG the surface, preserving speed magnitude. Kept HORIZONTAL —
	# converting speed into the up-the-wall tangent rocketed the car straight up (floaty, slow to
	# fall). For a dead head-on (no along-direction) fall back to a horizontal tangent along the wall,
	# steer picking the side. The ONLY vertical in the launch is the small wall_save_pop hop.
	var into := vehicle_physics.velocity.dot(normal)
	var along := vehicle_physics.velocity - normal * into
	var reflected := vehicle_physics.velocity - 2.0 * normal * into
	var dir_v := reflected.lerp(along, wall_save_deflect)
	var dir := Vector3(dir_v.x, 0.0, dir_v.z)                      # horizontal skim — never launch upward
	if dir.length() < 1.0:
		var tangent := normal.cross(Vector3.UP)                   # horizontal, along the wall
		if tangent.length() < 0.01:
			tangent = Vector3(normal.z, 0.0, -normal.x)           # degenerate guard
		var side := signf(steer) if absf(steer) > 0.1 else 1.0
		dir = tangent.normalized() * side
	dir = dir.normalized()
	vehicle_physics.velocity = dir * speed + Vector3.UP * wall_save_pop
	gravity_system.force_airborne()

	vehicle_physics.earn_boost_move(boost_on_wall_save, "wall_save")
	if is_instance_valid(flow_system):
		flow_system.increase(flow_on_wall_save, "wall_save")
	print("[Wall] SAVE: normal=(%.2f,%.2f,%.2f) speed=%.1f" % [normal.x, normal.y, normal.z, speed])
	emit_signal("on_wall_save", speed, normal)
	return true

func _on_gravity_state_changed(new_state: GravitySystem.AttachmentState) -> void:
	if not _is_wall_riding:
		return

	var on_wall := (new_state == GravitySystem.AttachmentState.WALL_LEFT or
					new_state == GravitySystem.AttachmentState.WALL_RIGHT)
	if on_wall:
		return

	var current_speed := vehicle_physics.get_speed() if is_instance_valid(vehicle_physics) else 0.0
	var reason := "edge_exit"

	if new_state == GravitySystem.AttachmentState.INVERTED:
		reason = "ceiling_transition"
		if is_instance_valid(flow_system):
			flow_system.increase(flow_on_ceiling_transition, "ceiling_transition")
	elif current_speed < (gravity_system.detach_speed_threshold if is_instance_valid(gravity_system) else wall_detach_speed):
		reason = "speed_loss"

	emit_signal("on_wall_detach", _wall_ride_timer, current_speed, reason)
	_is_wall_riding = false
	_wall_ride_timer = 0.0

# Called explicitly by VehiclePhysics.apply_intent each frame — NOT _physics_process.
# Guarantees this runs after the velocity rebuild so apply_speed_decay is not overwritten,
# removing the scene-tree-order dependency that made wall drag non-deterministic.
func update_wall(delta: float, steer: float = 0.0) -> void:
	if not _is_wall_riding:
		return
	if not is_instance_valid(vehicle_physics):
		return

	_wall_ride_timer += delta

	vehicle_physics.apply_speed_decay(wall_speed_decay * delta)
	vehicle_physics.earn_boost(boost_per_wall_second * delta)
	if _move_along_wall(delta, steer):
		return   # back on the road

	if is_instance_valid(flow_system):
		flow_system.increase(flow_per_second_on_wall * delta, "wall_ride")

	var current_speed := vehicle_physics.get_speed()
	if current_speed < near_miss_speed_threshold and current_speed >= wall_detach_speed:
		if not _near_miss_triggered:
			emit_signal("on_near_miss")
			_near_miss_triggered = true
	elif current_speed >= near_miss_speed_threshold:
		_near_miss_triggered = false

# Carries the car along its arc on the wall. Returns true when it has sunk back to the road and let go.
func _move_along_wall(delta: float, steer: float) -> bool:
	var normal := gravity_system.get_surface_normal()
	var wall_up := _wall_up(normal)
	var into := steer if gravity_system.get_state() == GravitySystem.AttachmentState.WALL_LEFT else -steer
	var climb := vehicle_physics.velocity.dot(wall_up) + (into * wall_climb_steer - wall_sink) * delta
	climb = clampf(climb, -wall_climb_max, wall_climb_max)
	var along_dir := _along_wall(normal, wall_up)
	var speed := vehicle_physics.velocity.dot(along_dir)
	vehicle_physics.velocity = along_dir * speed + wall_up * climb

	if climb < 0.0:
		var from := vehicle_physics.global_position
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * wall_release_height, vehicle_physics.collision_mask, [vehicle_physics.get_rid()])
		if not vehicle_physics.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			vehicle_physics.velocity = along_dir * speed + normal * wall_release_push
			gravity_system.force_airborne()   # ends the ride through _on_gravity_state_changed
			return true

	var nose := -vehicle_physics.global_transform.basis.z
	nose = (nose - normal * nose.dot(normal)).normalized()
	if nose.length() > 0.5:
		vehicle_physics.rotate(normal, nose.signed_angle_to(vehicle_physics.velocity.normalized(), normal) * clampf(wall_facing_rate * delta, 0.0, 1.0))
	return false


func _wall_up(normal: Vector3) -> Vector3:
	return (Vector3.UP - normal * Vector3.UP.dot(normal)).normalized()


# Unit direction of travel along the wall, with the into-wall and up-the-wall parts removed.
func _along_wall(normal: Vector3, wall_up: Vector3) -> Vector3:
	var along := vehicle_physics.velocity
	if along.slide(normal).slide(wall_up).length() < 0.5:
		along = -vehicle_physics.global_transform.basis.z   # hit it almost head-on: follow the nose
	along = along.slide(normal).slide(wall_up)
	return along.normalized() if along.length() > 0.01 else normal.cross(wall_up)


func is_wall_riding() -> bool:
	return _is_wall_riding

func get_wall_ride_timer() -> float:
	return _wall_ride_timer
