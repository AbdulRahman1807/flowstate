# Builds the brutalist concrete kit (metres, Blender Z-up -> Godot Y-up; Blender +Y = Godot -Z = travel).
# Run: blender -b -P tools/build_kit.py
# Material slots: concrete, neon (recessed light slots), window (glazing), sign (light boxes on towers), beacon (roof lights).
# Vertex colour: R = ambient occlusion baked from the piece itself, G = 1 on bevels (edge wear).
import bpy, bmesh, os, math, random
from mathutils import Vector
from mathutils.bvhtree import BVHTree

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "flowstate", "assets", "neon", "kit.glb")
bpy.ops.wm.read_factory_settings(use_empty=True)
CONCRETE, NEON, WINDOW, SIGN, BEACON = range(5)
MATS = [bpy.data.materials.new(n) for n in ("concrete", "neon", "window", "sign", "beacon")]

rnd = random.Random(3)
RAYS = []                                       # cosine-weighted hemisphere around +Z
for i in range(28):
    r = math.sqrt((i + 0.5) / 28); a = i * 2.399963
    RAYS.append(Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))))


def prism(bm, pts, axis, a, b, mat=0):
    """Extrude a 2D polygon from a to b along axis ('x','y','z')."""
    def v(p, t): return {"x": (t, p[0], p[1]), "y": (p[0], t, p[1]), "z": (p[0], p[1], t)}[axis]
    lo = [bm.verts.new(v(p, a)) for p in pts]; hi = [bm.verts.new(v(p, b)) for p in pts]
    fs = [bm.faces.new(lo[::-1]), bm.faces.new(hi)]
    n = len(pts)
    fs += [bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i])) for i in range(n)]
    for f in fs: f.material_index = mat
    return fs


def box(bm, x0, x1, y0, y1, z0, z1, mat=0):
    return prism(bm, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], "z", z0, z1, mat)


def finish(name, bm, bevel=0.12, ao_dist=14.0, noao=()):
    """Bevels the concrete, bakes AO and edge masks into vertex colour, box-projects metric UVs."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel > 0:
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.link_faces[0].material_index == 0 and e.link_faces[1].material_index == 0
                 and e.calc_face_angle(0) > math.radians(28) and e.is_convex]
        r = bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, affect="EDGES", profile=0.5, clamp_overlap=True)
        worn = set(r["faces"])
    else: worn = set()
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4 and f not in worn])   # glTF tangents need tris / quads
    worn = {f for f in worn if f.is_valid}
    bm.normal_update()
    bm.faces.index_update()
    tree = BVHTree.FromBMesh(bm)
    flat = {}                                   # vertex -> normal of the main face it belongs to
    for f in bm.faces:
        if f not in worn:
            for v in f.verts: flat.setdefault(v, f.normal.copy())
    cols, norms, uvs = [], [], []
    for f in bm.faces:
        c = f.calc_center_median(); edge = f in worn
        q = f.normal.to_track_quat("Z", "Y")
        for l in f.loops:
            n = flat.get(l.vert, f.normal) if edge else f.normal
            norms.append(tuple(n))
            if f.material_index in (NEON, SIGN, BEACON): ao = 1.0
            else:
                d = c - l.vert.co; k = min(0.12, 1.5 / max(d.length, 0.01))
                p = l.vert.co + d * max(k, 0.02) + f.normal * 0.06; o = 0.0
                for ray in RAYS:
                    h = tree.ray_cast(p, q @ ray, ao_dist)
                    if h[0] is not None: o += 1.0 - h[3] / ao_dist
                ao = max(1.0 - o / len(RAYS) * 1.15, 0.0)
            cols.append((ao, 1.0 if edge else 0.0, 0.0, 1.0))
            n, p = f.normal, l.vert.co          # 1 UV unit = 1 m, V up on walls
            uvs.append((p.x, p.y) if abs(n.z) > 0.7 else ((p.y, p.z) if abs(n.x) > abs(n.y) else (p.x, p.z)))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    for m in MATS: me.materials.append(m)
    uv = me.uv_layers.new(name="UVMap"); ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for i in range(len(cols)):
        uv.data[i].uv = uvs[i]; ca.data[i].color = cols[i]
    me.color_attributes.active_color = ca
    me.normals_split_custom_set(norms)
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    print("KIT", name, sum(len(p.vertices) - 2 for p in me.polygons), "dims", [round(v) for v in o.dimensions])
    return o


# ---------------------------------------------------------------------------------------------- track pieces

# PIER: carries the deck (top at z=0), splayed capital, twin blades running down into the fog.
bm = bmesh.new()
prism(bm, [(-6.4, 0), (6.4, 0), (6.4, -1.2), (3.6, -7), (-3.6, -7), (-6.4, -1.2)], "y", -1.6, 1.6)
for s in (-1, 1):
    prism(bm, [(s * 1.0, -6.9), (s * 3.6, -6.9), (s * 5.2, -90), (s * 1.6, -90)], "y", -1.3, 1.3)
    prism(bm, [(s * 3.2, -7.2), (s * 3.9, -7.2), (s * 5.6, -90), (s * 4.6, -90)], "y", -0.35, 0.35)
for z in (-26, -46, -66): box(bm, -4.4, 4.4, -0.8, 0.8, z - 2.2, z)
finish("Pier", bm, 0.16)

# FIN: a leaning blade with a vertical light slot on the lane side (+X faces the lane). Base z=-60, top +46.
bm = bmesh.new()
prism(bm, [(0, -60), (0, 30), (-3.5, 46), (-13, 46), (-13, 38), (-9, 18), (-9, -60)], "y", -1.1, 1.1)
for s in (-1, 1): box(bm, -0.25, 0.32, s * 0.42 - 0.16, s * 0.42 + 0.16, 2.6, 27.4)          # housing either side of the slot
for z in (-14, -4, 6, 16, 26, 36): box(bm, -9.6 if z < 18 else -13.4, -0.35, -1.35, 1.35, z - 0.45, z + 0.45)   # pour joints
prism(bm, [(-3, 33), (-6.5, 41), (-11.5, 41), (-11.5, 37), (-8.6, 24)], "y", -1.6, 1.6)      # raised cheek
box(bm, -0.1, 0.12, -0.16, 0.16, 3, 27, NEON)
finish("Fin", bm, 0.14)

# PORTAL: squat legs and a very deep, coffered lintel. Clear opening 18 x 12 m.
# PortalTall lifts the lintel for the hop corridors, where the car leaves the walls up to 18 m high.
for name, up in (("Portal", 0), ("PortalTall", 12)):
    bm = bmesh.new()
    for s in (-1, 1):
        prism(bm, [(s * 9, -30), (s * 9, 12.2 + up), (s * 16, 12.2 + up), (s * 16, 4 + up), (s * 13, -30)], "y", -3.0, 3.0)
        for y in (-3.0, 3.0): prism(bm, [(s * 10.4, -20), (s * 10.4, 10.5 + up), (s * 14.4, 10.5 + up), (s * 14.4, 4 + up), (s * 12.2, -20)], "y", y - 0.35, y + 0.35)
    prism(bm, [(-20, 12 + up), (20, 12 + up), (22, 15 + up), (22, 24 + up), (-22, 24 + up), (-22, 15 + up)], "y", -4.0, 4.0)
    for i in (-4, -3, 3, 4): box(bm, i * 5.0 - 0.45, i * 5.0 + 0.45, -4.5, 4.5, 14.8 + up, 24.6 + up)
    box(bm, -10.5, 10.5, -4.35, 4.35, 14.6 + up, 22.6 + up)                                   # flat panel: carries the painted number
    for i in range(-6, 7): box(bm, i * 1.4 - 0.2, i * 1.4 + 0.2, -3.6, 3.6, 11.72 + up, 12.1 + up) if i else None   # soffit ribs
    box(bm, -8.6, 8.6, -0.18, 0.18, 11.60 + up, 11.80 + up, NEON)
    for s in (-1, 1): box(bm, s * 8.93 - 0.1, s * 8.93 + 0.1, -0.18, 0.18, 0.4, 12.0 + up, NEON)
    finish(name, bm, 0.18)

# BRIDGE: a monstrous ribbed beam that crosses overhead. Underside at z=0.
bm = bmesh.new()
prism(bm, [(-9, 3), (-6, 0), (6, 0), (9, 3), (9, 14), (-9, 14)], "x", -90, 90)
for i in range(-14, 15): prism(bm, [(-9.8, 2.6), (-6.3, -0.9), (6.3, -0.9), (9.8, 2.6), (9.8, 14.8), (-9.8, 14.8)], "x", i * 6 - 0.5, i * 6 + 0.5)
for s in (-1, 1): box(bm, -90, 90, s * 9.5 - 0.7, s * 9.5 + 0.7, 9.0, 10.6)
finish("Bridge", bm, 0.2)


# CRADLE: a slab with a circular void, one either side of a loop. Loop radius 13 -> void 15. Centre z=0 at the loop centre.
def cradle(name, r):
    bm = bmesh.new(); n = 56; t = 1.6
    W, B, T = r + 15, -(r + 60), r + 13
    outer = []
    for i in range(n):
        a = 2 * math.pi * i / n; d = (math.cos(a), math.sin(a))
        k = min((W / abs(d[0])) if abs(d[0]) > 1e-6 else 1e9, ((T if d[1] > 0 else r + 14) / abs(d[1])) if abs(d[1]) > 1e-6 else 1e9)
        outer.append((d[0] * k, d[1] * k))
    inner = [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)) for i in range(n)]
    for i in range(n):
        j = (i + 1) % n
        prism(bm, [inner[i], outer[i], outer[j], inner[j]], "x", -t, t)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001)
    seen = {}
    for f in list(bm.faces):                                   # drop the internal walls between segments
        seen.setdefault(tuple(sorted((round(v.co.x, 3), round(v.co.y, 3), round(v.co.z, 3)) for v in f.verts)), []).append(f)
    for fs in seen.values():
        if len(fs) > 1: bmesh.ops.delete(bm, geom=fs, context="FACES_ONLY")
    for s in (-1, 1):
        box(bm, -t - 0.8, t + 0.8, s * W - 4, s * W + 4, B, T + 5)
        for z in range(int(-r), int(T), 6): box(bm, -t - 1.2, t + 1.2, s * W - 4.4, s * W + 4.4, z - 0.4, z + 0.4)
    for i in range(0, n, 2):                                   # radial ribs around the void
        a = 2 * math.pi * (i + 0.5) / n; ca, sa = math.cos(a), math.sin(a); w = 0.32
        pts = [((r + 1.0) * ca - w * sa, (r + 1.0) * sa + w * ca), ((r + 1.0) * ca + w * sa, (r + 1.0) * sa - w * ca),
               ((r + 9.0) * ca + w * sa, (r + 9.0) * sa - w * ca), ((r + 9.0) * ca - w * sa, (r + 9.0) * sa + w * ca)]
        prism(bm, pts, "x", -t - 0.7, t + 0.7)
    for i in range(n):                                         # neon ring just inside the void
        a0, a1 = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        q = [((r - e) * math.cos(a), (r - e) * math.sin(a)) for e, a in ((0.02, a0), (0.24, a0), (0.24, a1), (0.02, a1))]
        prism(bm, q, "x", -0.16, 0.16, NEON)
    finish(name, bm, 0.14)
cradle("Cradle13", 15.0)
cradle("Cradle16", 18.0)

# ---------------------------------------------------------------------------------------------- procedural towers
BASE, DETAIL = -90, -48                           # nothing finer than a plain wall below DETAIL: it is lost in the haze


def mass(bm, x0, x1, y0, y1, z0, z1, style, fl=7.0, bay=6.0, d=1.5):
    """One building volume: a glazed core dressed with a structural facade."""
    zd = max(z0, DETAIL)
    if style == "solid":
        box(bm, x0, x1, y0, y1, z0, z1)
        for z in range(int(math.ceil(zd / 14.0)) * 14, int(z1), 14): box(bm, x0 - 0.3, x1 + 0.3, y0 - 0.3, y1 + 0.3, z - 0.3, z + 0.3)
        return
    box(bm, x0 + d, x1 - d, y0 + d, y1 - d, zd, z1 - 0.2, WINDOW)
    if z0 < DETAIL: box(bm, x0, x1, y0, y1, z0, DETAIL)
    nx, ny = max(1, round((x1 - x0) / bay)), max(1, round((y1 - y0) / bay))
    floors = max(1, round((z1 - zd) / fl)); fh = (z1 - zd) / floors
    if style in ("egg", "bands"):
        up = 0.45 if style == "egg" else 1.5                    # bands: deep balcony upstands
        for k in range(floors + 1):
            z = zd + k * fh
            box(bm, x0 + 0.35, x1 - 0.35, y0 + 0.35, y1 - 0.35, z - 0.45, min(z + up, z1 + 0.6))
    if style in ("egg", "ribs"):
        w = 0.42 if style == "egg" else 0.6
        for i in range(nx + 1):
            x = x0 + (x1 - x0) * i / nx; box(bm, max(x - w, x0), min(x + w, x1), y0, y1, zd, z1)
        for i in range(ny + 1):
            y = y0 + (y1 - y0) * i / ny; box(bm, x0, x1, max(y - w, y0), min(y + w, y1), zd, z1)
        if style == "ribs":
            for z in (zd, (zd + z1) * 0.5, z1): box(bm, x0 - 0.3, x1 + 0.3, y0 - 0.3, y1 + 0.3, z - 1.4, z + 1.4)
    if style == "bands":
        for x in (x0, x1):
            for y in (y0, y1): box(bm, x - 1.6 if x == x1 else x, x if x == x1 else x + 1.6, y - 1.6 if y == y1 else y, y if y == y1 else y + 1.6, zd, z1 + 1)


def roof(bm, R, x0, x1, y0, y1, z):
    """Parapet, plant rooms, vents, a mast with a warning light."""
    for s in ((x0, x1, y0, y0 + 0.7), (x0, x1, y1 - 0.7, y1), (x0, x0 + 0.7, y0, y1), (x1 - 0.7, x1, y0, y1)): box(bm, *s, z, z + 1.6)
    w, h = x1 - x0, y1 - y0
    for _ in range(R.randint(2, 4)):
        a, b = R.uniform(0.12, 0.32) * w, R.uniform(0.12, 0.32) * h
        cx, cy = R.uniform(x0 + a, x1 - a), R.uniform(y0 + b, y1 - b); t = R.uniform(2.5, 8)
        box(bm, cx - a * 0.8, cx + a * 0.8, cy - b * 0.8, cy + b * 0.8, z, z + t)
    cx, cy, t = (x0 + x1) / 2, (y0 + y1) / 2, R.uniform(14, 26)
    box(bm, cx - 0.3, cx + 0.3, cy - 0.3, cy + 0.3, z, z + t); box(bm, cx - 0.45, cx + 0.45, cy - 0.45, cy + 0.45, z + t, z + t + 0.9, BEACON)


def sign(bm, x, y, z0, z1, w, axis, out):
    """A light box bracketed off a wall. axis 'x' = the wall faces +-x."""
    s = 1 if out > 0 else -1
    if axis == "x":
        box(bm, min(x, x + s * 0.9), max(x, x + s * 0.9), y - w / 2 - 0.25, y + w / 2 + 0.25, z0 - 0.25, z1 + 0.25)
        box(bm, min(x + s * 0.88, x + s * 1.0), max(x + s * 0.88, x + s * 1.0), y - w / 2, y + w / 2, z0, z1, SIGN)
    else:
        box(bm, x - w / 2 - 0.25, x + w / 2 + 0.25, min(y, y + s * 0.9), max(y, y + s * 0.9), z0 - 0.25, z1 + 0.25)
        box(bm, x - w / 2, x + w / 2, min(y + s * 0.88, y + s * 1.0), max(y + s * 0.88, y + s * 1.0), z0, z1, SIGN)


def core(bm, x, y, w, z1, d=None):                               # stair / lift shaft standing proud of the facade
    d = d or w
    mass(bm, x - w / 2, x + w / 2, y - d / 2, y + d / 2, BASE, z1, "solid")
    for k in range(3): box(bm, x - w / 2 - 0.05 + 0.6, x + w / 2 + 0.05 - 0.6, y - d / 2 - 0.12, y + d / 2 + 0.12, z1 - 4 - k * 5, z1 - 2.6 - k * 5, WINDOW)


def megablock(bm, R):
    t = R.choice([84, 105, 126])
    mass(bm, -19, 19, -19, 19, BASE, t, "egg")
    for sx in (-1, 1):
        for sy in (-1, 1): core(bm, sx * 19, sy * 19, 9, t + (12 if sx * sy > 0 else 4))
    roof(bm, R, -17, 17, -17, 17, t); sign(bm, 23.5, 19, 40, 76, 5, "x", 1)

def slab(bm, R):
    t = R.choice([70, 90])
    mass(bm, -32, 24, -8, 8, BASE, t, "bands", fl=3.5)
    core(bm, 33, 0, 8, t + 14, 11)
    for z in range(-34, t - 4, 14): box(bm, 23, 30, -2, 2, z, z + 3.2)            # link bridges, Trellick style
    roof(bm, R, -31, 23, -7, 7, t + 0.6); sign(bm, 33, -5.5, 30, 66, 4.5, "y", -1)

def ziggurat(bm, R):
    z, w = BASE, 22.0
    for k, h in enumerate((92, 26, 22, 18, 14)):
        mass(bm, -w, w, -w * 0.8, w * 0.8, z, z + h, "bands" if k % 2 else "egg", fl=3.5 if k % 2 else 7)
        z += h; box(bm, -w - 0.8, w + 0.8, -w * 0.8 - 0.8, w * 0.8 + 0.8, z - 0.9, z + 1.3); w -= 3.8
    core(bm, -15, 0, 8, z + 10); roof(bm, R, -w - 3, w + 3, -w * 0.8 - 2, w * 0.8 + 2, z + 1)

def overhang(bm, R):
    core(bm, 0, 0, 20, 30); z = 6
    for k in range(5):                                                          # grows as it rises
        w = 15 + k * 3.2; mass(bm, -w, w, -w * 0.75, w * 0.75, z, z + 10.5, "ribs" if k % 2 else "bands", fl=3.5, bay=4)
        prism(bm, [(-w + 2.4, z - 3), (w - 2.4, z - 3), (w - 0.2, z), (-w + 0.2, z)], "y", -w * 0.7, w * 0.7); z += 13.5
    for s in (-1, 1): core(bm, s * 9, 0, 6, z + 9, 8)
    roof(bm, R, -20, 20, -15, 15, z - 3)

def cells(bm, R):
    t = 78; mass(bm, -13, 13, -13, 13, BASE, t, "solid")
    for k in range(20):                                                         # pods plugged into a shaft
        z = -44 + k * 6.1
        for ax in range(4):
            if R.random() < 0.22: continue
            o = R.uniform(-6, 6); L = R.uniform(5, 9.5); w = R.uniform(4.2, 6)
            if ax < 2:
                s = 1 if ax else -1; a, b = sorted((s * 12, s * (13 + L)))
                box(bm, a, b, o - w, o + w, z, z + 5.0); e = s * (13 + L)
                box(bm, min(e, e + s * 0.1), max(e, e + s * 0.1), o - w + 0.8, o + w - 0.8, z + 1, z + 4.2, WINDOW)
            else:
                s = 1 if ax == 3 else -1; a, b = sorted((s * 12, s * (13 + L)))
                box(bm, o - w, o + w, a, b, z, z + 5.0); e = s * (13 + L)
                box(bm, o - w + 0.8, o + w - 0.8, min(e, e + s * 0.1), max(e, e + s * 0.1), z + 1, z + 4.2, WINDOW)
    roof(bm, R, -12, 12, -12, 12, t); core(bm, 9, 9, 7, t + 16)

def ministry(bm, R):
    t = 96                                                                       # one block with a colossal square void
    for s in (-1, 1): mass(bm, s * 18 - 8, s * 18 + 8, -13, 13, BASE, t, "ribs", bay=2.6)
    mass(bm, -26, 26, -13.5, 13.5, t - 26, t + 8, "egg", fl=3.4, bay=4); mass(bm, -26, 26, -13.5, 13.5, BASE, 6, "ribs", bay=2.6)
    for x in (-6, 0, 6): box(bm, x - 0.8, x + 0.8, -3, 3, 0, t)
    roof(bm, R, -25, 25, -12, 12, t + 8); sign(bm, 0, -13.5, 74, 84, 34, "y", -1)

def twins(bm, R):
    for s, t in ((-1, 118), (1, 92)):
        mass(bm, s * 15 - 9, s * 15 + 9, -10, 10, BASE, t, "ribs" if s < 0 else "egg", fl=3.5, bay=3)
        core(bm, s * 15, 11.5, 6, t + 8); roof(bm, R, s * 15 - 8, s * 15 + 8, -9, 9, t)
    for z in (22, 46, 70): mass(bm, -7, 7, -6, 6, z, z + 7, "bands", fl=3.5); box(bm, -7, 7, -7, 7, z - 1.2, z)
    sign(bm, -24, 0, 50, 90, 5, "x", -1)

def drums(bm, R):
    for cx, cy, r, t in ((0, 0, 12, 110), (15, 9, 8.5, 84), (-14, 10, 8.5, 70), (3, -15, 7.5, 60)):
        n = 20; ring = lambda q: [(cx + q * math.cos(2 * math.pi * i / n), cy + q * math.sin(2 * math.pi * i / n)) for i in range(n)]
        prism(bm, ring(r - 1.1), "z", DETAIL, t, WINDOW); prism(bm, ring(r), "z", BASE, DETAIL)
        k = DETAIL
        while k < t + 1: prism(bm, ring(r), "z", k - 0.5, k + 1.3); k += 7
        prism(bm, ring(r + 0.9), "z", t - 1, t + 4)
        for i in range(0, n, 2):
            a = 2 * math.pi * i / n; x, y = cx + r * math.cos(a), cy + r * math.sin(a); box(bm, x - 0.45, x + 0.45, y - 0.45, y + 0.45, DETAIL, t)
    roof(bm, R, -5, 5, -5, 5, 114)

for i, fn in enumerate((megablock, slab, ziggurat, overhang, cells, ministry, twins, drums)):
    bm = bmesh.new(); fn(bm, random.Random(40 + i)); finish("Tower" + "ABCDEFGH"[i], bm, 0.22, 22.0)

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_tangents=True, export_yup=True, export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True)
print("SIZE MB", os.path.getsize(OUT) / 1e6)
