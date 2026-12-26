extends "res://scripts/tests/CircuitBuilder.gd"
class_name NeonBuilder

# ============================================================================
#  NeonBuilder (017) — the neon / realism / brutalism skin for the circuit.
# ----------------------------------------------------------------------------
#  CircuitBuilder still lays out the course and creates EVERY collider and run trigger. This subclass only
#  replaces what is drawn: the base primitives keep their collision and lose their meshes, and the lane is
#  re-drawn as a wet road on a deep concrete viaduct. Scenery never has collision (camera, ground-snap and
#  wall-sensor rays hit every layer).
# ============================================================================

@export var full_course: bool = false          ## false = the short look-dev section, true = the whole circuit
@export_group("Neon")
@export var lane_color: Color = Color(0.0, 0.8, 1.0)      ## cyan = edge of the drivable lane
@export var ride_color: Color = Color(1.0, 0.03, 0.55)    ## magenta = a wall you can ride
@export var hazard_color: Color = Color(1.0, 0.42, 0.05)  ## amber = gap ahead
@export var gate_color: Color = Color(0.85, 0.93, 1.0)    ## white = start / checkpoint / finish
@export var neon_energy: float = 5.0
@export_group("Scenery")
@export var scenery_seed: int = 7
@export var pier_spacing: float = 44.0
@export var fin_spacing: float = 24.0
@export var near_towers: int = 26              ## buildings lining the track
@export var tower_count: int = 60              ## buildings in total
@export var near_gap: float = 24.0             ## closest a building's wall comes to a lane centre line
@export var steam_count: int = 26
@export var probe_spacing: float = 95.0       ## one captured reflection of the city per this many metres of lane (more if the course is long)
@export var probe_intensity: float = 3.5      ## how strongly the wet road mirrors it
@export var clearance: float = 13.0            ## scenery keeps at least this far from any lane centre line

@export_group("Flow Reaction")
@export var flow_path: NodePath = NodePath("../Vehicle/FlowSystem")
@export var flow_glow: float = 0.7             ## how much brighter the lane neon burns at full Flow (0 = no reaction)
@export var gain_pulse: float = 0.45           ## extra flare when a move lands

@export_group("Rendering")
@export var render_scale: float = 0.7          ## 3D resolution, upscaled to the window (MetalFX on Apple, FSR elsewhere)
@export var msaa: Viewport.MSAA = Viewport.MSAA_2X

const KIT := "res://assets/neon/kit.glb"
const TEX := "res://assets/neon/textures/"
const LINE_X := 5.65
const LANE_LAYER := 3                          # lane geometry: left out of the probes, which only mirror the city

var road_mat: ShaderMaterial
var lane_concrete: ShaderMaterial
var concrete: ShaderMaterial
var concrete_far: ShaderMaterial
var window_mat: ShaderMaterial
var lane_neon: ShaderMaterial
var ride_neon: ShaderMaterial
var hazard_neon: ShaderMaterial
var gate_neon: ShaderMaterial
var slot_neon: ShaderMaterial
var sign_mat: ShaderMaterial
var beacon_neon: ShaderMaterial
var steel: StandardMaterial3D

var path: Array[Transform3D] = []              # every dressed lane frame, in order
const TALL_GATE_LIFT := 12.0                   # matches PortalTall in tools/build_kit.py
var _after_corridor := false
var _in_loop := false
var gates: Array[Transform3D] = []             # overhead light bars (portals), read by NeonCarLight
var _runs: Array = []                          # per lane piece: {frames, heights, walls, fins, start, end}
var _tall: Array = []                          # [size, position, basis] of rideable walls awaiting their lane
var _loops: Array = []                         # [entry transform, radius]
var _straights: Array = []                     # [start transform, length] of long open straights
var _along: float = 0.0                         # metres of lane drawn so far
var _gate_along: PackedFloat32Array = []
var _kit: Dictionary = {}
var _placed: Dictionary = {}                   # kit piece -> Array[Transform3D]
var _flow: FlowSystem
var _glow: float = 0.0                          # eased Flow level, 0..1
var _pulse: float = 0.0


func _build() -> void:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if OS.get_name() == "macOS" else Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = render_scale
	vp.msaa_3d = msaa
	_build_materials()
	_load_kit()
	if full_course:
		super()
	else:
		_build_section()
	_dress()
	_flow = get_node_or_null(flow_path) as FlowSystem
	if _flow:
		_flow.on_event.connect(func(amount: float, _reason: String) -> void:
			if amount > 0.25:
				_pulse = 1.0)


# The lane burns brighter as Flow builds, and flares when a move lands.
func _process(delta: float) -> void:
	if _flow == null:
		return
	_glow = lerpf(_glow, _flow.get_normalized(), clampf(delta * 3.0, 0.0, 1.0))
	_pulse = move_toward(_pulse, 0.0, delta * 2.2)
	var e := neon_energy * (1.0 + _glow * flow_glow + _pulse * _pulse * gain_pulse)
	lane_neon.set_shader_parameter("energy", e)
	road_mat.set_shader_parameter("lane_energy", e)
	lane_concrete.set_shader_parameter("lane_energy", e)


# Look-dev section: straight, sweeping turn, loop, turn, ride wall + gap, finish.
func _build_section() -> void:
	var cur := Transform3D(Basis.IDENTITY, Vector3(0, 0, 22))
	cur = _straight(cur, 12.0, _mat_deck)
	_add_start_line(cur)
	cur = _straight(cur, 120.0, _mat_deck, true)
	cur = _checkpoint(cur, 0)
	cur = _arc(cur, 60.0, 65.0, -1, _mat_accent)
	cur = _straight(cur, 60.0, _mat_deck, true)
	cur = _real_loop(cur, 13.0, 56)
	cur = _straight(cur, 30.0, _mat_deck, true)
	cur = _checkpoint(cur, 1)
	cur = _arc(cur, 45.0, 75.0, 1, _mat_accent)
	cur = _wall_jump_gap(cur, 60.0, 16.0, 52.0)
	cur = _checkpoint(cur, 2)
	cur = _arc(cur, 50.0, 40.0, -1, _mat_accent)
	cur = _straight(cur, 60.0, _mat_deck, true)
	_add_finish_line(cur)
	_plaza(cur, 40.0)


# ============================================================================
#  Materials
# ============================================================================

func _build_materials() -> void:
	super()
	road_mat = _shader("wet_road", {
		"albedo_tex": _tex("asphalt_track_diff"), "normal_tex": _tex("asphalt_track_nor"), "rough_tex": _tex("asphalt_track_rough")})
	concrete = _shader("concrete", {
		"form_albedo": _tex("concrete_wall_008_diff"), "form_normal": _tex("concrete_wall_008_nor")})
	concrete_far = _shader("concrete_far", {"form_albedo": _tex("concrete_wall_008_diff")})
	lane_concrete = _shader("concrete", {
		"form_albedo": _tex("concrete_layers_02_diff"), "form_normal": _tex("concrete_layers_02_nor"),
		"tile": 2.5, "panel": 4.0, "lane_spill": true})
	window_mat = _shader("window", {})
	for m: ShaderMaterial in [road_mat, lane_concrete]:
		m.set_shader_parameter("lane_color", lane_color)
		m.set_shader_parameter("lane_energy", neon_energy)
		m.set_shader_parameter("wall_color", ride_color)
		m.set_shader_parameter("wall_energy", neon_energy)
	lane_neon = _neon(lane_color, neon_energy)
	ride_neon = _neon(ride_color, neon_energy)
	hazard_neon = _neon(hazard_color, neon_energy)
	gate_neon = _neon(gate_color, neon_energy * 0.9)
	slot_neon = _neon(gate_color, neon_energy * 0.45)
	sign_mat = _shader("sign", {})
	beacon_neon = _neon(Color(1.0, 0.05, 0.03), neon_energy)
	steel = StandardMaterial3D.new()
	steel.albedo_color = Color(0.16, 0.17, 0.19)
	steel.metallic = 0.85
	steel.roughness = 0.32


func _shader(shader_name: String, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/neon/%s.gdshader" % shader_name)
	if shader_name in ["wet_road", "concrete", "concrete_far", "window", "sign", "city", "steam"]:
		m.set_shader_parameter("noise_tex", load(TEX + "noise.png"))
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	return m


func _neon(c: Color, energy: float) -> ShaderMaterial:
	return _shader("neon_tube", {"color": c, "energy": energy})


func _tex(tex_name: String) -> Texture2D:
	return load(TEX + tex_name + ".jpg")


# ============================================================================
#  Base primitives: collision only
# ============================================================================

func _add_box(size: Vector3, pos: Vector3, basis: Basis, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis.orthonormalized(), pos)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	return body


func _commit_surface(_st: SurfaceTool, faces: PackedVector3Array, _mat: Material) -> void:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _add_edge_box(_size: Vector3, _pos: Vector3, _basis: Basis, _mat: Material = null) -> void:
	pass


func _wall_top_strip(_frames: Array[Transform3D], _side: float) -> void:
	pass


func _add_wall(size: Vector3, pos: Vector3, basis: Basis) -> void:
	super(size, pos, basis)
	if size.y > 10.0:
		_tall.append([size, pos, basis])
	elif size.y > BARRIER_H + 0.1:
		_draw_box(size, pos, basis, concrete)


# ============================================================================
#  Lane: every lane piece ends in _edge_lines_frames with its exact path
# ============================================================================

func _edge_lines_frames(frames: Array[Transform3D]) -> void:
	if frames.size() < 2:
		return
	var start := _along
	for i in range(frames.size() - 1):
		_along += frames[i].origin.distance_to(frames[i + 1].origin)
	_runs.append({"frames": frames, "heights": Vector2.ZERO, "faces": Vector2(6, 6), "walls": [], "fins": Vector2.ZERO, "start": start, "end": _along,
		"bare": _bare.duplicate(), "cut": _on_cut, "loop": _in_loop})
	if not _on_cut:
		path.append_array(frames)
	_claim_walls()


# Hands the tall walls built since the last call to the latest lane piece. Drawing waits until the course is complete.
func _claim_walls() -> void:
	var run: Dictionary = _runs[-1]
	var f: Transform3D = run.frames[0]
	for w: Array in _tall:
		var lateral: float = (w[1] - f.origin).dot(f.basis.x)
		var side := 0 if lateral < 0.0 else 1
		run.heights[side] = w[0].y
		run.faces[side] = absf(lateral) - w[0].x * 0.5
		run.walls.append(w + [signf(lateral), run.faces[side]])
	_tall.clear()


func _draw_lane(run: Dictionary) -> void:
	var frames: Array[Transform3D] = run.frames
	var heights: Vector2 = run.heights
	var start: float = run.start
	if run.cut and run.bare.has(true):          # shares its surface with the road here: drawn a hair lower, so the two don't flicker
		frames = frames.duplicate()
		for i in range(frames.size()):
			frames[i].origin.y -= 0.03
	for w: Array in run.walls:
		_draw_ride_wall(w[0], w[1], w[2], w[3], w[4])
	var road := _sweep(frames, [Vector2(-6, 0), Vector2(6, 0)], road_mat, true, false, heights, start)
	if heights != Vector2.ZERO:
		road.set_instance_shader_parameter("wall_span", Vector2(start, run.end))
		road.set_instance_shader_parameter("wall_faces", run.faces)
	if run.fins.y > 0.0:
		road.set_instance_shader_parameter("fin_row", run.fins)
	var near := Vector2(-1e4, -1e4)             # portals behind / ahead, for their reflection
	for g in _gate_along:
		if g <= (start + run.end) * 0.5:
			near.x = maxf(near.x, g)
		elif near.y < 0.0:
			near.y = g
	road.set_instance_shader_parameter("gates", near)
	# Viaduct section, clockwise from the right-hand barrier foot round the underside to the left one.
	var right: Array[Vector2] = [Vector2(6, 0), Vector2(6, 2.2), Vector2(6.25, 2.5), Vector2(7.0, 2.5), Vector2(7.5, 1.7), Vector2(7.5, -1.0)]
	var left: Array[Vector2] = [Vector2(-7.5, -1.0), Vector2(-7.5, 1.7), Vector2(-7.0, 2.5), Vector2(-6.25, 2.5), Vector2(-6, 2.2), Vector2(-6, 0)]
	var open := [run.bare[0] and heights.x == 0.0, run.bare[1] and heights.y == 0.0]     # sides that run into the lane beside them
	if open != [false, false]:
		road.set_instance_shader_parameter("edge_on", Vector2(0.0 if open[0] else 1.0, 0.0 if open[1] else 1.0))
	if open[1]:
		right = [Vector2(6, -0.06), Vector2(6, -1.0)]
	elif heights.y > 0.0:
		right = [Vector2(6, 0), Vector2(7.5, 0), Vector2(7.5, -1.0)]
	if open[0]:
		left = [Vector2(-6, -1.0), Vector2(-6, -0.06)]
	elif heights.x > 0.0:
		left = [Vector2(-7.5, -1.0), Vector2(-7.5, 0), Vector2(-6, 0)]
	var belly: Array[Vector2] = [Vector2(6.4, -1.5), Vector2(3.6, -3.4), Vector2(-3.6, -3.4), Vector2(-6.4, -1.5)]
	var section: Array[Vector2] = right + (([] as Array[Vector2]) if run.loop else belly) + left
	_sweep(frames, section, lane_concrete, false, true, heights, start)
	for i in range(2):
		if open[i]:
			continue
		var at := minf(LINE_X, run.faces[i] - 0.35)
		_tube(frames, Vector2((i * 2 - 1) * at, 0.03), 0.09, lane_neon)
		if run.loop:
			_tube(frames, Vector2((i * 2 - 1) * 7.5, -1.0), 0.14, lane_neon)   # outer rim: the loop reads as a ring from afar
		elif heights[i] == 0.0:
			_dress_rail(frames, i * 2 - 1)


# A rideable wall: ribbed slab with a magenta tube under a concrete hood.
func _draw_ride_wall(size: Vector3, pos: Vector3, basis: Basis, side: float, face: float) -> void:
	var a := Transform3D(basis, pos + basis.z * (size.z * 0.5) - basis.y * (size.y * 0.5) - basis.x * (side * (face + size.x * 0.5)))
	var b := a.translated(-basis.z * size.z)
	var frames: Array[Transform3D] = [a, b]
	var h := size.y
	var sec: Array[Vector2] = [Vector2(face, 0), Vector2(face, h), Vector2(face - 0.3, h + 0.35), Vector2(face - 0.3, h + 1.3), Vector2(8.2, h + 1.3), Vector2(8.2, -3.0), Vector2(face, -3.0)]
	if side < 0.0:
		var m: Array[Vector2] = []
		for i in range(sec.size() - 1, -1, -1):
			m.append(Vector2(-sec[i].x, sec[i].y))
		sec = m
	_sweep(frames, sec, lane_concrete, false, true, Vector2(h if side < 0.0 else 0.0, h if side > 0.0 else 0.0))
	_tube(frames, Vector2(side * (face - 0.18), h + 0.1), 0.14, ride_neon)
	for k in [1, 2]:                           # flush rails, so the whole face reads as "ride me"
		_draw_box(Vector3(0.05, 0.28, size.z - 0.6), pos + basis.y * (h * (k / 3.0 - 0.5)) - basis.x * (side * 0.5), basis, ride_neon)
	var n := int(size.z / 6.0)
	for i in range(n + 1):
		var p := a.origin - basis.z * (size.z * float(i) / float(n)) + basis.x * (side * 8.9) + basis.y * (h * 0.5 - 3.0)
		_draw_box(Vector3(1.6, h + 9.0, 0.9), p, basis, concrete)


func _real_loop(cur: Transform3D, radius: float, segments: int) -> Transform3D:
	var nc := super(cur, radius, segments)
	_edge_lines_seg(cur, nc)                   # the deck that runs through the loop
	# Same slabs as the collision, joined edge to edge (corners sit on the circumscribed polygon).
	var up := cur.basis.y
	var fwd := -cur.basis.z
	var centre := cur.origin + up * radius
	var step := TAU / float(segments)
	var frames: Array[Transform3D] = []
	for i in range(segments):
		var ang := step * float(i)
		var height := radius * (1.0 - cos(ang))
		if height < (loop_back_cut if sin(ang) < 0.0 else loop_front_cut):
			continue
		for half: float in ([-0.5, 0.5] if frames.is_empty() else [0.5]):
			var a := ang + step * half
			var inward := (up * cos(a) - fwd * sin(a)).normalized()
			frames.append(Transform3D(Basis(cur.basis.x, inward, cur.basis.x.cross(inward)), centre - inward * (radius / cos(step * 0.5))))
	_sweep(frames, [Vector2(-6, 0), Vector2(6, 0)], road_mat, true, false, Vector2.ZERO)
	# Same thin front lip as the collision, easing into the full section above it.
	var shell: Array[Transform3D] = frames.duplicate()
	for i in range(shell.size()):
		var height: float = (shell[i].origin - cur.origin).dot(up)
		if (shell[i].origin - cur.origin).dot(fwd) > 0.0:
			shell[i].basis.y *= clampf(remap(height, loop_lip_height, loop_lip_height + 5.0, 0.11, 1.0), 0.11, 1.0)
	_sweep(shell, [Vector2(6, 0), Vector2(6.3, 0.35), Vector2(6.7, 0.35), Vector2(6.7, -1.1), Vector2(-6.7, -1.1), Vector2(-6.7, 0.35), Vector2(-6.3, 0.35), Vector2(-6, 0)],
		lane_concrete, false, true, Vector2.ZERO)
	for s: float in [-1.0, 1.0]:
		_tube(frames, Vector2(s * LINE_X, 0.03), 0.09, lane_neon)
		_tube(frames, Vector2(s * 6.45, -1.12), 0.14, lane_neon)   # outer rim: the loop reads as a ring from afar
	_loops.append([cur, radius])
	return nc


func _straight(cur: Transform3D, length: float, mat: Material, arrows: bool = false) -> Transform3D:
	if arrows and length > 25.0:
		_straights.append([cur, length, _runs.size()])
	return super(cur, length, mat, arrows)


func _wall_jump_gap(cur: Transform3D, wall_len: float, gap: float, pad_len: float) -> Transform3D:
	var nc := super(cur, wall_len, gap, pad_len)
	_gap_sills(cur.translated_local(Vector3(0, 0, -wall_len)), cur.translated_local(Vector3(0, 0, -wall_len - gap)))
	return nc


# Amber sill on both lips of a gap: the only warning colour on the course.
func _gap_sills(lip: Transform3D, pad: Transform3D) -> void:
	for e: Transform3D in [lip.translated_local(Vector3(0, 0.04, 0.12)), pad.translated_local(Vector3(0, 0.04, -0.12))]:
		_draw_box(Vector3(11.0, 0.10, 0.22), e.origin, e.basis, hazard_neon)


func _cork_loop(cur: Transform3D, radius: float, shift: float) -> Transform3D:
	_in_loop = true
	var nc := super(cur, radius, shift)
	_in_loop = false
	var piece := "Cradle%d" % int(radius)
	for x: float in [-9.4, shift + 9.4]:
		_place(piece, Transform3D(cur.basis, cur.origin + cur.basis.y * radius + cur.basis.x * x))
	return nc


func _plaza(cur: Transform3D, depth: float) -> void:
	super(cur, depth)
	var c := cur.origin - cur.basis.z * (depth * 0.5)
	_draw_box(Vector3(40, 3.0, depth), c - cur.basis.y * 1.5, cur.basis, concrete)


# Hopping between the walls throws the car up to 18 m high, so the portal after a corridor is the tall one.
func _broken_corridor(cur: Transform3D) -> Transform3D:
	var nc := super(cur)
	_after_corridor = true
	return nc


# Triggers keep their Area3D; the glowing slab becomes a concrete portal.
func _trigger(cur: Transform3D, size: Vector3, group: String, index: int, mat: Material) -> void:
	super(cur, size, group, index, mat)
	var area := get_child(get_child_count() - 1)
	area.get_child(1).queue_free()
	gates.append(cur)
	_gate_along.append(_along)
	var lift := TALL_GATE_LIFT if _after_corridor else 0.0
	_place("PortalTall" if _after_corridor else "Portal", cur)
	_after_corridor = false
	_dress_number(cur.translated_local(Vector3(0, lift, 0)), "START" if group == "start_line" else ("FINISH" if group == "finish_line" else "%02d" % (index + 1)))


# ============================================================================
#  Scenery
# ============================================================================

func _load_kit() -> void:
	var scene: Node = (load(KIT) as PackedScene).instantiate()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D"):
		_kit[String(mi.name)] = mi.mesh
	scene.free()


func _place(piece: String, xf: Transform3D) -> void:
	if not _placed.has(piece):
		_placed[piece] = []
	_placed[piece].append(xf)


# Distance from p to the nearest lane centre line, ignoring height.
func _lane_distance(p: Vector3) -> float:
	var best := 1e9
	var q := Vector2(p.x, p.z)
	for run: Dictionary in _runs:
		var frames: Array[Transform3D] = run.frames
		for i in range(frames.size() - 1):
			var a := Vector2(frames[i].origin.x, frames[i].origin.z)
			var b := Vector2(frames[i + 1].origin.x, frames[i + 1].origin.z)
			best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)))
	return best


func _dress() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = scenery_seed
	road_mat.set_shader_parameter("fin_spacing", fin_spacing)
	road_mat.set_shader_parameter("slot_color", gate_color)
	road_mat.set_shader_parameter("slot_energy", neon_energy * 0.6)
	_dress_piers()
	var post := BoxMesh.new()
	post.size = Vector3(0.06, 1.0, 0.06)
	post.material = steel
	_kit["Post"] = post
	for s: Array in _straights:
		_dress_fins(s[0], s[1], _runs[s[2]])
	for run: Dictionary in _runs:
		_draw_lane(run)
	for l: Array in _loops:
		_dress_loop(l[0], l[1])
	_dress_bridges()
	_dress_towers(rng)
	_dress_steam(rng)
	_dress_city()
	_dress_probes()
	for piece: String in _placed:
		_commit_piece(piece, _placed[piece])


func _dress_piers() -> void:
	var since := pier_spacing
	for run: Dictionary in _runs:
		if run.loop:
			continue
		var frames: Array[Transform3D] = run.frames
		for i in range(frames.size() - 1):
			var a := frames[i]
			var span := a.origin.distance_to(frames[i + 1].origin)
			var at := pier_spacing - since
			while at < span:
				var o := a.origin.lerp(frames[i + 1].origin, at / span)
				var fwd := frames[i + 1].origin - a.origin
				fwd.y = 0.0
				_place("Pier", Transform3D(Basis.looking_at(fwd.normalized()), o - Vector3.UP * 3.3))
				since = 0.0
				at += pier_spacing
			since = span - (at - pier_spacing) if at > pier_spacing - since else since + span


# A pair of fins every fin_spacing. The road reflects one unbroken row per piece, so keep the longest clear stretch.
func _dress_fins(cur: Transform3D, length: float, run: Dictionary) -> void:
	var best := Vector2i.ZERO                  # first fin, count
	var first := 0
	var n := int(length / fin_spacing)
	for i in range(n + 1):
		var o := cur.origin - cur.basis.z * (fin_spacing * (float(i) + 0.5))
		var clear := i < n
		for side: float in [-1.0, 1.0]:
			var p := o + cur.basis.x * (side * clearance)
			clear = clear and _lane_distance(p) >= clearance - 0.5 and _lane_distance(p + cur.basis.x * side * 9.0) >= clearance
		if not clear:
			if i - first > best.y:
				best = Vector2i(first, i - first)
			first = i + 1
	for i in range(best.x, best.x + best.y):
		var o := cur.origin - cur.basis.z * (fin_spacing * (float(i) + 0.5))
		for side: float in [-1.0, 1.0]:
			_place("Fin", Transform3D(cur.basis if side < 0.0 else cur.basis.rotated(cur.basis.y, PI), o + cur.basis.x * (side * clearance)))
	run.fins = Vector2(run.start + fin_spacing * (float(best.x) + 0.5), best.y)


func _dress_loop(cur: Transform3D, radius: float) -> void:
	var piece := "Cradle%d" % int(radius)
	for side: float in [-1.0, 1.0]:
		_place(piece, Transform3D(cur.basis, cur.origin + cur.basis.y * radius + cur.basis.x * (side * 9.4)))


func _dress_bridges() -> void:
	for s: Array in _straights:
		var cur: Transform3D = s[0]
		if s[1] < 50.0:
			continue
		var o: Vector3 = cur.origin - cur.basis.z * (s[1] * 0.62) + Vector3.UP * 34.0
		_place("Bridge", Transform3D(cur.basis.rotated(Vector3.UP, 0.22), o))


# Seeded city: first a row of buildings squared up to the track, then scattered ones behind them.
func _dress_towers(rng: RandomNumberGenerator) -> void:
	var kinds: Array[String] = []
	for k: String in _kit:
		if k.begins_with("Tower"):
			kinds.append(k)
	kinds.sort()
	var spots: Array = []                      # [position, radius]
	var lo := Vector2(1e9, 1e9)
	var hi := -lo
	for f in path:
		lo = lo.min(Vector2(f.origin.x, f.origin.z))
		hi = hi.max(Vector2(f.origin.x, f.origin.z))
	for attempt in range(tower_count * 40):
		if spots.size() >= tower_count:
			break
		var kind := kinds[rng.randi_range(0, kinds.size() - 1)]
		var box: AABB = (_kit[kind] as Mesh).get_aabb()
		var radius := Vector2(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z))).length()
		var p: Vector3
		var turn := float(rng.randi_range(0, 3)) * PI * 0.5
		if spots.size() < near_towers and attempt < tower_count * 20:
			var run: Dictionary = _runs[rng.randi_range(0, _runs.size() - 1)]
			var a: Transform3D = run.frames[0]
			var b: Transform3D = run.frames[-1]
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			p = a.origin.lerp(b.origin, rng.randf()) + a.basis.x * side * (radius + near_gap + rng.randf_range(0.0, 14.0))
			turn += a.basis.get_euler().y
		else:
			p = Vector3(rng.randf_range(lo.x - 260.0, hi.x + 260.0), 0.0, rng.randf_range(lo.y - 260.0, hi.y + 260.0))
			turn += 0.3
		p.y = 0.0
		if _lane_distance(p) < radius + near_gap - 1.0 or spots.any(func(q: Array) -> bool: return p.distance_to(q[0]) < (radius + q[1]) * 0.82):
			continue
		spots.append([p, radius])
		_place(kind, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(1.0, rng.randf_range(0.8, 1.3), 1.0)), p))


# Steam rising past the deck, lit by whatever is next to it.
func _dress_steam(rng: RandomNumberGenerator) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.center_offset = Vector3(0, 0.5, 0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = steam_count
	for i in range(steam_count):
		var run: Dictionary = _runs[(i * _runs.size()) / steam_count]
		var f: Transform3D = run.frames[rng.randi_range(0, run.frames.size() - 1)]
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var wall: bool = run.heights != Vector2.ZERO
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(13.0, rng.randf_range(15.0, 26.0), 1.0)), f.origin + f.basis.x * side * (12.5 if not wall else 15.0) - Vector3.UP * 9.0))
		mm.set_instance_color(i, Color(0.95, 0.75, 1.0) if wall else Color(0.72, 0.92, 1.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Steam"
	mmi.multimesh = mm
	mmi.material_override = _shader("steam", {})
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# Captured once at load, so they cost next to nothing while driving.
func _dress_probes() -> void:
	# Godot crashes when a scene holds more probes than its atlas has room for, so a long course spreads them wider.
	var room: int = ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count")
	var gap := maxf(probe_spacing, _along / float(room - 2))
	var next := gap * 0.5
	for run: Dictionary in _runs:
		if run.cut or run.loop:                 # the road beside a shortcut has its own, and a loop's middle is up in the air
			continue
		next = maxf(next, run.start)
		while next < run.end:
			var frames: Array[Transform3D] = run.frames
			var f := frames[0].interpolate_with(frames[-1], (next - run.start) / (run.end - run.start)) if frames.size() == 2 else frames[int((next - run.start) / (run.end - run.start) * (frames.size() - 1))]
			var probe := ReflectionProbe.new()
			probe.size = Vector3(gap + 50.0, 70.0, gap + 50.0)
			probe.blend_distance = 24.0
			probe.max_distance = 700.0
			probe.cull_mask = 1
			probe.reflection_mask = (1 << (LANE_LAYER - 1)) | 2      # only the lane and the car mirror them
			probe.intensity = probe_intensity
			probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
			probe.transform = Transform3D(Basis(Vector3.UP, f.basis.get_euler().y), f.origin + Vector3.UP * 5.0)
			add_child(probe)
			next += gap


func _dress_city() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000, 4000)
	var mi := _add_mesh(plane, _shader("city", {}), Vector2.ZERO)
	mi.name = "City"
	mi.layers = 1
	mi.position = path[path.size() / 2].origin * Vector3(1, 0, 1) - Vector3.UP * 88.0


# Steel handrail outside a barrier: gives the concrete a human scale.
func _dress_rail(frames: Array[Transform3D], side: float) -> void:
	for h: float in [2.95, 3.4]:
		_tube(frames, Vector2(side * 7.0, h), 0.045, steel)
	var since := 0.0
	for i in range(frames.size() - 1):
		var a := frames[i]
		var span := a.origin.distance_to(frames[i + 1].origin)
		while since < span:
			var f := a.interpolate_with(frames[i + 1], since / span)
			_place("Post", Transform3D(f.basis, f.origin + f.basis.x * side * 7.0 + f.basis.y * 2.95))
			since += 4.0
		since -= span


# Sector number painted on the lintel of a portal.
func _dress_number(cur: Transform3D, text: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/Anton.ttf")
	l.font_size = 256
	l.pixel_size = 0.021
	l.outline_size = 0
	l.modulate = Color(0.62, 0.64, 0.66)
	l.shaded = true
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.transform = Transform3D(cur.basis, cur.origin + cur.basis.y * 18.5 + cur.basis.z * 4.42)
	add_child(l)


func _commit_piece(piece: String, xforms: Array) -> void:
	var mesh: Mesh = _kit[piece].duplicate()
	for i in range(mesh.get_surface_count() if mesh is ArrayMesh else 0):
		var slot := mesh.surface_get_material(i).resource_name
		var m: Material = _piece_concrete(piece)
		if slot == "neon":
			m = gate_neon if piece.begins_with("Portal") else (lane_neon if piece.begins_with("Cradle") else slot_neon)
		elif slot == "window":
			m = window_mat
		elif slot == "sign":
			m = sign_mat
		elif slot == "beacon":
			m = beacon_neon
		mesh.surface_set_material(i, m)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = piece + "s"
	mmi.multimesh = mm
	if piece == "Post":
		mmi.layers = 1 << (LANE_LAYER - 1)
	if piece != "Fin":                         # the rest is too far off or too low to shade the lane
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# Concrete lit by the light strips modelled into the piece.
func _piece_concrete(piece: String) -> ShaderMaterial:
	var segs: Array = {
		"Fin": [[Vector3(0.4, 3, 0), Vector3(0.4, 27, 0)]],
		"Portal": [[Vector3(-8.6, 11.8, 0), Vector3(8.6, 11.8, 0)], [Vector3(-8.7, 0.4, 0), Vector3(-8.7, 12, 0)], [Vector3(8.7, 0.4, 0), Vector3(8.7, 12, 0)]],
		"PortalTall": [[Vector3(-8.6, 23.8, 0), Vector3(8.6, 23.8, 0)], [Vector3(-8.7, 0.4, 0), Vector3(-8.7, 24, 0)], [Vector3(8.7, 0.4, 0), Vector3(8.7, 24, 0)]],
	}.get(piece, [])
	if segs.is_empty():
		return concrete if piece.begins_with("Cradle") else concrete_far
	var m: ShaderMaterial = concrete.duplicate()
	var a: PackedVector3Array = []
	var b: PackedVector3Array = []
	for i in range(3):
		a.append(segs[i][0] if i < segs.size() else Vector3.ZERO)
		b.append(segs[i][1] if i < segs.size() else Vector3.ONE)
	m.set_shader_parameter("seg_a", a)
	m.set_shader_parameter("seg_b", b)
	m.set_shader_parameter("seg_count", segs.size())
	m.set_shader_parameter("seg_color", gate_color)
	m.set_shader_parameter("seg_energy", neon_energy * 1.4)
	return m


# ============================================================================
#  Mesh helpers
# ============================================================================

# Sweeps a cross-section (x = lateral, y = height) along the frames. Flat-shaded, metric UVs, UV2 = lane space.
func _sweep(frames: Array[Transform3D], section: Array[Vector2], mat: Material, road: bool, caps: bool, heights: Vector2, along: float = 5000.0) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var seg := a.origin.distance_to(b.origin)
		var v := 0.0
		for j in range(section.size() - 1):
			var p := section[j]
			var q := section[j + 1]
			var w := p.distance_to(q)
			var a0 := a.origin + a.basis.x * p.x + a.basis.y * p.y
			var a1 := a.origin + a.basis.x * q.x + a.basis.y * q.y
			var b0 := b.origin + b.basis.x * p.x + b.basis.y * p.y
			var b1 := b.origin + b.basis.x * q.x + b.basis.y * q.y
			var n := (b0 - a0).cross(a1 - a0).normalized() * -1.0
			if n == Vector3.ZERO:
				n = (b1 - a1).cross(a1 - a0).normalized() * -1.0
			if road:
				n = a.basis.y
			var t := a.basis.x if road else (b0 - a0).normalized()
			var vdir := (b0 - a0) if road else (a1 - a0)
			var sgn := 1.0 if n.cross(t).dot(vdir) >= 0.0 else -1.0
			var bevel := 1.0 if not road and w < 0.6 and section.size() > 4 else 0.0
			st.set_color(Color(1.0, bevel, 0.0))
			var uv := func(lat: Vector2, along_m: float, vv: float) -> Vector2:
				return Vector2(lat.x, along_m) if road else Vector2(along_m, vv)
			for c: Array in [[a0, p, along, v], [b0, p, along + seg, v], [b1, q, along + seg, v + w], [a0, p, along, v], [b1, q, along + seg, v + w], [a1, q, along, v + w]]:
				st.set_normal(n)
				st.set_tangent(Plane(t, sgn))
				st.set_uv(uv.call(c[1], c[2], c[3]))
				st.set_uv2(c[1])
				st.add_vertex(c[0])
			v += w
		along += seg
	if caps:
		var poly := PackedVector2Array(section)
		var tris := Geometry2D.triangulate_polygon(poly)
		for e: Array in [[frames[0], 1.0], [frames[-1], -1.0]]:
			var f: Transform3D = e[0]
			for k in tris:
				st.set_color(Color(1.0, 0.0, 0.0))
				st.set_normal(f.basis.z * e[1])
				st.set_tangent(Plane(f.basis.x, 1.0))
				st.set_uv(poly[k])
				st.set_uv2(Vector2(50, 50))
				st.add_vertex(f.origin + f.basis.x * poly[k].x + f.basis.y * poly[k].y)
	return _add_mesh(st.commit(), mat, heights)


# Half-round neon tube along the frames.
func _tube(frames: Array[Transform3D], at: Vector2, r: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 6
	for i in range(frames.size() - 1):
		for j in range(SIDES):
			var quad: Array = []
			for c: Array in [[frames[i], j], [frames[i + 1], j], [frames[i + 1], j + 1], [frames[i], j + 1]]:
				var f: Transform3D = c[0]
				var ang := TAU * float(c[1]) / float(SIDES)
				var n := f.basis.x * cos(ang) + f.basis.y * sin(ang)
				quad.append([f.origin + f.basis.x * at.x + f.basis.y * at.y + n * r, n])
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(quad[k][1])
				st.add_vertex(quad[k][0])
	_add_mesh(st.commit(), mat, Vector2.ZERO)


# A box with chamfered edges. Chamfers borrow the normals of the faces they join, so they catch light softly.
func _draw_box(size: Vector3, pos: Vector3, basis: Basis, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	var c := minf(0.09, minf(size.x, minf(size.y, size.z)) * 0.25)
	var add := func(pts: Array, normals: Array, worn: float) -> void:
		var flat: Vector3 = (normals[0] + normals[1] + normals[2]).normalized()
		var face := flat.abs().max_axis_index()
		var u := Vector3.BACK if face == 0 else Vector3.RIGHT
		var v := Vector3.BACK if face == 1 else Vector3.UP
		var idx := [0, 1, 2] if pts.size() == 3 else [0, 1, 2, 0, 2, 3]
		if (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(flat) > 0.0:
			idx.reverse()
		for k: int in idx:
			st.set_color(Color(1.0, worn, 0.0))
			st.set_normal(normals[k])
			st.set_tangent(Plane(u, 1.0 if flat.cross(u).dot(v) >= 0.0 else -1.0))
			st.set_uv(Vector2(pts[k].dot(u), pts[k].dot(v)))
			st.set_uv2(Vector2(50, 50))
			st.add_vertex(pts[k])
	var corner := func(axis: int, s: Vector3) -> Vector3:      # the corner of the face on `axis`, pulled in by the chamfer
		var p := (h - Vector3.ONE * c) * s
		p[axis] = h[axis] * s[axis]
		return p
	var n := func(axis: int, s: Vector3) -> Vector3:
		var r := Vector3.ZERO
		r[axis] = s[axis]
		return r
	for axis in range(3):
		var b := (axis + 1) % 3
		var d := (axis + 2) % 3
		for sa: float in [-1.0, 1.0]:
			var ring: Array = []
			for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var sg := Vector3.ZERO
				sg[axis] = sa
				sg[b] = k.x
				sg[d] = k.y
				ring.append(sg)
			add.call(ring.map(func(g: Vector3) -> Vector3: return corner.call(axis, g)), ring.map(func(g: Vector3) -> Vector3: return n.call(axis, g)), 0.0)
			for sb: float in [-1.0, 1.0]:                     # the edge shared with the face on axis b
				var e0 := Vector3.ZERO
				e0[axis] = sa
				e0[b] = sb
				e0[d] = -1.0
				var e1 := e0
				e1[d] = 1.0
				add.call([corner.call(axis, e0), corner.call(axis, e1), corner.call(b, e1), corner.call(b, e0)], [n.call(axis, e0), n.call(axis, e1), n.call(b, e1), n.call(b, e0)], 1.0)
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				var g := Vector3(x, y, z)
				add.call([corner.call(0, g), corner.call(1, g), corner.call(2, g)], [n.call(0, g), n.call(1, g), n.call(2, g)], 1.0)
	var mi := _add_mesh(st.commit(), mat, Vector2.ZERO)
	mi.transform = Transform3D(basis.orthonormalized(), pos)


func _add_mesh(mesh: Mesh, mat: Material, heights: Vector2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = 1 << (LANE_LAYER - 1)
	if heights != Vector2.ZERO:
		mi.set_instance_shader_parameter("wall_heights", heights)
	add_child(mi)
	return mi
