"""Models the flooded temple's architecture and writes GLBs to assets/models/arch/.
Pure Python 3 standard library: python3 tools/archgen.py [part ...]
Node names start with a material key (stone, dark, leaf, bark, hull, metal, glow, red) that
scripts/temple.gd maps to materials. Vertex colours carry per-stone colour variation and grime."""
import math, os, random, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshlib import (Mesh, stone, bend, lathe, sweep_x, ring_sweep, tube, leaf, write_glb,
                     fbm, noise, rot_x, rot_y, rot_z, add, sub, mul, norm, length)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "models", "arch")

def stone_col(rnd, y=1.0, base=(0.80, 0.82, 0.80)):
    k = rnd.uniform(0.72, 1.08)
    warm = rnd.uniform(-0.04, 0.05)
    wet = 0.75 + 0.25 * min(1.0, max(0.0, y / 1.6))  # darker and wetter near the water
    return (base[0] * k * wet * (1 + warm), base[1] * k * wet, base[2] * k * wet * (1 - warm * 0.6))

def grime(m, ground=0.0, top=None):
    """Darken towards the ground (splash and moss) and streak downwards."""
    out = []
    for p, c in zip(m.v, m.c):
        h = p[1] - ground
        d = 0.6 + 0.4 * min(1.0, max(0.0, h / 1.2))
        streak = 0.85 + 0.15 * noise(p[0] * 3.1, p[1] * 0.25, p[2] * 3.1, 77)
        g = d * streak
        moss = max(0.0, 0.25 - h * 0.25) * fbm(p[0] * 2, p[1] * 2, p[2] * 2, 2, 5)
        out.append((c[0] * g * (1 - moss), c[1] * g * (1 + moss * 0.6), c[2] * g * (1 - moss * 0.8)))
    m.c = out
    return m

def place(m, mesh, pos, yaw=0.0, tilt=(0.0, 0.0, 0.0)):
    def xf(p):
        q = rot_x(p, tilt[0]); q = rot_z(q, tilt[2]); q = rot_y(q, yaw + tilt[1])
        return add(q, pos)
    m.merge(mesh, xf)

# --- masonry -----------------------------------------------------------------------------------

def masonry(x0, x1, y0, y1, zf, depth, course, rnd, holes=(), arches=(), ragged=0, joint=0.02,
            length_range=(1.1, 2.2), step=0.45, band=(0.04,), back=True, offset=0.0, plate=None):
    """Coursed ashlar on a wall face at z = zf facing +z, from x0..x1 and y0..y1.
    holes: (x0, x1, y0, y1) left open. arches: (cx, cy, r) circles left open.
    ragged: the top `ragged` courses lose stones, so the edge reads as ruined."""
    m = Mesh()
    rows = []
    y = y0
    while y < y1 - 0.05:
        h = course * rnd.uniform(0.85, 1.15)
        if y1 - (y + h) < course * 0.45:
            h = y1 - y
        rows.append((y, h))
        y += h
    backing_top = y1
    if ragged:
        backing_top = rows[max(0, len(rows) - ragged)][0]
    for ri, (y, h) in enumerate(rows):
        cuts = []
        for hx0, hx1, hy0, hy1 in holes:
            if y < hy1 - 0.01 and y + h > hy0 + 0.01:
                cuts.append((hx0, hx1))
        for cx, cy, r in arches:
            dy = 0.0 if y <= cy <= y + h else min(abs(y - cy), abs(y + h - cy))
            if y + h > cy - 0.01 and dy < r:
                half = math.sqrt(r * r - dy * dy)
                cuts.append((cx - half, cx + half))
        spans = [(x0, x1)]
        for a, b in cuts:
            nxt = []
            for s0, s1 in spans:
                if b <= s0 or a >= s1:
                    nxt.append((s0, s1))
                    continue
                if a > s0:
                    nxt.append((s0, a))
                if b < s1:
                    nxt.append((b, s1))
            spans = nxt
        top_row = ri >= len(rows) - ragged
        for s0, s1 in spans:
            x = s0
            first = True
            while x < s1 - 0.08:
                ln = course * rnd.uniform(*length_range)
                if first and (ri + int(offset)) % 2:
                    ln *= 0.55
                first = False
                if s1 - (x + ln) < course * 0.6:
                    ln = s1 - x
                if top_row and rnd.random() < 0.45 + 0.2 * (ri - (len(rows) - ragged)):
                    x += ln
                    continue
                d = rnd.uniform(0.38, 0.55)
                hh = h
                if top_row and rnd.random() < 0.4:
                    hh = h * rnd.uniform(0.5, 0.85)
                s = stone(ln - joint, hh - joint, d, seed=rnd.randint(0, 1 << 30), step=step, band=band,
                          bottom=False, wear=rnd.uniform(0.025, 0.05))
                s.paint(stone_col(rnd, y))
                tilt = (rnd.uniform(-0.01, 0.01), rnd.uniform(-0.012, 0.012), rnd.uniform(-0.008, 0.008))
                if top_row:
                    tilt = (rnd.uniform(-0.05, 0.03), rnd.uniform(-0.08, 0.08), rnd.uniform(-0.04, 0.04))
                place(m, s, (x + ln * 0.5, y + hh * 0.5, zf - d * 0.5 + rnd.uniform(-0.012, 0.02)), 0.0, tilt)
                x += ln
    if back and backing_top > y0 + 0.05:
        # The core behind the stones, seen only through joints; openings stay open.
        for bx0, bx1, by0, by1 in _subtract((x0, x1, y0, backing_top), holes if not arches else ()):
            core = stone(bx1 - bx0 - 0.02, by1 - by0 - 0.02, depth - 0.06, seed=rnd.randint(0, 9999), wear=0.0, chips=0, step=3.0, band=(), bottom=False)
            core.paint((0.3, 0.31, 0.3))
            place(m, core, ((bx0 + bx1) * 0.5, (by0 + by1) * 0.5, zf - 0.04 - (depth - 0.06) * 0.5))
    if plate:
        # A thin backing with an arched opening: (cx, cy, r, half_width).
        cx, cy, r, hw = plate
        n = 48
        p = Mesh()
        def top_of_hole(x):
            dx = abs(x - cx)
            if dx >= hw:
                return y0
            return cy + math.sqrt(max(0.0, r * r - dx * dx))
        p.grid(n, 1, lambda i, j: (x0 + (x1 - x0) * i / n, top_of_hole(x0 + (x1 - x0) * i / n) + (y1 - top_of_hole(x0 + (x1 - x0) * i / n)) * j, zf - 0.5), flip=False)
        p.paint((0.25, 0.26, 0.25))
        m.merge(p)
    return grime(m, y0 if y0 < 1 else -10.0)

def _subtract(rect, holes):
    """Split a rectangle (x0, x1, y0, y1) into pieces that avoid the holes."""
    pieces = [rect]
    for hx0, hx1, hy0, hy1 in holes:
        nxt = []
        for x0, x1, y0, y1 in pieces:
            if hx1 <= x0 or hx0 >= x1 or hy1 <= y0 or hy0 >= y1:
                nxt.append((x0, x1, y0, y1))
                continue
            if hx0 > x0: nxt.append((x0, hx0, y0, y1))
            if hx1 < x1: nxt.append((hx1, x1, y0, y1))
            a, b = max(x0, hx0), min(x1, hx1)
            if hy0 > y0: nxt.append((a, b, y0, hy0))
            if hy1 < y1: nxt.append((a, b, hy1, y1))
        pieces = nxt
    return [p for p in pieces if p[1] - p[0] > 0.05 and p[3] - p[2] > 0.05]

def turn_face(mesh, yaw, pivot):
    """Turn a wall built facing +z about a vertical pivot."""
    return mesh.transformed(lambda p: add(rot_y(sub(p, pivot), yaw), pivot))

def cornice(x0, x1, y, zf, scale=1.0, rnd=None, gaps=()):
    """A moulded cornice along x: fillet, cyma and corona, projecting from the wall at zf."""
    s = scale
    prof = [(0.0, 0.0), (0.06 * s, 0.0), (0.06 * s, 0.06 * s), (0.12 * s, 0.1 * s), (0.2 * s, 0.2 * s), (0.28 * s, 0.26 * s),
            (0.36 * s, 0.28 * s), (0.36 * s, 0.46 * s), (0.30 * s, 0.50 * s), (0.0, 0.52 * s)]
    # (z, y) offsets: z forward of the wall. Close the outline behind the wall.
    outline = [(zf - 0.3, y)] + [(zf + z, y + yy) for z, yy in prof] + [(zf - 0.3, y + 0.52 * s)]
    outline = list(reversed(outline))
    m = Mesh()
    rnd = rnd or random.Random(1)
    x = x0
    while x < x1 - 0.05:
        ln = min(rnd.uniform(1.0, 1.8), x1 - x)
        if any(a < x + ln * 0.5 < b for a, b in gaps):
            x += ln
            continue
        seg = sweep_x(outline, x + 0.01, x + ln - 0.01, seg=max(1, int(ln / 0.25)), wear=0.03, seed=rnd.randint(0, 999))
        seg.paint(stone_col(rnd, 3.0, (0.7, 0.72, 0.7)))
        # Chip the ends.
        m.merge(seg)
        x += ln
    return m

def half_column(x, y0, y1, zf, r=0.3, rnd=None, flutes=12):
    """An engaged fluted column standing against a wall face, base and capital included."""
    rnd = rnd or random.Random(2)
    h = y1 - y0
    prof = [(r * 1.45, 0.0), (r * 1.45, 0.12), (r * 1.3, 0.16), (r * 1.3, 0.24), (r * 1.12, 0.3), (r * 1.05, 0.34)]
    shaft0, shaft1 = 0.36, h - 0.55
    for i in range(6):
        t = i / 5
        prof.append((r * (1.0 - 0.08 * t), shaft0 + (shaft1 - shaft0) * t))
    prof += [(r * 1.0, h - 0.5), (r * 1.25, h - 0.38), (r * 1.45, h - 0.28), (r * 1.6, h - 0.26), (r * 1.6, h - 0.12), (r * 1.5, h - 0.1), (r * 1.5, h)]
    m = lathe(prof, seg=flutes * 4, flutes=flutes, flute_depth=r * 0.12, flute_range=(shaft0 + 0.05, shaft1), a0=0.0, a1=math.pi,
              cap_top=False, cap_bottom=False, wobble=0.02, seed=rnd.randint(0, 999))
    m = m.transformed(lambda p: (p[0], p[1], p[2]))
    # Lathe sweeps 0..pi from +x through -z; we want the half bulging towards +z.
    m = m.transformed(lambda p: (x - p[0], y0 + p[1], zf - p[2]))
    m.paint(stone_col(rnd, 2.0, (0.78, 0.8, 0.78)))
    return grime(m, y0 if y0 < 1 else -10)

def rosette(cx, cy, zf, r, rnd):
    prof = [(r, 0.0), (r, 0.03), (r * 0.8, 0.06), (r * 0.55, 0.07), (r * 0.5, 0.1), (r * 0.2, 0.12), (0.0, 0.12)]
    m = lathe(prof, seg=16, wobble=0.01, seed=rnd.randint(0, 99), cap_top=False)
    # Petals: notch the rim.
    m.v = [(p[0] * (1 - 0.15 * max(0, math.cos(8 * math.atan2(p[2], p[0])))), p[1], p[2] * (1 - 0.15 * max(0, math.cos(8 * math.atan2(p[2], p[0]))))) for p in m.v]
    m = m.transformed(lambda p: (cx + p[0], cy + p[2], zf + p[1]))
    m.paint(stone_col(rnd, 3.0, (0.72, 0.72, 0.68)))
    return m

def arch_ring(cx, cy, ri, ro, z0, z1, count, rnd, key=0.12, half=False):
    m = Mesh()
    rm = (ri + ro) * 0.5
    total = math.pi
    for k in range(count):
        a0 = -math.pi * 0.5 + total * k / count
        a1 = -math.pi * 0.5 + total * (k + 1) / count
        arc = (a1 - a0) * rm - 0.025
        extra = key if k == count // 2 else 0.0
        s = stone(arc, ro - ri + extra, z1 - z0 + extra * 0.5, seed=rnd.randint(0, 1 << 30), step=0.25, wear=0.04)
        s = s.transformed(lambda p, e=extra: (p[0], p[1] + e * 0.5, p[2]))
        s.paint(stone_col(rnd, 4.0))
        # Centre the block on its angle, then wrap it round the arch.
        mid = (a0 + a1) * 0.5
        s = s.transformed(lambda p, mid=mid: (p[0] + mid * rm, p[1], p[2] + (z0 + z1) * 0.5))
        m.merge(bend(s, cx, cy, rm))
    return m

def window(m, cx, y0, w, h, zf, recess, rnd):
    """Jambs, sill and a lintel with a keystone around an opening; the opening itself stays empty."""
    for side in (-1, 1):
        y = y0
        while y < y0 + h - 0.05:
            hh = min(rnd.uniform(0.35, 0.5), y0 + h - y)
            wide = 0.28 if int((y - y0) / 0.4) % 2 else 0.2
            s = stone(wide, hh - 0.015, recess + 0.12, seed=rnd.randint(0, 1 << 30), step=0.2, wear=0.03)
            s.paint(stone_col(rnd, 3, (0.74, 0.75, 0.72)))
            place(m, s, (cx + side * (w * 0.5 + wide * 0.5), y + hh * 0.5, zf - recess * 0.5 + 0.06))
            y += hh
    sill = sweep_x(list(reversed([(zf - recess, y0 - 0.16), (zf + 0.14, y0 - 0.16), (zf + 0.16, y0 - 0.08), (zf + 0.1, y0), (zf - recess, y0)])),
                   cx - w * 0.5 - 0.3, cx + w * 0.5 + 0.3, seg=3, wear=0.02)
    sill.paint(stone_col(rnd, 3, (0.7, 0.7, 0.68)))
    m.merge(sill)
    # Lintel of three wedge stones and a raised keystone.
    for i, (dx, ww, hh) in enumerate([(-w * 0.36, w * 0.4, 0.34), (0, w * 0.26, 0.46), (w * 0.36, w * 0.4, 0.34)]):
        s = stone(ww, hh, recess + 0.18, seed=rnd.randint(0, 1 << 30), step=0.2, wear=0.035)
        s.paint(stone_col(rnd, 3, (0.7, 0.72, 0.7)))
        place(m, s, (cx + dx * 1.25, y0 + h + hh * 0.5, zf - recess * 0.5 + 0.08 + (0.04 if i == 1 else 0)))

# --- the temple front --------------------------------------------------------------------------

TIERS = [  # x0, x1, y0, y1, z front, z back
    (4.0, 28.0, 0.0, 6.0, 3.7, 0.4),
    (6.5, 25.5, 6.0, 10.0, 2.4, 0.2),
    (9.5, 22.5, 10.0, 13.4, 1.4, 0.0),
    (12.5, 19.5, 13.4, 16.4, 0.8, -0.2),
]
WINDOWS = [  # x centre, y bottom, width, height, tier
    (6.6, 1.9, 0.9, 1.9, 0), (9.6, 1.9, 0.9, 1.9, 0), (22.4, 1.9, 0.9, 1.9, 0), (25.4, 1.9, 0.9, 1.9, 0),
    (11.5, 6.7, 0.8, 1.7, 1), (20.5, 6.7, 0.8, 1.7, 1), (14.2, 10.6, 0.7, 1.5, 2), (17.8, 10.6, 0.7, 1.5, 2),
]

def facade():
    rnd = random.Random(7)
    parts = {"stone": Mesh(), "dark": Mesh()}
    S, D = parts["stone"], parts["dark"]
    door_c, door_spring = 16.0, 3.4
    for ti, (x0, x1, y0, y1, zf, zb) in enumerate(TIERS):
        holes = [(w[0] - w[2] * 0.5, w[0] + w[2] * 0.5, w[1], w[1] + w[3]) for w in WINDOWS if w[4] == ti]
        arches = []
        ys = y0
        if ti == 0:
            holes.append((12.0, 20.0, 0.0, 6.0))  # the portal is built on its own
            ys = 0.7
            # Moulded plinth along the front and returning round the sides.
            plinth = ring_sweep([(0.25, 0.0), (0.25, 0.42), (0.16, 0.5), (0.1, 0.62), (0.0, 0.7)], (x1 - x0) * 0.5, (zf - zb) * 0.5)
            plinth = plinth.transformed(lambda p: (p[0] + (x0 + x1) * 0.5, p[1], p[2] + (zf + zb) * 0.5))
            # Break it up into stones by notching: simplest is colour per stretch.
            plinth.c = [stone_col(random.Random(int(p[0] / 1.3)), 0.2, (0.62, 0.64, 0.62)) for p in plinth.v]
            D.merge(plinth)
        ragged = 2 if ti == 3 else 0
        S.merge(masonry(x0, x1, ys, y1, zf, zf - zb, 0.66 if ti == 0 else 0.6, rnd, holes, arches, ragged=ragged))
        # Side returns.
        for side, xs in ((-1, x0), (1, x1)):
            w = masonry(-(zf - zb) * 0.5, (zf - zb) * 0.5, ys, y1, 0.0, 0.6, 0.66, rnd, (), (), ragged=ragged, back=False)
            w = w.transformed(lambda p, side=side, xs=xs: (xs + p[2] * side, p[1], (zf + zb) * 0.5 - p[0] * side))
            S.merge(w)
        for wx, wy, ww, wh, wt in WINDOWS:
            if wt == ti:
                window(S, wx, wy, ww, wh, zf, 0.45, rnd)
        if ti < 3:
            gaps = [(x0 + (x1 - x0) * 0.78, x0 + (x1 - x0) * 0.83)] if ti == 1 else []
            D.merge(cornice(x0 - 0.2, x1 + 0.2, y1 - 0.5, zf, 1.0, rnd, gaps))
        # Engaged columns between the windows.
        if ti == 0:
            for px in (4.5, 8.1, 11.3, 20.7, 23.9, 27.5):
                S.merge(half_column(px, 0.7, 5.5, zf, 0.3, rnd))
            # Carved frieze: rosettes between the columns, under the cornice.
            for a, b in ((4.5, 8.1), (8.1, 11.3), (20.7, 23.9), (23.9, 27.5)):
                n = max(2, int((b - a) / 0.75))
                for k in range(1, n):
                    D.merge(rosette(a + (b - a) * k / n, 5.0, zf + 0.0, 0.18, rnd))
        if ti == 1:
            for px in (7.2, 9.6, 13.4, 18.6, 22.4, 24.8):
                S.merge(half_column(px, 6.0, 9.5, zf, 0.24, rnd, 10))
    # Portal: deep arched doorway projecting from the front.
    pz = 4.3
    # Piers and spandrels in front.
    S.merge(masonry(12.0, 20.0, 0.25, 6.4, pz, 0.6, 0.55, rnd, [(13.2, 18.8, 0.0, door_spring)], [(door_c, door_spring, 3.25)], plate=(door_c, door_spring, 3.0, 2.8)))
    # Stepped orders of the arch: outer projecting ring, recessed inner ring, then the barrel vault.
    D.merge(arch_ring(door_c, door_spring, 2.55, 3.2, pz - 0.45, pz + 0.12, 15, rnd, key=0.25))
    S.merge(arch_ring(door_c, door_spring, 2.0, 2.6, pz - 1.1, pz - 0.4, 13, rnd, key=0.1))
    for zi, z0 in enumerate((1.3, 1.95, 2.6)):
        S.merge(arch_ring(door_c, door_spring, 2.0, 2.45, z0, z0 + 0.62, 11, rnd, key=0.0))
    # Jambs: the outer order (13.2 to 13.9) and the tunnel walls (14 inside).
    for side in (-1, 1):
        jamb = masonry(-0.75, 0.75, 0.25, door_spring, 0.0, 0.5, 0.5, rnd, (), (), length_range=(0.9, 1.3), back=False)
        jamb = jamb.transformed(lambda p, side=side: (door_c + side * (2.55 + 0.25) + p[2] * side * -1, p[1], pz - 0.4 - p[0] * side))
        S.merge(jamb)
        wall = masonry(1.3, 3.4, 0.05, door_spring, 0.0, 0.5, 0.5, rnd, (), (), back=False)
        wall = wall.transformed(lambda p, side=side: (door_c + side * 2.0 - p[2] * side, p[1], p[0] if side < 0 else 4.7 - p[0]))
        S.merge(wall)
        # Pilaster with a base and capital either side of the portal.
        S.merge(half_column(door_c + side * 3.6, 0.25, 6.2, pz, 0.34, rnd, 14))
    # Back of the hall: a smaller carved doorway into the lit sanctum.
    S.merge(masonry(14.0, 18.0, 0.05, 5.5, 1.5, 0.3, 0.5, rnd, [(15.0, 17.0, 0.0, 3.0)]))
    window(S, 16.0, 0.0, 2.0, 3.0, 1.5, 0.2, rnd)
    # Portal entablature, a broken pediment and the threshold steps.
    D.merge(cornice(11.6, 20.4, 6.4, pz, 1.2, rnd))
    ped = random.Random(3)
    for k in range(9):
        w = 8.4 - k * 0.95
        if w < 0.6:
            break
        x = door_c - w * 0.5
        while x < door_c + w * 0.5 - 0.1:
            ln = min(ped.uniform(0.8, 1.6), door_c + w * 0.5 - x)
            if k >= 4 and ped.random() < 0.4 + k * 0.06:
                x += ln
                continue
            s = stone(ln - 0.02, 0.3, 0.7, seed=ped.randint(0, 1 << 30), step=0.3, wear=0.04)
            s.paint(stone_col(ped, 7))
            place(S, s, (x + ln * 0.5, 7.0 + k * 0.32 + 0.15, pz - 0.35), 0, (0, ped.uniform(-0.03, 0.03), ped.uniform(-0.02, 0.02)))
            x += ln
    for i in range(3):
        z0 = pz + 0.25 + (2 - i) * 0.42
        x = 13.0 - i * 0.3
        while x < 19.0 + i * 0.3 - 0.1:
            ln = min(rnd.uniform(0.9, 1.6), 19.0 + i * 0.3 - x)
            s = stone(ln - 0.02, 0.1, 0.42, seed=rnd.randint(0, 1 << 30), wear=0.05, step=0.3)
            s.paint(stone_col(rnd, 0.2))
            place(D, s, (x + ln * 0.5, 0.05 + i * 0.0, z0 - 0.21), 0, (rnd.uniform(-0.02, 0.02), 0, rnd.uniform(-0.01, 0.01)))
            x += ln
    # Tunnel floor flags.
    for zi in range(4):
        x = 14.0
        while x < 17.95:
            ln = min(rnd.uniform(0.7, 1.2), 18.0 - x)
            s = stone(ln - 0.02, 0.1, 0.62, seed=rnd.randint(0, 1 << 30), wear=0.05, step=0.3)
            s.paint(stone_col(rnd, 0.2))
            place(D, s, (x + ln * 0.5, 0.02, 1.6 + zi * 0.66 + 0.33))
            x += ln
    # Pedestal for the guardian head on the first tier's roof.
    ped = ring_sweep([(0.35, 0.0), (0.35, 0.25), (0.2, 0.35), (0.0, 0.45), (0.0, 1.0), (0.18, 1.08), (0.25, 1.2)], 1.3, 0.8)
    ped.paint((0.6, 0.62, 0.6))
    D.merge(ped.transformed(lambda p: (p[0] + 23.0, p[1] + 6.0, p[2] + 3.0)))
    # Fallen blocks on the tiers.
    for i in range(14):
        ti = rnd.randint(1, 3)
        x0, x1, y0, y1, zf, zb = TIERS[ti]
        prev = TIERS[ti - 1]
        s = stone(rnd.uniform(0.4, 0.9), rnd.uniform(0.3, 0.5), rnd.uniform(0.35, 0.6), seed=rnd.randint(0, 1 << 30), wear=0.06, chips=4)
        s.paint(stone_col(rnd, 4))
        place(S, s, (rnd.uniform(prev[0] + 0.5, prev[1] - 0.5), y0 + 0.18, rnd.uniform(zf + 0.4, prev[4] - 0.3)), rnd.uniform(0, 6), (rnd.uniform(-0.2, 0.2), 0, rnd.uniform(-0.2, 0.2)))
    return [("stone_facade", S, None), ("dark_facade", D, None)]

# --- columns ---------------------------------------------------------------------------------

def column(h, broken, seed):
    rnd = random.Random(seed)
    r = 0.4
    prof = [(r * 1.3, 0.3), (r * 1.3, 0.38), (r * 1.18, 0.46), (r * 1.08, 0.5), (r * 1.12, 0.56), (r * 1.02, 0.62)]
    top = h - (0.0 if broken else 0.62)
    y = 0.62
    drum = 0.8
    while y < top - 0.05:
        y2 = min(top, y + drum * rnd.uniform(0.85, 1.1))
        t0 = y / 6.0
        t1 = y2 / 6.0
        rr0, rr1 = r * (1 - 0.1 * t0), r * (1 - 0.1 * t1)
        prof += [(rr0 - 0.012, y + 0.015), (rr0, y + 0.035), (rr1, y2 - 0.035), (rr1 - 0.012, y2 - 0.015)]
        y = y2
    if not broken:
        rt = r * 0.9
        prof += [(rt * 0.96, top), (rt * 1.15, top + 0.1), (rt * 1.4, top + 0.22), (rt * 1.5, top + 0.3)]
    m = lathe(prof, seg=64, flutes=16, flute_depth=0.05, flute_range=(0.64, top - 0.02), wobble=0.03, seed=seed,
              break_top=0.35 if broken else 0.0, cap_bottom=False, cap_top=True)
    m.c = [stone_col(random.Random(int(p[1] / 0.8) + seed * 13), p[1]) for p in m.v]
    plinth = stone(1.15, 0.3, 1.15, seed=seed + 1, wear=0.05, chips=4, step=0.3)
    plinth.paint(stone_col(rnd, 0.1))
    m.merge(plinth, lambda p: (p[0], p[1] + 0.15, p[2]))
    if not broken:
        aba = stone(1.25, 0.3, 1.25, seed=seed + 2, wear=0.05, chips=4, step=0.3)
        aba.paint(stone_col(rnd, 5))
        m.merge(aba, lambda p: (p[0], p[1] + h - 0.32 + 0.15 + 0.3, p[2]))
    return grime(m)

def columns():
    parts = [("stone_column_full", column(5.4, False, 3), None), ("stone_column_broken_a", column(2.2, True, 5), None),
             ("stone_column_broken_b", column(1.9, True, 8), None)]
    # A fallen column: three drums on their side, the capital apart.
    fallen = Mesh()
    rnd = random.Random(4)
    x = -1.6
    for k in range(3):
        ln = rnd.uniform(0.9, 1.2)
        d = lathe([(0.37, 0.0), (0.38, 0.03), (0.38, ln - 0.03), (0.37, ln)], seg=64, flutes=16, flute_depth=0.05, flute_range=(0.0, ln), wobble=0.04, seed=k + 20)
        d.paint(stone_col(rnd, 0.2))
        r = k * 0.9
        fallen.merge(d, lambda p, x=x, k=k, r=r: (x + p[1], 0.36 + p[0] * math.sin(r) + p[2] * math.cos(r),
                                                    p[0] * math.cos(r) - p[2] * math.sin(r) + (k - 1) * 0.08))
        x += ln + 0.06
    parts.append(("stone_column_fallen", grime(fallen), None))
    return parts

# --- loose stones, kerbs, pedestals --------------------------------------------------------------

def blocks():
    parts = []
    rnd = random.Random(12)
    sizes = [(1, 1, 1), (1.6, 1, 1), (2.4, 1, 1), (1, 0.5, 1), (1.6, 0.6, 1), (3.5, 1, 1), (1, 1, 0.6), (0.6, 1.6, 0.6)]
    for i, (sx, sy, sz) in enumerate(sizes):
        for v in range(2):
            k = 0.6
            s = stone(sx * k, sy * k, sz * k, seed=rnd.randint(0, 1 << 30), wear=0.05, chips=4, step=0.22)
            s.paint((0.82, 0.84, 0.82))
            parts.append(("stone_block_%d_%d" % (i, v), grime(s, -0.3), None))
    ped = ring_sweep([(0.1, 0.0), (0.1, 0.12), (0.04, 0.18), (0.0, 0.24), (0.0, 0.78), (0.05, 0.84), (0.1, 0.9), (0.1, 1.0)], 0.3, 0.3)
    ped.paint((0.66, 0.68, 0.66))
    parts.append(("stone_pedestal", ped, None))
    return parts

# --- perimeter castle walls ------------------------------------------------------------------------

def wall_module(seed):
    """A 4 m stretch of the court wall, 6.4 m high and 1.2 thick, facing +z, centred on x."""
    rnd = random.Random(seed)
    m = masonry(-2.0, 2.0, 0.0, 6.4, 0.6, 1.2, 0.62, rnd, ragged=2, length_range=(1.0, 2.0), step=0.45, band=(0.04,), offset=seed)
    # A projecting buttress at one end, stepping back as it climbs.
    for k, (y0, y1, out) in enumerate(((0.0, 2.4, 0.55), (2.4, 4.4, 0.4), (4.4, 5.6, 0.25))):
        b = masonry(-0.45, 0.45, y0, y1, 0.0, 0.1, 0.62, rnd, back=False, length_range=(1.2, 1.5), step=0.45, band=(0.04,))
        m.merge(b, lambda p, out=out: (p[0] - 1.6, p[1], p[2] + 0.6 + out))
        for side in (-1, 1):
            sb = masonry(0, out, y0, y1, 0.0, 0.1, 0.62, rnd, back=False, length_range=(1.2, 1.5), step=0.45, band=(0.04,))
            m.merge(sb, lambda p, side=side: (-1.6 + side * 0.45 + p[2] * side, p[1], 0.6 + p[0]))
    m.merge(cornice(-2.0, 2.0, 2.9, 0.6, 0.55, rnd, [(-1.9, -1.2)]))
    return m

def walls():
    return [("stone_wall_%d" % i, wall_module(30 + i), None) for i in range(3)]

# --- floor ----------------------------------------------------------------------------------------

POOL = (8.5, 23.5, 5.0, 26.0)
PUDDLES = [(5.0, 28.0, 1.4), (26.5, 28.5, 1.7), (13.0, 28.5, 1.1), (4.5, 8.0, 1.3), (27.0, 21.0, 1.2), (19.0, 29.5, 1.0), (27.5, 6.0, 1.5), (4.0, 22.0, 1.0)]

def floor_tiles(x0, x1, z0, z1, rnd, y_top=(0.012, 0.05), sunk=(), missing=0.03):
    m = Mesh()
    z = z0
    while z < z1 - 0.05:
        dz = min(rnd.uniform(0.55, 0.95), z1 - z)
        if z1 - (z + dz) < 0.3:
            dz = z1 - z
        x = x0 - rnd.uniform(0, 0.6)
        while x < x1 - 0.05:
            dx = rnd.uniform(0.6, 1.3)
            a, b = max(x, x0), min(x + dx, x1)
            x += dx
            if b - a < 0.15:
                continue
            cx, cz = (a + b) * 0.5, z + dz * 0.5
            top = rnd.uniform(*y_top)
            miss = missing
            for px, pz, pr in sunk:
                dd = math.hypot(cx - px, cz - pz)
                if dd < pr:
                    top -= 0.05 * (1 - dd / pr) + 0.012
                    miss += 0.12 * (1 - dd / pr)
            if rnd.random() < miss:
                continue
            gap = rnd.uniform(0.012, 0.03)
            s = stone(b - a - gap, 0.12, dz - gap, seed=rnd.randint(0, 1 << 30), wear=0.03, chips=rnd.randint(0, 3), step=0.45,
                      band=(0.035,), bottom=False, rough=0.01)
            s.paint(stone_col(rnd, 1.0, (0.78, 0.8, 0.8)))
            place(m, s, (cx, top - 0.06, cz), 0.0, (rnd.uniform(-0.012, 0.012), rnd.uniform(-0.02, 0.02), rnd.uniform(-0.012, 0.012)))
        z += dz
    return m

def floor():
    rnd = random.Random(21)
    parts = []
    chunk = 8.0
    x0, x1, z0, z1 = -0.6, 32.6, -0.6, 32.6
    px0, px1, pz0, pz1 = POOL
    cz = z0
    while cz < z1 - 0.01:
        cx = x0
        while cx < x1 - 0.01:
            m = Mesh()
            ax, bx, az, bz = cx, min(cx + chunk, x1), cz, min(cz + chunk, z1)
            # Court tiles, leaving the pool out; pool floor sits lower.
            for (a, b, c, d, low) in _split(ax, bx, az, bz, POOL):
                if low:
                    m.merge(floor_tiles(a, b, c, d, rnd, (-0.16, -0.12), missing=0.08))
                else:
                    m.merge(floor_tiles(a, b, c, d, rnd, sunk=PUDDLES))
            parts.append(("floor_%d_%d" % (int(cx), int(cz)), m, None))
            cx += chunk
        cz += chunk
    # Mud and gravel under the flags, seen through gaps and missing stones.
    bed = Mesh()
    bed.grid(66, 66, lambda i, j: (x0 + (x1 - x0) * i / 66, -0.07 + 0.03 * fbm(i * 0.4, 0, j * 0.4, 3, 9) - (0.12 if POOL[0] < x0 + (x1 - x0) * i / 66 < POOL[1] and POOL[2] < z0 + (z1 - z0) * j / 66 < POOL[3] else 0), z0 + (z1 - z0) * j / 66), flip=True)
    bed.paint((0.2, 0.2, 0.18))
    parts.append(("dark_floorbed", bed, None))
    return parts

def _split(ax, bx, az, bz, pool):
    """Cut a rectangle into pieces inside and outside the pool."""
    px0, px1, pz0, pz1 = pool
    xs = sorted(set([ax, bx] + [v for v in (px0, px1) if ax < v < bx]))
    zs = sorted(set([az, bz] + [v for v in (pz0, pz1) if az < v < bz]))
    out = []
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            mx, mz = (xs[i] + xs[i + 1]) * 0.5, (zs[j] + zs[j + 1]) * 0.5
            out.append((xs[i], xs[i + 1], zs[j], zs[j + 1], px0 < mx < px1 and pz0 < mz < pz1))
    return out

# --- chamber roof ---------------------------------------------------------------------------------

def roof():
    """Roof for a 6 x 10 m side chamber, centred on x/z, underside at y 0: beams, slabs and a cornice."""
    rnd = random.Random(40)
    S = Mesh()
    hx, hz = 3.3, 5.3
    for k in range(7):
        z = -hz + 0.4 + k * (2 * hz - 0.8) / 6
        b = stone(2 * hx, 0.34, 0.4, seed=rnd.randint(0, 1 << 30), wear=0.05, step=0.4)
        b.paint(stone_col(rnd, 3))
        place(S, b, (0, 0.17, z), 0, (rnd.uniform(-0.01, 0.01), 0, rnd.uniform(-0.006, 0.006)))
    z = -hz
    while z < hz - 0.05:
        dz = min(rnd.uniform(0.7, 1.2), hz - z)
        x = -hx
        while x < hx - 0.05:
            dx = min(rnd.uniform(0.9, 1.8), hx - x)
            if not (x > hx - 2.2 and z > hz - 2.0 and rnd.random() < 0.7):
                s = stone(dx - 0.03, 0.22, dz - 0.03, seed=rnd.randint(0, 1 << 30), wear=0.04, step=0.45)
                s.paint(stone_col(rnd, 4))
                place(S, s, (x + dx * 0.5, 0.34 + 0.11 + rnd.uniform(0, 0.03), z + dz * 0.5), 0, (rnd.uniform(-0.02, 0.02), 0, rnd.uniform(-0.02, 0.02)))
            x += dx
        z += dz
    D = Mesh()
    for (length_, yaw, off) in ((2 * hx + 0.5, 0.0, hz), (2 * hx + 0.5, math.pi, hz), (2 * hz + 0.5, math.pi * 0.5, hx), (2 * hz + 0.5, -math.pi * 0.5, hx)):
        c = cornice(-length_ * 0.5, length_ * 0.5, -0.05, 0.0, 0.7, rnd)
        D.merge(c, lambda p, yaw=yaw, off=off: rot_y((p[0], p[1], p[2] + off), yaw))
    return [("stone_roof", grime(S, -10), None), ("dark_roof", D, None)]

# --- foliage -----------------------------------------------------------------------------------------

def greens(rnd, dark=False):
    g = rnd.uniform(0.6, 1.0)
    return (0.07 * g + rnd.uniform(0, 0.03), (0.16 if not dark else 0.11) * g + rnd.uniform(0, 0.04), 0.05 * g)

def fern(rnd, fronds=11, size=1.0):
    L = Mesh()
    for f in range(fronds):
        yaw = 2 * math.pi * f / fronds + rnd.uniform(-0.2, 0.2)
        lift = rnd.uniform(0.5, 1.0)
        ln = size * rnd.uniform(0.7, 1.1)
        n = 14
        pts = []
        for i in range(n + 1):
            t = i / n
            pts.append((0, ln * (math.sin(lift) * t - 0.55 * t * t), ln * math.cos(lift) * t))
        col = greens(rnd)
        stem = tube(pts, 0.008 * size, 4, 0.4).paint((col[0] * 0.7, col[1] * 0.7, col[2] * 0.7))
        frond = Mesh()
        frond.merge(stem)
        for i in range(1, n):
            t = i / n
            p = pts[i]
            ll = ln * 0.22 * math.sin(math.pi * min(1, t * 1.1)) + 0.02
            for side in (-1, 1):
                lf = leaf(ll, ll * 0.32, 0.2, 0.3, 3, greens(rnd))
                frond.merge(lf, lambda q, side=side, p=p: add(rot_y(rot_x(q, -0.2), side * 1.25), p))
        L.merge(frond, lambda q, yaw=yaw: rot_y(q, yaw))
    return L

def ivy_curtain(rnd, width=2.4, drop=3.0, strands=12):
    """Ivy hanging from a ledge along x at y 0, falling towards -y, hugging z ~ 0."""
    L, B = Mesh(), Mesh()
    for s in range(strands):
        x = rnd.uniform(-width * 0.5, width * 0.5)
        ln = drop * rnd.uniform(0.35, 1.0)
        pts = []
        n = int(ln / 0.12) + 2
        for i in range(n):
            t = i / (n - 1)
            pts.append((x + 0.15 * math.sin(t * 5 + s), -ln * t, 0.05 + 0.08 * math.sin(t * 3 + s * 1.7)))
        B.merge(tube(pts, 0.008, 4, 0.5))
        for i in range(1, n):
            for _ in range(2):
                p = pts[i]
                sz = rnd.uniform(0.06, 0.12) * (1.2 - 0.5 * i / n)
                lf = leaf(sz, sz * 1.1, 0.25, 0.5, 3, greens(rnd, True))
                yaw = rnd.uniform(-1.2, 1.2)
                L.merge(lf, lambda q, p=p, yaw=yaw: add(rot_y(rot_x(q, rnd.uniform(-1.4, -0.6)), yaw), p))
    # A mat of leaves along the ledge itself.
    for _ in range(int(width * 40)):
        p = (rnd.uniform(-width * 0.55, width * 0.55), rnd.uniform(-0.25, 0.05), rnd.uniform(-0.05, 0.25))
        sz = rnd.uniform(0.07, 0.13)
        lf = leaf(sz, sz * 1.1, 0.25, 0.4, 3, greens(rnd, True))
        yaw = rnd.uniform(0, 6.28)
        L.merge(lf, lambda q, p=p, yaw=yaw: add(rot_y(rot_x(q, rnd.uniform(-1.2, 0.3)), yaw), p))
    B.paint((0.12, 0.09, 0.06))
    return L, B

def bush(rnd, size=1.0):
    L, B = Mesh(), Mesh()
    for k in range(9):
        yaw = rnd.uniform(0, 6.28)
        lean = rnd.uniform(0.2, 0.8)
        ln = size * rnd.uniform(0.5, 0.9)
        pts = [(0, 0, 0)]
        for i in range(1, 6):
            t = i / 5
            pts.append(rot_y((0, ln * t, ln * lean * t * t), yaw))
        B.merge(tube(pts, 0.015 * size, 5, 0.3))
        for i in range(2, 6):
            for _ in range(5):
                p = pts[i]
                sz = size * rnd.uniform(0.12, 0.22)
                lf = leaf(sz, sz * 0.5, 0.3, 0.35, 4, greens(rnd))
                a = rnd.uniform(0, 6.28)
                L.merge(lf, lambda q, p=p, a=a: add(rot_y(rot_x(q, rnd.uniform(-0.8, 0.4)), a), p))
    B.paint((0.14, 0.1, 0.07))
    return L, B

def grass(rnd, blades=40, h=0.4):
    L = Mesh()
    for _ in range(blades):
        p = (rnd.uniform(-0.15, 0.15), 0, rnd.uniform(-0.15, 0.15))
        lf = leaf(h * rnd.uniform(0.5, 1.2), 0.025, 0.1, rnd.uniform(0.2, 0.8), 4, greens(rnd))
        a = rnd.uniform(0, 6.28)
        L.merge(lf, lambda q, p=p, a=a: add(rot_y(rot_x(q, -1.2 + rnd.uniform(-0.2, 0.3)), a), p))
    return L

def moss(rnd, w=1.2, d=0.8):
    """A low cushion of tiny leaves, to drape on ledges and stones."""
    L = Mesh()
    for _ in range(int(w * d * 260)):
        p = (rnd.uniform(-w * 0.5, w * 0.5), 0, rnd.uniform(-d * 0.5, d * 0.5))
        sz = rnd.uniform(0.03, 0.06)
        lf = leaf(sz, sz * 0.8, 0.3, 0.2, 2, greens(rnd, True))
        a = rnd.uniform(0, 6.28)
        L.merge(lf, lambda q, p=p, a=a: add(rot_y(rot_x(q, rnd.uniform(-0.6, 0.2)), a), p))
    return L

def plants():
    rnd = random.Random(50)
    parts = [("leaf_fern_a", fern(rnd, 11, 0.9), None), ("leaf_fern_b", fern(rnd, 8, 0.6), None)]
    for name, (w, d, n) in (("a", (2.4, 3.0, 12)), ("b", (1.4, 2.0, 7))):
        L, B = ivy_curtain(rnd, w, d, n)
        parts += [("leaf_ivy_" + name, L, None), ("bark_ivy_" + name, B, None)]
    L, B = bush(rnd, 1.0)
    parts += [("leaf_bush", L, None), ("bark_bush", B, None), ("leaf_grass", grass(rnd), None), ("leaf_moss", moss(rnd), None)]
    return parts

# --- props: lantern -----------------------------------------------------------------------------------

def props():
    rnd = random.Random(60)
    metal = Mesh()
    cap = lathe([(0.02, 0.36), (0.13, 0.28), (0.15, 0.26), (0.15, 0.24), (0.1, 0.24)], seg=8, cap_bottom=True)
    base = lathe([(0.04, -0.06), (0.12, 0.0), (0.12, 0.02)], seg=8)
    metal.merge(cap).merge(base)
    for k in range(4):
        a = k * math.pi * 0.5 + math.pi * 0.25
        metal.merge(tube([(0.11 * math.cos(a), 0.0, 0.11 * math.sin(a)), (0.11 * math.cos(a), 0.25, 0.11 * math.sin(a))], 0.012, 4))
    metal.merge(tube([(0, 0.36, 0), (0, 0.48, 0), (-0.2, 0.52, 0), (-0.38, 0.52, 0)], 0.018, 5))
    metal.paint((0.08, 0.07, 0.06))
    glass = lathe([(0.06, 0.02), (0.09, 0.08), (0.09, 0.2), (0.05, 0.25)], seg=10)
    glass.paint((1, 1, 1))
    return [("metal_lantern", metal, None), ("glow_lantern", glass, None)]

# --- dropship ----------------------------------------------------------------------------------------

def dropship():
    """A droid dropship: lofted armoured hull, swept wings, engine pods, red sensor lights. Nose to +z."""
    H = Mesh()
    sections = []  # z, half width, half height, belly drop
    for z, w, h in ((-2.8, 0.7, 0.35), (-2.4, 1.0, 0.55), (-1.4, 1.2, 0.7), (0.0, 1.2, 0.75), (1.2, 1.0, 0.65), (2.2, 0.75, 0.5), (3.0, 0.45, 0.32), (3.5, 0.15, 0.12)):
        sections.append((z, w, h))
    n = 20
    rings = []
    for z, w, h in sections:
        ring = []
        for k in range(n):
            a = 2 * math.pi * k / n
            c, s = math.cos(a), math.sin(a)
            # Superellipse: flat-sided armoured cross-section.
            x = w * math.copysign(abs(c) ** 0.55, c)
            y = h * math.copysign(abs(s) ** 0.7, s) - (0.15 * h if s < 0 else 0)
            ring.append(H.add((x, y, z)))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for k in range(n):
            k2 = (k + 1) % n
            H.quad(rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k2])
    for ring, rev in ((rings[0], True), (rings[-1], False)):
        c = H.add((0, 0, sections[0][0] if rev else sections[-1][0]))
        for k in range(n):
            if rev:
                H.tri(c, ring[k], ring[(k + 1) % n])
            else:
                H.tri(c, ring[(k + 1) % n], ring[k])
    H.outward()
    # Swept, slightly drooped wings with thickness.
    for side in (-1, 1):
        root_z = (-1.6, 0.6)
        tip_z = (-2.4, -1.4)
        wing = Mesh()
        prof = [(0, 0.0), (0.4, 0.06), (1.0, 0.04), (1.0, -0.02), (0.4, -0.04), (0.0, 0.0)]
        rows = []
        for t in (0.0, 1.0):
            span = 0.9 + t * 3.0
            z0, z1 = root_z[0] + (tip_z[0] - root_z[0]) * t, root_z[1] + (tip_z[1] - root_z[1]) * t
            row = []
            for u, yy in prof[:-1]:
                zz = z1 + (z0 - z1) * u
                row.append(wing.add((side * span, 0.05 - t * 0.35 + yy * (1 - 0.6 * t), zz)))
            rows.append(row)
        m_ = len(rows[0])
        for k in range(m_):
            k2 = (k + 1) % m_
            wing.quad(rows[0][k], rows[0][k2], rows[1][k2], rows[1][k])
        wing.quad(rows[1][0], rows[1][1], rows[1][2], rows[1][3]) if False else None
        for row, rev in ((rows[0], False), (rows[1], True)):
            for k in range(1, m_ - 1):
                if rev:
                    wing.tri(row[0], row[k + 1], row[k])
                else:
                    wing.tri(row[0], row[k], row[k + 1])
        wing.outward()
        H.merge(wing)
        # Engine pod at the wing tip and a tail fin.
        pod = lathe([(0.0, -1.0), (0.3, -0.9), (0.42, -0.5), (0.45, 0.5), (0.38, 0.8), (0.3, 0.9)], seg=16, cap_top=True, cap_bottom=False)
        H.merge(pod, lambda p, side=side: (side * 3.9 + p[0], -0.3 + p[2], -1.9 - p[1]))
        fin = stone(0.08, 0.9, 1.0, seed=side + 5, wear=0.0, chips=0, step=1, band=())
        H.merge(fin, lambda p, side=side: rot_z((p[0], p[1], p[2]), side * 0.5) if False else (side * 0.7 + p[0] + side * p[1] * 0.5, 0.8 + p[1], -2.2 + p[2] - p[1] * 0.4))
    H.paint((0.13, 0.15, 0.18))
    # Armour seams: darker ventral plates.
    H.c = [(0.08, 0.09, 0.11) if p[1] < -0.3 else c for p, c in zip(H.v, H.c)]
    G = Mesh()
    for side in (-1, 1):
        ex = lathe([(0.0, 0.0), (0.33, 0.0), (0.33, 0.05)], seg=16)
        G.merge(ex, lambda p, side=side: (side * 3.9 + p[0], -0.3 + p[2], -2.92 - p[1]))
    G.paint((1, 1, 1))
    R = Mesh()
    for x, z in ((-0.5, 3.0), (0.5, 3.0), (-0.25, 3.3), (0.25, 3.3), (-3.9, -0.95), (3.9, -0.95)):
        eye = lathe([(0.0, -0.06), (0.06, -0.04), (0.07, 0.0), (0.06, 0.04), (0.0, 0.06)], seg=8)
        R.merge(eye, lambda p, x=x, z=z: (x + p[0], 0.05 + p[1] * 0.6, z + p[2]))
    R.paint((1, 1, 1))
    return [("hull_ship", H, None), ("glow_engine", G, None), ("red_ship", R, None)]

PARTS = {"facade": facade, "columns": columns, "blocks": blocks, "walls": walls, "floor": floor, "roof": roof,
         "plants": plants, "props": props, "dropship": dropship}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    want = sys.argv[1:] or list(PARTS)
    for name in want:
        t = time.time()
        parts = PARTS[name]()
        tris = write_glb(os.path.join(OUT, name + ".glb"), parts, angle=75.0 if name in ("plants",) else 50.0)
        print("%-9s %7d tris  %5.1fs  %s" % (name, tris, time.time() - t, ", ".join(p[0] for p in parts)[:120]))
