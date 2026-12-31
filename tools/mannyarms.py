"""Builds the first-person arm from Epic's UE5 Mannequin (Manny) template mesh.

    python mannyarms.py <dir with manny.npz and reference.json> <out-dir>

The mesh, skeleton and weights are Epic's (Unreal Engine template "Examples").
"""
import json
import os
import sys
from collections import Counter
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

SRC, OUT = Path(sys.argv[1]), Path(sys.argv[2])
data = np.load(SRC / "manny.npz")
bones = json.load(open(SRC / "reference.json"))["profiles"]["manny"]
names = [b["name"] for b in bones]
world = []
for b in bones:
    q = b["rotation"]
    local = Matrix.Translation(b["position"]) @ Quaternion((q[3], q[0], q[1], q[2])).to_matrix().to_4x4()
    world.append(local if b["parent"] < 0 else world[b["parent"]] @ local)
# The bone reference is in Unreal's left handed space, the mesh export is not: mirror the bones.
FLIP = Vector((1.0, -1.0, 1.0))
where = {n: world[i].translation * FLIP for i, n in enumerate(names)}


def under(i, root):
    while i >= 0:
        if names[i] == root:
            return True
        i = bones[i]["parent"]
    return False


def ours(i):
    n = names[i]
    if not under(i, "upperarm_r"):
        return None
    if not under(i, "hand_r"):
        # One game bone per stretch of the arm, so the forearm can twist gradually.
        if not under(i, "lowerarm_r"):
            return "upper"
        return {"lowerarm_twist_01_r": "wr", "lowerarm_twist_02_r": "mid"}.get(n, "fore")
    for f, finger in enumerate(["index", "middle", "ring", "pinky"]):
        for k in range(3):
            if n.startswith("%s_0%d" % (finger, k + 1)):
                return "f%d_%d" % (f, k)
    for k in range(3):
        if n.startswith("thumb_0%d" % (k + 1)):
            return "t%d" % k
    return "hand"


verts = data["vertices"]  # already right handed in the export
vw, upw = {}, {}
for (v, b), w in zip(data["indices"].tolist(), data["weights"].tolist()):
    if b >= len(bones) or v >= len(verts):
        raise SystemExit("indices are not (vertex, bone): %d %d" % (v, b))
    o = ours(b)
    if o:
        vw.setdefault(v, {}).setdefault(o, 0.0)
        vw[v][o] += w
        if not under(b, "lowerarm_r") and o == "arm":
            upw[v] = upw.get(v, 0.0) + w

wrist = where["hand_r"]
fwd = (where["middle_01_r"] - wrist).normalized()
across = where["pinky_01_r"] - where["index_01_r"]
x = (across - fwd * across.dot(fwd)).normalized()
z = -fwd
y = z.cross(x).normalized()
if (where["thumb_02_r"] - wrist).dot(y) > 0:
    y, x = -y, -x
    print("flipped")


def to_hand(p):
    d = Vector(p) - wrist
    return Vector((d.dot(x), d.dot(y), d.dot(z))) * 0.01




pos, tris = {}, []
for t in data["triangles"].tolist():
    if all(sum(vw.get(i, {}).values()) > 0.6 for i in t):
        tris.append(t)
used = sorted({i for t in tris for i in t})
index = {v: n for n, v in enumerate(used)}
for v in used:
    pos[v] = to_hand(verts[v].tolist())


# Manny's arm reads as a stick from behind the eyes: thicken it around its own bones, most
# through the middle of the forearm, not at all at the wrist, so the glove still fits.
_elbow, _shoulder = to_hand(where["lowerarm_r"]), to_hand(where["upperarm_r"])
for v in used:
    total = sum(vw[v].values())
    arm_share = sum(w for bone, w in vw[v].items() if bone in ("wr", "mid", "fore", "upper")) / total
    if arm_share <= 0.0:
        continue
    best = None
    for a0, b0 in ((Vector(), _elbow), (_elbow, _shoulder)):
        d = b0 - a0
        t = max(0.0, min(1.0, (pos[v] - a0).dot(d) / d.length_squared))
        on = a0 + d * t
        if best is None or (pos[v] - on).length < (pos[v] - best[0]).length:
            best = (on, (on - Vector()).length)
    on, along = best
    ease = max(0.0, min(1.0, along / (_elbow.length * 0.55)))
    pos[v] = on + (pos[v] - on) * (1.0 + 0.24 * ease * ease * (3.0 - 2.0 * ease) * arm_share)


def B(g):
    return Vector((g.x, -g.z, g.y))


# Separate shells of the mannequin: find them so plates and joints can be coloured apart.
parent = {v: v for v in used}


def find(v):
    while parent[v] != v:
        parent[v] = parent[parent[v]]
        v = parent[v]
    return v


for t in tris:
    for v in t[1:]:
        parent[find(v)] = find(t[0])
shells = Counter(find(t[0]) for t in tris)
print("verts", len(used), "tris", len(tris), "shells", len(shells), shells.most_common(30))
print("length to elbow %.3f, hand %.3f" % (to_hand(where["lowerarm_r"]).length, to_hand(where["middle_01_r"]).length))

bpy.ops.wm.read_factory_settings(use_empty=True)
me = bpy.data.meshes.new("hand")
# Keep the triangle winding in step with Epic's normals after the mirror.
corners = data["normals"].reshape(-1, 3, 3)
agree = 0
for n, t in enumerate(data["triangles"][:4000].tolist()):
    a, b, c = (Vector(verts[i].tolist()) for i in t)
    agree += 1 if (b - a).cross(c - a).dot(Vector(corners[n][0].tolist())) > 0 else -1
winding = (0, 1, 2) if agree > 0 else (0, 2, 1)
print("winding", agree, winding)
faces = [[index[t[i]] for i in winding] for t in tris]
me.from_pydata([B(pos[v]) for v in used], [], faces)
assert len(me.polygons) == len(tris), "triangles were dropped"
order = ["hand"] + ["f%d_%d" % (f, k) for f in range(4) for k in range(3)] + ["t%d" % k for k in range(3)] + ["wr", "mid", "fore", "upper"]
ARMY = os.environ.get("STOCK") != "1"   # STOCK=1 builds the plain mannequin look
# Army paint keeps Epic's mesh and only changes what each of its pieces is made of.
for name in (["glove_fabric", "glove_armor", "sleeve"] if ARMY else ["manny_shell", "manny_joint"]):
    me.materials.append(bpy.data.materials.new(name))
# Epic's own vertex normals, turned with the pose.
corner = data["normals"].reshape(-1, 3, 3)
keep_t = [n for n, t in enumerate(data["triangles"].tolist()) if all(sum(vw.get(i, {}).values()) > 0.6 for i in t)]
normals = []
for n, t in zip(keep_t, tris):
    for c in winding:
        v = t[c]
        d = Vector(corner[n][c].tolist())
        g = Vector((d.dot(x), d.dot(y), d.dot(z)))
        normals.append(B(g).normalized())
# The pieces of the right arm, by triangle count: palm, elbow and finger pads are the dark
# parts of the stock mannequin; the two long plates are the arm itself.
JOINTS, ARMS = {2352, 1668, 334, 320}, {4093, 2544, 2742}
for p, t in zip(me.polygons, tris):
    p.use_smooth = True
    count = shells[find(t[0])]
    p.material_index = 1 if count in JOINTS else (2 if ARMY and count in ARMS and pos[t[0]].z > 0.02 else 0)
me.normals_split_custom_set(normals)
ob = bpy.data.objects.new("hand", me)
if ARMY:
    from mathutils import noise
    CAMO = [(0.066, 0.072, 0.042), (0.125, 0.112, 0.066), (0.058, 0.044, 0.026), (0.200, 0.178, 0.115)]

    def camo(p):
        def n(scale, off):
            q = Vector((p.x * scale, p.y * scale, p.z * scale * 0.7)) + Vector((off, off * 1.7, off * 0.3))
            return noise.noise(q) + 0.5 * noise.noise(q * 2.3)

        c = CAMO[0]
        for scale, off, level, k in [(22, 1.0, 0.02, 1), (27, 7.0, 0.3, 2), (46, 13.0, 0.42, 3)]:
            if n(scale, off) > level:
                c = CAMO[k]
        return (*c, 1.0)

    colours = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    for v in used:
        colours.data[index[v]].color = camo(pos[v])
    me.color_attributes.active_color = colours
bpy.context.collection.objects.link(ob)
for n in order:
    ob.vertex_groups.new(name=n)
for v in used:
    total = sum(vw[v].values())
    for bone, w in vw[v].items():
        ob.vertex_groups[bone].add([index[v]], w / total, "REPLACE")

joint = {}
for f, finger in enumerate(["index", "middle", "ring", "pinky"]):
    pts = [to_hand(where["%s_0%d_r" % (finger, k)]) for k in (1, 2, 3)]
    pts.append(pts[2] + (pts[2] - pts[1]) * 0.8)
    for k in range(3):
        joint["f%d_%d" % (f, k)] = (pts[k], pts[k + 1])
pts = [to_hand(where["thumb_0%d_r" % k]) for k in (1, 2, 3)]
pts.append(pts[2] + (pts[2] - pts[1]) * 0.8)
for k in range(3):
    joint["t%d" % k] = (pts[k], pts[k + 1])
joint["hand"] = (Vector(), Vector((0, 0, -0.06)))
ELBOW = to_hand(where["lowerarm_r"])
joint["wr"] = (to_hand(where["lowerarm_twist_01_r"]), Vector())
joint["mid"] = (to_hand(where["lowerarm_twist_02_r"]), to_hand(where["lowerarm_twist_01_r"]))
joint["fore"] = (ELBOW, to_hand(where["lowerarm_twist_02_r"]))
joint["upper"] = (to_hand(where["upperarm_r"]), ELBOW)

arm = bpy.data.armatures.new("rig")
rig = bpy.data.objects.new("rig", arm)
bpy.context.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
made = {}
for n in order:
    e = arm.edit_bones.new(n)
    e.head, e.tail = B(joint[n][0]), B(joint[n][1])
    made[n] = e
for n in order[1:-4]:   # the four arm bones stand alone: the game places each one
    k = int(n[-1])
    made[n].parent = made["hand" if k == 0 else n[:-1] + str(k - 1)]
bpy.ops.object.mode_set(mode="OBJECT")
ob.parent = rig
ob.modifiers.new("skin", "ARMATURE").object = rig
bpy.ops.export_scene.gltf(filepath=str(OUT / "hand.glb"), export_format="GLB", export_yup=True,
                          export_skins=True, export_animations=False, export_apply=False,
                          export_materials="EXPORT", export_image_format="NONE",
                          export_vertex_color="ACTIVE")
