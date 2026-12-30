"""Props for the Tehran Rooftops map: evaporative coolers, water tanks, satellite dishes, TV antennas,
heater flues, steel doors, samovars, floor cushions, courtyard trees, a cypress, geraniums and laundry.
Writes assets/models/tehran/props.glb. Pure Python 3 standard library: python3 tools/tehrangen.py

Node names are "<material>_<prop>": the map groups nodes by prop and picks a material by the prefix.
Every prop stands on its own origin (y = 0 at the foot), facing +z where it has a front."""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshlib import Mesh, write_glb, lathe, tube, leaf, ring_sweep, rot_y, rot_x, rot_z, add, mul, sub, norm, cross, fbm

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "assets", "models", "tehran", "props.glb")


def box(sx, sy, sz, c=(0.0, 0.0, 0.0), col=(1.0, 1.0, 1.0)):
    m = Mesh()
    m.colour = col
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    v = [m.add((c[0] + x * hx, c[1] + y * hy, c[2] + z * hz)) for x, y, z in
         [(-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)]]
    for q in [(0, 3, 2, 1), (4, 5, 6, 7), (0, 4, 7, 3), (1, 2, 6, 5), (0, 1, 5, 4), (3, 7, 6, 2)]:
        m.quad(v[q[0]], v[q[1]], v[q[2]], v[q[3]])
    return m


def xform(m, rx=0.0, ry=0.0, rz=0.0, t=(0.0, 0.0, 0.0), s=1.0):
    def f(p):
        p = (p[0] * s, p[1] * s, p[2] * s)
        if rx:
            p = rot_x(p, rx)
        if rz:
            p = rot_z(p, rz)
        if ry:
            p = rot_y(p, ry)
        return add(p, t)
    return m.transformed(f)


def bar(a, b, r, seg=6, col=(1, 1, 1)):
    m = tube([a, b], r, seg)
    # caps
    for end, sign in ((0, -1), (len(m.v) - seg, 1)):
        c = m.add(a if end == 0 else b)
        for k in range(seg):
            i, j = end + k, end + (k + 1) % seg
            if sign < 0:
                m.tri(c, j, i)
            else:
                m.tri(c, i, j)
    return m.paint(col)


def merge(*parts):
    m = Mesh()
    for p in parts:
        m.merge(p)
    return m


# --- rooftop equipment ---------------------------------------------------------------------------

def cooler():
    """Evaporative cooler: galvanised box with louvred pad panels on three sides, a lid, a square
    blower duct out of the back that turns down into the roof, on an angle-iron stand."""
    rnd = random.Random(5)
    W, D, H, LEG = 0.92, 0.92, 0.86, 0.3
    body = ring_sweep([(0.0, LEG), (0.0, LEG + H - 0.04), (-0.025, LEG + H)], W * 0.5, D * 0.5)
    lid = ring_sweep([(0.02, LEG + H), (0.02, LEG + H + 0.035), (-0.06, LEG + H + 0.07), (-0.2, LEG + H + 0.09)], W * 0.5, D * 0.5)
    # Back: blower outlet and duct: out 0.32, elbow, down to the roof.
    duct = Mesh()
    d = 0.44
    ys = LEG + 0.18
    out = merge(box(d, d, 0.34, (0, ys + d * 0.5, -D * 0.5 - 0.17)),
                box(d + 0.05, d + 0.05, 0.04, (0, ys + d * 0.5, -D * 0.5 - 0.02)))
    elbow = box(d, ys + d, d, (0, (ys + d) * 0.5, -D * 0.5 - 0.34 - d * 0.5))
    seam = merge(*[box(d + 0.03, 0.03, d + 0.03, (0, y, -D * 0.5 - 0.34 - d * 0.5)) for y in (0.08, ys * 0.6, ys + d - 0.05)])
    duct.merge(out).merge(elbow).merge(seam)
    galv = merge(body, lid, duct)
    # Louvres on the pad panels (+x, -x, +z): recessed frame plus slanted blades.
    louv = Mesh()
    for side in range(3):
        ry = [math.pi * 0.5, -math.pi * 0.5, 0.0][side]
        panel = Mesh()
        panel.merge(box(W - 0.12, H - 0.16, 0.012, (0, LEG + H * 0.5 - 0.01, 0)))
        n = 13
        for i in range(n):
            y = LEG + 0.1 + (H - 0.22) * (i + 0.5) / n
            blade = box(W - 0.14, 0.012, 0.05, (0, 0, 0))
            blade = xform(blade, rx=-0.6, t=(0, y, 0.025))
            panel.merge(blade)
        louv.merge(xform(panel, ry=ry, t=rot_y((0, 0, D * 0.5 + 0.005), ry)))
    # Stand: four angle legs and two rails.
    frame = Mesh()
    for sx in (-1, 1):
        for sz in (-1, 1):
            frame.merge(box(0.04, LEG + 0.02, 0.04, (sx * (W * 0.5 - 0.03), (LEG + 0.02) * 0.5, sz * (D * 0.5 - 0.03))))
        frame.merge(box(0.04, 0.04, D, (sx * (W * 0.5 - 0.03), LEG - 0.02, 0)))
    for sz in (-1, 1):
        frame.merge(box(W, 0.04, 0.04, (0, LEG - 0.02, sz * (D * 0.5 - 0.03))))
    # Water pipe and float valve box on the side.
    frame.merge(bar((W * 0.5 + 0.03, 0.0, 0.2), (W * 0.5 + 0.03, LEG + 0.6, 0.2), 0.012))
    frame.merge(box(0.08, 0.12, 0.1, (W * 0.5 + 0.04, LEG + 0.66, 0.2)))
    return [("galv_cooler", galv), ("dark_cooler", louv), ("steel_cooler", frame)]


def tank_poly():
    """Ribbed polyethylene water tank with a screw lid and outlet."""
    prof = [(0.5, 0.0), (0.53, 0.03)]
    for i in range(6):
        y0 = 0.08 + i * 0.19
        prof += [(0.53, y0), (0.555, y0 + 0.05), (0.555, y0 + 0.11), (0.53, y0 + 0.16)]
    prof += [(0.53, 1.24), (0.5, 1.3), (0.4, 1.36), (0.24, 1.39), (0.2, 1.39)]
    body = lathe(prof, seg=28, cap_bottom=True)
    lid = lathe([(0.2, 1.38), (0.21, 1.42), (0.19, 1.46), (0.0, 1.47)], seg=20)
    out = bar((0.0, 0.08, 0.5), (0.0, 0.08, 0.72), 0.03, 8)
    return [("poly_tank", merge(body, lid)), ("steel_tank", out)]


def tank_steel():
    """Horizontal galvanised tank on saddles."""
    L, R = 1.5, 0.42
    prof = [(0.0, -L * 0.5 - 0.1), (R * 0.6, -L * 0.5 - 0.08), (R * 0.92, -L * 0.5 - 0.03), (R, -L * 0.5)]
    for i in range(5):
        y = -L * 0.5 + L * (i + 0.5) / 5
        prof += [(R, y - 0.02), (R + 0.012, y), (R, y + 0.02)]
    prof += [(R, L * 0.5), (R * 0.92, L * 0.5 + 0.03), (R * 0.6, L * 0.5 + 0.08), (0.0, L * 0.5 + 0.1)]
    shell = xform(lathe(prof, seg=24, cap_top=False, cap_bottom=False), rz=math.pi * 0.5, t=(0, 0.62, 0))
    hatch = lathe([(0.14, 0.0), (0.14, 0.08), (0.12, 0.1), (0.0, 0.1)], seg=14)
    hatch = xform(hatch, t=(0.3, 0.62 + R - 0.02, 0))
    galv = merge(shell, hatch)
    frame = Mesh()
    for x in (-0.45, 0.45):
        frame.merge(box(0.06, 0.24, 0.8, (x, 0.12, 0)))
        frame.merge(box(0.08, 0.04, 0.9, (x, 0.02, 0)))
    frame.merge(bar((0.0, 0.62 - R + 0.02, 0.0), (0.0, 0.0, 0.0), 0.025))
    return [("galv_tanks", galv), ("steel_tanks", frame)]


def dish():
    """Satellite dish on a pole: shallow paraboloid, feed arm and LNB, pole and base plate."""
    Rd, f = 0.42, 0.42
    prof = [(r, r * r / (4 * f)) for r in [i * Rd / 8 for i in range(9)]]
    front = lathe(prof, seg=28, cap_top=False, cap_bottom=False)
    back = lathe([(r, y - 0.012) for r, y in prof], seg=28, cap_top=False, cap_bottom=False)
    back.flip()
    rim = lathe([(Rd, prof[-1][1] - 0.012), (Rd + 0.01, prof[-1][1] - 0.006), (Rd, prof[-1][1])], seg=28, cap_top=False, cap_bottom=False)
    shell = merge(front, back, rim)
    # Arm to the LNB at the focus.
    arm = merge(bar((0.0, -0.01, -Rd * 0.85), (0.0, f, -0.03), 0.012), box(0.06, 0.08, 0.1, (0.0, f + 0.02, 0.0)))
    # Dish faces up its +y; tilt it to look south-ish and up 35 degrees, mount on a pole.
    tilt = math.radians(55)
    shell = xform(shell, rx=tilt, t=(0, 1.15, 0.05))
    arm = xform(arm, rx=tilt, t=(0, 1.15, 0.05))
    pole = merge(bar((0, 0.0, 0), (0, 1.15, 0), 0.025, 8), box(0.3, 0.02, 0.3, (0, 0.01, 0)), box(0.12, 0.1, 0.08, (0, 1.12, 0.03)))
    for a in range(3):
        ang = a * 2.1 + 0.4
        pole.merge(bar((0, 0.5, 0), (math.cos(ang) * 0.28, 0.02, math.sin(ang) * 0.28), 0.012))
    return [("white_dish", shell), ("steel_dish", merge(arm, pole))]


def antenna():
    """TV mast with two Yagi aerials and guy wires."""
    m = Mesh()
    m.merge(bar((0, 0, 0), (0, 3.0, 0), 0.022, 8))
    for (y, L, n) in ((2.95, 1.3, 9), (2.3, 0.9, 6)):
        m.merge(bar((0, y, -0.15), (0, y, L - 0.15), 0.012))
        for i in range(n):
            z = -0.1 + (L - 0.1) * i / (n - 1)
            w = 0.55 - 0.3 * i / n
            m.merge(bar((-w * 0.5, y, z), (w * 0.5, y, z), 0.005, 4))
    for a in range(3):
        ang = a * 2.094
        m.merge(bar((0, 2.0, 0), (math.cos(ang) * 1.3, 0.0, math.sin(ang) * 1.3), 0.004, 4))
    m.merge(box(0.18, 0.03, 0.18, (0, 0.015, 0)))
    return [("steel_antenna", m)]


def flue(bent):
    """Heater flue: galvanised pipe with a cone cap; the bent one comes out of a wall."""
    m = Mesh()
    r = 0.065
    if bent:
        m.merge(tube([(0, 0.0, -0.35), (0, 0.0, -0.1), (0, 0.05, -0.02), (0, 0.13, 0.0), (0, 0.3, 0.0), (0, 1.5, 0.0)], r, 12))
    else:
        m.merge(tube([(0, 0.0, 0), (0, 1.35, 0)], r, 12))
        m.merge(lathe([(0.12, 0.0), (0.12, 0.03), (r, 0.05)], seg=12))
    top = 1.5 if bent else 1.35
    m.merge(lathe([(0.0, top + 0.06), (0.17, top + 0.09), (0.0, top + 0.2)], seg=12))
    for a in range(3):
        ang = a * 2.094
        m.merge(bar((math.cos(ang) * r, top - 0.02, math.sin(ang) * r), (math.cos(ang) * 0.12, top + 0.1, math.sin(ang) * 0.12), 0.006, 4))
    return [("galv_flue" + ("b" if bent else ""), m)]


def door_leaf():
    """One leaf of a Tehran steel house door, 0.62 x 2.2, hinge on the origin, opening along +x:
    pressed lower panel, rail, upper grille of bars with a ring, a mail slot."""
    W, H = 0.62, 2.2
    m = Mesh()
    t = 0.04
    m = merge(m, box(0.05, H, t, (0.025, H * 0.5, 0)), box(0.05, H, t, (W - 0.025, H * 0.5, 0)))
    m = merge(m, box(W, 0.06, t, (W * 0.5, 0.03, 0)), box(W, 0.06, t, (W * 0.5, H - 0.03, 0)), box(W, 0.08, t, (W * 0.5, 1.0, 0)))
    # Lower panel with a raised diamond.
    m.merge(box(W - 0.08, 0.9, 0.012, (W * 0.5, 0.52, 0)))
    dm = Mesh()
    cx, cy = W * 0.5, 0.52
    a = dm.add((cx, cy + 0.33, 0.02)); b = dm.add((cx + 0.2, cy, 0.02)); c = dm.add((cx, cy - 0.33, 0.02)); d = dm.add((cx - 0.2, cy, 0.02))
    e = dm.add((cx, cy, 0.035))
    for p, q in ((a, b), (b, c), (c, d), (d, a)):
        dm.tri(p, q, e)
    m.merge(dm)
    m.merge(xform(dm, ry=math.pi, t=(W, 0, 0)))
    # Upper: glass backing behind vertical bars, a ring in the middle.
    m.merge(box(W - 0.08, H - 1.1, 0.006, (W * 0.5, 1.59, -0.012)))
    bars = Mesh()
    for i in range(5):
        x = 0.07 + (W - 0.14) * i / 4
        bars.merge(bar((x, 1.05, 0.012), (x, H - 0.06, 0.012), 0.009, 5))
    ring = lathe([(0.13, -0.01), (0.15, -0.01), (0.15, 0.01), (0.13, 0.01)], seg=18, cap_top=False, cap_bottom=False)
    bars.merge(xform(ring, rx=math.pi * 0.5, t=(W * 0.5, 1.6, 0.012)))
    bars.merge(box(0.18, 0.02, 0.01, (W * 0.5, 1.15, 0.022)))
    return [("paint_door", m), ("iron_door", bars)]


def transom():
    """Sunburst grille for the arched head above a 1.3 m door (spring at 0, radius 0.65)."""
    R = 0.65
    m = Mesh()
    m.merge(box(2 * R, 0.05, 0.05, (0, 0.025, 0)))
    for i in range(9):
        ang = math.pi * (i + 0.5) / 9
        m.merge(bar((0, 0.05, 0), (math.cos(ang) * (R - 0.02), 0.05 + math.sin(ang) * (R - 0.05), 0), 0.009, 5))
    arc = Mesh()
    pts = [(math.cos(math.pi * k / 16) * 0.2, 0.05 + math.sin(math.pi * k / 16) * 0.2, 0) for k in range(17)]
    arc.merge(tube(pts, 0.012, 5))
    m.merge(arc)
    return [("iron_transom", m)]


# --- interior -----------------------------------------------------------------------------------

def samovar():
    body = lathe([(0.0, 0.0), (0.11, 0.0), (0.12, 0.03), (0.06, 0.06), (0.06, 0.1), (0.12, 0.13), (0.15, 0.2), (0.155, 0.34),
                  (0.13, 0.42), (0.08, 0.45), (0.07, 0.48), (0.09, 0.5), (0.0, 0.51)], seg=20)
    tap = merge(bar((0.0, 0.2, 0.14), (0.0, 0.18, 0.22), 0.012), box(0.03, 0.03, 0.03, (0, 0.17, 0.22)))
    handles = Mesh()
    for s in (-1, 1):
        handles.merge(tube([(s * 0.15, 0.36, 0), (s * 0.2, 0.37, 0), (s * 0.21, 0.31, 0), (s * 0.16, 0.28, 0)], 0.008, 5))
    pot = lathe([(0.0, 0.51), (0.06, 0.51), (0.08, 0.55), (0.075, 0.6), (0.03, 0.63), (0.035, 0.65), (0.0, 0.66)], seg=16)
    spout = tube([(0.07, 0.55, 0), (0.12, 0.58, 0), (0.15, 0.62, 0)], 0.012, 5)
    return [("brass_samovar", merge(body, tap, handles, spout)), ("china_samovar", pot)]


def toshak():
    """Floor mattress along a wall: a long low cushion with rolled edges."""
    m = ring_sweep([(-0.02, 0.0), (0.0, 0.02), (0.0, 0.07), (-0.025, 0.09)], 0.95, 0.33)
    return [("fabric_toshak", m)]


def poshti():
    """Back cushion leaning on the wall: a fat rounded block, slightly squashed at the bottom."""
    prof = [(-0.05, 0.0), (0.0, 0.05), (0.0, 0.38), (-0.04, 0.45), (-0.09, 0.47)]
    m = ring_sweep(prof, 0.26, 0.09)
    m = xform(m, rx=-0.18, t=(0, 0.0, 0.0))
    return [("fabric_poshti", m)]


# --- plants -----------------------------------------------------------------------------------

def tree(seed, height, spread, leaves, col=(0.16, 0.3, 0.09)):
    """Broadleaf courtyard tree (mulberry or plane): forked trunk, limbs, twigs and leaf clumps."""
    rnd = random.Random(seed)
    bark = Mesh()
    leafm = Mesh()
    tips = []

    def branch(p, d, length, r, depth):
        pts = [p]
        q = p
        for i in range(4):
            d = norm(add(d, (rnd.uniform(-0.25, 0.25), rnd.uniform(-0.05, 0.2), rnd.uniform(-0.25, 0.25))))
            q = add(q, mul(d, length / 4))
            pts.append(q)
        bark.merge(tube(pts, r, 7 if depth < 2 else 5, taper=0.62).paint((0.45, 0.38, 0.3)))
        if depth >= 3 or r < 0.02:
            tips.append((q, d))
            return
        kids = 2 if depth == 0 else rnd.choice([2, 3])
        for k in range(kids):
            ang = rnd.uniform(0, 2 * math.pi)
            side = (math.cos(ang), 0, math.sin(ang))
            nd = norm(add(mul(d, 0.7), mul(side, 0.65 + 0.2 * depth)))
            branch(q, nd, length * rnd.uniform(0.55, 0.75), r * 0.62, depth + 1)
            if depth >= 1:
                tips.append((add(p, mul(sub(q, p), 0.6)), nd))

    trunk_h = height * 0.32
    bark.merge(tube([(0, 0, 0), (0.03, trunk_h * 0.5, 0.02), (0.0, trunk_h, 0.05)], 0.16, 9, taper=0.8).paint((0.42, 0.36, 0.29)))
    for k in range(3):
        ang = k * 2.1 + rnd.uniform(-0.3, 0.3)
        branch((0.0, trunk_h, 0.05), norm((math.cos(ang) * 0.55, 1.0, math.sin(ang) * 0.55)), height * 0.36, 0.11, 0)
    per = max(1, leaves // max(1, len(tips)))
    for (p, d) in tips:
        for i in range(per):
            off = (rnd.gauss(0, spread * 0.17), rnd.gauss(0.1, spread * 0.12), rnd.gauss(0, spread * 0.17))
            c = add(p, off)
            g = rnd.uniform(0.75, 1.25)
            lc = (col[0] * g * rnd.uniform(0.9, 1.2), col[1] * g, col[2] * g * rnd.uniform(0.8, 1.2))
            l = leaf(rnd.uniform(0.11, 0.17), rnd.uniform(0.08, 0.12), curl=0.25, droop=0.3, seg=2, col=lc)
            l = xform(l, rx=rnd.uniform(-1.2, 0.6), ry=rnd.uniform(0, 2 * math.pi), rz=rnd.uniform(-0.4, 0.4), t=c)
            leafm.merge(l)
    return bark, leafm


def cypress(seed):
    """Persian cypress (sarv): a tall narrow flame of dense sprays."""
    rnd = random.Random(seed)
    bark = tube([(0, 0, 0), (0, 1.2, 0)], 0.09, 7, taper=0.8).paint((0.35, 0.28, 0.22))
    leafm = Mesh()
    H = 6.5
    for i in range(1400):
        t = rnd.random()
        y = 0.8 + t * (H - 0.8)
        rad = 0.55 * math.sin(math.pi * min(1.0, (t + 0.06) * 0.95)) ** 0.9 * (1.0 - t * 0.35)
        ang = rnd.uniform(0, 2 * math.pi)
        rr = rad * math.sqrt(rnd.random())
        c = (math.cos(ang) * rr, y, math.sin(ang) * rr)
        g = rnd.uniform(0.7, 1.15)
        l = leaf(rnd.uniform(0.18, 0.26), 0.07, curl=0.4, droop=-0.2, seg=2, col=(0.07 * g, 0.16 * g, 0.07 * g))
        leafm.merge(xform(l, rx=-1.2 + rnd.uniform(-0.3, 0.3), ry=ang + math.pi, t=c))
    return bark, leafm


def geranium(seed):
    rnd = random.Random(seed)
    leaves = Mesh()
    flowers = Mesh()
    for i in range(46):
        ang = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(0.02, 0.17)
        c = (math.cos(ang) * r, 0.03 + rnd.uniform(0.0, 0.16), math.sin(ang) * r)
        g = rnd.uniform(0.8, 1.2)
        l = leaf(0.08, 0.08, curl=0.2, droop=0.2, seg=2, col=(0.12 * g, 0.28 * g, 0.08 * g))
        leaves.merge(xform(l, rx=rnd.uniform(-0.9, -0.2), ry=ang, t=c))
    for i in range(7):
        ang = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(0.0, 0.12)
        c = (math.cos(ang) * r, 0.22 + rnd.uniform(0, 0.08), math.sin(ang) * r)
        flowers.merge(bar((c[0], 0.08, c[2]), c, 0.004, 4).paint((0.2, 0.35, 0.1)))
        for k in range(9):
            p = add(c, (rnd.gauss(0, 0.025), rnd.gauss(0, 0.015), rnd.gauss(0, 0.025)))
            pet = leaf(0.025, 0.025, curl=0.0, droop=0.0, seg=1, col=(0.85, rnd.uniform(0.05, 0.15), 0.1))
            flowers.merge(xform(pet, rx=rnd.uniform(-1.5, 0), ry=rnd.uniform(0, 6.3), t=p))
    return [("leaf_geranium", leaves), ("flower_geranium", flowers)]


# --- laundry ------------------------------------------------------------------------------------

def cloth(kind):
    """A piece of laundry hanging from y = 0 down, pegged at the top, with soft folds."""
    rnd = random.Random(hash(kind) & 0xffff)
    if kind == "shirt":
        outline = [(-0.25, 0), (0.25, 0), (0.28, -0.05), (0.42, -0.2), (0.32, -0.28), (0.24, -0.2), (0.22, -0.72), (-0.22, -0.72), (-0.24, -0.2), (-0.32, -0.28), (-0.42, -0.2), (-0.28, -0.05)]
        w, h = 0.84, 0.72
    elif kind == "towel":
        w, h = 0.5, 0.8
        outline = None
    elif kind == "trousers":
        outline = [(-0.2, 0), (0.2, 0), (0.22, -0.95), (0.06, -0.95), (0.0, -0.3), (-0.06, -0.95), (-0.22, -0.95)]
        w, h = 0.44, 0.95
    else:
        w, h = 1.3, 1.1
        outline = None
    m = Mesh()
    nx, ny = (10, 10) if kind != "sheet" else (16, 12)
    grid = []
    for j in range(ny + 1):
        row = []
        for i in range(nx + 1):
            x = -w * 0.5 + w * i / nx
            y = -h * j / ny
            z = 0.025 * math.sin(x * 9.0 + j * 0.3) * (j / ny) + 0.015 * math.sin(x * 23.0) + 0.04 * (j / ny) ** 2 * math.sin(x * 4 + 1)
            row.append(m.add((x, y - 0.01 * math.cos(x * 5) * (j / ny), z)))
        grid.append(row)

    def inside(x, y):
        if outline is None:
            return True
        c = False
        n = len(outline)
        for k in range(n):
            x1, y1 = outline[k]
            x2, y2 = outline[(k + 1) % n]
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                c = not c
        return c
    for j in range(ny):
        for i in range(nx):
            cx = -w * 0.5 + w * (i + 0.5) / nx
            cy = -h * (j + 0.5) / ny
            if inside(cx, cy):
                m.quad(grid[j][i], grid[j + 1][i], grid[j + 1][i + 1], grid[j][i + 1])
    return [("cloth_" + kind, m)]


def main():
    parts = []
    def put(items):
        for name, mesh in items:
            parts.append((name, mesh, None))
    put(cooler())
    put(tank_poly())
    put(tank_steel())
    put(dish())
    put(antenna())
    put(flue(False))
    put(flue(True))
    put(door_leaf())
    put(transom())
    put(samovar())
    put(toshak())
    put(poshti())
    for i, (h, sp, lv) in enumerate([(6.5, 2.6, 2600), (5.2, 2.2, 2000)]):
        bark, lf = tree(31 + i * 7, h, sp, lv, (0.15, 0.3, 0.08) if i == 0 else (0.18, 0.31, 0.09))
        parts.append(("bark_tree%d" % i, bark, None))
        parts.append(("leaf_tree%d" % i, lf, None))
    bark, lf = cypress(4)
    parts.append(("bark_cypress", bark, None))
    parts.append(("leaf_cypress", lf, None))
    put(geranium(2))
    for k in ("shirt", "towel", "trousers", "sheet"):
        put(cloth(k))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    tris = write_glb(OUT, parts, angle=40.0)
    for name, mesh, _ in parts:
        print("%-18s %6d tris" % (name, len(mesh.f)))
    print("wrote", OUT, tris, "triangles")


if __name__ == "__main__":
    main()
