extends Node3D
class_name NeonCarFX

# ============================================================================
#  NeonCarFX (017) — the car's own lights, wheels and grounding shadow.
# ----------------------------------------------------------------------------
#  Passive visual observer: reads the vehicle, writes nothing to it. Everything is parented to the car mesh,
#  so it follows VehicleVisuals' ground-snap and landing settle. Lights cast no shadows; the two lane rim
#  lights only touch the car (light layer 2). RunManager strips this node from the ghost.
# ============================================================================

@export var mesh_path: NodePath = NodePath("../AE86")
@export var wheel_radius: float = 0.311
@export var max_steer_deg: float = 24.0
@export_group("Lights")
@export var lane_color: Color = Color(0.0, 0.8, 1.0)
@export var ride_color: Color = Color(1.0, 0.03, 0.55)
@export var rim_energy: float = 2.6
@export var fill_energy: float = 1.6
@export var headlight_color: Color = Color(1.0, 0.93, 0.8)
@export var headlight_energy: float = 18.0
@export var headlight_range: float = 48.0
@export var tail_color: Color = Color(1.0, 0.03, 0.02)
@export var tail_energy: float = 2.0
@export var brake_boost: float = 3.0           ## tail light multiplier while losing speed
@export var brake_decel: float = 6.0           ## m/s² of slowing that counts as braking
@export_group("Weather")
@export var rain_amount: int = 1400
@export var spray_amount: int = 260
@export var spray_min_speed: float = 9.0
@export var splash_amount: int = 700            ## raindrops bursting on the road around the car
@export var beam_energy: float = 0.10           ## headlight beams showing in the rain

const CAR_LAYER := 2

var _vehicle: VehiclePhysics
var _gravity: GravitySystem
var _mesh: Node3D
var _rig: Node3D                              # holds everything this node adds to the car mesh
var _hubs: Dictionary = {}
var _rims: Array[OmniLight3D] = []
var _tail_light: OmniLight3D
var _tail_mat: ShaderMaterial
var _streak_mat: ShaderMaterial
var _tail_streak: MeshInstance3D
var _shadow: MeshInstance3D
var _spray: GPUParticles3D
var _rain: GPUParticles3D
var _splash: GPUParticles3D
var _spin: float = 0.0
var _steer: float = 0.0
var _last_speed: float = 0.0
var _brake: float = 0.0


func _ready() -> void:
	_vehicle = get_parent() as VehiclePhysics
	_gravity = get_node_or_null("../GravitySystem") as GravitySystem
	_mesh = get_node_or_null(mesh_path) as Node3D
	if _vehicle == null or _mesh == null:
		set_process(false)
		return
	for n in ["FL", "FR", "RL", "RR"]:
		_hubs[n] = _mesh.find_child("Hub" + n) as Node3D
	for g: Node in _mesh.find_children("*", "VisualInstance3D"):
		(g as VisualInstance3D).layers = 1 << (CAR_LAYER - 1)
	_rig = Node3D.new()
	_rig.name = "FXRig"                         # RunManager strips it from the ghost by this name
	_mesh.add_child.call_deferred(_rig)
	_build_lights.call_deferred()
	_build_weather.call_deferred()
	_build_splash.call_deferred()


func _build_lights() -> void:
	for s: float in [-1.0, 1.0]:
		var rim := OmniLight3D.new()
		rim.position = Vector3(s * 2.7, 0.35, 0.3)
		rim.omni_range = 4.5
		rim.light_cull_mask = 1 << (CAR_LAYER - 1)
		rim.light_specular = 1.5
		_rig.add_child(rim)
		_rims.append(rim)
		var lens := Vector3(s * 0.55, 0.86, -1.62)
		_rig.add_child(_bar(Vector3(0.26, 0.13, 0.01), lens + Vector3(0, 0, -0.08), headlight_color, 9.0))
		var tail := _bar(Vector3(0.33, 0.075, 0.01), Vector3(s * 0.55, 0.685, 2.045), tail_color, tail_energy)
		_tail_mat = tail.material_override if _tail_mat == null else _tail_mat
		tail.material_override = _tail_mat
		_rig.add_child(tail)
		_rig.add_child(_beam(lens))
	var head := SpotLight3D.new()
	head.position = Vector3(0, 0.8, -1.9)
	head.rotation_degrees.x = -5.0
	head.light_color = headlight_color
	head.light_energy = headlight_energy
	head.spot_range = headlight_range
	head.spot_angle = 34.0
	head.spot_angle_attenuation = 0.8
	head.spot_attenuation = 0.9
	head.light_specular = 0.3
	_rig.add_child(head)
	_tail_light = OmniLight3D.new()
	_tail_light.position = Vector3(0, 0.62, 2.5)
	_tail_light.omni_range = 6.0
	_tail_light.light_specular = 0.0           # the streak below does this job without a hard dot
	_tail_light.light_color = tail_color
	_tail_light.light_cull_mask = ~(1 << (CAR_LAYER - 1))      # lights the road, not the car's own paint
	_rig.add_child(_tail_light)
	var fill := OmniLight3D.new()              # soft key from the camera side, so the car never sinks into the dark
	fill.position = Vector3(0.8, 3.2, 3.6)
	fill.omni_range = 9.0
	fill.light_energy = fill_energy
	fill.light_color = Color(0.86, 0.92, 1.0)
	fill.light_cull_mask = 1 << (CAR_LAYER - 1)
	_rig.add_child(fill)
	_tail_streak = MeshInstance3D.new()
	var strip := PlaneMesh.new()
	strip.size = Vector2(2.9, 6.0)
	_tail_streak.mesh = strip
	_tail_streak.position = Vector3(0, 0.03, 5.0)
	_streak_mat = ShaderMaterial.new()
	_streak_mat.shader = load("res://shaders/neon/tail_streak.gdshader")
	_streak_mat.set_shader_parameter("color", tail_color)
	_streak_mat.set_shader_parameter("noise_tex", load("res://assets/neon/textures/noise.png"))
	_tail_streak.material_override = _streak_mat
	_rig.add_child(_tail_streak)
	_shadow = MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2(2.7, 5.2)
	_shadow.mesh = quad
	_shadow.position.y = 0.025
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/neon/car_shadow.gdshader")
	_shadow.material_override = sm
	_rig.add_child(_shadow)


func _build_weather() -> void:
	# Rain: world-space streaks in a box that rides ahead of the car.
	_rain = GPUParticles3D.new()
	var rp := ParticleProcessMaterial.new()
	rp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rp.emission_box_extents = Vector3(22, 1, 30)
	rp.direction = Vector3(0.12, -1, 0)
	rp.spread = 2.0
	rp.initial_velocity_min = 30.0
	rp.initial_velocity_max = 38.0
	rp.gravity = Vector3.ZERO
	_rain.process_material = rp
	_rain.amount = rain_amount
	_rain.lifetime = 0.7
	_rain.visibility_aabb = AABB(Vector3(-60, -40, -60), Vector3(120, 60, 120))
	_rain.draw_pass_1 = _streak(Vector2(0.012, 0.75), Color(0.62, 0.72, 0.85, 0.20))
	_rain.top_level = true
	add_child(_rain)
	# Spray thrown up by the rear tyres, tinted by the tail lights and the lane.
	_spray = GPUParticles3D.new()
	var sp := ParticleProcessMaterial.new()
	sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sp.emission_box_extents = Vector3(0.85, 0.05, 0.15)
	sp.direction = Vector3(0, 0.45, 1)
	sp.spread = 20.0
	sp.initial_velocity_min = 1.5
	sp.initial_velocity_max = 5.0
	sp.inherit_velocity_ratio = 0.55            # dragged along behind the car instead of left as dots
	sp.gravity = Vector3(0, -3.0, 0)
	sp.scale_min = 0.5
	sp.scale_max = 1.3
	var grow := CurveTexture.new()
	grow.curve = Curve.new()
	grow.curve.add_point(Vector2(0, 0.25))
	grow.curve.add_point(Vector2(1, 1))
	sp.scale_curve = grow
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(0.62, 0.68, 0.76, 0.03))
	fade.gradient.set_color(1, Color(0.5, 0.58, 0.68, 0.0))
	sp.color_ramp = fade
	_spray.process_material = sp
	_spray.amount = spray_amount
	_spray.lifetime = 0.42
	_spray.position = Vector3(0, 0.15, 1.6)
	_spray.visibility_aabb = AABB(Vector3(-20, -10, -20), Vector3(40, 20, 60))
	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 1.1)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.proximity_fade_enabled = true           # no hard edge where a puff meets the road
	qm.proximity_fade_distance = 0.6
	var puff := GradientTexture2D.new()
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	puff.gradient = Gradient.new()
	puff.gradient.set_color(0, Color.WHITE)
	puff.gradient.set_color(1, Color(1, 1, 1, 0))
	qm.albedo_texture = puff
	quad.material = qm
	_spray.draw_pass_1 = quad
	_spray.emitting = false
	_rig.add_child(_spray)


# Little crowns of water where drops hit the road. Emitted in a flat box ahead of the car, left behind in the world.
func _build_splash() -> void:
	_splash = GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(5.4, 0.0, 17.0)
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var grow := CurveTexture.new()
	grow.curve = Curve.new()
	grow.curve.add_point(Vector2(0, 0.3))
	grow.curve.add_point(Vector2(1, 1))
	pm.scale_curve = grow
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(0.75, 0.85, 1.0, 0.30))
	fade.gradient.set_color(1, Color(0.75, 0.85, 1.0, 0.0))
	pm.color_ramp = fade
	_splash.process_material = pm
	_splash.amount = splash_amount
	_splash.lifetime = 0.22
	_splash.position = Vector3(0, 0.07, -11.0)
	_splash.visibility_aabb = AABB(Vector3(-20, -10, -40), Vector3(40, 20, 80))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.10, 0.07)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var img := Image.create(32, 20, false, Image.FORMAT_RGBA8)      # a thin V-shaped crown with a drop above it
	for y in range(20):
		for x in range(32):
			var px := absf(float(x) - 15.5) / 15.5
			var py := 1.0 - float(y) / 19.0
			var arm := exp(-pow((py - px * 0.75) * 7.0, 2.0)) * smoothstep(1.0, 0.55, px) * smoothstep(0.0, 0.2, px)
			var drop := exp(-(px * px * 90.0 + pow((py - 0.75) * 9.0, 2.0)))
			img.set_pixel(x, y, Color(1, 1, 1, clampf(arm * 0.5 + drop * 0.4 + exp(-py * 6.0) * (1.0 - px), 0.0, 1.0)))
	m.albedo_texture = ImageTexture.create_from_image(img)
	quad.material = m
	_splash.draw_pass_1 = quad
	_rig.add_child(_splash)


# Hollow cone from a lamp, opening forward (-Z).
func _beam(lens: Vector3) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 20
	const LENGTH := 13.0
	for i in range(SIDES):
		for c: Array in [[i, 0.0], [i + 1, 0.0], [i + 1, 1.0], [i, 0.0], [i + 1, 1.0], [i, 1.0]]:
			var a := TAU * float(c[0]) / float(SIDES)
			var r := lerpf(0.10, 2.3, c[1])
			st.set_normal(Vector3(cos(a), sin(a), 0.17).normalized())
			st.set_uv(Vector2(float(c[0]) / float(SIDES), c[1]))
			st.add_vertex(Vector3(cos(a) * r, sin(a) * r * 0.45 - c[1] * 0.35, -LENGTH * c[1]))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.position = lens
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/neon/beam.gdshader")
	m.set_shader_parameter("color", headlight_color)
	m.set_shader_parameter("energy", beam_energy)
	m.set_shader_parameter("noise_tex", load("res://assets/neon/textures/noise.png"))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _streak(size: Vector2, c: Color) -> Mesh:
	var quad := QuadMesh.new()
	quad.size = size
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.albedo_color = c
	quad.material = m
	return quad


func _bar(size: Vector3, pos: Vector3, c: Color, energy: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/neon/neon_tube.gdshader")
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("core", 0.0 if c == tail_color else 0.12)
	mi.material_override = m
	return mi


func _process(delta: float) -> void:
	if _tail_light == null:
		return
	var speed := _vehicle.get_speed()
	_spin = wrapf(_spin - speed / wheel_radius * delta * (-1.0 if _vehicle.is_reversing() else 1.0), -PI, PI)
	_steer = lerpf(_steer, _vehicle.get_steer_input(), clampf(delta * 10.0, 0.0, 1.0))
	for n: String in _hubs:
		if _hubs[n]:
			var yaw := -_steer * deg_to_rad(max_steer_deg) if n.begins_with("F") else 0.0
			(_hubs[n] as Node3D).basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, _spin)

	var braking := delta > 0.0 and (_last_speed - speed) / delta > brake_decel
	_last_speed = speed
	_brake = lerpf(_brake, 1.0 if braking else 0.0, clampf(delta * 12.0, 0.0, 1.0))
	var tail := tail_energy * (1.0 + _brake * (brake_boost - 1.0))
	_tail_mat.set_shader_parameter("energy", tail)
	_streak_mat.set_shader_parameter("energy", tail)
	_tail_light.light_energy = tail * 0.55

	_rain.global_position = _vehicle.global_position + Vector3.UP * 16.0 + _vehicle.get_vehicle_velocity() * 0.5
	_spray.emitting = _vehicle.is_grounded() and speed > spray_min_speed
	_splash.emitting = _vehicle.is_grounded()
	_spray.amount_ratio = clampf(speed / 45.0, 0.1, 1.0)

	var on_wall: bool = _gravity != null and _gravity.get_state() in [GravitySystem.AttachmentState.WALL_LEFT, GravitySystem.AttachmentState.WALL_RIGHT]
	var grounded := _vehicle.is_grounded()
	_shadow.visible = grounded
	_tail_streak.visible = grounded
	var target := rim_energy if grounded else rim_energy * 0.25
	for rim in _rims:
		rim.light_color = rim.light_color.lerp(ride_color if on_wall else lane_color, clampf(delta * 8.0, 0.0, 1.0))
		rim.light_energy = lerpf(rim.light_energy, target, clampf(delta * 8.0, 0.0, 1.0))
