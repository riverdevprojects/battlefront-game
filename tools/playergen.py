"""Builds the first-person player models with Blender (the bpy module).

    python playergen.py <makehuman-data-dir> <out-dir>

Writes hand.glb (skinned, gloved right hand), arm_r.glb, arm_l.glb (sleeves) and carbine.glb.
The hand mesh, skeleton and weights come from MakeHuman's base mesh (CC0).
Everything is authored in the game's space: -Z forward, +Y up, metres.
"""
import json
import math
import sys
from pathlib import Path

import bpy  # must come first: it provides bmesh and mathutils
import bmesh
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

SRC, OUT = Path(sys.argv[1]), Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)


def B(v):
    """Game (x, y-up, z) -> Blender (x, y, z-up); the glTF exporter converts back."""
    return Vector((v[0], -v[2], v[1]))


def material(name, color, rough=0.6, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    if emit:
        p.inputs["Emission Color"].default_value = (*color, 1)
        p.inputs["Emission Strength"].default_value = emit
    return m


def mats():
    return {
        "gun_metal": material("gun_metal", (0.035, 0.037, 0.042), 0.42, 0.75),
        "gun_polymer": material("gun_polymer", (0.022, 0.023, 0.025), 0.62, 0.1),
        "gun_steel": material("gun_steel", (0.22, 0.22, 0.23), 0.3, 0.95),
        "gun_rubber": material("gun_rubber", (0.008, 0.008, 0.008), 0.92),
        "gun_glass": material("gun_glass", (0.03, 0.09, 0.1), 0.04, 0.6),
        "gun_reticle": material("gun_reticle", (1.0, 0.06, 0.03), 0.4, 0.0, 4.0),
        "gun_brass": material("gun_brass", (0.6, 0.42, 0.16), 0.3, 0.95),
        "glove_fabric": material("glove_fabric", (0.03, 0.031, 0.033), 0.9),
        "glove_leather": material("glove_leather", (0.018, 0.016, 0.015), 0.6),
        "glove_armor": material("glove_armor", (0.014, 0.014, 0.016), 0.45, 0.2),
        "sleeve": material("sleeve", (0.045, 0.052, 0.05), 0.95),
        "sleeve_trim": material("sleeve_trim", (0.04, 0.045, 0.035), 0.95),
        "strap": material("strap", (0.012, 0.012, 0.012), 0.85),
        "screen": material("screen", (0.9, 0.35, 0.08), 0.3, 0.0, 0.7),
    }


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def link(name, bm, materials, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in materials:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    return ob


def cube_uv(bm, scale=1.0):
    uv = bm.loops.layers.uv.verify()
    bm.normal_update()
    for f in bm.faces:
        n = f.normal
        a = max(range(3), key=lambda i: abs(n[i]))
        i, j = [k for k in range(3) if k != a]
        for loop in f.loops:
            loop[uv].uv = (loop.vert.co[i] * scale, loop.vert.co[j] * scale)


# --- hard surface kit --------------------------------------------------------------------

class Part:
    """One exported object, assembled from bevelled solids."""

    def __init__(self, name):
        self.name = name
        self.objs = []
        self.m = mats()

    def _finish(self, bm, mat, bevel, segs=2, cuts=()):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        ob = link("s", bm, [self.m[mat]], smooth=False)
        for c in cuts:
            mod = ob.modifiers.new("cut", "BOOLEAN")
            mod.operation = "DIFFERENCE"
            mod.solver = "EXACT"
            mod.object = c
        self._apply(ob)
        for c in cuts:
            bpy.data.objects.remove(c)
        if bevel > 0:
            mod = ob.modifiers.new("bevel", "BEVEL")
            mod.width = bevel
            mod.segments = segs
            mod.limit_method = "ANGLE"
            mod.angle_limit = math.radians(35)
            mod.use_clamp_overlap = True
            mod.harden_normals = False
            self._apply(ob)
        for p in ob.data.polygons:
            p.use_smooth = True
        mod = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        mod.weight = 100
        ob.data.set_sharp_from_angle(angle=math.radians(50))
        self._apply(ob)
        self.objs.append(ob)
        return ob

    def _apply(self, ob):
        bpy.context.view_layer.objects.active = ob
        for mod in list(ob.modifiers):
            bpy.ops.object.modifier_apply(modifier=mod.name)

    def side(self, mat, pts, width, x=0.0, bevel=0.0022, cuts=()):
        """A side profile, points (z, y), extruded across X."""
        bm = bmesh.new()
        a = [bm.verts.new(B((x - width / 2, y, z))) for z, y in pts]
        b = [bm.verts.new(B((x + width / 2, y, z))) for z, y in pts]
        n = len(pts)
        bm.faces.new(a)
        bm.faces.new(list(reversed(b)))
        for i in range(n):
            bm.faces.new((a[(i + 1) % n], a[i], b[i], b[(i + 1) % n]))
        return self._finish(bm, mat, bevel, cuts=cuts)

    def box(self, mat, c, size, rot=(0, 0, 0), bevel=0.0015, cuts=()):
        return self._finish(box_bm(c, size, rot), mat, bevel, cuts=cuts)

    def cyl(self, mat, c, r, length, axis="z", segs=28, r2=None, bevel=0.0009, bore=0.0, cuts=()):
        cuts = list(cuts)
        if bore:
            cuts.append(cutter_cyl(c, bore, length * 1.2, axis))
        return self._finish(cyl_bm(c, r, length, axis, segs, r2), mat, bevel, cuts=cuts)

    def done(self):
        bpy.ops.object.select_all(action="DESELECT")
        for o in self.objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = self.objs[0]
        if len(self.objs) > 1:
            bpy.ops.object.join()
        ob = self.objs[0]
        ob.name = self.name
        ob.data.name = self.name
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        cube_uv(bm)
        bm.to_mesh(ob.data)
        bm.free()
        return ob


def box_bm(c, size, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    r = (Matrix.Rotation(rot[2], 3, "Z") @ Matrix.Rotation(rot[1], 3, "Y")
         @ Matrix.Rotation(rot[0], 3, "X"))
    for v in bm.verts:
        # Blender axes of the unit cube map to game x, -z, y.
        g = Vector((v.co.x * size[0], v.co.z * size[1], -v.co.y * size[2]))
        v.co = B(r @ g + Vector(c))
    return bm


def cyl_bm(c, r, length, axis, segs, r2=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r,
                          radius2=r if r2 is None else r2, depth=length)
    for v in bm.verts:
        x, y, z = v.co
        g = {"z": (x, y, -z), "x": (z, y, x), "y": (x, z, -y)}[axis]
        v.co = B(Vector(g) + Vector(c))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def cutter_box(c, size, rot=(0, 0, 0), radius=0.0):
    """A slot-shaped cutter: rounded in the side (y, z) plane, straight along its own X."""
    w, h, d = size
    r = max(radius, 1e-5)
    outline = []
    for cy, cz, a0 in [(1, 1, 0), (-1, 1, 1), (-1, -1, 2), (1, -1, 3)]:
        for k in range(5):
            a = (a0 + k / 4) * math.pi / 2
            outline.append((cy * (h / 2 - r) + math.cos(a) * r, cz * (d / 2 - r) + math.sin(a) * r))
    rm = (Matrix.Rotation(rot[2], 3, "Z") @ Matrix.Rotation(rot[1], 3, "Y")
          @ Matrix.Rotation(rot[0], 3, "X"))
    bm = bmesh.new()
    n = len(outline)
    a = [bm.verts.new(B(rm @ Vector((-w / 2, y, z)) + Vector(c))) for y, z in outline]
    b = [bm.verts.new(B(rm @ Vector((w / 2, y, z)) + Vector(c))) for y, z in outline]
    bm.faces.new(a)
    bm.faces.new(list(reversed(b)))
    for i in range(n):
        bm.faces.new((a[(i + 1) % n], a[i], b[i], b[(i + 1) % n]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return link("cut", bm, [], smooth=False)


def cutter_cyl(c, r, length, axis="z", segs=20):
    return link("cut", cyl_bm(c, r, length, axis, segs), [], smooth=False)


def rail(p, y, z0, z1, width=0.021):
    """Picatinny rail from z0 back to z1 (z0 < z1), base at height y."""
    p.side("gun_metal", [(z0, y), (z1, y), (z1, y + 0.004), (z0, y + 0.004)], width * 0.75, bevel=0.0008)
    z = z0 + 0.003
    while z + 0.0052 < z1:
        bm_pts = [(-width * 0.39, 0.004), (-width * 0.5, 0.0062), (-width * 0.39, 0.0088),
                  (width * 0.39, 0.0088), (width * 0.5, 0.0062), (width * 0.39, 0.004)]
        bm = bmesh.new()
        a = [bm.verts.new(B((x, y + h, z))) for x, h in bm_pts]
        b = [bm.verts.new(B((x, y + h, z + 0.0052))) for x, h in bm_pts]
        bm.faces.new(a)
        bm.faces.new(list(reversed(b)))
        for i in range(6):
            bm.faces.new((a[(i + 1) % 6], a[i], b[i], b[(i + 1) % 6]))
        p._finish(bm, "gun_metal", 0.0005, segs=1)
        z += 0.01


# --- carbine -----------------------------------------------------------------------------

def carbine():
    reset()
    body = Part("body")
    # Upper receiver with ejection port, forward assist and brass deflector.
    body.side("gun_metal", [(-0.172, 0.012), (0.052, 0.012), (0.06, 0.022), (0.06, 0.05),
                            (0.048, 0.0615), (-0.172, 0.0615)], 0.038, bevel=0.004,
              cuts=[cutter_box((0.019, 0.033, -0.04), (0.008, 0.019, 0.056), radius=0.002)])
    body.box("gun_rubber", (0.0146, 0.033, -0.04), (0.001, 0.018, 0.054), bevel=0)
    body.side("gun_metal", [(-0.008, 0.02), (0.02, 0.02), (0.008, 0.047), (-0.008, 0.034)], 0.008, x=0.022)
    body.cyl("gun_metal", (0.024, 0.043, 0.032), 0.0062, 0.024, r2=0.005)
    for k in range(5):
        body.cyl("gun_metal", (0.024, 0.043, 0.041 + k * 0.0018), 0.0068, 0.0008, segs=20, bevel=0.0002)
    body.box("gun_metal", (0.0212, 0.0195, -0.04), (0.004, 0.005, 0.064))
    # Lower receiver, magazine well and controls.
    body.side("gun_metal", [(-0.142, 0.012), (0.062, 0.012), (0.075, 0.0), (0.078, -0.022),
                            (0.05, -0.028), (0.012, -0.022), (-0.052, -0.022), (-0.058, -0.056),
                            (-0.138, -0.056), (-0.136, -0.02)], 0.036, bevel=0.0035)
    body.side("gun_metal", [(-0.141, -0.047), (-0.052, -0.047), (-0.054, -0.06), (-0.14, -0.06)], 0.042, bevel=0.003)
    body.side("gun_metal", [(-0.125, -0.008), (-0.07, -0.008), (-0.072, -0.04), (-0.122, -0.04)], 0.040, bevel=0.0015)
    for s in (-1, 1):
        for z, y, r in [(-0.115, 0.004, 0.0042), (0.052, 0.004, 0.0042), (-0.014, -0.006, 0.0032),
                        (0.028, -0.008, 0.0032)]:
            body.cyl("gun_steel", (s * 0.0188, y, z), r, 0.0024, axis="x", segs=18, bore=r * 0.45)
        body.side("gun_metal", [(0.022, -0.004), (0.05, -0.007), (0.05, -0.0125), (0.022, -0.012)],
                  0.003, x=s * 0.0205, bevel=0.0008)
    body.cyl("gun_steel", (0.0205, -0.012, -0.035), 0.0058, 0.004, axis="x")
    body.box("gun_metal", (-0.0208, -0.008, -0.043), (0.004, 0.022, 0.011))
    # Trigger guard.
    body.side("gun_metal", [(-0.052, -0.022), (-0.044, -0.022), (-0.044, -0.048), (0.008, -0.05),
                            (0.016, -0.03), (0.022, -0.03), (0.012, -0.058), (-0.052, -0.055)],
              0.012, bevel=0.0018)
    # Pistol grip, raked, with finger swell and textured panels.
    grip = [(0.006, -0.018), (0.052, -0.018), (0.068, -0.03), (0.063, -0.042), (0.093, -0.122),
            (0.085, -0.129), (0.047, -0.129), (0.043, -0.12), (0.036, -0.09), (0.031, -0.082),
            (0.031, -0.072), (0.012, -0.036)]
    body.side("gun_polymer", grip, 0.029, bevel=0.0085)
    for s in (-1, 1):
        for k in range(7):
            y = -0.052 - k * 0.0095
            z = 0.042 + k * 0.0036
            body.box("gun_rubber", (s * 0.0146, y, z), (0.0016, 0.0042, 0.028), (-0.34, 0, 0), bevel=0.0006)
    # Handguard: a slim eight-sided tube with M-LOK slots and a full top rail.
    zc, ln, y = -0.305, 0.262, 0.031
    slots = []
    for k in range(5):
        z = -0.21 - k * 0.047
        for a in (0.0, -math.pi / 2, math.pi, -math.pi / 4, -3 * math.pi / 4):
            c = (math.cos(a) * 0.027, y + math.sin(a) * 0.027, z)
            slots.append(cutter_box(c, (0.016, 0.0085, 0.033), (0, 0, a), radius=0.0038))
    bm = bmesh.new()
    ring = []
    for i in range(8):
        a = math.tau * (i + 0.5) / 8
        ring.append((math.cos(a) * 0.028, y + math.sin(a) * 0.028))
    inner = [(x * 0.8, y + (yy - y) * 0.8) for x, yy in ring]
    loops = []
    for pts, z in [(ring, zc + ln / 2), (ring, zc - ln / 2), (inner, zc - ln / 2), (inner, zc + ln / 2)]:
        loops.append([bm.verts.new(B((px, py, z))) for px, py in pts])
    for j in range(4):
        a, b = loops[j], loops[(j + 1) % 4]
        for i in range(8):
            bm.faces.new((a[i], a[(i + 1) % 8], b[(i + 1) % 8], b[i]))
    body._finish(bm, "gun_metal", 0.0014, cuts=slots)
    body.cyl("gun_metal", (0, y, -0.172), 0.0305, 0.016, segs=16, bore=0.018, bevel=0.0018)
    for s in (-1, 1):
        for z in (-0.19, -0.425):
            body.cyl("gun_steel", (s * 0.0262, y - 0.008, z), 0.0034, 0.003, axis="x", segs=14, bore=0.0016)
    rail(body, 0.0575, -0.432, 0.048)
    # Vertical fore-grip: it keeps the support hand out in the open, below the handguard.
    body.box("gun_metal", (0, 0.001, -0.315), (0.024, 0.008, 0.052), bevel=0.0018)
    body.side("gun_polymer", [(-0.334, -0.002), (-0.298, -0.002), (-0.294, -0.098), (-0.3, -0.106),
                              (-0.33, -0.106), (-0.336, -0.098)], 0.027, bevel=0.0095)
    for k in range(6):
        body.cyl("gun_rubber", (0, -0.026 - k * 0.0135, -0.315), 0.0145, 0.004, axis="y", segs=24, bevel=0.0008)
    # Barrel, gas block and a ported muzzle brake.
    body.cyl("gun_steel", (0, 0.018, -0.5), 0.0082, 0.14)
    body.cyl("gun_metal", (0, 0.018, -0.455), 0.0115, 0.024)
    body.cyl("gun_metal", (0, 0.018, -0.572), 0.0108, 0.012)
    ports = [cutter_box((0, 0.018, z), (0.04, 0.0065, 0.0085), radius=0.002) for z in (-0.595, -0.611, -0.627)]
    body.cyl("gun_metal", (0, 0.018, -0.612), 0.0128, 0.07, segs=24, bevel=0.0012,
             cuts=ports + [cutter_cyl((0, 0.018, -0.645), 0.0058, 0.05)])
    # Buffer tube and collapsible stock.
    body.cyl("gun_metal", (0, 0.031, 0.135), 0.0145, 0.16)
    body.cyl("gun_steel", (0, 0.031, 0.066), 0.0178, 0.009, segs=10)
    # An open-framed stock: it sits right beside the eye, so it needs shape, not a flat flank.
    body.side("gun_polymer", [(0.135, 0.046), (0.262, 0.046), (0.276, 0.034), (0.276, -0.05),
                              (0.256, -0.058), (0.21, -0.016), (0.138, 0.012)], 0.03, bevel=0.0065,
              cuts=[cutter_box((0, -0.01, 0.238), (0.06, 0.028, 0.042), (0.45, 0, 0), radius=0.01),
                    cutter_box((0, 0.031, 0.215), (0.06, 0.011, 0.07), radius=0.005)])
    for s2 in (-1, 1):
        body.box("gun_metal", (s2 * 0.0158, 0.016, 0.21), (0.0024, 0.006, 0.108), bevel=0.001)
        body.cyl("gun_steel", (s2 * 0.0155, 0.0, 0.17), 0.0052, 0.003, axis="x", segs=14, bore=0.0028)
        for k in range(5):
            body.box("gun_rubber", (s2 * 0.0153, -0.006 - k * 0.0085, 0.263), (0.0016, 0.0036, 0.018), bevel=0.0006)
    body.side("gun_rubber", [(0.155, 0.046), (0.256, 0.046), (0.25, 0.054), (0.163, 0.054)], 0.024, bevel=0.003)
    for k in range(7):
        body.box("gun_polymer", (0, 0.0552, 0.172 + k * 0.012), (0.022, 0.0022, 0.0045), bevel=0.0007)
    body.box("gun_rubber", (0, -0.004, 0.28), (0.033, 0.104, 0.01), bevel=0.0045)
    # Charging-handle channel and serial plate.
    body.box("gun_steel", (-0.0193, 0.038, -0.11), (0.0006, 0.012, 0.042), bevel=0)
    # Holographic sight, its window centred on the sight line (y = 0.118).
    body.side("gun_metal", [(-0.052, 0.066), (0.03, 0.066), (0.03, 0.084), (0.016, 0.09),
                            (-0.046, 0.09), (-0.052, 0.082)], 0.038, bevel=0.0035)
    body.side("gun_metal", [(-0.04, 0.09), (0.008, 0.09), (0.008, 0.096), (-0.04, 0.096)], 0.03, bevel=0.0015)
    hood = [(-0.0245, 0.09), (-0.026, 0.13), (-0.019, 0.142), (0.019, 0.142), (0.026, 0.13), (0.0245, 0.09)]
    win = [(-0.0195, 0.0975), (-0.0205, 0.129), (-0.0155, 0.1365), (0.0155, 0.1365), (0.0205, 0.129), (0.0195, 0.0975)]
    for z, depth, grow in [(-0.022, 0.026, 1.0), (-0.036, 0.008, 1.09)]:
        bm = bmesh.new()
        loops = []
        for pts, zz in [(hood, z + depth / 2), (hood, z - depth / 2), (win, z - depth / 2), (win, z + depth / 2)]:
            g = grow if pts is hood else 1.0
            loops.append([bm.verts.new(B((px * g, 0.116 + (py - 0.116) * g, zz))) for px, py in pts])
        for j in range(4):
            a, b = loops[j], loops[(j + 1) % 4]
            for i in range(6):
                bm.faces.new((a[i], a[(i + 1) % 6], b[(i + 1) % 6], b[i]))
        body._finish(bm, "gun_metal", 0.0018)
    for s in (-1, 1):
        body.cyl("gun_metal", (s * 0.022, 0.079, -0.008), 0.0085, 0.008, axis="x", segs=20, bevel=0.0012)
        body.cyl("gun_steel", (s * 0.0265, 0.079, -0.008), 0.004, 0.002, axis="x", segs=8)
    body.box("gun_rubber", (-0.008, 0.078, 0.0305), (0.009, 0.007, 0.003))
    body.box("gun_rubber", (0.008, 0.078, 0.0305), (0.009, 0.007, 0.003))
    # Reticle: ring, centre dot and four ticks.
    for i in range(32):
        a = math.tau * i / 32
        body.box("gun_reticle", (math.cos(a) * 0.0052, 0.118 + math.sin(a) * 0.0052, -0.02),
                 (0.0011, 0.00042, 0.0002), (0, 0, a + math.pi / 2), bevel=0)
    body.cyl("gun_reticle", (0, 0.118, -0.02), 0.00055, 0.0002, segs=10, bevel=0)
    for dx, dy, w, h in [(0.0068, 0, 0.003, 0.00045), (-0.0068, 0, 0.003, 0.00045),
                         (0, -0.0068, 0.00045, 0.003), (0, 0.0068, 0.00045, 0.003)]:
        body.box("gun_reticle", (dx, 0.118 + dy, -0.02), (w, h, 0.0002), bevel=0)
    # Flip-up front sight, folded, and a weapon light on the left.
    body.box("gun_metal", (0, 0.071, -0.415), (0.022, 0.009, 0.026), bevel=0.002)
    body.box("gun_metal", (-0.032, 0.031, -0.385), (0.01, 0.016, 0.028))
    body.cyl("gun_metal", (-0.044, 0.031, -0.392), 0.0112, 0.07)
    body.cyl("gun_metal", (-0.044, 0.031, -0.435), 0.0142, 0.02, bore=0.0102, bevel=0.0015)
    body.cyl("gun_glass", (-0.044, 0.031, -0.437), 0.01, 0.002, bevel=0)
    body.cyl("gun_rubber", (-0.044, 0.031, -0.354), 0.0095, 0.008)
    objs = [body.done()]

    mag = Part("mag")
    curve = [(-0.033, 0.028), (0.029, 0.028), (0.03, -0.03), (0.024, -0.085), (0.012, -0.138),
             (-0.05, -0.128), (-0.04, -0.082), (-0.034, -0.03)]
    mag.side("gun_polymer", curve, 0.024, bevel=0.003)
    for s in (-1, 1):
        for dz in (-0.014, 0.0, 0.014):
            mag.side("gun_polymer", [(dz - 0.003, -0.012), (dz + 0.003, -0.012), (dz - 0.001, -0.07),
                                     (dz - 0.012, -0.12), (dz - 0.018, -0.119), (dz - 0.007, -0.068)],
                     0.0022, x=s * 0.0128, bevel=0.0009)
    mag.side("gun_rubber", [(-0.055, -0.127), (0.014, -0.139), (0.011, -0.151), (-0.058, -0.139)], 0.03, bevel=0.0035)
    mag.cyl("gun_brass", (0, 0.032, -0.002), 0.0046, 0.046)
    mag.cyl("gun_brass", (0, 0.032, -0.032), 0.0046, 0.016, r2=0.0016)
    objs.append(mag.done())

    handle = Part("handle")
    handle.box("gun_metal", (0, 0, -0.012), (0.012, 0.007, 0.046))
    handle.side("gun_metal", [(0.008, -0.004), (0.02, -0.004), (0.02, 0.005), (0.008, 0.005)], 0.05, bevel=0.0022)
    handle.box("gun_metal", (-0.024, 0.001, 0.012), (0.01, 0.012, 0.016), bevel=0.002)
    objs.append(handle.done())

    blower = Part("blower")
    blower.cyl("gun_steel", (-0.007, 0, -0.012), 0.0078, 0.046)
    objs.append(blower.done())

    trigger = Part("trigger")
    trigger.side("gun_steel", [(-0.003, 0.0), (0.004, 0.0), (0.001, -0.01), (0.002, -0.018),
                               (-0.004, -0.024), (-0.006, -0.022), (-0.003, -0.016), (-0.004, -0.008)],
                 0.0055, bevel=0.0009)
    objs.append(trigger.done())
    export(OUT / "carbine.glb")
    print("carbine tris", sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons))


def export(path, skins=False):
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True,
                              export_skins=skins, export_animations=False, export_apply=False,
                              export_materials="EXPORT", export_image_format="NONE",
                              export_vertex_color="ACTIVE")


# --- the other three guns ------------------------------------------------------------------

def trigger_part(at_height=0.022):
    t = Part("trigger")
    t.side("gun_steel", [(-0.003, 0.0), (0.004, 0.0), (0.001, -0.01), (0.002, -0.018), (-0.004, -at_height - 0.002),
                         (-0.006, -at_height), (-0.003, -0.015), (-0.004, -0.008)], 0.0055, bevel=0.0009)
    return t.done()


def pins(p, x, spots):
    for s in (-1, 1):
        for z, y, r in spots:
            p.cyl("gun_steel", (s * x, y, z), r, 0.0024, axis="x", segs=16, bore=r * 0.45)


def grip(p, profile, width, panel_y, panel_z, slope):
    p.side("gun_polymer", profile, width, bevel=0.0085)
    for s in (-1, 1):
        for k in range(7):
            p.box("gun_rubber", (s * width * 0.503, panel_y - k * 0.0095, panel_z + k * slope),
                  (0.0016, 0.0042, 0.028), (-0.3, 0, 0), bevel=0.0006)


def heavy():
    reset()
    b = Part("body")
    b.side("gun_metal", [(-0.195, 0.008), (0.07, 0.008), (0.08, 0.02), (0.08, 0.052), (0.062, 0.066), (-0.18, 0.066),
                         (-0.195, 0.052)], 0.05, bevel=0.005,
           cuts=[cutter_box((0.025, 0.038, -0.045), (0.009, 0.023, 0.062), radius=0.002),
                 cutter_box((-0.025, 0.04, -0.13), (0.006, 0.01, 0.1), radius=0.004)])
    b.box("gun_rubber", (0.0198, 0.038, -0.045), (0.001, 0.022, 0.06), bevel=0)
    b.side("gun_metal", [(-0.165, 0.008), (0.07, 0.008), (0.082, -0.026), (0.055, -0.032), (-0.05, -0.028),
                         (-0.056, -0.064), (-0.146, -0.064), (-0.144, -0.028)], 0.045, bevel=0.0038)
    b.side("gun_metal", [(-0.149, -0.054), (-0.05, -0.054), (-0.052, -0.068), (-0.148, -0.068)], 0.052, bevel=0.003)
    pins(b, 0.0232, [(-0.125, -0.004, 0.0045), (0.058, -0.006, 0.0045), (-0.02, -0.014, 0.0034)])
    b.side("gun_metal", [(-0.048, -0.028), (-0.04, -0.028), (-0.04, -0.056), (0.012, -0.06), (0.02, -0.036),
                         (0.027, -0.036), (0.016, -0.07), (-0.048, -0.066)], 0.012, bevel=0.0018)
    grip(b, [(0.008, -0.022), (0.058, -0.022), (0.072, -0.038), (0.068, -0.05), (0.098, -0.132), (0.09, -0.14),
             (0.048, -0.14), (0.036, -0.092), (0.032, -0.074), (0.012, -0.042)], 0.033, -0.062, 0.046, 0.0034)
    # Perforated round handguard between two clamp rings.
    holes = []
    for k in range(5):
        for n in range(8):
            a = math.tau * (n + 0.5 * (k % 2)) / 8
            holes.append(cutter_cyl((math.cos(a) * 0.028, 0.03 + math.sin(a) * 0.028, -0.235 - k * 0.055), 0.0001, 0.001))
            bpy.data.objects.remove(holes.pop())
            holes.append(cutter_box((math.cos(a) * 0.028, 0.03 + math.sin(a) * 0.028, -0.235 - k * 0.055),
                                    (0.014, 0.012, 0.03), (0, 0, a), radius=0.0058))
    b.cyl("gun_metal", (0, 0.03, -0.35), 0.028, 0.3, segs=32, bore=0.0235, cuts=holes)
    for z in (-0.203, -0.497):
        b.cyl("gun_metal", (0, 0.03, z), 0.0315, 0.016, segs=32, bore=0.016, bevel=0.0018)
    b.box("gun_metal", (0, -0.004, -0.48), (0.03, 0.014, 0.022), bevel=0.003)
    for s2 in (-1, 1):
        b.cyl("gun_steel", (s2 * 0.011, -0.007, -0.402), 0.0046, 0.145)
        b.box("gun_rubber", (s2 * 0.011, -0.007, -0.322), (0.012, 0.011, 0.02), bevel=0.0035)
    # Carry handle, notch rear sight and protected front post.
    b.side("gun_metal", [(-0.185, 0.064), (-0.165, 0.064), (-0.15, 0.098), (-0.012, 0.098), (0.008, 0.064),
                         (0.03, 0.064), (0.012, 0.114), (-0.165, 0.114)], 0.018, bevel=0.0045)
    b.cyl("gun_polymer", (0, 0.108, -0.082), 0.0105, 0.12, bevel=0.003)
    b.box("gun_metal", (0, 0.117, 0.012), (0.03, 0.008, 0.018), bevel=0.0018)
    for s2 in (-1, 1):
        b.box("gun_metal", (s2 * 0.0095, 0.1255, 0.015), (0.01, 0.009, 0.012), bevel=0.001)
    b.side("gun_metal", [(-0.505, 0.03), (-0.473, 0.03), (-0.482, 0.102), (-0.499, 0.102)], 0.018, bevel=0.003)
    for s2 in (-1, 1):
        b.side("gun_metal", [(-0.498, 0.1), (-0.482, 0.1), (-0.485, 0.129), (-0.495, 0.129)], 0.004, x=s2 * 0.011, bevel=0.0012)
    b.box("gun_metal", (0, 0.117, -0.49), (0.004, 0.026, 0.005), bevel=0.0008)
    b.cyl("gun_reticle", (0, 0.1275, -0.487), 0.0019, 0.0012, segs=10, bevel=0)
    # Fluted barrel and brake.
    flutes = [cutter_cyl((math.cos(math.tau * k / 6) * 0.0142, 0.018 + math.sin(math.tau * k / 6) * 0.0142, -0.6), 0.0038, 0.16, segs=10) for k in range(6)]
    b.cyl("gun_steel", (0, 0.018, -0.6), 0.012, 0.2, cuts=flutes)
    ports = [cutter_box((0, 0.018, z), (0.05, 0.02, 0.009), radius=0.003) for z in (-0.712, -0.727, -0.742)]
    b.side("gun_metal", [(-0.762, 0.005), (-0.7, 0.003), (-0.7, 0.033), (-0.762, 0.031)], 0.034, bevel=0.0055,
           cuts=ports + [cutter_cyl((0, 0.018, -0.75), 0.0075, 0.06)])
    b.side("gun_polymer", [(0.075, 0.048), (0.19, 0.06), (0.3, 0.052), (0.306, 0.04), (0.306, -0.07), (0.27, -0.075),
                           (0.17, -0.028), (0.075, -0.006)], 0.044, bevel=0.01,
           cuts=[cutter_box((0, -0.012, 0.245), (0.07, 0.03, 0.06), (0.35, 0, 0), radius=0.012)])
    b.box("gun_rubber", (0, -0.01, 0.314), (0.047, 0.128, 0.016), bevel=0.006)
    b.done()
    m = Part("mag")
    m.side("gun_metal", [(-0.038, 0.022), (0.035, 0.022), (0.03, -0.128), (-0.044, -0.126)], 0.03, bevel=0.0038)
    for s2 in (-1, 1):
        for dz in (-0.018, 0.004):
            m.side("gun_metal", [(dz, -0.02), (dz + 0.008, -0.02), (dz + 0.005, -0.112), (dz - 0.003, -0.112)], 0.0024, x=s2 * 0.0158, bevel=0.001)
    m.side("gun_rubber", [(-0.048, -0.124), (0.035, -0.127), (0.034, -0.142), (-0.048, -0.139)], 0.037, bevel=0.004)
    m.cyl("gun_brass", (-0.004, 0.028, 0.0), 0.0058, 0.06)
    m.cyl("gun_brass", (0.006, 0.022, 0.002), 0.0058, 0.06)
    m.done()
    h = Part("handle")
    h.cyl("gun_metal", (-0.004, 0, 0), 0.004, 0.012, axis="x")
    h.cyl("gun_rubber", (-0.014, 0, 0), 0.008, 0.012, axis="x")
    h.done()
    bl = Part("blower")
    bl.cyl("gun_steel", (-0.009, 0, -0.014), 0.0095, 0.052)
    bl.done()
    trigger_part()
    export(OUT / "heavy.glb")


def sniper():
    reset()
    sy = 0.108
    b = Part("body")
    b.cyl("gun_steel", (0, 0.02, -0.05), 0.022, 0.22, cuts=[cutter_box((0.022, 0.028, -0.03), (0.016, 0.015, 0.052), radius=0.005)])
    # Chassis: magazine well, slotted fore-end.
    b.side("gun_metal", [(-0.24, 0.016), (0.12, 0.016), (0.11, -0.03), (0.04, -0.036), (-0.135, -0.034), (-0.24, -0.028)], 0.048, bevel=0.0065)
    slots = [cutter_box((0, -0.004, -0.285 - k * 0.044), (0.08, 0.013, 0.03), radius=0.0062) for k in range(5)]
    b.side("gun_polymer", [(-0.51, 0.008), (-0.238, 0.014), (-0.238, -0.03), (-0.5, -0.022)], 0.046, bevel=0.008, cuts=slots)
    rail(b, 0.04, -0.2, 0.045, 0.022)
    for z in (0.0, -0.15):
        b.box("gun_metal", (0, 0.058, z), (0.03, 0.016, 0.022), bevel=0.003)
        b.side("gun_metal", [(z - 0.008, 0.062), (z + 0.008, 0.062), (z + 0.008, sy - 0.016), (z - 0.008, sy - 0.016)], 0.014, bevel=0.002)
        b.cyl("gun_metal", (0, sy, z), 0.0215, 0.016, segs=32, bore=0.0165, bevel=0.0012)
    b.cyl("gun_metal", (0, sy, -0.06), 0.017, 0.28, segs=32)
    b.cyl("gun_metal", (0, sy, -0.22), 0.026, 0.04, segs=32, r2=0.017)
    b.cyl("gun_metal", (0, sy, -0.273), 0.0265, 0.068, segs=32, bore=0.0225, bevel=0.0012)
    b.cyl("gun_glass", (0, sy, -0.298), 0.0228, 0.002, segs=32, bevel=0)
    b.cyl("gun_metal", (0, sy, 0.095), 0.017, 0.03, segs=32, r2=0.022)
    b.cyl("gun_metal", (0, sy, 0.135), 0.022, 0.05, segs=32)
    b.cyl("gun_rubber", (0, sy, 0.168), 0.023, 0.018, segs=32, bore=0.017, bevel=0.002)
    b.cyl("gun_glass", (0, sy, 0.1602), 0.0172, 0.002, segs=32, bevel=0)
    for k in range(5):
        b.cyl("gun_rubber", (0, sy, 0.112 + k * 0.005), 0.0232, 0.0022, segs=32, bevel=0.0004)
    for c, axis, r, ln in [((0, sy + 0.027, -0.06), "y", 0.012, 0.022), ((0.028, sy, -0.06), "x", 0.011, 0.022), ((-0.027, sy, -0.06), "x", 0.0138, 0.022)]:
        flutes = []
        for k in range(14):
            a = math.tau * k / 14
            u, v = math.cos(a) * r, math.sin(a) * r
            at = {"y": (c[0] + u, c[1], c[2] + v), "x": (c[0], c[1] + u, c[2] + v)}[axis]
            flutes.append(cutter_cyl(at, 0.0012, ln * 0.7, axis, segs=6))
        b.cyl("gun_metal", c, r, ln, axis=axis, segs=32, cuts=flutes)
    flutes = [cutter_cyl((math.cos(math.tau * k / 6) * 0.0128, 0.018 + math.sin(math.tau * k / 6) * 0.0128, -0.72), 0.0034, 0.3, segs=10) for k in range(6)]
    b.cyl("gun_steel", (0, 0.018, -0.73), 0.0115, 0.42, r2=0.0095, cuts=flutes)
    ports = [cutter_box((0, 0.018, z), (0.05, 0.01, 0.008), radius=0.003) for z in (-0.952, -0.968, -0.984)]
    b.cyl("gun_metal", (0, 0.018, -0.97), 0.0155, 0.06, segs=8, cuts=ports + [cutter_cyl((0, 0.018, -0.98), 0.007, 0.06)], bevel=0.0015)
    grip(b, [(0.035, -0.03), (0.082, -0.03), (0.096, -0.044), (0.092, -0.056), (0.104, -0.128), (0.094, -0.134),
             (0.062, -0.134), (0.052, -0.09), (0.05, -0.07), (0.038, -0.048)], 0.032, -0.066, 0.068, 0.0022)
    b.side("gun_metal", [(-0.02, -0.03), (-0.012, -0.03), (-0.012, -0.052), (0.038, -0.054), (0.044, -0.04),
                         (0.052, -0.04), (0.042, -0.064), (-0.02, -0.062)], 0.012, bevel=0.0018)
    # Skeleton stock with a raised cheek piece.
    b.side("gun_polymer", [(0.11, 0.02), (0.345, 0.028), (0.35, 0.015), (0.35, -0.085), (0.325, -0.09), (0.2, -0.062), (0.11, -0.03)], 0.034, bevel=0.007,
           cuts=[cutter_box((0, -0.03, 0.25), (0.07, 0.042, 0.13), (0.12, 0, 0), radius=0.018)])
    b.side("gun_polymer", [(0.17, 0.032), (0.29, 0.032), (0.29, 0.055), (0.19, 0.055)], 0.038, bevel=0.009)
    b.box("gun_rubber", (0, -0.028, 0.36), (0.042, 0.128, 0.022), bevel=0.009)
    b.done()
    m = Part("mag")
    m.side("gun_metal", [(-0.041, 0.012), (0.041, 0.012), (0.039, -0.048), (-0.041, -0.048)], 0.03, bevel=0.004)
    m.side("gun_rubber", [(-0.044, -0.045), (0.043, -0.045), (0.042, -0.055), (-0.044, -0.054)], 0.034, bevel=0.003)
    m.cyl("gun_brass", (0, 0.02, 0.0), 0.0058, 0.07)
    m.done()
    h = Part("handle")
    h.cyl("gun_steel", (0, 0, -0.04), 0.0135, 0.08)
    h.cyl("gun_metal", (0, 0, 0.035), 0.017, 0.03)
    h.cyl("gun_metal", (0, 0, 0.052), 0.008, 0.006)
    stem = bmesh.new()
    bmesh.ops.create_cone(stem, cap_ends=True, segments=16, radius1=0.0048, radius2=0.004, depth=0.036)
    a, c = Vector((0.012, 0, 0.012)), Vector((0.043, -0.017, 0.02))
    q = Vector((0, 0, 1)).rotation_difference(B(c - a).normalized())
    for v in stem.verts:
        v.co = q @ v.co + B((a + c) / 2)
    h._finish(stem, "gun_steel", 0.001)
    knob = bmesh.new()
    bmesh.ops.create_icosphere(knob, subdivisions=3, radius=0.0108)
    for v in knob.verts:
        v.co += B((0.045, -0.019, 0.021))
    h._finish(knob, "gun_polymer", 0)
    h.done()
    trigger_part(0.02)
    export(OUT / "sniper.glb")


def pistol():
    reset()
    b = Part("body")
    b.side("gun_polymer", [(-0.21, 0.002), (0.036, 0.002), (0.05, 0.008), (0.048, -0.006), (0.03, -0.014), (-0.01, -0.02),
                           (-0.115, -0.023), (-0.205, -0.02), (-0.212, -0.012)], 0.028, bevel=0.004,
           cuts=[cutter_box((0, -0.025, -0.14 - k * 0.016), (0.05, 0.006, 0.007), radius=0.001) for k in range(4)])
    grip(b, [(-0.012, -0.012), (0.034, -0.012), (0.042, -0.026), (0.048, -0.11), (0.04, -0.116), (0.002, -0.116),
             (-0.008, -0.08), (-0.006, -0.06), (-0.016, -0.03)], 0.03, -0.042, 0.012, 0.0024)
    b.side("gun_polymer", [(-0.07, -0.018), (-0.062, -0.018), (-0.062, -0.042), (-0.012, -0.044), (-0.006, -0.03),
                           (0.0, -0.03), (-0.008, -0.052), (-0.07, -0.05)], 0.011, bevel=0.0016)
    b.box("gun_metal", (-0.0155, 0.001, -0.05), (0.003, 0.006, 0.028), bevel=0.001)
    pins(b, 0.0145, [(0.003, -0.012, 0.0042), (-0.085, -0.008, 0.0028)])
    b.cyl("gun_steel", (0, 0.018, -0.244), 0.0082, 0.014, bore=0.0046)
    b.done()
    m = Part("mag")
    m.box("gun_metal", (0, -0.05, 0), (0.021, 0.1, 0.032), bevel=0.003)
    m.box("gun_polymer", (0, -0.106, 0.002), (0.032, 0.012, 0.052), bevel=0.004)
    m.cyl("gun_brass", (0, 0.002, -0.002), 0.0045, 0.028)
    m.done()
    sl = Part("handle")   # the slide
    cuts = [cutter_box((s2 * 0.016, 0.032, z), (0.004, 0.04, 0.0026), (0.22, 0, 0), radius=0.001)
            for s2 in (-1, 1) for z in [-0.004 - k * 0.0062 for k in range(6)] + [-0.186 - k * 0.0072 for k in range(4)]]
    cuts.append(cutter_box((0.012, 0.052, -0.075), (0.016, 0.022, 0.042), radius=0.002))
    sl.side("gun_metal", [(-0.24, 0.006), (0.008, 0.006), (0.01, 0.04), (0.002, 0.058), (-0.228, 0.058), (-0.24, 0.046)], 0.03, bevel=0.0048, cuts=cuts)
    sl.cyl("gun_steel", (0, 0.04, -0.075), 0.0095, 0.04)
    sl.side("gun_metal", [(-0.19, 0.056), (-0.02, 0.056), (-0.022, 0.066), (-0.188, 0.066)], 0.012, bevel=0.002,
            cuts=[cutter_box((0, 0.066, -0.04 - k * 0.032), (0.03, 0.003, 0.012), radius=0.001) for k in range(5)])
    sl.box("gun_metal", (0, 0.066, 0.0), (0.028, 0.016, 0.012), bevel=0.0022)
    for s2 in (-1, 1):
        sl.box("gun_metal", (s2 * 0.009, 0.0765, 0.0), (0.009, 0.017, 0.012), bevel=0.001)
        sl.cyl("gun_reticle", (s2 * 0.009, 0.0806, 0.0064), 0.0016, 0.0008, segs=10, bevel=0)
    sl.side("gun_metal", [(-0.23, 0.056), (-0.218, 0.056), (-0.222, 0.085), (-0.229, 0.085)], 0.0045, bevel=0.001)
    sl.cyl("gun_reticle", (0, 0.082, -0.2205), 0.0018, 0.0008, segs=10, bevel=0)
    sl.done()
    trigger_part(0.024)
    export(OUT / "pistol.glb")


# --- hand --------------------------------------------------------------------------------

def read_base():
    verts, faces, group = [], [], ""
    for line in (SRC / "base.obj").read_text().splitlines():
        if line.startswith("v "):
            verts.append(Vector(tuple(map(float, line.split()[1:4]))))
        elif line.startswith("g "):
            group = line[2:].strip()
        elif line.startswith("f ") and group == "body":
            faces.append([int(t.split("/")[0]) - 1 for t in line.split()[1:]])
    return verts, faces


def guards(glove, m, heads, tails, order):
    """Knuckle shells, finger plates and a back-of-hand plate, sat on the glove's surface."""
    surface = BVHTree.FromPolygons([v.co.copy() for v in glove.data.vertices],
                                   [list(p.vertices) for p in glove.data.polygons])

    def top(p):
        hit = surface.ray_cast(B((p.x, p.y + 0.05, p.z)), B((0, -1, 0)), 0.09)[0]
        return hit.z if hit else p.y + 0.008   # Blender Z is game Y

    made = []

    def shell(bone, centre, direction, width, thick, length, mat, sink=0.35):
        d = Vector((direction.x, direction.y, direction.z)).normalized()
        side = d.cross(Vector((0, 1, 0))).normalized()
        up = side.cross(d).normalized()
        base = Vector((centre.x, top(centre) - thick * sink, centre.z))
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.subdivide_edges(bm, edges=bm.edges, cuts=5, use_grid_fill=True)
        for v in bm.verts:
            u = v.co.copy() * 2.0
            # Rounded-rectangle outline with a domed top.
            r = Vector((u.x, u.y, u.z)).normalized()
            q = u.lerp(r * 1.25, 0.42)
            dome = max(0.0, q.z) * (1.0 - 0.35 * q.x * q.x)
            g = base + side * (q.x * width / 2) + d * (q.y * length / 2) + up * (dome * thick + min(0.0, q.z) * thick * 0.4)
            v.co = B(g)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        ob = link("guard", bm, [m[mat]])
        ob.vertex_groups.new(name=bone).add(range(len(ob.data.vertices)), 1.0, "REPLACE")
        made.append(ob)

    for f in range(4):
        k = heads["f%d_0" % f]
        d = tails["f%d_0" % f] - k
        shell("hand", k + Vector((0, 0, 0.003)), d, 0.0150, 0.0055, 0.019, "glove_armor")
        for seg, w, l in [(0, 0.0115, 0.45), (1, 0.0105, 0.6)]:
            a, b = heads["f%d_%d" % (f, seg)], tails["f%d_%d" % (f, seg)]
            shell("f%d_%d" % (f, seg), a.lerp(b, 0.58 if seg == 0 else 0.45), b - a, w, 0.0028, (b - a).length * l, "glove_leather")
    for x, bone in [(-0.011, "hand"), (0.012, "hand")]:
        shell(bone, Vector((x, 0.0, -0.045)), Vector((x * 0.6, 0, -1)), 0.017, 0.0022, 0.040, "glove_leather")
    shell("hand", Vector((0.0, 0.0, -0.014)), Vector((0, 0, -1)), 0.046, 0.0035, 0.015, "strap")
    a, b = heads["t2"], tails["t2"]
    shell("t1", heads["t1"].lerp(tails["t1"], 0.5), tails["t1"] - heads["t1"], 0.012, 0.0028, 0.018, "glove_leather")

    bpy.ops.object.select_all(action="DESELECT")
    for o in made + [glove]:
        o.select_set(True)
    bpy.context.view_layer.objects.active = glove
    bpy.ops.object.join()


def hand():
    reset()
    m = mats()
    verts, faces = read_base()
    skel = json.loads((SRC / "default.mhskel").read_text())
    weights = json.loads((SRC / "weights.mhw").read_text())["weights"]

    def joint(name):
        ids = skel["joints"][name]
        return sum((verts[i] for i in ids), Vector()) / len(ids)

    def head(bone):
        return joint(skel["bones"][bone]["head"])

    def tail(bone):
        return joint(skel["bones"][bone]["tail"])

    wrist = head("wrist.R")
    fwd = (head("finger3-1.R") - wrist)
    scale = 0.094 / fwd.length
    fwd.normalize()
    across = head("finger5-1.R") - head("finger2-1.R")   # index -> pinky
    x = (across - fwd * across.dot(fwd)).normalized()
    z = -fwd
    y = z.cross(x).normalized()
    if (head("finger1-2.R") - wrist).dot(y) > 0:
        print("warning: thumb is on the back of the hand")

    def to_hand(p):
        d = p - wrist
        return Vector((d.dot(x), d.dot(y), d.dot(z))) * scale

    names = {"finger1": "t", "finger2": "f0_", "finger3": "f1_", "finger4": "f2_", "finger5": "f3_"}
    mine = {}   # MakeHuman bone -> our bone
    for bone in weights:
        if not bone.endswith(".R"):
            continue
        stem = bone[:-2]
        if stem.startswith("finger"):
            f, k = stem.split("-")
            mine[bone] = names[f] + str(int(k) - 1)
        elif stem.startswith("metacarpal") or stem.startswith("wrist") or stem.startswith("lowerarm"):
            mine[bone] = "hand"
    vw = {}
    for bone, ours in mine.items():
        for i, w in weights[bone]:
            vw.setdefault(i, {}).setdefault(ours, 0.0)
            vw[i][ours] += w

    keep = []
    for f in faces:
        if all(sum(vw.get(i, {}).values()) > 0.6 and to_hand(verts[i]).z < 0.022 for i in f):
            keep.append(f)
    used = sorted({i for f in keep for i in f})
    index = {v: n for n, v in enumerate(used)}
    pos = [to_hand(verts[i]) for i in used]

    bm = bmesh.new()
    deform = bm.verts.layers.deform.verify()   # before the vertices: adding a layer later voids them
    bvs = [bm.verts.new(B(p)) for p in pos]
    order = ["hand"] + ["f%d_%d" % (f, k) for f in range(4) for k in range(3)] + ["t%d" % k for k in range(3)]
    for n, i in enumerate(used):
        total = sum(vw[i].values())
        for bone, w in vw[i].items():
            bvs[n][deform][order.index(bone)] = w / total
    for f in keep:
        bm.faces.new([bvs[index[i]] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    for v in bm.verts:   # the glove's own thickness
        v.co += v.normal * 0.0011
    ob = link("hand", bm, [m["glove_fabric"], m["glove_leather"], m["glove_armor"], m["strap"]])
    for n in order:
        ob.vertex_groups.new(name=n)
    bpy.context.view_layer.objects.active = ob
    mod = ob.modifiers.new("sub", "SUBSURF")
    mod.levels = 2
    bpy.ops.object.modifier_apply(modifier="sub")

    heads = {"hand": Vector(), }
    tails = {"hand": Vector((0, 0, -0.06))}
    for bone, ours in mine.items():
        if ours != "hand":
            heads[ours] = to_hand(head(bone))
            tails[ours] = to_hand(tail(bone))

    # Palm side and fingertips are leather, with a stitched seam of strap along the cuff.
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    deform = bm.verts.layers.deform.verify()
    tips = {order.index(n) for n in ["f0_2", "f1_2", "f2_2", "f3_2", "t2"]}
    for f in bm.faces:
        c = f.calc_center_median()
        g = Vector((c.x, c.z, -c.y))
        n = f.normal
        gy = n.z
        tip = sum(v[deform].get(t, 0.0) for v in f.verts for t in tips) / len(f.verts)
        f.material_index = 1 if (gy < -0.35 or tip > 0.8) else 0
        if g.z > -0.004:
            f.material_index = 3
    cube_uv(bm)

    bm.to_mesh(ob.data)
    bm.free()
    for p in ob.data.polygons:
        p.use_smooth = True
    guards(ob, m, heads, tails, order)

    arm = bpy.data.armatures.new("rig")
    rig = bpy.data.objects.new("rig", arm)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for n in order:
        e = arm.edit_bones.new(n)
        e.head = B(heads[n])
        e.tail = B(tails[n])
        made[n] = e
    for n in order[1:]:
        k = int(n[-1])
        made[n].parent = made["hand" if k == 0 else n[:-1] + str(k - 1)]
    bpy.ops.object.mode_set(mode="OBJECT")
    ob.parent = rig
    ob.modifiers.new("skin", "ARMATURE").object = rig
    export(OUT / "hand.glb", skins=True)
    info = {n: [round(c, 4) for c in heads[n]] + [round(c, 4) for c in tails[n]] for n in order}
    print("hand verts", len(ob.data.vertices))
    print(json.dumps(info))


# --- sleeves -----------------------------------------------------------------------------

def sleeve_radius(t):
    return 0.033 + 0.034 * min(1.0, t * 1.4) ** 0.9


CAMO = [(0.066, 0.072, 0.042), (0.125, 0.112, 0.066), (0.058, 0.044, 0.026), (0.200, 0.178, 0.115)]


def camo(p, seed):
    """Broken multi-tone camouflage, as vertex colour so it has no seams or tiling."""
    def n(scale, off):
        q = Vector((p.x * scale, p.y * scale, p.z * scale * 0.7)) + Vector((off + seed, off * 1.7, off * 0.3))
        return noise.noise(q) + 0.5 * noise.noise(q * 2.3)

    c = CAMO[0]
    if n(22, 1.0) > 0.02:
        c = CAMO[1]
    if n(27, 7.0) > 0.3:
        c = CAMO[2]
    if n(46, 13.0) > 0.42:
        c = CAMO[3]
    return (*c, 1.0)


def folded_tube(mat, left):
    """The sleeve is cloth: cut too long, then pushed up the forearm so it really folds."""
    length, n_a, n_z, stretch = 0.47, 72, 110, 1.24
    seed = 7.3 if left else 0.0

    def tube(name, k, ln, na, nz, jitter):
        bm = bmesh.new()
        rings = []
        for j in range(nz + 1):
            t = j / nz
            ring = []
            for i in range(na):
                a = math.tau * i / na
                q = sleeve_radius(t) * k * (1 + jitter * noise.noise(Vector((math.cos(a) * 2 + seed, math.sin(a) * 2, t * 9))))
                ring.append(bm.verts.new((math.cos(a) * q, math.sin(a) * q * 0.84, t * ln)))
            rings.append(ring)
        for j in range(nz):
            for i in range(na):
                bm.faces.new((rings[j][i], rings[j][(i + 1) % na], rings[j + 1][(i + 1) % na], rings[j + 1][i]))
        return link(name, bm, [])

    core = tube("core", 0.86, length, 32, 40, 0.0)
    core.modifiers.new("c", "COLLISION")
    core.collision.thickness_outer = 0.0015
    cloth = tube("cloth", 1.07, length * stretch, n_a, n_z, 0.025)
    pin = cloth.vertex_groups.new(name="pin")
    pin.add([i for i in range(len(cloth.data.vertices)) if i // n_a in (0, 1, n_z - 1, n_z)], 1.0, "REPLACE")
    cloth.shape_key_add(name="Basis")
    key = cloth.shape_key_add(name="pushed")
    for i, v in enumerate(cloth.data.vertices):
        x, y, z = v.co.x, v.co.y / 0.84, v.co.z / stretch
        if i // n_a >= n_z - 1:   # a little twist, so creases run at a slant
            x, y = x * math.cos(0.35) - y * math.sin(0.35), x * math.sin(0.35) + y * math.cos(0.35)
        key.data[i].co = Vector((x, y * 0.84, z))
    for value, frame in [(0, 1), (1, 40)]:
        key.value = value
        key.keyframe_insert("value", frame=frame)
    mod = cloth.modifiers.new("cloth", "CLOTH")
    st = mod.settings
    st.vertex_group_mass = "pin"
    st.quality, st.mass = 8, 0.15
    st.tension_stiffness = st.compression_stiffness = 25
    st.shear_stiffness, st.bending_stiffness = 8, 0.08
    st.effector_weights.gravity = 0.15
    mod.collision_settings.distance_min = 0.0015
    mod.collision_settings.use_self_collision = True
    mod.collision_settings.self_distance_min = 0.0015
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, 60
    mod.point_cache.frame_start, mod.point_cache.frame_end = 1, 60
    for f in range(1, 61):
        scene.frame_set(f)
    result = cloth.evaluated_get(bpy.context.evaluated_depsgraph_get())
    points = [v.co.copy() for v in result.data.vertices]
    faces = [list(p.vertices) for p in cloth.data.polygons]
    for o in (core, cloth):
        bpy.data.objects.remove(o)
    bm = bmesh.new()
    verts = [bm.verts.new(B((p.x, p.y, 0.016 + p.z))) for p in points]
    for f in faces:
        bm.faces.new([verts[i] for i in f])
    # Keep the big folds, lose the crumbs.
    for _ in range(3):
        bmesh.ops.smooth_vert(bm, verts=[v for v in bm.verts if not v.is_boundary], factor=0.55,
                              use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    cube_uv(bm)
    ob = link("sleeve", bm, [mat])
    colours = ob.data.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    for i, p in enumerate(points):
        colours.data[i].color = camo(p, seed)
    ob.data.color_attributes.active_color = colours


def sleeve(name, left):
    """Cuff and folded sleeve from the wrist (origin) back toward the elbow (+Z)."""
    reset()
    m = mats()
    folded_tube(m["sleeve"], left)
    p = Part("trim")
    oval = []

    def band(mat, z, ra, rb, width, depth=0.0035):
        t = bmesh.new()
        loops = []
        for zz, grow in [(z - width / 2, 0.0), (z + width / 2, 0.0), (z + width / 2, -depth), (z - width / 2, -depth)]:
            loops.append([t.verts.new(B((math.cos(math.tau * i / 40) * (ra + grow), math.sin(math.tau * i / 40) * (rb + grow), zz))) for i in range(40)])
        for j in range(4):
            a, b = loops[j], loops[(j + 1) % 4]
            for i in range(40):
                t.faces.new((a[i], a[(i + 1) % 40], b[(i + 1) % 40], b[i]))
        p._finish(t, mat, 0.0012)

    # Gauntlet of the glove over the wrist, strap and buckle, then the sleeve's cuff.
    band("glove_fabric", 0.026, 0.0345, 0.0285, 0.05, 0.006)
    band("strap", 0.022, 0.0368, 0.0308, 0.016)
    p.box("glove_armor", (0.012, 0.031, 0.022), (0.018, 0.005, 0.02), bevel=0.0018)
    band("sleeve_trim", 0.058, 0.0405, 0.0338, 0.022, 0.008)
    # A cuff tab, and on the support arm a plain field watch.
    p.box("strap", (0.0, 0.034, 0.066), (0.022, 0.003, 0.018), bevel=0.0012)
    if left:
        band("strap", 0.105, 0.0485, 0.041, 0.017)
        p.cyl("gun_metal", (-0.049, 0.0, 0.105), 0.0155, 0.008, axis="x", segs=28, bevel=0.0012)
        p.cyl("gun_glass", (-0.0536, 0.0, 0.105), 0.012, 0.0016, axis="x", segs=28, bevel=0.0003)
    p.done()
    export(OUT / (name + ".glb"))


carbine()
heavy()
sniper()
pistol()
hand()
sleeve("arm_r", False)
sleeve("arm_l", True)
