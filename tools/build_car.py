# Builds the game-ready car from the source AE86 scan-quality model.
# Run: blender -b -P tools/build_car.py
# Source: "Toyota AE86 Sprinter Trueno Zenki" by Martin Trafas (Bexxie), CC-BY-4.0 — see assets/CREDITS.md
import bpy, os
from mathutils import Matrix, Vector

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "flowstate", "assets")
RATIO = {  # share of triangles kept, by material
    "Primary": 0.7, "Secondary": 0.6, "Trim1": 0.16, "Trim2": 0.25, "LampCovers": 0.25, "Reflector": 0.25,
    "TailightFrame": 0.5, "Windows": 0.35, "TireMaterial": 0.06, "RimMaterial": 0.16, "Brake_Disc": 0.1,
    "BrakeCaliper": 0.06, "Interior": 0.06, "InteriorPlastic": 0.03, "InteriorPlastic2": 0.06,
    "SteeringWheel": 0.08, "Seatbelt": 0.0, "Shadow": 0.0,
}
TEX = 1024

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "meshes", "ae86.glb"))
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in meshes:
    m = o.matrix_world.copy()
    o.parent = None
    o.data = o.data.copy()
    o.data.transform(m)
    o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)

pts = [v.co for o in meshes for v in o.data.vertices]
lo = Vector([min(p[i] for p in pts) for i in range(3)]); hi = Vector([max(p[i] for p in pts) for i in range(3)])
print("BOUNDS", lo, hi)
front = next(o for o in meshes if "Trueno" in o.name)
fy = sum((v.co.y for v in front.data.vertices)) / len(front.data.vertices)
scale = 4.2 / (hi.y - lo.y)                                   # real AE86 length, metres
centre = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
fix = Matrix.Scale(scale, 4) @ Matrix.Translation(-centre)
if fy < centre.y:                                             # exporter maps Blender +Y to Godot -Z (forward)
    fix = Matrix.Rotation(3.14159265, 4, "Z") @ fix

groups = {}
for o in meshes:
    o.data.transform(fix)
    mat = o.data.materials[0].name.split(".")[0].replace(" ", "_")
    r = RATIO.get(mat, 1.0)
    if r <= 0.0:
        bpy.data.objects.remove(o); continue
    if r < 1.0:
        bpy.context.view_layer.objects.active = o
        o.select_set(True)
        w = o.modifiers.new("weld", "WELD"); w.merge_threshold = 0.0004
        d = o.modifiers.new("dec", "DECIMATE"); d.ratio = r
        for md in ("weld", "dec"): bpy.ops.object.modifier_apply(modifier=md)
        o.select_set(False)
    part = next((n for n in ("FL_Wheel", "FR_Wheel", "RL_Wheel", "RR_Wheel", "Headlights") if o.name.startswith(n)), "Body")
    groups.setdefault(part, []).append(o)

total = 0
for part, objs in groups.items():
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = objs[0]
    name = "Hub" + part[:2] if "Wheel" in part else part       # a "_Wheel" suffix makes Godot import a VehicleWheel3D
    o.name = name; o.data.name = name
    if "Wheel" in part:                                       # origin on the hub so it can spin
        vs = [v.co for v in o.data.vertices]
        c = Vector([(min(v[i] for v in vs) + max(v[i] for v in vs)) / 2 for i in range(3)])
        o.data.transform(Matrix.Translation(-c)); o.location = c
        print(part, "hub", c, "radius", (max(v[2] for v in vs) - min(v[2] for v in vs)) / 2)
    n = sum(len(p.vertices) - 2 for p in o.data.polygons); total += n
    print("PART", part, n)
print("TOTAL TRIS", total)
for im in bpy.data.images:
    if im.size[0] > TEX or im.size[1] > TEX:
        im.scale(min(TEX, im.size[0]), min(TEX, im.size[1]))
out = os.path.join(ROOT, "neon", "car.glb")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_image_format="JPEG", export_jpeg_quality=88, export_tangents=True, export_yup=True)
print("SIZE MB", os.path.getsize(out) / 1e6)
