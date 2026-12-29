"""Tiny mesh toolkit: build triangle meshes in pure Python and write them as GLB.
Standard library only. Y is up, front faces wind counter-clockwise (glTF)."""
import json, math, random, struct
from array import array

# --- noise ---------------------------------------------------------------------------------

def _h(x, y, z, s):
    n = (x * 374761393 + y * 668265263 + z * 1274126177 + s * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0

def noise(x, y, z, s=0):
    """Value noise in [0, 1]."""
    xi, yi, zi = math.floor(x), math.floor(y), math.floor(z)
    fx, fy, fz = x - xi, y - yi, z - zi
    fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
    def l(a, b, t):
        return a + (b - a) * t
    c = [[[_h(xi + i, yi + j, zi + k, s) for k in (0, 1)] for j in (0, 1)] for i in (0, 1)]
    return l(l(l(c[0][0][0], c[0][0][1], fz), l(c[0][1][0], c[0][1][1], fz), fy),
             l(l(c[1][0][0], c[1][0][1], fz), l(c[1][1][0], c[1][1][1], fz), fy), fx)

def fbm(x, y, z, octaves=3, s=0):
    t, a, f, n = 0.0, 0.5, 1.0, 0.0
    for o in range(octaves):
        t += a * noise(x * f, y * f, z * f, s + o * 17)
        n += a
        a *= 0.5
        f *= 2.03
    return t / n

# --- vector helpers ------------------------------------------------------------------------

def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))
def norm(a):
    l = length(a)
    return (a[0] / l, a[1] / l, a[2] / l) if l > 1e-12 else (0.0, 1.0, 0.0)

def rot_y(p, a):
    c, s = math.cos(a), math.sin(a)
    return (p[0] * c + p[2] * s, p[1], -p[0] * s + p[2] * c)

def rot_x(p, a):
    c, s = math.cos(a), math.sin(a)
    return (p[0], p[1] * c - p[2] * s, p[1] * s + p[2] * c)

def rot_z(p, a):
    c, s = math.cos(a), math.sin(a)
    return (p[0] * c - p[1] * s, p[0] * s + p[1] * c, p[2])

# --- mesh ----------------------------------------------------------------------------------

class Mesh:
    def __init__(self):
        self.v = []      # positions
        self.c = []      # colours (r, g, b)
        self.f = []      # triangles
        self.colour = (1.0, 1.0, 1.0)

    def add(self, p, col=None):
        self.v.append(p)
        self.c.append(col or self.colour)
        return len(self.v) - 1

    def tri(self, a, b, c):
        self.f.append((a, b, c))

    def quad(self, a, b, c, d):
        """Counter-clockwise as seen from the front."""
        self.f.append((a, b, c))
        self.f.append((a, c, d))

    def grid(self, nu, nv, fn, flip=False):
        """A surface of (nu+1) x (nv+1) points; fn(i, j) -> position."""
        base = len(self.v)
        for i in range(nu + 1):
            for j in range(nv + 1):
                self.add(fn(i, j))
        for i in range(nu):
            for j in range(nv):
                a = base + i * (nv + 1) + j
                b = a + nv + 1
                if flip:
                    self.quad(a, a + 1, b + 1, b)
                else:
                    self.quad(a, b, b + 1, a + 1)
        return base

    def merge(self, other, xf=None):
        off = len(self.v)
        for p, col in zip(other.v, other.c):
            self.v.append(xf(p) if xf else p)
            self.c.append(col)
        for a, b, c in other.f:
            self.f.append((a + off, b + off, c + off))
        return self

    def transformed(self, xf):
        m = Mesh()
        m.merge(self, xf)
        return m

    def paint(self, col):
        self.c = [col] * len(self.v)
        return self

    def volume(self):
        t = 0.0
        for a, b, c in self.f:
            t += dot(self.v[a], cross(self.v[b], self.v[c]))
        return t / 6.0

    def flip(self):
        self.f = [(a, c, b) for a, b, c in self.f]
        return self

    def outward(self):
        if self.volume() < 0:
            self.flip()
        return self

    def bounds(self):
        xs = [p[0] for p in self.v]; ys = [p[1] for p in self.v]; zs = [p[2] for p in self.v]
        return (min(xs), min(ys), min(zs)), (max(xs), max(ys), max(zs))


def shade(mesh, angle=50.0, uv_scale=0.5):
    """Split vertices at creases, give smooth normals elsewhere and box-projected UVs."""
    cos_t = math.cos(math.radians(angle))
    fn = []
    for a, b, c in mesh.f:
        n = cross(sub(mesh.v[b], mesh.v[a]), sub(mesh.v[c], mesh.v[a]))
        fn.append(n)
    unit = [norm(n) for n in fn]
    groups = {}
    for fi, tri in enumerate(mesh.f):
        for k in range(3):
            p = mesh.v[tri[k]]
            key = (round(p[0] * 2000), round(p[1] * 2000), round(p[2] * 2000))
            groups.setdefault(key, []).append((fi, k))
    pos, nor, uv, col, idx = array("f"), array("f"), array("f"), array("f"), array("I")
    out_index = {}
    corner = {}
    for key, members in groups.items():
        for fi, k in members:
            u = unit[fi]
            acc = [0.0, 0.0, 0.0]
            for fj, _ in members:
                if dot(unit[fj], u) >= cos_t:
                    n = fn[fj]
                    acc[0] += n[0]; acc[1] += n[1]; acc[2] += n[2]
            n = norm(acc)
            vi = mesh.f[fi][k]
            q = (vi, round(n[0] * 60), round(n[1] * 60), round(n[2] * 60))
            if q not in out_index:
                out_index[q] = len(pos) // 3
                p = mesh.v[vi]
                pos.extend(p)
                nor.extend(n)
                ax = max(range(3), key=lambda i: abs(n[i]))
                if ax == 0:
                    uv.extend((p[2] * uv_scale, -p[1] * uv_scale))
                elif ax == 1:
                    uv.extend((p[0] * uv_scale, p[2] * uv_scale))
                else:
                    uv.extend((p[0] * uv_scale, -p[1] * uv_scale))
                col.extend(mesh.c[vi])
            corner[(fi, k)] = out_index[q]
    for fi in range(len(mesh.f)):
        idx.extend((corner[(fi, 0)], corner[(fi, 1)], corner[(fi, 2)]))
    return pos, nor, uv, col, idx


def write_glb(path, parts, angle=50.0):
    """parts: list of (node_name, Mesh, (x, y, z) translation or None)."""
    bin_data = bytearray()
    accessors, views, meshes, nodes, materials = [], [], [], [], []
    mat_index = {}

    def push(arr, target, comp, kind, count, mn=None, mx=None):
        while len(bin_data) % 4:
            bin_data.append(0)
        off = len(bin_data)
        bin_data.extend(arr.tobytes())
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(arr) * 4, "target": target})
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": count, "type": kind}
        if mn is not None:
            acc["min"], acc["max"] = mn, mx
        accessors.append(acc)
        return len(accessors) - 1

    for name, mesh, offset in parts:
        if not mesh.f:
            continue
        pos, nor, uv, col, idx = shade(mesh, angle)
        n = len(pos) // 3
        mn = [min(pos[i::3]) for i in range(3)]
        mx = [max(pos[i::3]) for i in range(3)]
        a_pos = push(pos, 34962, 5126, "VEC3", n, mn, mx)
        a_nor = push(nor, 34962, 5126, "VEC3", n)
        a_uv = push(uv, 34962, 5126, "VEC2", n)
        a_col = push(col, 34962, 5126, "VEC3", n)
        a_idx = push(idx, 34963, 5125, "SCALAR", len(idx))
        mname = name.split("_")[0]
        if mname not in mat_index:
            mat_index[mname] = len(materials)
            materials.append({"name": mname, "pbrMetallicRoughness": {"baseColorFactor": [0.5, 0.5, 0.5, 1], "metallicFactor": 0.0, "roughnessFactor": 0.8}, "doubleSided": mname in ("leaf", "cloth")})
        meshes.append({"name": name, "primitives": [{"attributes": {"POSITION": a_pos, "NORMAL": a_nor, "TEXCOORD_0": a_uv, "COLOR_0": a_col}, "indices": a_idx, "material": mat_index[mname]}]})
        node = {"name": name, "mesh": len(meshes) - 1}
        if offset:
            node["translation"] = list(offset)
        nodes.append(node)
    while len(bin_data) % 4:
        bin_data.append(0)
    doc = {"asset": {"version": "2.0", "generator": "battlefront tools/meshlib.py"}, "scene": 0,
           "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes, "meshes": meshes,
           "materials": materials, "accessors": accessors, "bufferViews": views,
           "buffers": [{"byteLength": len(bin_data)}]}
    js = json.dumps(doc, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    total = 12 + 8 + len(js) + 8 + len(bin_data)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, total))
        fh.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        fh.write(struct.pack("<II", len(bin_data), 0x004E4942) + bytes(bin_data))
    return sum(len(m.f) for _, m, _ in parts)

# --- shapes --------------------------------------------------------------------------------

def graded(length, band=(0.03, 0.07), step=0.3):
    """Cut positions along an edge: fine near both ends, coarse in the middle."""
    half = length * 0.5
    edge = [b for b in band if b < half * 0.8]
    cuts = [0.0] + edge
    inner0 = edge[-1] if edge else 0.0
    inner1 = length - inner0
    span = inner1 - inner0
    n = max(1, int(round(span / step)))
    for i in range(1, n):
        cuts.append(inner0 + span * i / n)
    cuts += [length - b for b in reversed(edge)] + [length]
    return cuts


def stone(sx, sy, sz, seed=0, wear=0.035, chips=3, bottom=True, band=(0.03, 0.07), step=0.3, rough=0.006):
    """A dressed stone block centred on the origin: flat faces, crisp but worn and chipped arrises."""
    rnd = random.Random(seed)
    m = Mesh()
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    cx, cy, cz = graded(sx, band, step), graded(sy, band, step), graded(sz, band, step)
    chip_list = []
    for _ in range(chips):
        corner = (rnd.choice((-hx, hx)) * rnd.uniform(0.3, 1.0), rnd.choice((-hy, hy)), rnd.choice((-hz, hz)) * rnd.uniform(0.3, 1.0))
        chip_list.append((corner, rnd.uniform(0.04, 0.11) * min(1.0, min(sx, sy, sz) * 3)))
    ns = rnd.randint(0, 10000)
    inner = (max(hx - 0.06, 0.001), max(hy - 0.06, 0.001), max(hz - 0.06, 0.001))

    def disp(p):
        # Distance to the nearest edge, measured on the surface.
        on = [abs(abs(p[i]) - (hx, hy, hz)[i]) < 1e-6 for i in range(3)]
        d_edge = 9.0
        for i in range(3):
            if not on[i]:
                d_edge = min(d_edge, (hx, hy, hz)[i] - abs(p[i]))
        w = max(0.0, 1.0 - d_edge / 0.08)
        d = wear * w * w * (0.25 + 1.5 * fbm(p[0] * 9, p[1] * 9, p[2] * 9, 2, ns))
        d += rough * (fbm(p[0] * 2.5, p[1] * 2.5, p[2] * 2.5, 3, ns + 5) - 0.5) * 2
        for c, r in chip_list:
            dd = length(sub(p, c))
            if dd < r:
                d += (r - dd) * 0.7
        q = (max(-inner[0], min(inner[0], p[0])), max(-inner[1], min(inner[1], p[1])), max(-inner[2], min(inner[2], p[2])))
        out = norm(sub(p, q))
        return sub(p, mul(out, d))

    def face(axis, side, cu, cv):
        u_ax, v_ax = (axis + 1) % 3, (axis + 2) % 3
        h = (hx, hy, hz)
        def fn(i, j):
            p = [0.0, 0.0, 0.0]
            p[axis] = side * h[axis]
            p[u_ax] = -h[u_ax] + cu[i]
            p[v_ax] = -h[v_ax] + cv[j]
            return disp(tuple(p))
        m.grid(len(cu) - 1, len(cv) - 1, fn, flip=side < 0)

    cuts = (cx, cy, cz)
    for axis in range(3):
        for side in (-1, 1):
            if axis == 1 and side < 0 and not bottom:
                continue
            face(axis, side, cuts[(axis + 1) % 3], cuts[(axis + 2) % 3])
    return m


def bend(mesh, cx, cy, r_mid):
    """Wrap a block lying along x around a circle in the xy plane (for arch stones)."""
    def xf(p):
        a = math.pi * 0.5 - p[0] / r_mid
        r = r_mid + p[1]
        return (cx + r * math.cos(a), cy + r * math.sin(a), p[2])
    return mesh.transformed(xf)


def lathe(profile, seg=24, flutes=0, flute_depth=0.0, flute_range=None, a0=0.0, a1=2 * math.pi, cap_top=True, cap_bottom=True, wobble=0.0, seed=0, break_top=0.0):
    """Revolve [(r, y), ...] (bottom to top) about the y axis."""
    m = Mesh()
    full = abs(a1 - a0 - 2 * math.pi) < 1e-6
    na = seg if full else seg
    rows = []
    top_y = profile[-1][1]
    for (r, y) in profile:
        row = []
        for k in range(na + (0 if full else 1)):
            a = a0 + (a1 - a0) * k / na
            rr = r
            if flutes and flute_range and flute_range[0] <= y <= flute_range[1]:
                rr -= flute_depth * max(0.0, math.cos(a * flutes)) ** 0.6
            if wobble:
                rr += wobble * (fbm(math.cos(a) * 2 + 5, y * 1.5, math.sin(a) * 2, 2, seed) - 0.5)
            yy = y
            if break_top and abs(y - top_y) < 1e-6:
                yy -= break_top * fbm(math.cos(a) * 1.3, 0, math.sin(a) * 1.3, 3, seed + 3) * 1.6
            row.append(m.add((rr * math.cos(a), yy, -rr * math.sin(a))))
        rows.append(row)
    width = len(rows[0])
    for j in range(len(rows) - 1):
        for k in range(width - (0 if full else 1)):
            k2 = (k + 1) % width
            a, b, c, d = rows[j][k], rows[j][k2], rows[j + 1][k2], rows[j + 1][k]
            m.quad(a, b, c, d)
    if full:
        if cap_top:
            centre = m.add((0, top_y - (break_top * 0.5 if break_top else 0), 0))
            for k in range(width):
                m.tri(centre, rows[-1][k], rows[-1][(k + 1) % width])
        if cap_bottom:
            centre = m.add((0, profile[0][1], 0))
            for k in range(width):
                m.tri(centre, rows[0][(k + 1) % width], rows[0][k])
    return m


def sweep_x(profile, x0, x1, seg=1, caps=True, wear=0.0, seed=0):
    """Extrude [(z, y), ...] (a closed outline, counter-clockwise seen from +x) along x."""
    m = Mesh()
    n = len(profile)
    rings = []
    for i in range(seg + 1):
        x = x0 + (x1 - x0) * i / seg
        ring = []
        for (z, y) in profile:
            dz = dy = 0.0
            if wear:
                dz = wear * (fbm(x * 3, y * 6, z * 6, 2, seed) - 0.5)
            ring.append(m.add((x, y + dy, z + dz)))
        rings.append(ring)
    for i in range(seg):
        for k in range(n):
            k2 = (k + 1) % n
            m.quad(rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k])
    if caps:
        for ring, rev in ((rings[0], True), (rings[-1], False)):
            c = m.add((m.v[ring[0]][0], sum(p[1] for p in profile) / n, sum(p[0] for p in profile) / n))
            for k in range(n):
                if rev:
                    m.tri(c, ring[(k + 1) % n], ring[k])
                else:
                    m.tri(c, ring[k], ring[(k + 1) % n])
    return m.outward()


def ring_sweep(profile, hx, hz):
    """Sweep [(offset, y), ...] (bottom to top) around a rectangle: plinths, bases, pedestals."""
    m = Mesh()
    corners = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
    rows = []
    for (o, y) in profile:
        row = []
        for sx, sz in corners:
            # Two vertices per corner keep the faces flat.
            row.append(m.add((sx * (hx + o), y, sz * (hz + o))))
        rows.append(row)
    for j in range(len(rows) - 1):
        for k in range(4):
            k2 = (k + 1) % 4
            m.quad(rows[j][k], rows[j][k2], rows[j + 1][k2], rows[j + 1][k])
    t = rows[-1]
    m.quad(t[0], t[3], t[2], t[1])
    b = rows[0]
    m.quad(b[0], b[1], b[2], b[3])
    return m.outward()


def tube(points, radius, seg=6, taper=1.0):
    """A tube along a polyline (vines, stems, cables)."""
    m = Mesh()
    rings = []
    n = len(points)
    for i, p in enumerate(points):
        t = norm(sub(points[min(i + 1, n - 1)], points[max(i - 1, 0)]))
        a = norm(cross(t, (0, 1, 0) if abs(t[1]) < 0.9 else (1, 0, 0)))
        b = cross(t, a)
        r = radius * (1.0 + (taper - 1.0) * i / max(1, n - 1))
        ring = []
        for k in range(seg):
            ang = 2 * math.pi * k / seg
            ring.append(m.add(add(p, add(mul(a, math.cos(ang) * r), mul(b, math.sin(ang) * r)))))
        rings.append(ring)
    for i in range(n - 1):
        for k in range(seg):
            k2 = (k + 1) % seg
            m.quad(rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k])
    return m


def leaf(length_, width, curl=0.3, droop=0.4, seg=5, col=(0.1, 0.2, 0.1)):
    """A curved leaf blade along +z from the origin, folded slightly on its midrib."""
    m = Mesh()
    m.colour = col
    rows = []
    for i in range(seg + 1):
        t = i / seg
        w = width * math.sin(math.pi * min(1.0, t * 1.08)) ** 0.8 * 0.5
        z = length_ * t
        y = -droop * length_ * t * t
        fold = curl * w
        rows.append([m.add((-w, y + fold, z)), m.add((0, y, z)), m.add((w, y + fold, z))])
    for i in range(seg):
        a, b = rows[i], rows[i + 1]
        m.quad(a[0], b[0], b[1], a[1])
        m.quad(a[1], b[1], b[2], a[2])
    return m
