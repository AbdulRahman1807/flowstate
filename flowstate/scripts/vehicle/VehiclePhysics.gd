class_name VehiclePhysics
extends CharacterBody3D

signal landed(impact_velocity: float)
signal jumped(jump_direction: Vector3)
signal clean_landing(impact_velocity: float)   # Perfect landing (angle ~parallel) — consumed by ScoreSystem for flow + style
signal drift_started
signal drift_ended
signal trick_landed(degrees: float, clean: bool)   # Air trick landed — total degrees rotated, clean = landed upright. Consumed by ScoreSystem for style.

@export var max_speed: float = 39.0             # Engine top speed (140 km/h). Only boost goes beyond it
@export var acceleration: float = 15.0          # Pull from a standstill (m/s²)
@export var acceleration_fade: float = 0.7      # Fraction of that pull lost by max_speed, so the top end takes effort
@export var brake_force: float = 22.0
@export var max_reverse_speed: float = 14.0   # ~36% of max_speed (08 target 35-40%)
@export var reverse_acceleration: float = 18.0
@export var reverse_engage_speed: float = 10.0
@export var drag: float = 0.08
@export var stop_speed_threshold: float = 1.0   # Grounded coasting below this (no throttle/brake) snaps to a true stop — drag is multiplicative so it only asymptotes toward 0; without this the car coasts forever at a minute speed

@export var steering_speed: float = 3.5
@export var high_speed_steering_dampen: float = 0.45
@export var lateral_grip: float = 26.0          # Hardest cornering the tyres hold (m/s²). Turning radius = speed² / this
@export var drift_lateral_grip: float = 72.0    # Same limit at full slide: a drift takes corners that gripping can't
@export var corner_drag: float = 6.0            # Speed scrubbed per second when cornering at the grip limit (m/s²)

@export var barrier_align_rate: float = 12.0    # How fast a barrier turns the nose along itself (rad/s)
@export var barrier_glance_deg: float = 55.0    # Hits steeper than this are a crash, not a glance

@export var jump_force: float = 12.0
@export var jump_max_rise: float = 14.0         # Most upward speed a jump can leave the road with, ramp included
@export var scrape_wall_dot_max: float = 0.5   # a slide contact with |normal·up| above this is the floor/ceiling under us, not a wall scrape
@export var scrape_min_speed: float = 5.0      # minimum slide speed ALONG a wall to count as a scrape (drives friction sparks)
@export var air_control_strength: float = 0.6
@export var air_lateral_accel: float = 10.0     # Most the flight path can be bent by steering (m/s²)
@export var air_drag: float = 0.01              # The throttle can't make up for drag in the air, so it is far lower than on the ground
@export var gravity_force: float = 18.0

# Boost: a charge (0..1) that ONLY stunts refill. It charges inside the vehicle's own nodes, never from
# ScoreSystem, because the ghost has no ScoreSystem and would drift off its recording.
@export var boost_force: float = 14.0            # Extra push while boosting (m/s²)
@export var boost_max_speed: float = 52.0        # Boost stops pushing here (187 km/h)
@export var boost_drain: float = 0.4             # Charge used per second (a full charge lasts 2.5 s)
@export var boost_min_charge: float = 0.1        # Needed to start a boost
@export var boost_decay_rate: float = 4.0        # How fast speed above max_speed bleeds off on the ground (m/s²)
@export var boost_start_charge: float = 0.0
@export var boost_per_trick_360: float = 0.35    # Clean trick landing, per full turn
@export var boost_per_drift_second: float = 0.25
@export var boost_per_loop: float = 0.6         # Going upside down on a loop or ceiling
@export var boost_loop_cooldown: float = 2.0
@export var boost_repeat_factor: float = 0.5     # Each repeat of the same move in a row earns this much of the last

# Landings are judged by how the CAR comes down, not by the angle it falls at.
@export var landing_flat_dot: float = 0.9          # wheels this square to the surface (or level) = no speed lost
@export var landing_tilt_penalty: float = 0.9      # speed lost beyond that, times how far off
@export var hard_landing_speed: float = 24.0       # falling faster than this costs speed even on the wheels (a ~16 m drop)
@export var hard_landing_loss: float = 0.02        # fraction of speed lost per m/s beyond it
@export var clean_landing_min_dot: float = 0.97    # wheels this square = a "perfect landing"
@export var clean_landing_min_impact: float = 14.0 # ...from a real drop. A jump on flat ground lands at 12

# Flow: high-speed driving is the GDD's primary flow trigger (02_GDD.md)
@export var flow_speed_threshold_ratio: float = 0.55   # Fraction of max_speed above which flow accumulates
@export var flow_per_second_at_speed: float = 0.6    # Flow gained per second while driving fast on the ground
@export var settle_speed: float = 6.0                # How fast a grounded car sinks onto the road when nothing touches it (m/s)
@export var max_road_angle_deg: float = 65.0          # Landing on anything steeper counts as hitting a wall. Godot's 45 stopped the car dead when it jumped into a loop
@export var flow_speed_cap: float = 1.0              # Speed alone can only build Flow up to here; beyond it takes moves

# Drift: BRAKE-TO-DRIFT — hold brake while steering hard (above the thresholds below) to slide
# instead of slowing. No dedicated drift button; brake + a committed turn at speed initiates it.
# Preserves speed (brake scrub is suppressed while drifting), charges flow.
@export var drift_max_slip_deg: float = 48.0     # How far the nose hangs out from the direction of travel at full lock
@export var drift_kick_rate: float = 11.0        # How fast the nose swings to that angle, and across to the other side (1/s)
@export var drift_turn_max: float = 2.9          # Fastest the path can bend at low speed (rad/s); above that drift_lateral_grip limits it
@export var drift_exit_rate: float = 20.0        # How fast travel catches up with the nose on release (1/s): the car shoots off where it points
@export var drift_exit_turn_max: float = 4.0     # The most that catching up can bend the path (rad/s), so tapping the brake can't out-turn holding a slide
@export var drift_end_slip_deg: float = 10.0     # With the brake still held, the slide lasts until the nose is this straight, so switching sides is one move
@export var drift_min_speed: float = 8.0         # Minimum forward speed required to enter drift
@export var drift_flow_per_second: float = 1.3   # Flow per second while actively drifting with steering input
@export var drift_brake_threshold: float = 0.5   # Brake input above this (with steer) initiates brake-to-drift
@export var drift_steer_threshold: float = 0.3   # |steer| above this (with brake) initiates brake-to-drift

# Air tricks (010): while AIRBORNE, hold the air-trick key (E / RB) + a direction to rotate —
# barrel roll (steer), flip (accelerate), spin (no direction). E is air-only, so it never misfires
# the way brake did. Rotation is orientation-only (momentum preserved, Pillar 1); land upright to score.
@export var air_trick_rate: float = 360.0          # deg/sec for roll & spin
@export var air_trick_flip_rate: float = 330.0     # deg/sec for flips — just enough to complete one in a jump off flat ground
@export var air_trick_min_degrees: float = 270.0   # min accumulated rotation for a landing to count as a trick
@export var air_trick_clean_dot: float = 0.8       # car-up · surface-normal at landing >= this = clean (landed upright / wheels-down)
@export var air_trick_facing_dot: float = 0.5      # car-forward · travel at landing >= this = front-first; below = landed facing the wrong way (the car has a fixed front) = a crash
@export var air_trick_input_threshold: float = 0.3 # |steer| / accelerate above this selects roll / flip (else spin)
@export var trick_flow_per_360: float = 0.6        # Flow on a clean trick landing, per full 360°
@export var air_trick_min_airtime: float = 0.12    # Min continuous airtime before a trick can engage — blocks accidental spins on tiny hops / brief airborne moments while braking
# Botched-orientation landing after a trick = landing on the roof/side = a CRASH (it's a car). The
# car still auto-rights (Pillar 5: costs momentum, not progress), but bleeds speed + flow scaled by
# how far from upright it came down. Only evaluated when a trick happened (else slope landings would
# false-trigger). 0 disables.
@export var trick_level_time: float = 0.15        # a held trick lets go this long before touchdown and levels the car (saves small errors, not big ones)
@export var trick_crash_speed_penalty: float = 0.6 # Fraction of speed lost on a full roof landing (scales with how inverted)
@export var trick_crash_flow_penalty: float = 1.0  # Flow lost on a full roof landing (scales with how inverted)

# Airborne pitch: outside tricks the car flies nearly flat, with the nose only hinting at the flight path
# (following it fully made every drop a nosedive).
# Orientation-only (step 3 reprojects velocity onto the new basis, so momentum is untouched).
@export var air_pitch_enabled: bool = true
@export var air_pitch_rate: float = 6.0        # how fast the nose eases toward the velocity direction (slerp/sec)
@export var air_pitch_max_deg: float = 8.0     # most the nose tips up or down
@export var air_pitch_min_speed: float = 3.0   # below this airborne speed, don't reorient (direction ill-defined)
@export var air_pitch_min_airtime: float = 0.2 # only pitch after this much CONTINUOUS airtime — brief surface bumps (banked spirals/loops) keep their orientation so surface re-attach isn't disturbed
@export var air_recover_rate: float = 8.0      # how fast a RELEASED trick eases (slerp/sec) to upright + facing-travel in the air — smooth, no backward snap
@export var trick_rate_ramp: float = 9.0       # how fast trick rotation eases in / cross-fades when the axis switches (spin<->flip), so transitions aren't jarring

var _is_grounded: bool = false
var _scrape_active: bool = false
var _scrape_point: Vector3 = Vector3.ZERO
var _scrape_normal: Vector3 = Vector3.ZERO
var _scrape_tangent: Vector3 = Vector3.ZERO   # unit direction of sliding along the scraped wall
var _scrape_speed: float = 0.0
var _last_landing_pitch: float = 0.0       # nose elevation (rad) of the car at the instant it last touched down — read by VehicleVisuals to ease the dive→flat landing settle (negative = nose-down)
var _boost_active: bool = false
var _boost_charge: float = 0.0
var _boost_last_move: String = ""
var _boost_repeat: float = 1.0
var _boost_loop_timer: float = 0.0
var _trick_name: String = ""
var _current_speed: float = 0.0
var _signed_forward_speed: float = 0.0
var _last_steer: float = 0.0
var _was_grounded_last_frame: bool = false
var _is_drifting: bool = false
var _drift_exiting: bool = false           # released, travel still catching up with the nose
var _drift_vel_xz: Vector2 = Vector2.ZERO  # Jolt auto-realigns velocity to facing between frames; this stores intended drift direction
var _trick_active: bool = false            # an air trick is rotating this frame
var _trick_rotation_accum: float = 0.0     # degrees rotated since leaving the ground (reset on landing)
var _trick_rate_cur: float = 0.0           # ramped current trick rotation rate (eases in; resets on axis switch → smooth spin<->flip cross-fade)
var _trick_axis_prev: Vector3 = Vector3.ZERO
var _airborne_time: float = 0.0            # continuous seconds airborne — gates air-trick engagement

@onready var _vehicle_controller: VehicleController = $VehicleController
@onready var gravity_system: GravitySystem = $GravitySystem
@onready var _wall_riding: WallRiding = get_node_or_null("WallRiding")
@onready var _flow_system: FlowSystem = get_node_or_null("FlowSystem")

func _ready() -> void:
	up_direction = Vector3.UP
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(max_road_angle_deg)
	reset_boost()
	if gravity_system:
		gravity_system.on_state_changed.connect(_on_attachment_changed)



# Called by VehicleController every physics frame.
func apply_intent(intent: MovementIntent) -> void:
	var delta := get_physics_process_delta_time()
	_last_steer = intent.steer
	var incoming_velocity := velocity  # pre-update velocity; landing impact/angle read from this
	var incoming_basis_y := global_transform.basis.y  # car-up BEFORE this frame's gravity re-align — air-trick landing reads this
	var incoming_forward := -global_transform.basis.z  # car-FORWARD before re-align — air-trick landing reads facing (front-first vs rear-first) from this


	# 1. Update Gravity System
	if gravity_system:
		gravity_system.update_system(delta)
		_is_grounded = gravity_system.get_state() != GravitySystem.AttachmentState.AIRBORNE
	else:
		_is_grounded = is_on_floor()

	# Air-trick state — AIRBORNE only; brake = modifier, direction picks the axis (reuses idle
	# airborne inputs, no new keybind). Computed before step 2 so the gravity up-align can be
	# suspended while a trick rotates (otherwise it snaps the car upright every frame, killing it).
	if _is_grounded:
		_airborne_time = 0.0
	else:
		_airborne_time += delta
	var _trick_axis := Vector3.ZERO
	var _trick_dir := 1.0
	var _trick_rate := air_trick_rate
	_trick_active = false
	if not _is_grounded and _airborne_time >= air_trick_min_airtime and intent.air_trick and not _about_to_land():
		if absf(intent.steer) > air_trick_input_threshold:
			_trick_axis = Vector3.FORWARD          # barrel roll around the forward axis
			_trick_dir = signf(intent.steer)
			_trick_name = "roll"
		elif intent.accelerate > air_trick_input_threshold:
			_trick_axis = Vector3.RIGHT            # flip around the lateral axis
			_trick_rate = air_trick_flip_rate
			_trick_name = "flip"
		else:
			_trick_axis = Vector3.UP               # spin around the up axis
			_trick_name = "spin"
		_trick_active = true

	# Ease the trick rotation rate in, and RESET it when the axis switches, so starting a trick and
	# changing spin<->flip cross-fades the rotation up to speed instead of snapping the plane to full rate.
	if _trick_active:
		if not _trick_axis.is_equal_approx(_trick_axis_prev):
			_trick_rate_cur = 0.0
		_trick_rate_cur = lerpf(_trick_rate_cur, _trick_rate, clampf(delta * trick_rate_ramp, 0.0, 1.0))
		_trick_axis_prev = _trick_axis
	else:
		_trick_rate_cur = 0.0
		_trick_axis_prev = Vector3.ZERO

	# 2. Align vehicle orientation to gravity
	var gravity_vec := Vector3(0, -gravity_force, 0)
	var gravity_up := Vector3.UP
	
	if gravity_system:
		gravity_vec = gravity_system.get_gravity_vector()
		gravity_up = -gravity_vec.normalized()
		
		var current_up := global_transform.basis.y
		# Suspend the up-align while a trick is rotating so the player's rotation holds. It resumes the
		# moment the trick ends / the car lands. On a grounded TRICK RECOVERY (just landed from a trick)
		# we fully re-seat the car: upright AND facing its DIRECTION OF TRAVEL — so a tumbled (flip) or
		# spun-around (spin) car recovers to a drivable forward heading. The car has a fixed front, so
		# landing inverted/backward is judged a CRASH in step 10 (momentum cost), but control recovers
		# (Pillar a 5). This grounded recovery also covers SPINS, where up is unchanged so the plain
		# up-align below would skip and leave the car stuck facing backward (janky reverse). Surface-
		# following (loops) never accrues trick rotation, so it keeps the -basis.z heading exactly as before.
		var ground_recover := _is_grounded and _trick_rotation_accum > 0.0
		if not _trick_active:
			if _is_grounded:
				if ground_recover or not current_up.is_equal_approx(gravity_up):
					var forward_ref := -global_transform.basis.z
					if ground_recover:
						var travel := velocity - gravity_up * velocity.dot(gravity_up)
						if travel.length() > 1.0:
							forward_ref = travel.normalized()
					var right_ref := forward_ref.cross(gravity_up)
					if right_ref.length_squared() < 0.001:
						right_ref = global_transform.basis.x
					right_ref = right_ref.normalized()
					var true_forward := gravity_up.cross(right_ref).normalized()
					global_transform.basis = Basis(right_ref, gravity_up, -true_forward)
			else:
				# Airborne, not mid-trick. Sustained real airtime (no trick) → pitch the nose to follow the
				# velocity ARC. Otherwise — brief surface bumps (banked spirals/loops), low speed, or
				# recovering from a trick — keep the prior behavior of leveling to gravity-up so surface
				# re-attachment is undisturbed (dropping this stalled the climbing-spiral probe).
				var recovering := _trick_rotation_accum > 0.0
				if velocity.length() > air_pitch_min_speed and (recovering or (air_pitch_enabled and _airborne_time >= air_pitch_min_airtime)):
					# Slerp toward a velocity-aligned orientation. RECOVERING from a trick → heading = TRAVEL
					# (eases a released flip/spin to upright + facing-forward, no backward snap); otherwise
					# keep the current heading and just pitch to the arc. Orientation-only: step 3 reprojects
					# velocity onto this basis, so momentum is preserved.
					var flat_fwd := (velocity - gravity_up * velocity.dot(gravity_up)) if recovering else -global_transform.basis.z
					if not recovering:
						flat_fwd.y = 0.0
					if flat_fwd.length() < 0.05:
						flat_fwd = Vector3(velocity.x, 0.0, velocity.z)
					if flat_fwd.length() > 0.05:
						flat_fwd = flat_fwd.normalized()
						var horiz := Vector2(velocity.x, velocity.z).length()
						var pitch := clampf(atan2(velocity.y, maxf(horiz, 0.01)),
							-deg_to_rad(air_pitch_max_deg), deg_to_rad(air_pitch_max_deg))
						var p_right := flat_fwd.cross(Vector3.UP).normalized()
						var des_fwd := flat_fwd.rotated(p_right, pitch)
						var des_up := p_right.cross(des_fwd).normalized()
						var des_q := Basis(p_right, des_up, -des_fwd).get_rotation_quaternion()
						var cur_q := global_transform.basis.get_rotation_quaternion()
						var rate := air_recover_rate if recovering else air_pitch_rate
						global_transform.basis = Basis(cur_q.slerp(des_q, clampf(delta * rate, 0.0, 1.0)))
				elif not current_up.is_equal_approx(gravity_up):
					var forward_ref := -global_transform.basis.z
					var right_ref := forward_ref.cross(gravity_up)
					if right_ref.length_squared() < 0.001:
						right_ref = global_transform.basis.x
					right_ref = right_ref.normalized()
					var true_forward := gravity_up.cross(right_ref).normalized()
					global_transform.basis = Basis(right_ref, gravity_up, -true_forward)
			
	up_direction = gravity_up
	var forward := -transform.basis.z

	# Determine drift state — brake-to-drift: braking while steering hard at speed slides instead of
	# slowing. intent.drift (programmatic/explicit) also forces it. Grounded, off-wall, above min speed.
	var was_drifting := _is_drifting
	var _drift_on_wall := false
	if gravity_system:
		var _dcs := gravity_system.get_state()
		_drift_on_wall = (_dcs == GravitySystem.AttachmentState.WALL_LEFT
				or _dcs == GravitySystem.AttachmentState.WALL_RIGHT)
	var _drift_input := intent.drift or (intent.brake > drift_brake_threshold
			and (absf(intent.steer) > drift_steer_threshold or (was_drifting and absf(_drift_slip(forward)) > deg_to_rad(drift_end_slip_deg))))
	# Gate on SIGNED forward speed (velocity.dot(forward)), not unsigned velocity.length(): with
	# brake-to-drift, holding brake+steer to reverse-and-turn would trip drift once reverse speed
	# passed drift_min_speed, and the step-6 grip flipped the backward velocity toward facing
	# -> reverse/forward oscillation. Drift is a forward-motion move only.
	_is_drifting = _drift_input and _is_grounded and not _drift_on_wall and velocity.dot(forward) >= drift_min_speed
	if _is_drifting and not was_drifting:
		if not _drift_exiting:
			_drift_vel_xz = Vector2(velocity.x, velocity.z)  # Capture world-space direction at drift entry
		drift_started.emit()
	elif not _is_drifting and was_drifting:
		drift_ended.emit()
	# A drift jumped out of lands still sideways: slide out of it too, or the grounded rebuild below eats a third of the speed.
	var landed_sideways := false
	if not _was_grounded_last_frame and _is_grounded and not _is_drifting and _trick_rotation_accum <= 0.0 and velocity.dot(forward) >= drift_min_speed:
		_drift_vel_xz = Vector2(velocity.x, velocity.z)
		landed_sideways = absf(_drift_slip(forward)) > 0.1
	_drift_exiting = (not _is_drifting and (was_drifting or _drift_exiting or landed_sideways) and _is_grounded and not _drift_on_wall
			and absf(_drift_slip(forward)) > 0.01)
	var sliding := _is_drifting or _drift_exiting

	if gravity_system:
		var current_state := gravity_system.get_state()
		var on_wall := (current_state == GravitySystem.AttachmentState.WALL_LEFT or
						current_state == GravitySystem.AttachmentState.WALL_RIGHT)

		if on_wall:
			# Project velocity onto wall plane to prevent move_and_slide()
			# from destroying momentum while orientation lerp is still in progress
			var wall_normal := gravity_system.get_surface_normal()
			velocity = velocity - wall_normal * velocity.dot(wall_normal)
			
			var projected_forward := forward - wall_normal * forward.dot(wall_normal)
			if projected_forward.length_squared() > 0.001:
				forward = projected_forward.normalized()
			else:
				# Degenerate case: vehicle is head-on to wall
				# forward is parallel to wall normal — projection collapses to zero
				# Use world up projected onto wall plane as the climb direction instead
				var world_up := Vector3.UP
				var up_on_wall := world_up - wall_normal * world_up.dot(wall_normal)
				if up_on_wall.length_squared() > 0.001:
					forward = up_on_wall.normalized()
				else:
					forward = global_transform.basis.x  # absolute last resort

	# 3. Velocity projections
	var signed_forward_speed := velocity.dot(forward)
	var local_right_vel := velocity.dot(transform.basis.x)
	var local_up_vel := velocity.dot(transform.basis.y)

	# 4. Acceleration, braking, reverse, and drag
	if _is_grounded:
		# Accelerate only up to max_speed and never overshoot it; the decay below only bleeds off boost overspeed.
		if intent.accelerate > 0.0 and signed_forward_speed < max_speed:
			var pull := acceleration * (1.0 - acceleration_fade * clampf(signed_forward_speed / max_speed, 0.0, 1.0))
			signed_forward_speed = minf(signed_forward_speed + pull * intent.accelerate * delta, max_speed)

		if intent.brake > 0.0 and not _is_drifting:
			# While drifting, brake is the drift trigger — not a decelerator. Suppressing the scrub
			# here is what lets brake-to-drift preserve momentum (Pillar 1).
			if signed_forward_speed > reverse_engage_speed:
				# Forward braking (above the reverse-engage threshold)
				signed_forward_speed -= brake_force * intent.brake * delta
				signed_forward_speed = maxf(signed_forward_speed, 0.0)
			elif intent.accelerate == 0.0:
				# Brake-to-reverse: at/below the engage threshold, holding brake decelerates through
				# zero and builds reverse down to -max_reverse_speed (the cap clamps it). The old
				# "reverse braking" middle branch was dead (cap < engage) and stalled reverse at the
				# engage speed; removing it lets reverse actually reach max_reverse_speed. W cancels.
				signed_forward_speed -= reverse_acceleration * intent.brake * delta

	if absf(signed_forward_speed) > 0.0:
		var drag_factor := maxf(1.0 - (drag if _is_grounded else air_drag) * delta, 0.0)
		signed_forward_speed *= drag_factor

	# Stiction: drag is multiplicative so it only ASYMPTOTES toward zero — the car would coast forever
	# at a minute speed and never truly stop. When grounded and purely coasting (no throttle, no brake,
	# not drifting), snap a sub-threshold crawl to a real stop.
	if _is_grounded and not _is_drifting and intent.accelerate == 0.0 and intent.brake == 0.0 and absf(signed_forward_speed) < stop_speed_threshold:
		signed_forward_speed = 0.0

	if gravity_system and _is_grounded and gravity_system.get_state() != GravitySystem.AttachmentState.GROUNDED:
		signed_forward_speed *= maxf(0.0, 1.0 - gravity_system.wall_grip_decay * delta)

	if not _boost_active and _is_grounded:
		if signed_forward_speed > max_speed:
			# Decay overspeed (from a boost kick) smoothly toward max_speed instead of snapping
			signed_forward_speed = maxf(max_speed, signed_forward_speed - boost_decay_rate * delta)
		elif signed_forward_speed < -max_reverse_speed:
			signed_forward_speed = -max_reverse_speed

	# 5. Rebuild velocity vector
	if _is_grounded:
		if gravity_system and (
			gravity_system.get_state() == GravitySystem.AttachmentState.WALL_LEFT
			or gravity_system.get_state() == GravitySystem.AttachmentState.WALL_RIGHT
		):
			var lateral := velocity - forward * velocity.dot(forward)
			velocity = forward * signed_forward_speed + lateral
		elif sliding:
			# Jolt's CharacterVirtual auto-runs a physics step between frames that re-aligns
			# velocity to the car's facing, defeating lateral drift. Restore from _drift_vel_xz
			# (saved after step 6 last frame) to get back the intended world-space drift direction.
			velocity.x = _drift_vel_xz.x
			velocity.z = _drift_vel_xz.y
			velocity = velocity.slide(transform.basis.y)   # or a landing's fall speed would turn into road speed
			var spd := velocity.length()
			if spd > max_speed:
				velocity = velocity * (maxf(max_speed, spd - boost_decay_rate * delta) / spd)
		else:
			velocity = forward * signed_forward_speed
	else:
		# Air trick: leave world-space velocity untouched (orientation-only). Rebuilding from the
		# tumbling basis + the clamped signed_forward_speed shrinks velocity whenever forward
		# anti-aligns with travel (flips/spins) — that corrupted momentum and spiked the FOV.
		if not _trick_active:
			velocity = forward * signed_forward_speed + transform.basis.y * local_up_vel + transform.basis.x * local_right_vel

	# 6. Steering
	if _is_grounded:
		var speed_ratio := clampf(absf(signed_forward_speed) / max_speed, 0.0, 1.0) if max_speed > 0.0 else 0.0
		var low_speed_dampen := clampf(speed_ratio * 3.0, 0.0, 1.0)
		var high_speed_dampen := lerpf(1.0, high_speed_steering_dampen, speed_ratio)
		var dampen_factor := low_speed_dampen * high_speed_dampen
		var reverse_factor := -1.0 if signed_forward_speed < 0.0 else 1.0
		var on_wall := gravity_system != null and (gravity_system.get_state() == GravitySystem.AttachmentState.WALL_LEFT
				or gravity_system.get_state() == GravitySystem.AttachmentState.WALL_RIGHT)
		if not on_wall and not sliding:   # on a wall, steering moves the car up and down it instead (WallRiding.update_wall)
			# The tyres only hold so much: the faster the car goes, the wider it turns.
			var pace := maxf(absf(signed_forward_speed), 0.1)
			var yaw_rate := clampf(intent.steer * steering_speed * dampen_factor, -lateral_grip / pace, lateral_grip / pace)
			rotate_object_local(Vector3.UP, yaw_rate * reverse_factor * delta)
			var load_used := absf(yaw_rate) * pace / lateral_grip
			signed_forward_speed = move_toward(signed_forward_speed, 0.0, corner_drag * load_used * load_used * delta)

		forward = -transform.basis.z
		if on_wall:
			pass
		elif sliding:
			# The nose and the path turn separately: the nose swings straight to its slide angle, and the
			# further out it hangs the harder the path bends. Turning costs no speed.
			var spd := velocity.length()
			var slip := _drift_slip(forward)
			if _is_drifting:
				var new_slip := lerpf(slip, clampf(intent.steer, -1.0, 1.0) * deg_to_rad(drift_max_slip_deg), minf(drift_kick_rate * delta, 1.0))
				var bend := minf(drift_lateral_grip / maxf(spd, 0.1), drift_turn_max) * clampf(new_slip / deg_to_rad(drift_max_slip_deg), -1.0, 1.0)
				rotate_object_local(Vector3.UP, new_slip - slip + bend * delta)
				slip = new_slip
			else:
				rotate_object_local(Vector3.UP, intent.steer * minf(steering_speed * dampen_factor, lateral_grip / maxf(spd, 0.1)) * delta)
				slip = move_toward(slip, 0.0, minf(absf(slip) * drift_exit_rate, drift_exit_turn_max) * delta)
			forward = -transform.basis.z
			velocity = forward.rotated(transform.basis.y.normalized(), -slip) * spd
			# Save XZ — restored next frame in step 5 to override Jolt's auto re-alignment
			_drift_vel_xz = Vector2(velocity.x, velocity.z)
		else:
			velocity = forward * signed_forward_speed
	elif _trick_active:
		# Air trick: rotate ORIENTATION ONLY around the trick axis. Do NOT rebuild velocity from the
		# rotated basis — the car spins/flips but keeps flying the same way (momentum preserved, Pillar 1).
		rotate_object_local(_trick_axis, _trick_dir * deg_to_rad(_trick_rate_cur) * delta)
		_trick_rotation_accum += _trick_rate_cur * delta
	elif intent.steer != 0.0:
		var speed_ratio := clampf(absf(signed_forward_speed) / max_speed, 0.0, 1.0) if max_speed > 0.0 else 0.0
		var dampen_factor := lerpf(1.0, high_speed_steering_dampen, speed_ratio)
		var air_yaw_max := air_lateral_accel / maxf(absf(signed_forward_speed), 0.1)
		rotate_object_local(Vector3.UP, clampf(intent.steer * steering_speed * dampen_factor * air_control_strength, -air_yaw_max, air_yaw_max) * delta)
		forward = -transform.basis.z
		velocity = forward * signed_forward_speed + transform.basis.y * local_up_vel + transform.basis.x * local_right_vel

	# 7. Jump
	if intent.jump and _wall_riding and _wall_riding.is_wall_riding():
		_wall_riding.try_wall_detach(intent.steer, intent.accelerate, intent.brake)   # jumping off a wall is a wall jump
		_is_grounded = false
		intent.jump = false
		_vehicle_controller.consume_jump()
	elif intent.jump and _is_grounded:
		velocity += transform.basis.y * jump_force
		if transform.basis.y.y > 0.7:
			velocity.y = minf(velocity.y, maxf(jump_max_rise, velocity.y - jump_force))   # a ramp's lift and the jump don't fully stack
		jumped.emit(transform.basis.y)
		if gravity_system:
			gravity_system.force_airborne()
		_is_grounded = false
		intent.jump = false
		_vehicle_controller.consume_jump()

	# 8. Boost — only on the ground or in the air. While attached to a wall/ceiling the
	# forward axis points up the surface, so boosting there flings the launch unpredictably
	# high; disabling it keeps wall jump-offs consistent.
	var boost_allowed := true
	if gravity_system:
		var bstate := gravity_system.get_state()
		boost_allowed = (bstate == GravitySystem.AttachmentState.GROUNDED
				or bstate == GravitySystem.AttachmentState.AIRBORNE)

	_boost_active = (intent.boost and boost_allowed and signed_forward_speed >= 0.0
			and _boost_charge > (0.0 if _boost_active else boost_min_charge))
	if _boost_active:
		_boost_charge = maxf(_boost_charge - boost_drain * delta, 0.0)
		var along := velocity.dot(forward)
		if along < boost_max_speed and not _trick_active:
			velocity += forward * minf(boost_force * delta, boost_max_speed - along)
			if sliding:
				_drift_vel_xz = Vector2(velocity.x, velocity.z)
	_boost_loop_timer = maxf(_boost_loop_timer - delta, 0.0)

	# 8.5. Sustained wall-riding update — explicit call guarantees it runs after velocity rebuild
	if _wall_riding:
		_wall_riding.update_wall(delta, intent.steer)

	# 9. Wall attach / detach / save
	if intent.wall_attach:
		if _wall_riding and _wall_riding.is_wall_riding():
			_wall_riding.try_wall_detach(intent.steer, intent.accelerate, intent.brake)
			_vehicle_controller.consume_wall_attach()
		elif _wall_riding:
			# Ride a glancing wall; if none, try a SAVE — deflect off a wall you're heading into.
			if _wall_riding._try_attach_to_wall():
				_vehicle_controller.consume_wall_attach()
			elif _wall_riding._try_wall_save(intent.steer):
				_vehicle_controller.consume_wall_attach()
		intent.wall_attach = false

	if _trick_active:
		# The forward axis tumbles mid-trick, so its projection is meaningless. Use HORIZONTAL travel
		# speed (perpendicular to gravity), NOT velocity.length(): the full magnitude grows with the
		# fall, which made get_speed() spike and the camera FOV lurch during tricks. Horizontal travel
		# speed is ~constant (momentum is preserved), so the FOV stays calm.
		var trick_horiz := velocity - gravity_up * velocity.dot(gravity_up)
		_signed_forward_speed = trick_horiz.length()
		_current_speed = _signed_forward_speed
	else:
		_signed_forward_speed = velocity.dot(forward)
		_current_speed = absf(_signed_forward_speed)

	# Speed-based flow accumulation (GDD primary trigger) — grounded high-speed driving feeds flow
	if _is_grounded and is_instance_valid(_flow_system) and max_speed > 0.0:
		if _current_speed >= max_speed * flow_speed_threshold_ratio and _flow_system.get_value() < flow_speed_cap:
			_flow_system.increase(flow_per_second_at_speed * delta, "high_speed")

	# Drift flow — reward active drifting with steering input
	if _is_drifting and absf(intent.steer) > 0.1:
		earn_boost(boost_per_drift_second * delta)
		if is_instance_valid(_flow_system):
			_flow_system.increase(drift_flow_per_second * delta, "drift")

	# 10. Landing impact detection — read from the incoming (pre-rebuild) velocity, since the
	# grounded velocity rebuild above has already flattened this frame's fall component. Reading
	# the post-rebuild velocity here gave impact_velocity ~0 (camera dip never fired) and a
	# landing_dot ~0 (steep landings were never penalized — every landing felt identical).
	if not _was_grounded_last_frame and _is_grounded:
		var impact_velocity := absf(incoming_velocity.dot(gravity_up))
		# Nose elevation of the pre-snap forward vs the surface — VehicleVisuals eases this to flat so a
		# nosedive settles instead of teleporting level. Negative = nose-down. Set before the signal.
		_last_landing_pitch = asin(clampf(incoming_forward.dot(gravity_up), -1.0, 1.0))
		landed.emit(impact_velocity)

		var surface_normal := gravity_up
		var is_wall := false
		if gravity_system:
			surface_normal = gravity_system.get_surface_normal()
			var state := gravity_system.get_state()
			is_wall = (state == GravitySystem.AttachmentState.WALL_LEFT or state == GravitySystem.AttachmentState.WALL_RIGHT)

		# Did it come down on its wheels? Level counts as flat too, so jumping into a loop or an upslope
		# isn't punished. Tricks are judged below instead.
		if not is_wall and surface_normal != Vector3.ZERO:
			var fall_speed := maxf(-incoming_velocity.y, 0.0)
			var flat_dot := maxf(incoming_basis_y.dot(surface_normal), incoming_basis_y.dot(Vector3.UP))
			if flat_dot >= clean_landing_min_dot and fall_speed >= clean_landing_min_impact and fall_speed <= hard_landing_speed:
				clean_landing.emit(impact_velocity)
			var loss := maxf(fall_speed - hard_landing_speed, 0.0) * hard_landing_loss
			if flat_dot < landing_flat_dot and _trick_rotation_accum <= 0.0:
				loss += (1.0 - flat_dot) * landing_tilt_penalty
			velocity *= 1.0 - clampf(loss, 0.0, 0.8)
			_current_speed = velocity.length()

		# Air-trick landing. A trick rotates orientation freely, so the car comes down on its WHEELS (clean) or its
		# ROOF/side (a crash) — it's a car, inverted landings aren't a free reset. Only evaluated when
		# a trick happened (else an upright landing on a slope would false-trigger). orient_dot: 1 =
		# wheels-down, 0 = on its side, <0 = on the roof.
		if _trick_rotation_accum > 0.0 and not is_wall and surface_normal != Vector3.ZERO:
			var orient_dot := incoming_basis_y.dot(surface_normal)        # 1 wheels-down, <0 roof
			# Facing: was the car's REAL front (pre-recovery) pointing along travel? The car has a
			# fixed front — a half-spin that lands you rear-first is NOT a clean drive-away.
			var facing_dot := 1.0                                         # 1 front-first, <0 rear-first
			var travel_flat := incoming_velocity - surface_normal * incoming_velocity.dot(surface_normal)
			if travel_flat.length() > 1.0:
				facing_dot = incoming_forward.dot(travel_flat.normalized())
			# Clean needs BOTH wheels-down and front-first (and a full enough rotation).
			if orient_dot >= air_trick_clean_dot and facing_dot >= air_trick_facing_dot and _trick_rotation_accum >= air_trick_min_degrees:
				trick_landed.emit(_trick_rotation_accum, true)
				earn_boost_move(boost_per_trick_360 * _trick_rotation_accum / 360.0, _trick_name)
				if is_instance_valid(_flow_system):
					_flow_system.increase(trick_flow_per_360 * (_trick_rotation_accum / 360.0), "air_trick")
			else:
				# Landed on the roof/side OR facing the wrong way = CRASH: bleed momentum + Flow by the
				# WORSE of the two errors. step-2 still recovers a drivable forward heading so you keep
				# going (Pillar 5: failure costs momentum, not progress). No trick reward.
				var orient_sev := clampf((air_trick_clean_dot - orient_dot) / (air_trick_clean_dot + 1.0), 0.0, 1.0)
				var facing_sev := clampf((air_trick_facing_dot - facing_dot) / (air_trick_facing_dot + 1.0), 0.0, 1.0)
				var severity := maxf(orient_sev, facing_sev)
				if severity > 0.0:
					velocity *= (1.0 - trick_crash_speed_penalty * severity)
					_current_speed = velocity.length()
					if is_instance_valid(_flow_system):
						_flow_system.decrease(trick_crash_flow_penalty * severity, "bad_landing")
					trick_landed.emit(_trick_rotation_accum, false)
		_trick_rotation_accum = 0.0

	# 11. move_and_slide()
	var velocity_in := velocity
	move_and_slide()
	_glance_off_barriers(velocity_in, delta)

	# 11a. GravitySystem's down-ray attaches from up to ray_length away, and the grounded rebuild removes
	# the fall speed, so a soft landing would leave the car floating. Ease it onto the surface; velocity is untouched.
	if gravity_system and _is_grounded and get_slide_collision_count() == 0:
		var follow_state := gravity_system.get_state()
		if follow_state == GravitySystem.AttachmentState.GROUNDED or follow_state == GravitySystem.AttachmentState.INVERTED:
			move_and_collide(-gravity_system.get_surface_normal() * settle_speed * delta)

	# 11b. Friction-spark contact — record the strongest wall-scrape from this frame's slide
	# collisions so WallVFX can spark at the real contact point along the slide direction.
	_update_scrape_contact()

	# 12. Gravity accumulation — after move_and_slide so this frame's landing impact_velocity is
	# not inflated. GravitySystem composes the applied gravity (Seam 2): pure into-surface while
	# attached (H4-clean), world gravity airborne. VehiclePhysics just applies it, so Phase 2's
	# tangent gravity needs no change here.
	if gravity_system:
		velocity += gravity_system.get_applied_gravity() * delta
	else:
		velocity += gravity_vec * delta

	_was_grounded_last_frame = _is_grounded


# Slide along a barrier and turn with it, losing only the speed that went into it. move_and_slide() alone
# stops the car dead when it touches two segments of a curved barrier in one frame, and the grounded
# rebuild points it back into the wall every frame, which grinds away the rest.
func _glance_off_barriers(velocity_in: Vector3, delta: float) -> void:
	if not _is_grounded or (_wall_riding and _wall_riding.is_wall_riding()):
		return
	var up := transform.basis.y
	var barriers: Array[Vector3] = []
	for i in range(get_slide_collision_count()):
		var n := get_slide_collision(i).get_normal()
		if absf(n.dot(up)) <= scrape_wall_dot_max:
			barriers.append(n.slide(up).normalized())
	var travel := velocity_in.slide(up)
	var along := travel
	for _pass in range(2):   # twice, so the order the segments were touched in doesn't matter
		for n in barriers:
			if along.dot(n) < 0.0:
				along = along.slide(n)
	if along == travel or along.length() < travel.length() * cos(deg_to_rad(barrier_glance_deg)):
		return
	velocity = along + up * velocity.dot(up)
	if _is_drifting or _drift_exiting:
		_drift_vel_xz = Vector2(along.x, along.z)
	var nose := -transform.basis.z if velocity_in.dot(transform.basis.z) < 0.0 else transform.basis.z
	for n in barriers:
		if nose.dot(n) < 0.0:
			var turn := nose.signed_angle_to(along, up)
			rotate(up, clampf(turn, -barrier_align_rate * delta, barrier_align_rate * delta))
			break


# Read-only access to current speed — used by DynamicCamera in Task 002.
func get_speed() -> float:
	return _current_speed


# Read-only access to grounded state — used by camera landing dip in Task 002.
func is_grounded() -> bool:
	return _is_grounded


# --- Scrape contact (friction sparks; read by WallVFX) ----------------------
# After move_and_slide, find the strongest WALL-like slide contact (normal roughly perpendicular to
# our up, so the floor/ceiling we drive on is excluded) and record where it is + how fast we are
# sliding ALONG it. WallVFX turns this into friction sparks at the real contact point.
func _update_scrape_contact() -> void:
	_scrape_active = false
	_scrape_speed = 0.0
	var up := transform.basis.y
	var best := 0.0
	for i in range(get_slide_collision_count()):
		var c := get_slide_collision(i)
		var n := c.get_normal()
		if absf(n.dot(up)) > scrape_wall_dot_max:
			continue   # floor / ceiling under us — not a wall scrape
		var tang := velocity - n * velocity.dot(n)   # velocity component along the surface
		var tspeed := tang.length()
		if tspeed > best:
			best = tspeed
			_scrape_point = c.get_position()
			_scrape_normal = n
			_scrape_tangent = tang / maxf(tspeed, 0.001)
			_scrape_speed = tspeed
	_scrape_active = best >= scrape_min_speed


# {active:bool, point:Vector3, normal:Vector3, tangent:Vector3, speed:float}
func get_scrape_contact() -> Dictionary:
	return {
		"active": _scrape_active,
		"point": _scrape_point,
		"normal": _scrape_normal,
		"tangent": _scrape_tangent,
		"speed": _scrape_speed,
	}


func is_boost_active() -> bool:
	return _boost_active


func get_boost_charge() -> float:
	return _boost_charge


# Continuous moves (drift, wall ride) — called every frame they last.
func earn_boost(amount: float) -> void:
	_boost_charge = clampf(_boost_charge + amount, 0.0, 1.0)


# One-off moves. The same move over and over pays less each time, so mixing moves beats spamming one.
func earn_boost_move(amount: float, move: String) -> void:
	_boost_repeat = _boost_repeat * boost_repeat_factor if move == _boost_last_move else 1.0
	_boost_last_move = move
	earn_boost(amount * _boost_repeat)


# RunManager calls this as a run starts, so the player and the ghost begin with the same charge.
func reset_boost() -> void:
	_boost_charge = boost_start_charge
	_boost_active = false
	_boost_last_move = ""
	_boost_repeat = 1.0
	_boost_loop_timer = 0.0


func _on_attachment_changed(state: GravitySystem.AttachmentState) -> void:
	if state == GravitySystem.AttachmentState.INVERTED and _boost_loop_timer <= 0.0:
		_boost_loop_timer = boost_loop_cooldown
		earn_boost_move(boost_per_loop, "loop")


# True when the car, falling as it is now, reaches the surface below within trick_level_time.
func _about_to_land() -> bool:
	var fall := -velocity.y
	if fall <= 0.0:
		return false
	var reach := fall * trick_level_time + gravity_force * trick_level_time * trick_level_time * 0.5 + 1.7
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * reach, collision_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# Read-only access to reverse state — used by debug overlay and camera.
func is_reversing() -> bool:
	return _signed_forward_speed < -0.5


# Reduces current speed by a flat amount — used by WallRiding for wall drag
func apply_speed_decay(amount: float) -> void:
	var forward := -transform.basis.z
	var current := velocity.dot(forward)
	var reduced := maxf(current - amount, 0.0)
	var lateral_comp := velocity.dot(transform.basis.x)
	var surface_normal_comp := velocity.dot(transform.basis.y)
	velocity = forward * reduced + transform.basis.x * lateral_comp + transform.basis.y * surface_normal_comp

func get_steer_input() -> float:
	return _last_steer

func is_drifting() -> bool:
	return _is_drifting


# Angle from the direction of travel to the nose, + = nose out to the left.
func _drift_slip(forward: Vector3) -> float:
	var travel := Vector3(_drift_vel_xz.x, velocity.y, _drift_vel_xz.y).slide(transform.basis.y)
	return travel.signed_angle_to(forward, transform.basis.y) if travel.length_squared() > 0.01 else 0.0

func get_last_landing_pitch() -> float:
	return _last_landing_pitch

func is_tricking() -> bool:
	return _trick_active

func get_trick_rotation() -> float:
	return _trick_rotation_accum

# Direct velocity override — used by wall jump
func set_vehicle_velocity(new_velocity: Vector3) -> void:
	velocity = new_velocity

# Teleports the car after a fall and drops any unfinished drift or air trick — used by RunManager and ghost playback
func respawn_at(xform: Transform3D, new_velocity: Vector3) -> void:
	global_transform = xform
	velocity = new_velocity
	_is_drifting = false
	_drift_exiting = false
	_trick_rotation_accum = 0.0
	if gravity_system:
		gravity_system.force_airborne()

# Returns current velocity vector — used by WallRiding
func get_vehicle_velocity() -> Vector3:
	return velocity
