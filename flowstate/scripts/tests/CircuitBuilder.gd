extends Node3D

# ============================================================================
#  CircuitBuilder — a long, PROPER directional track for FLOWSTATE
# ----------------------------------------------------------------------------
#  A clear point-to-point course: START gate -> one channelled racing line ->
#  FINISH gate. Direction is never ambiguous because the whole lane is lined with
#  CONTINUOUS SIDE BARRIERS plus forward arrow chevrons — you follow the corridor.
#
#  Built with a moving "cursor" (Transform3D: travel = -basis.z, right = basis.x,
#  up = basis.y) advanced piece by piece, so straights, arcs, ramps, LOOPS, and
#  wall sections chain seamlessly at any heading. There is NO floor under the
#  course: leaving the lane is a fall, and RunManager respawns at the last checkpoint.
#
#  Built around 018 (handling): bends sized for drifting, jumps that land into the
#  next piece, two LOOPS on the only road, a broken road between ride walls, a climb
#  and a big drop, and two FORKS where a wall ride or a ramp jump cuts a bend off.
# ============================================================================

const LANE_W := 12.0
const DECK_T := 1.0
const BARRIER_T := 0.6
const BARRIER_H := 2.5
const SEG_LEN := 4.0

# --- Visual theming (014_Track_Visual_Baseline / 04_Art_Direction: dark world,
#     glowing cyan edge lines). Every colour is @export so the whole palette is
#     tunable live in the inspector. Defaults are dark + high-contrast — no muddy
#     mid-tones — with subtle hue separation so section TYPES stay distinguishable.
@export_group("Track Palette")
@export var col_deck: Color = Color(0.10, 0.10, 0.18)      ## track surface — dark, cool
@export var col_accent: Color = Color(0.10, 0.13, 0.22)    ## arcs / sweeping turns — slightly bluer
@export var col_ramp: Color = Color(0.15, 0.12, 0.10)      ## ramps / humps — slightly warm
@export var col_pad: Color = Color(0.09, 0.16, 0.16)       ## landing pads — slight teal (reads "safe")
@export var col_wall: Color = Color(0.22, 0.12, 0.30)      ## walls / barriers — saturated purple, clearly distinct from deck
@export var col_loop: Color = Color(0.16, 0.10, 0.21)      ## loops — distinct purple
@export_group("Edge Lines")
@export var col_edge: Color = Color(0.0, 1.0, 0.8)         ## emissive FLOOR edge-line colour (04 cyan)
@export var edge_emission_energy: float = 2.0              ## edge-line glow intensity
@export var edge_width: float = 0.4                        ## width of the glowing strip
@export var edge_margin: float = 0.35                      ## inset from the lane edge
@export var edge_lift: float = 0.06                        ## lift above the deck (avoids z-fighting)
@export var col_wall_edge: Color = Color(0.9, 0.05, 0.78)  ## emissive WALL-top colour — true magenta (high blue) so it doesn't read red
@export var wall_edge_emission_energy: float = 1.4         ## wall-top glow intensity
@export_group("Loop Clearance")
@export var loop_front_cut: float = 2.2   ## cut loop FRONT slabs below this height — the jump-in entry gap (unchanged)
@export var loop_lip_height: float = 4.2  ## front slabs below this are thinned, so the car clears the edge when it drives out under it
@export var loop_lip_thickness: float = 0.12
@export var loop_back_cut: float = 4.5    ## cut loop BACK slabs below this — clears the descending-back off the approach lane (anti-scrape)
@export_group("Arrows")
@export var col_arrow: Color = Color(0.0, 1.0, 0.8)        ## forward chevron colour
@export var arrow_emission_energy: float = 1.4

# Surface materials — assigned in _build_materials() (called from _build, AFTER the
# @export palette is applied by the scene/inspector). Field initialisers can't read
# exports, so these stay declared-only here.
var _mat_deck: Material
var _mat_accent: Material
var _mat_ramp: Material
var _mat_pad: Material
var _mat_wall: Material
var _mat_loop: Material
var _mat_arrow: Material
var _mat_edge: Material
var _mat_wall_edge: Material

var _bare: Array[bool] = [false, false]   # left / right side laid without a barrier: lanes joining, or a ride wall there
var _on_cut := false                      # laying a shortcut beside the main road


func _ready() -> void:
	_build()


func _build() -> void:
	_build_materials()
	var cur := Transform3D(Basis.IDENTITY, Vector3(0, 0, 22))

	cur = _straight(cur, 12.0, _mat_deck)              # lead-in deck under the spawn (vehicle at z=16)
	_add_start_line(cur)

	# 1. Launch straight into a banked drift sweeper.
	cur = _straight(cur, 100.0, _mat_deck, true)
	cur = _checkpoint(cur, 0)
	cur = _arc(cur, 36.0, 100.0, 1, _mat_accent, 0.0, 14.0)

	# 2. First jump: off the ramp, over the drop.
	cur = _straight(cur, 26.0, _mat_deck, true)
	cur = _jump(cur, 16.0, 3.0, 20.0, 78.0)
	cur = _checkpoint(cur, 1)

	# 3. Linked drift, right then left, straight into loop #1.
	cur = _arc(cur, 32.0, 110.0, -1, _mat_accent)
	cur = _arc(cur, 32.0, 60.0, 1, _mat_accent)
	cur = _straight(cur, 34.0, _mat_deck, true)
	cur = _cork_loop(cur, 13.0, 17.0)
	cur = _straight(cur, 26.0, _mat_deck, true)
	cur = _checkpoint(cur, 2)

	# 4. FORK: the road drifts round the drop, a ride wall crosses it.
	cur = _fork(cur, 32.0, -1, _wall_cut)
	cur = _straight(cur, 50.0, _mat_deck, true)
	cur = _checkpoint(cur, 3)

	# 5. Hairpin into the broken road between two ride walls.
	cur = _arc(cur, 30.0, 150.0, -1, _mat_accent)
	cur = _broken_corridor(cur)
	cur = _checkpoint(cur, 4)

	# 6. FORK: the road drifts round, a ramp jumps straight over.
	cur = _arc(cur, 34.0, 90.0, 1, _mat_accent)
	cur = _straight(cur, 24.0, _mat_deck, true)
	cur = _fork(cur, 32.0, 1, _jump_cut)
	cur = _straight(cur, 70.0, _mat_deck, true)
	cur = _checkpoint(cur, 5)

	# 7. Climbing drift, then the big drop.
	cur = _arc(cur, 38.0, 190.0, -1, _mat_accent, 10.0, 8.0)
	cur = _straight(cur, 30.0, _mat_deck, true)
	cur = _jump(cur, 0.0, 0.0, 14.0, 105.0, 10.0)
	cur = _checkpoint(cur, 6)

	# 8. Linked drift into loop #2, the big one.
	cur = _arc(cur, 30.0, 70.0, 1, _mat_accent)
	cur = _arc(cur, 30.0, 70.0, -1, _mat_accent)
	cur = _straight(cur, 30.0, _mat_deck, true)
	cur = _cork_loop(cur, 16.0, 19.0)
	cur = _straight(cur, 26.0, _mat_deck, true)
	cur = _checkpoint(cur, 7)

	# 9. Last drift, then burn the boost to the line.
	cur = _arc(cur, 36.0, 90.0, 1, _mat_accent, 0.0, 14.0)
	cur = _straight(cur, 120.0, _mat_deck, true)
	_add_finish_line(cur)
	_plaza(cur, 40.0)


# ============================================================================
#  Composite sections
# ============================================================================

# A real 360° LOOP-DE-LOOP. The car drives in grounded, up the front, fully inverted over the top,
# and down — a pure vertical circle (which drives perfectly at speed: no bleed). The trick to ENTRY:
# a full loop's descending back hangs low across the approach and blocks a grounded car, so we OMIT
# those low back-bottom slabs (cut where the point is behind the entry AND low) — the car then drives
# straight in unobstructed. The rest of the circle is intact, so it's a genuine loop. `radius` sets
# the size; the loop returns the cursor advanced forward past it (a turn should follow to flow out).
func _real_loop(cur: Transform3D, radius: float, segments: int) -> Transform3D:
	var fwd := -cur.basis.z
	var up := cur.basis.y
	var right := cur.basis.x
	var base := cur.origin
	var centre := base + up * radius
	# Flat deck running through/under the loop: it catches you coming out the bottom of the circle, and
	# (since both bottoms are cut) lets you drive straight under if you don't jump in.
	var deck_len := radius * 2.0 + 16.0
	_add_box(Vector3(LANE_W, DECK_T, deck_len), base + fwd * (deck_len * 0.5) - up * (DECK_T * 0.5), cur.basis, _mat_deck)
	_side_barriers(cur, deck_len, cur.basis)   # outside the ring; without them the next section's barrier is a blunt end to hit
	for i in range(segments):
		var ang := TAU * float(i) / float(segments)
		var p := centre - up * cos(ang) * radius + fwd * sin(ang) * radius
		# Cut the low bottoms so a grounded car can drive in/out. ASYMMETRIC: the FRONT keeps a low cut
		# (jump in onto it above the cut), but the descending BACK is cut HIGHER — its low slabs otherwise
		# hang over the approach lane at ~car-roof height and the car scrapes them before entering. The
		# car still rides the back down to loop_back_cut, then drops the rest to the under-deck.
		var height := (p - base).dot(up)
		var is_back := (p - base).dot(fwd) < 0.0
		if height < (loop_back_cut if is_back else loop_front_cut):
			continue
		var inward := (up * cos(ang) - fwd * sin(ang)).normalized()
		var tangent := (up * sin(ang) + fwd * cos(ang)).normalized()
		var basis := Basis(right, inward, -tangent)
		var seg_len := TAU * radius / float(segments) + 0.7
		var thick := loop_lip_thickness if not is_back and height < loop_lip_height else 0.6
		_add_box(Vector3(LANE_W, thick, seg_len), p - inward * (thick * 0.5), basis, _mat_loop)
		# Glowing edge strips on the inner (driving) face — a cyan ring around the loop.
		for s: float in [-1.0, 1.0]:
			var ep := p + right * (s * (LANE_W * 0.5 - edge_margin)) + inward * edge_lift
			_add_edge_box(Vector3(edge_width, 0.05, seg_len), ep, basis)
	var nc := cur
	nc.origin += fwd * deck_len
	return nc


# Up a ramp (or straight off the edge), over a gap and down onto a landing pad `drop` lower.
func _jump(cur: Transform3D, ramp_len: float, rise: float, gap: float, pad_len: float, drop: float = 0.0) -> Transform3D:
	var lip := _ramp(cur, ramp_len, rise, _mat_ramp) if ramp_len > 0.0 else cur
	var pad := Transform3D(cur.basis, lip.origin - cur.basis.z * gap - Vector3.UP * (rise + drop))
	_gap_sills(lip, pad)
	return _straight(pad, pad_len, _mat_pad, true)


# A LOOP you drive straight into and out of. Its axis is turned a little, so holding the wheel straight carries
# the car `shift` to the right on the way round: the exit lies beside the entry and nothing has to be cut away.
func _cork_loop(cur: Transform3D, radius: float, shift: float) -> Transform3D:
	var up := cur.basis.y
	var lean := asin(shift / (TAU * radius))
	var round_dir := (-cur.basis.z).rotated(up, lean)
	var axis := cur.basis.x.rotated(up, lean)
	var frames: Array[Transform3D] = []
	var n := int(TAU * radius / 1.5)
	for i in range(n + 1):
		var ang := TAU * float(i) / float(n)
		var inward := up * cos(ang) - round_dir * sin(ang)
		var travel := (round_dir * cos(ang) + up * sin(ang)) * cos(lean) + axis * sin(lean)
		var at := cur.origin + round_dir * (sin(ang) * radius) + up * ((1.0 - cos(ang)) * radius) + axis * (shift / cos(lean) * float(i) / float(n))
		frames.append(Transform3D(Basis(travel.cross(inward), inward, -travel), at))
	_ribbon(frames, LANE_W, _mat_loop)
	for side: float in [-1.0, 1.0]:
		_wall_ribbon(frames, side)
	_edge_lines_frames(frames)
	return Transform3D(cur.basis, frames[-1].origin)


# The road swings out towards `dir` (1 left, -1 right) and back in one long drift, while a shortcut runs straight across the
# drop inside the bend. Both leave and join along the same line. `shortcut` builds the middle of the cut.
func _fork(cur: Transform3D, radius: float, dir: int, shortcut: Callable) -> Transform3D:
	var hw := LANE_W * 0.5 + 0.75
	var split := acos((radius - hw) / (radius + hw))           # where the two lanes have moved a lane apart
	var lead := (radius + hw) * sin(split)
	var inner := 1 if dir > 0 else 0                           # the side of the road that faces the cut
	_bare[inner] = true
	var c := _arc(cur, radius, rad_to_deg(split), dir, _mat_accent)
	_bare[inner] = false
	c = _arc(c, radius, 90.0 - rad_to_deg(split), dir, _mat_accent)
	c = _arc(c, radius, 180.0, -dir, _mat_accent)
	c = _arc(c, radius, 90.0 - rad_to_deg(split), dir, _mat_accent)
	_bare[inner] = true
	var out := _arc(c, radius, rad_to_deg(split), dir, _mat_accent)
	_bare[inner] = false
	_on_cut = true
	shortcut.call(cur, lead, radius * 4.0 - lead * 2.0, inner)
	_on_cut = false
	return out


# Shortcut 1: a ride wall from the split to the far side, with nothing under it in between.
func _wall_cut(cur: Transform3D, lead: float, span: float, wall_side: int) -> void:
	var length := lead + span
	var side := float(wall_side * 2 - 1)
	_add_wall(Vector3(1.0, 14.0, length), cur.origin - cur.basis.z * (length * 0.5) + cur.basis.x * (side * (LANE_W * 0.5 + 0.5)) + cur.basis.y * 7.0, cur.basis)
	_bare = [true, true]
	var lip := _straight(cur, lead, _mat_deck, true)
	_bare = [false, false]
	var pad := Transform3D(cur.basis, lip.origin - cur.basis.z * span)
	_gap_sills(lip, pad)
	_bare[1 - wall_side] = true
	_straight(pad, lead, _mat_pad, true)
	_bare = [false, false]


# Shortcut 2: a ramp that throws the car across.
func _jump_cut(cur: Transform3D, lead: float, span: float, outer: int) -> void:
	const RAMP := 16.0
	const EARLY := 5.0                                         # the landing starts this far before the lanes meet
	_bare[1 - outer] = true
	var c := _straight(cur, lead, _mat_deck, true)
	_bare = [false, false]
	var pad := _jump(c, RAMP, 4.0, span - RAMP - EARLY, EARLY)
	_bare[1 - outer] = true
	_straight(pad, lead, _mat_pad, true)
	_bare = [false, false]


# Slabs of road with drops between them and a ride wall down each side: jump from slab to slab, or stay on
# the walls and hop across. A flat jump carries about 50 m, so the slabs are long enough to land on.
func _broken_corridor(cur: Transform3D) -> Transform3D:
	const HEIGHT := 16.0
	const GAP := 28.0
	const RUNOUT := 52.0                                       # open road past the walls: a wall jump at the very end still lands on it
	for slab: Array in [[0.0, 30.0, 0.0], [GAP, 46.0, 0.0], [GAP, 24.0, RUNOUT]]:
		var length: float = slab[0] + slab[1]
		for side: float in [-1.0, 1.0]:
			_add_wall(Vector3(1.0, HEIGHT, length), cur.origin - cur.basis.z * (length * 0.5) + cur.basis.x * (side * (LANE_W * 0.5 + 0.5)) + cur.basis.y * (HEIGHT * 0.5), cur.basis)
		var deck := Transform3D(cur.basis, cur.origin - cur.basis.z * slab[0])
		if slab[0] > 0.0:
			_gap_sills(cur, deck)
		_bare = [true, true]
		cur = _straight(deck, slab[1], _mat_deck, true)
		_bare = [false, false]
		if slab[2] > 0.0:
			cur = _straight(cur, slab[2], _mat_pad, true)
	return cur


# Marks both lips of a gap. NeonBuilder draws them.
func _gap_sills(_lip: Transform3D, _pad: Transform3D) -> void:
	pass


# Ride the left wall, then wall-jump (Q) off it across an open GAP onto the landing pad. Miss = fall,
# respawn at the last checkpoint.
func _wall_jump_gap(cur: Transform3D, wall_len: float, gap: float, pad_len: float) -> Transform3D:
	var fwd := -cur.basis.z
	var hw := LANE_W * 0.5
	# Wall straight: deck + tall ride-wall on the LEFT, a normal barrier on the right.
	var mid := cur.origin + fwd * (wall_len * 0.5)
	_add_box(Vector3(LANE_W, DECK_T, wall_len), mid - cur.basis.y * (DECK_T * 0.5), cur.basis, _mat_deck)
	_add_wall(Vector3(1.0, 16.0, wall_len), mid - cur.basis.x * (hw + 0.5) + cur.basis.y * 8.0, cur.basis)
	_add_wall(Vector3(BARRIER_T, BARRIER_H, wall_len), mid + cur.basis.x * (hw + BARRIER_T * 0.5) + cur.basis.y * (BARRIER_H * 0.5), cur.basis)
	var wall_end := cur
	wall_end.origin += fwd * wall_len
	_edge_lines_seg(cur, wall_end)
	var c := cur
	c.origin += fwd * (wall_len + gap)                 # cross the gap (no deck)
	# Landing pad (teal) with barriers.
	var pmid := c.origin + fwd * (pad_len * 0.5)
	_add_box(Vector3(LANE_W, DECK_T, pad_len), pmid - c.basis.y * (DECK_T * 0.5), c.basis, _mat_pad)
	_side_barriers(c, pad_len, c.basis)
	var nc := c
	nc.origin += fwd * pad_len
	_edge_lines_seg(c, nc)
	return nc


# ============================================================================
#  Basic section builders (travel = -basis.z, right = basis.x, up = basis.y)
# ============================================================================

func _straight(cur: Transform3D, length: float, mat: Material, arrows: bool = false) -> Transform3D:
	var fwd := -cur.basis.z
	var mid := cur.origin + fwd * (length * 0.5)
	_add_box(Vector3(LANE_W, DECK_T, length), mid - cur.basis.y * (DECK_T * 0.5), cur.basis, mat)
	_side_barriers(cur, length, cur.basis)
	if arrows:
		_arrows_along(cur, length)
	var nc := cur
	nc.origin += fwd * length
	_edge_lines_seg(cur, nc)
	return nc


func _ramp(cur: Transform3D, length: float, rise: float, mat: Material) -> Transform3D:
	var fwd := -cur.basis.z
	var slope := atan2(rise, length)
	var deck_len := sqrt(length * length + rise * rise)
	var deck_basis := cur.basis.rotated(cur.basis.x.normalized(), slope)
	var mid := cur.origin + fwd * (length * 0.5) + cur.basis.y * (rise * 0.5)
	_add_box(Vector3(LANE_W, DECK_T, deck_len), mid - deck_basis.y * (DECK_T * 0.5), deck_basis, mat)
	var hw := LANE_W * 0.5
	for side: float in [-1.0, 1.0]:
		var bc: Vector3 = mid + cur.basis.x * (side * (hw + BARRIER_T * 0.5)) + deck_basis.y * (BARRIER_H * 0.5)
		_add_wall(Vector3(BARRIER_T, BARRIER_H, deck_len), bc, deck_basis)
	var nc := cur
	nc.origin += fwd * length + cur.basis.y * rise
	_edge_lines_seg(Transform3D(deck_basis, cur.origin), Transform3D(deck_basis, nc.origin))
	return nc


# `dir`: 1 turns left, -1 right. `rise` climbs evenly through the turn, `bank_deg` leans the road into it.
func _arc(cur: Transform3D, radius: float, sweep_deg: float, dir: int, mat: Material, rise: float = 0.0, bank_deg: float = 0.0) -> Transform3D:
	var arclen := deg_to_rad(absf(sweep_deg)) * radius
	var segs := maxi(2, int(ceil(arclen / SEG_LEN)))
	var seg_len := arclen / segs
	var step := deg_to_rad(sweep_deg / float(segs)) * float(dir)
	var c := cur
	var frames: Array[Transform3D] = []
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var f := c
		f.origin.y += rise * smoothstep(0.0, 1.0, t)
		var ease_len := 12.0 / arclen                      # the lean fades in and out over 12 m
		f.basis = f.basis.rotated(f.basis.z, deg_to_rad(bank_deg) * dir * smoothstep(0.0, ease_len, t) * smoothstep(0.0, ease_len, 1.0 - t))
		frames.append(f)
		if i < segs:
			c.origin += (-c.basis.z) * seg_len
			c.basis = c.basis.rotated(c.basis.y.normalized(), step)
	_ribbon(frames, LANE_W, mat)
	_edge_lines_frames(frames)
	for k in range(2):
		if not _bare[k]:
			_wall_ribbon(frames, float(k * 2 - 1))
			_wall_top_strip(frames, float(k * 2 - 1))
	c.origin.y += rise
	return c


func _side_barriers(cur: Transform3D, length: float, basis: Basis) -> void:
	var fwd := -basis.z
	var hw := LANE_W * 0.5
	var mid := cur.origin + fwd * (length * 0.5)
	for side: float in [-1.0, 1.0]:
		if _bare[int(side > 0.0)]:
			continue
		var bc: Vector3 = mid + basis.x * (side * (hw + BARRIER_T * 0.5)) + basis.y * (BARRIER_H * 0.5)
		_add_wall(Vector3(BARRIER_T, BARRIER_H, length), bc, basis)


func _arrows_along(cur: Transform3D, length: float) -> void:
	var fwd := -cur.basis.z
	var n := maxi(1, int(length / 24.0))
	for i in range(n):
		var t := (float(i) + 0.5) * (length / float(n))
		var p := cur.origin + fwd * t + cur.basis.y * 0.06
		for side: float in [-1.0, 1.0]:
			var b := cur.basis.rotated(cur.basis.y.normalized(), deg_to_rad(35.0 * side))
			# Visual-only (_add_edge_box, no collision) — arrows are decoration; the car must not hit them.
			_add_edge_box(Vector3(0.4, 0.12, 3.2), p + cur.basis.x * (side * 0.9), b, _mat_arrow)


func _plaza(cur: Transform3D, depth: float) -> void:
	var fwd := -cur.basis.z
	var center := cur.origin + fwd * (depth * 0.5)
	_add_box(Vector3(40, DECK_T, depth), center - cur.basis.y * (DECK_T * 0.5), cur.basis, _mat_accent)
	_add_wall(Vector3(40, 6, 1), cur.origin + fwd * depth + cur.basis.y * 3.0, cur.basis)


# ============================================================================
#  Primitives
# ============================================================================

func _add_box(size: Vector3, position: Vector3, basis: Basis, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis.orthonormalized(), position)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	if mat != null:
		mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	return body


func _ribbon(frames: Array[Transform3D], width: float, mat: Material) -> void:
	if frames.size() < 2:
		return
	var hw := width * 0.5
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var a_l := a.origin - a.basis.x * hw
		var a_r := a.origin + a.basis.x * hw
		var b_l := b.origin - b.basis.x * hw
		var b_r := b.origin + b.basis.x * hw
		for tri in [[a_l, a_r, b_r], [a_l, b_r, b_l]]:
			for p: Vector3 in tri:
				st.add_vertex(p)
				faces.append(p)
	st.generate_normals()
	_commit_surface(st, faces, mat)


func _wall_ribbon(frames: Array[Transform3D], side: float) -> void:
	if frames.size() < 2:
		return
	var hw := LANE_W * 0.5
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var a_b := a.origin + a.basis.x * (side * hw)
		var a_t := a_b + a.basis.y * BARRIER_H
		var b_b := b.origin + b.basis.x * (side * hw)
		var b_t := b_b + b.basis.y * BARRIER_H
		for tri in [[a_b, a_t, b_t], [a_b, b_t, b_b]]:
			for p: Vector3 in tri:
				st.add_vertex(p)
				faces.append(p)
	st.generate_normals()
	_commit_surface(st, faces, _mat_wall)


func _commit_surface(st: SurfaceTool, faces: PackedVector3Array, mat: Material) -> void:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	if mat != null:
		mi.material_override = mat
	body.add_child(mi)
	add_child(body)


func _make_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


# ============================================================================
#  Emissive edge lines (014) — glowing cyan strips along the lane edges.
#  Visual ONLY: a MeshInstance3D with no StaticBody/collision, lifted slightly
#  above the deck. They make the racing line unmistakable and give the M5
#  ComicPostFX Sobel pass bright edges to ink. They never touch the car.
# ============================================================================

# Two-frame convenience for straight/ramp/deck sections.
func _edge_lines_seg(a: Transform3D, b: Transform3D) -> void:
	var frames: Array[Transform3D] = [a, b]
	_edge_lines_frames(frames)


# Glowing strip down each lane edge, following the given path frames (so it curves
# with arcs and tilts with ramps automatically).
func _edge_lines_frames(frames: Array[Transform3D]) -> void:
	if frames.size() < 2:
		return
	_edge_ribbon(frames, -1.0)
	_edge_ribbon(frames, 1.0)


func _edge_ribbon(frames: Array[Transform3D], side: float) -> void:
	var off := (LANE_W * 0.5 - edge_margin) * side
	var sw := edge_width
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var a_in := a.origin + a.basis.x * (off - sw * 0.5) + a.basis.y * edge_lift
		var a_out := a.origin + a.basis.x * (off + sw * 0.5) + a.basis.y * edge_lift
		var b_in := b.origin + b.basis.x * (off - sw * 0.5) + b.basis.y * edge_lift
		var b_out := b.origin + b.basis.x * (off + sw * 0.5) + b.basis.y * edge_lift
		for tri in [[a_in, a_out, b_out], [a_in, b_out, b_in]]:
			for p: Vector3 in tri:
				st.add_vertex(p)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_edge
	add_child(mi)


# Single thin emissive strip oriented to an arbitrary basis (used for loop segments
# and wall tops). Visual only. Defaults to the cyan floor-edge material.
func _add_edge_box(size: Vector3, position: Vector3, basis: Basis, mat: Material = null) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat if mat != null else _mat_edge
	mi.transform = Transform3D(basis.orthonormalized(), position)
	add_child(mi)


# Builds a wall box (_mat_wall) PLUS a magenta glow strip along its top edge, so EVERY
# straight/ramp/ride/corridor/gap wall reads consistently. position = wall CENTRE; size.y
# = wall height; basis.y = up. (Curved arc walls use _wall_top_strip instead.)
func _add_wall(size: Vector3, position: Vector3, basis: Basis) -> void:
	_add_box(size, position, basis, _mat_wall)
	var top := position + basis.y * (size.y * 0.5 + edge_lift)
	_add_edge_box(Vector3(size.x + 0.1, 0.14, size.z), top, basis, _mat_wall_edge)


# Magenta glow strip along the TOP of an arc's side wall, following the wall frames.
# Makes curved walls read as walls (distinct from the cyan floor lines). Visual only.
func _wall_top_strip(frames: Array[Transform3D], side: float) -> void:
	if frames.size() < 2:
		return
	var hw := LANE_W * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var a_o := a.origin + a.basis.x * (side * hw) + a.basis.y * BARRIER_H
		var a_i := a_o - a.basis.x * (side * edge_width)
		var b_o := b.origin + b.basis.x * (side * hw) + b.basis.y * BARRIER_H
		var b_i := b_o - b.basis.x * (side * edge_width)
		for tri in [[a_o, a_i, b_i], [a_o, b_i, b_o]]:
			for p: Vector3 in tri:
				st.add_vertex(p)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_wall_edge
	add_child(mi)


func _make_emissive(color: Color, energy: float = 0.8) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # edge strips are single-sided ribbons — must show from above
	return mat


func _build_materials() -> void:
	_mat_deck = _make_mat(col_deck)
	_mat_accent = _make_mat(col_accent)
	_mat_ramp = _make_mat(col_ramp)
	_mat_pad = _make_mat(col_pad)
	_mat_wall = _make_mat(col_wall)
	_mat_loop = _make_mat(col_loop)
	_mat_arrow = _make_emissive(col_arrow, arrow_emission_energy)
	_mat_edge = _make_emissive(col_edge, edge_emission_energy)
	_mat_wall_edge = _make_emissive(col_wall_edge, wall_edge_emission_energy)


# ============================================================================
#  Run markers (groups read by RunManager)
# ============================================================================

const START_GROUP := "start_line"
const FINISH_GROUP := "finish_line"
const CHECKPOINT_GROUP := "checkpoints"

var _mat_start := _make_trigger_mat(Color(0.20, 1.00, 0.40))
var _mat_finish := _make_trigger_mat(Color(1.00, 0.85, 0.10))
var _mat_checkpoint := _make_trigger_mat(Color(0.00, 1.00, 0.80))


func _add_start_line(cur: Transform3D) -> void:
	_trigger(cur, Vector3(LANE_W, 8.0, 1.0), START_GROUP, -1, _mat_start)


func _add_finish_line(cur: Transform3D) -> void:
	_trigger(cur, Vector3(LANE_W, 8.0, 1.0), FINISH_GROUP, -1, _mat_finish)


func _checkpoint(cur: Transform3D, index: int) -> Transform3D:
	_trigger(cur, Vector3(LANE_W, 8.0, 1.0), CHECKPOINT_GROUP, index, _mat_checkpoint)
	return cur


func _trigger(cur: Transform3D, size: Vector3, group: String, index: int, mat: Material) -> void:
	var area := Area3D.new()
	area.transform = Transform3D(cur.basis.orthonormalized(), cur.origin + cur.basis.y * (size.y * 0.5))
	area.collision_layer = 0
	area.collision_mask = 1
	area.monitoring = true
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	area.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	area.add_child(mi)
	area.add_to_group(group)
	if index >= 0:
		area.set_meta("checkpoint_index", index)
	add_child(area)


func _make_trigger_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.22)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat
