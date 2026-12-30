"""Ruin toolkit on top of meshlib: fitted irregular stones (2D Voronoi masonry with broken tops),
fractured rubble chunks, eroded columns and broken pedestals. Standard library only."""
import math, random
from meshlib import Mesh, fbm, noise, add, sub, mul, dot, cross, norm, length, rot_x, rot_y, rot_z, lathe

# --- 2D ------------------------------------------------------------------------------------------

def clip_half(poly, p, n):
    """Keep the part of a 2D polygon where dot(x - p, n) <= 0."""
    out = []
    k = len(poly)
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        da = (a[0] - p[0]) * n[0] + (a[1] - p[1]) * n[1]
        db = (b[0] - p[0]) * n[0] + (b[1] - p[1]) * n[1]
        if da <= 0:
            out.append(a)
        if (da <= 0) != (db <= 0):
            t = da / (da - db)
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    return out

def voronoi(points, x0, y0, x1, y1, reach):
    """Voronoi cells of 2D points inside a rectangle. `reach` must exceed the largest cell."""
    grid = {}
    for i, (x, y) in enumerate(points):
        grid.setdefault((int(math.floor(x / reach)), int(math.floor(y / reach))), []).append(i)
    cells = []
    for i, (x, y) in enumerate(points):
        poly = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        gx, gy = int(math.floor(x / reach)), int(math.floor(y / reach))
        near = []
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                near.extend(j for j in grid.get((gx + dx, gy + dy), ()) if j != i)
        near.sort(key=lambda j: (points[j][0] - x) ** 2 + (points[j][1] - y) ** 2)
        for j in near:
            qx, qy = points[j]
            d2 = (qx - x) ** 2 + (qy - y) ** 2
            if d2 > 4 * max((px - x) ** 2 + (py - y) ** 2 for px, py in poly):
                break
            poly = clip_half(poly, ((x + qx) * 0.5, (y + qy) * 0.5), (qx - x, qy - y))
            if len(poly) < 3:
                break
        cells.append(poly)
    return cells

def centroid2(poly):
    a = cx = cy = 0.0
    k = len(poly)
    for i in range(k):
        x0, y0 = poly[i]
        x1, y1 = poly[(i + 1) % k]
        c = x0 * y1 - x1 * y0
        a += c
        cx += (x0 + x1) * c
        cy += (y0 + y1) * c
    if abs(a) < 1e-9:
        return (sum(p[0] for p in poly) / k, sum(p[1] for p in poly) / k), 0.0
    return (cx / (3 * a), cy / (3 * a)), a * 0.5

def interp(ctrl, x):
    """Piecewise linear through [(x, y), ...]."""
    if x <= ctrl[0][0]:
        return ctrl[0][1]
    for (xa, ya), (xb, yb) in zip(ctrl, ctrl[1:]):
        if x <= xb:
            return ya + (yb - ya) * (x - xa) / max(1e-9, xb - xa)
    return ctrl[-1][1]

# --- colour --------------------------------------------------------------------------------------

def rock_col(rnd, base=(0.86, 0.88, 0.86)):
    k = rnd.uniform(0.7, 1.12)
    warm = rnd.uniform(-0.05, 0.06)
    return (base[0] * k * (1 + warm), base[1] * k, base[2] * k * (1 - warm * 0.7))

def weather(m, ground=0.0, moss=0.5, wet=1.6, seed=0):
    """Vertex colours: darker and wetter near the ground, moss on faces that look up, streaks."""
    up = [0.0] * len(m.v)
    cnt = [0] * len(m.v)
    for a, b, c in m.f:
        n = norm(cross(sub(m.v[b], m.v[a]), sub(m.v[c], m.v[a])))
        for i in (a, b, c):
            up[i] += n[1]
            cnt[i] += 1
    out = []
    for i, (p, col) in enumerate(zip(m.v, m.c)):
        h = p[1] - ground
        u = up[i] / max(1, cnt[i])
        d = 0.62 + 0.38 * min(1.0, max(0.0, h / wet))
        streak = 0.84 + 0.16 * noise(p[0] * 2.7, p[1] * 0.3, p[2] * 2.7, 77 + seed)
        g = d * streak
        mz = moss * max(0.0, u - 0.35) * 1.6 * fbm(p[0] * 1.7, p[1] * 1.7, p[2] * 1.7, 2, 5 + seed)
        mz += moss * 0.6 * max(0.0, 0.5 - h) * fbm(p[0] * 2.3, p[1] * 3, p[2] * 2.3, 2, 9 + seed)
        mz = min(0.85, mz)
        r, gg, b = col[0] * g, col[1] * g, col[2] * g
        out.append((r * (1 - mz) + 0.13 * mz, gg * (1 - mz) + 0.2 * mz, b * (1 - mz) + 0.08 * mz))
    m.c = out
    return m

# --- stones ----------------------------------------------------------------------------------------

def stone_prism(poly, zf, zb, rnd, bevel=0.06, bulge=0.014, chip=0.35, rough=0.016, col=None):
    """A stone whose face is the 2D polygon (x, y), running from depth zb to zf (zf > zb):
    bevelled, pillowed, chipped and rough on both faces. Returns a closed Mesh."""
    m = Mesh()
    m.colour = col or rock_col(rnd)
    (cx, cy), _ = centroid2(poly)
    pts = []
    k = len(poly)
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        pts.append(a)
        el = math.hypot(b[0] - a[0], b[1] - a[1])
        if el > 0.14:
            t = rnd.uniform(0.35, 0.65)
            mx, my = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            ins = rnd.uniform(0.0, 0.025)
            dx, dy = cx - mx, cy - my
            dl = math.hypot(dx, dy) or 1.0
            pts.append((mx + dx / dl * ins, my + dy / dl * ins))
    n = len(pts)

    def toward(p, d):
        dx, dy = cx - p[0], cy - p[1]
        dl = math.hypot(dx, dy) or 1.0
        d = min(d, dl * 0.45)
        return (p[0] + dx / dl * d, p[1] + dy / dl * d)

    rad = sum(math.hypot(p[0] - cx, p[1] - cy) for p in pts) / n
    bev = min(bevel, rad * 0.3)
    depth = zf - zb
    seed = rnd.randint(0, 1 << 20)
    chips = set(rnd.sample(range(n), min(n, int(chip * n + rnd.random()))))

    def ring(side):
        z_face = zf if side > 0 else zb
        o, i_, mid = [], [], []
        for j, p in enumerate(pts):
            cut = rnd.uniform(0.03, 0.09) if j in chips else 0.0
            q = toward(p, cut * 0.8)
            o.append((q[0], q[1], z_face - side * (bev * 0.9 + cut * 0.9)))
            qi = toward(p, bev + cut)
            i_.append((qi[0], qi[1], z_face - side * cut * 0.4))
            qm = (cx + (p[0] - cx) * 0.5, cy + (p[1] - cy) * 0.5)
            mid.append((qm[0], qm[1], z_face + side * bulge * 0.7))
        return o, i_, mid, (cx, cy, z_face + side * bulge)

    def disp(p, side):
        # Rough faces: displacement along depth, a little sideways.
        f = fbm(p[0] * 4.0, p[1] * 4.0, side * 3.0, 3, seed)
        g = fbm(p[0] * 11.0, p[1] * 11.0, side * 5.0, 2, seed + 3)
        return (p[0], p[1], p[2] + side * (rough * (f - 0.5) * 2.4 + rough * 0.5 * (g - 0.5)))

    rings = {}
    for side in (1, -1):
        o, i_, mid, c = ring(side)
        o = [disp(p, side) for p in o]
        i_ = [disp(p, side) for p in i_]
        mid = [disp(p, side) for p in mid]
        c = disp(c, side)
        ids = ([m.add(p) for p in o], [m.add(p) for p in i_], [m.add(p) for p in mid], m.add(c))
        rings[side] = ids
    for side in (1, -1):
        O, I, M, C = rings[side]
        for j in range(n):
            j2 = (j + 1) % n
            if side > 0:
                m.tri(C, M[j], M[j2])
                m.quad(M[j], I[j], I[j2], M[j2])
                m.quad(I[j], O[j], O[j2], I[j2])
            else:
                m.tri(C, M[j2], M[j])
                m.quad(M[j2], I[j2], I[j], M[j])
                m.quad(I[j2], O[j2], O[j], I[j])
    Of, Ob = rings[1][0], rings[-1][0]
    for j in range(n):
        j2 = (j + 1) % n
        m.quad(Of[j], Ob[j], Ob[j2], Of[j2])
    if _signed_area(pts) < 0:
        m.flip()
    return m

def _signed_area(pts):
    return sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts))) * 0.5

# --- fractured chunks --------------------------------------------------------------------------------

def _newell(f):
    nx = ny = nz = 0.0
    k = len(f)
    for i in range(k):
        a, b = f[i], f[(i + 1) % k]
        nx += (a[1] - b[1]) * (a[2] + b[2])
        ny += (a[2] - b[2]) * (a[0] + b[0])
        nz += (a[0] - b[0]) * (a[1] + b[1])
    return (nx, ny, nz)

def _clip_hull(faces, n, d):
    out, cap = [], []
    for f in faces:
        nf = []
        k = len(f)
        for i in range(k):
            a, b = f[i], f[(i + 1) % k]
            da, db = dot(a, n) - d, dot(b, n) - d
            if da <= 0:
                nf.append(a)
            if (da <= 0) != (db <= 0):
                t = da / (da - db)
                p = add(a, mul(sub(b, a), t))
                nf.append(p)
                cap.append(p)
        if len(nf) >= 3:
            out.append(nf)
    uniq = []
    for p in cap:
        if all(length(sub(p, q)) > 1e-6 for q in uniq):
            uniq.append(p)
    if len(uniq) >= 3:
        c = (sum(p[0] for p in uniq) / len(uniq), sum(p[1] for p in uniq) / len(uniq), sum(p[2] for p in uniq) / len(uniq))
        u = norm(cross(n, (0, 1, 0) if abs(n[1]) < 0.9 else (1, 0, 0)))
        w = cross(n, u)
        uniq.sort(key=lambda p: math.atan2(dot(sub(p, c), w), dot(sub(p, c), u)))
        out.append(uniq)
    return out

def chunk(sx, sy, sz, rnd, cuts=7, depth=(0.08, 0.32), rough=0.02, col=None, flat_bottom=False):
    """A broken stone: a box cut by random fracture planes, faces gently warped. Centred on the origin."""
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    V = [(-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz), (-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz)]
    faces = [[V[i] for i in f] for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5))]
    for _ in range(cuts):
        while True:
            n = (rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1))
            if length(n) > 0.1:
                break
        n = norm(n)
        if flat_bottom and n[1] < -0.3:
            n = (n[0], -n[1], n[2])
        pts = [p for f in faces for p in f]
        smax = max(dot(p, n) for p in pts)
        smin = min(dot(p, n) for p in pts)
        d = smax - (smax - smin) * rnd.uniform(*depth)
        nf = _clip_hull(faces, n, d)
        if len(nf) >= 4:
            faces = nf
    m = Mesh()
    m.colour = col or rock_col(rnd)
    seed = rnd.randint(0, 1 << 20)
    body = [p for f in faces for p in f]
    bc = (sum(p[0] for p in body) / len(body), sum(p[1] for p in body) / len(body), sum(p[2] for p in body) / len(body))
    size = max(sx, sy, sz)

    def warp(p):
        f = (fbm(p[0] * 3 / size + 1, p[1] * 3 / size, p[2] * 3 / size, 2, seed) - 0.5) * 2
        return add(p, mul(norm(sub(p, bc)), f * rough * size))

    for f in faces:
        nrm = _newell(f)
        fc = (sum(p[0] for p in f) / len(f), sum(p[1] for p in f) / len(f), sum(p[2] for p in f) / len(f))
        if dot(nrm, sub(fc, bc)) < 0:
            f = list(reversed(f))
            nrm = mul(nrm, -1)
        nn = norm(nrm)
        # A soft bulge in the middle of each fracture face.
        c = add(fc, mul(nn, rnd.uniform(0.0, 0.03) * size))
        ci = m.add(warp(c))
        ids = [m.add(warp(p)) for p in f]
        k = len(ids)
        for i in range(k):
            m.tri(ci, ids[i], ids[(i + 1) % k])
    return m

# --- walls -----------------------------------------------------------------------------------------

def course_points(x0, x1, y0, y1, rnd, size, long=(1.1, 2.6), tall=(0.5, 0.85)):
    """Seed points laid in rough courses: each course its own height, stones of mixed length."""
    pts = []
    y = y0 - size * rnd.uniform(0.1, 0.5)
    while y < y1 + size:
        h = size * rnd.uniform(*tall)
        x = x0 - rnd.uniform(0, size)
        while x < x1 + size:
            w = size * rnd.uniform(*long) * (2.0 if rnd.random() < 0.06 else 1.0)
            pts.append((x + w * 0.5 + rnd.uniform(-0.1, 0.1) * w, y + h * 0.5 + rnd.uniform(-0.09, 0.09) * h))
            x += w
        y += h
    return pts

def ruin_wall(length_, height, thick, rnd, top, size=0.42, loose=0.35, joint=0.018, lean=0.0, bow=0.0,
              rubble=1.0, col=(0.86, 0.88, 0.86), cols=0.5, holes=(), skin=None):
    """A ruined stone wall along +x from 0 to length_, centred on z = 0, faces +z and -z.
    top: [(x, y), ...] the broken top line (stones whose middle is above it are gone).
    holes: [(x0, x1, y0, y1)] openings. skin: depth of separate face stones (thick walls) or None.
    Returns (mesh, collision boxes [(cx, cy, cz, sx, sy, sz)], planting spots on the broken top)."""
    m = Mesh()
    pts = course_points(-0.2, length_ + 0.2, 0.0, height + 0.5, rnd, size)
    cells = voronoi(pts, 0.0, 0.0, length_, height + 0.6, size * 4.5)
    seed = rnd.randint(0, 9999)

    def top_at(x):
        return interp(top, x) + 0.35 * size * (fbm(x * 0.9, 0, 0, 2, seed) - 0.5) * 2

    kept = []
    for poly in cells:
        if len(poly) < 3:
            continue
        (cx, cy), area = centroid2(poly)
        if area < 0.004:
            continue
        t = top_at(cx)
        if cy > t:
            continue
        if any(h[0] < cx < h[1] and h[2] < cy < h[3] for h in holes):
            continue
        band = (t - cy) / size
        if band < 0.9 and rnd.random() < 0.3:
            continue
        kept.append((poly, cx, cy, band))
    for poly, cx, cy, band in kept:
        shrunk = []
        for p in poly:
            dx, dy = p[0] - cx, p[1] - cy
            dl = math.hypot(dx, dy) or 1.0
            s = max(0.3, 1 - joint / dl)
            shrunk.append((cx + dx * s, cy + dy * s))
        c = rock_col(rnd, col)
        stones = []
        if skin:
            for side in (1, -1):
                d = skin * rnd.uniform(0.85, 1.15)
                zf = thick * 0.5 + rnd.uniform(-0.02, 0.035)
                st = stone_prism(shrunk, zf, zf - d, rnd, col=rock_col(rnd, col))
                if side < 0:
                    st = st.transformed(lambda p: (p[0], p[1], -p[2])).flip()
                stones.append(st)
        else:
            out_f = rnd.uniform(-0.02, 0.035) - (0.08 if rnd.random() < 0.06 else 0.0)
            out_b = rnd.uniform(-0.02, 0.035)
            stones.append(stone_prism(shrunk, thick * 0.5 + out_f, -thick * 0.5 - out_b, rnd, col=c))
        # Stones near the broken top have shifted and tilted.
        if band < 1.6:
            k = loose * (1.6 - band) / 1.6
            ax, ay, az = rnd.uniform(-0.08, 0.08) * k, rnd.uniform(-0.14, 0.14) * k, rnd.uniform(-0.1, 0.1) * k
            off = (rnd.uniform(-0.05, 0.05) * k, 0.0, rnd.uniform(-0.12, 0.12) * k)
            stones = [s.transformed(lambda p, ax=ax, ay=ay, az=az, off=off: add(add(rot_y(rot_z(rot_x(sub(p, (cx, cy, 0)), ax), az), ay), (cx, cy, 0)), off)) for s in stones]
        for s in stones:
            m.merge(s)
        # Dark core behind the joints.
        core = Mesh()
        core.colour = (0.08, 0.08, 0.075)
        cid = core.add((cx, cy, 0.0))
        ring = [core.add((p[0], p[1], 0.0)) for p in poly]
        for i in range(len(ring)):
            core.tri(cid, ring[i], ring[(i + 1) % len(ring)])
            core.tri(cid, ring[(i + 1) % len(ring)], ring[i])
        if skin:
            # Rubble fill between the face stones, seen from above where the wall has broken.
            pass
        m.merge(core)
    # Lean and bow the whole wall a little.
    if lean or bow:
        m = m.transformed(lambda p: (p[0], p[1], p[2] + lean * p[1] + bow * math.sin(math.pi * p[0] / length_) * min(1.0, p[1] / 2.0)))
    # Collision: the stones' upper outline in 0.5 m strips.
    heights = []
    for i in range(int(length_ / 0.1) + 1):
        x = i * 0.1
        best = 0.0
        for poly, cx, cy, band in kept:
            if min(p[0] for p in poly) <= x <= max(p[0] for p in poly):
                best = max(best, max(p[1] for p in poly) if band > 0.4 else cy)
        heights.append(best)
    boxes = []
    strips = max(1, int(round(length_ / 0.5)))
    for s in range(strips):
        a, b = length_ * s / strips, length_ * (s + 1) / strips
        hs = [heights[i] for i in range(len(heights)) if a <= i * 0.1 <= b]
        h = sorted(hs)[len(hs) // 2] if hs else 0.0
        if h > 0.15:
            boxes.append(((a + b) * 0.5, h * 0.5, 0.0, b - a, h, thick + 0.06))
    tops = []
    for poly, cx, cy, band in kept:
        if band < 0.7 and rnd.random() < 0.7:
            tops.append((cx, max(p[1] for p in poly) - 0.03, rnd.uniform(-thick * 0.3, thick * 0.3)))
    if rubble:
        m.merge(rubble_strip(length_, thick, rnd, top_at, size, rubble, col))
    return weather(m, 0.0, cols, seed=seed), boxes, tops

def rubble_strip(length_, thick, rnd, top_at, size, amount, col):
    """Fallen stones and grit along both feet of a wall, heaped where the wall came down."""
    m = Mesh()
    n = int(length_ * 5 * amount)
    for _ in range(n):
        x = rnd.uniform(-0.3, length_ + 0.3)
        lost = max(0.0, 3.0 - top_at(min(max(x, 0), length_))) / 3.0
        if rnd.random() > 0.35 + 0.65 * lost:
            continue
        side = rnd.choice((-1, 1))
        z = side * (thick * 0.5 + abs(rnd.gauss(0, 0.35)) + 0.05)
        s = size * rnd.uniform(0.18, 0.75) * (0.6 + 0.6 * lost)
        c = chunk(s * rnd.uniform(0.8, 1.6), s * rnd.uniform(0.4, 0.8), s * rnd.uniform(0.7, 1.3), rnd, cuts=rnd.randint(4, 8), col=rock_col(rnd, col))
        y = s * 0.2
        c = c.transformed(lambda p, a=rnd.uniform(0, 6.3), t=(rnd.uniform(-0.4, 0.4), rnd.uniform(-0.4, 0.4)): add(rot_y(rot_z(rot_x(p, t[0]), t[1]), a), (x, y, z)))
        m.merge(c)
    return m

# --- columns and pedestals -----------------------------------------------------------------------------

def spall(m, cx, cz, r, seed, amount=0.12, ymin=0.0, ymax=99.0):
    """Knock chunks out of a round surface: vertices pulled in where a noise field runs high."""
    out = []
    for p in m.v:
        dx, dz = p[0] - cx, p[2] - cz
        rr = math.hypot(dx, dz)
        if rr < 1e-6 or not (ymin <= p[1] <= ymax):
            out.append(p)
            continue
        a = math.atan2(dz, dx)
        s = fbm(math.cos(a) * 1.6 + 7, p[1] * 1.1, math.sin(a) * 1.6, 3, seed)
        cut = max(0.0, s - 0.56) * amount / 0.44 * 2.2
        cut += 0.012 * (fbm(math.cos(a) * 9, p[1] * 9, math.sin(a) * 9, 2, seed + 1) - 0.5)
        k = max(0.4, (rr - cut) / rr)
        out.append((cx + dx * k, p[1], cz + dz * k))
    m.v = out
    return m

def ruin_column(h, rnd, full=False, r=0.38, flutes=16, lean=0.0):
    """A fluted column: drums, eroded flutes, spalled chunks, a broken top (or a worn capital),
    on a cracked moulded base and a chipped plinth."""
    seed = rnd.randint(0, 9999)
    m = Mesh()
    # Plinth: a heavy chipped slab, one corner broken off.
    pl = chunk(1.2, 0.34, 1.2, rnd, cuts=3, depth=(0.03, 0.12), rough=0.015, col=rock_col(rnd), flat_bottom=True)
    m.merge(pl, lambda p: (p[0], p[1] + 0.17, p[2]))
    # Base moulding: torus and scotia, eroded.
    base = lathe([(r * 1.32, 0.34), (r * 1.36, 0.42), (r * 1.3, 0.5), (r * 1.14, 0.54), (r * 1.18, 0.6), (r * 1.06, 0.66)], seg=40, wobble=0.04, seed=seed, cap_top=False, cap_bottom=False)
    base.paint(rock_col(rnd))
    m.merge(spall(base, 0, 0, r, seed + 2, 0.08))
    top = h - (0.0 if not full else 0.7)
    prof = []
    y = 0.66
    while y < top - 0.05:
        y2 = min(top, y + 0.85 * rnd.uniform(0.85, 1.1))
        rr0, rr1 = r * (1 - 0.08 * y / 6), r * (1 - 0.08 * y2 / 6)
        prof.append((rr0 - 0.015, y + 0.012))
        rows = max(2, int((y2 - y) / 0.18))
        for i in range(rows + 1):
            t = i / rows
            prof.append((rr0 + (rr1 - rr0) * t, y + 0.03 + (y2 - y - 0.06) * t))
        prof.append((rr1 - 0.015, y2 - 0.012))
        y = y2
    shaft = lathe(prof, seg=64, flutes=flutes, flute_depth=0.045, flute_range=(0.7, top - 0.02), wobble=0.035, seed=seed,
                  break_top=0.0 if full else 0.42, cap_bottom=False, cap_top=True)
    shaft.c = [rock_col(random.Random(int(p[1] / 0.85) + seed), (0.64, 0.66, 0.63)) for p in shaft.v]
    m.merge(spall(shaft, 0, 0, r, seed + 5, 0.11, 0.7, top + 1))
    if full:
        cap = lathe([(r * 0.92, top), (r * 0.98, top + 0.08), (r * 1.25, top + 0.22), (r * 1.45, top + 0.34), (r * 1.5, top + 0.4)], seg=40, wobble=0.05, seed=seed + 7, cap_bottom=False)
        cap.paint(rock_col(rnd))
        m.merge(spall(cap, 0, 0, r, seed + 8, 0.1))
        aba = chunk(1.3, 0.32, 1.3, rnd, cuts=4, depth=(0.03, 0.14), rough=0.015, col=rock_col(rnd))
        m.merge(aba, lambda p: (p[0], p[1] + top + 0.56, p[2]))
    if lean:
        m = m.transformed(lambda p: (p[0] + lean * max(0.0, p[1] - 0.34), p[1], p[2]))
    return weather(m, 0.0, 0.6, seed=seed)

def fallen_drums(rnd, count=3, r=0.37):
    """Column drums lying where they fell, one cracked across."""
    m = Mesh()
    x = -1.6
    for k in range(count):
        ln = rnd.uniform(0.75, 1.05)
        seed = rnd.randint(0, 9999)
        d = lathe([(r - 0.01, 0.0), (r, 0.03), (r, ln * 0.5), (r, ln - 0.03), (r - 0.01, ln)], seg=56, flutes=16, flute_depth=0.045, flute_range=(0.0, ln),
                  wobble=0.04, seed=seed, break_top=0.12 if k == count - 1 else 0.0)
        d.paint(rock_col(rnd))
        d = spall(d, 0, 0, r, seed, 0.1)
        roll = rnd.uniform(0, 6.3)
        yaw = rnd.uniform(-0.25, 0.25)
        d = d.transformed(lambda p, roll=roll: (p[1], r - 0.06 + p[0] * math.sin(roll) + p[2] * math.cos(roll), p[0] * math.cos(roll) - p[2] * math.sin(roll)))
        m.merge(d, lambda p, x=x, yaw=yaw, k=k: add(rot_y(p, yaw), (x, 0, (k - 1) * 0.12)))
        x += ln + rnd.uniform(0.05, 0.3)
    for _ in range(10):
        s = rnd.uniform(0.08, 0.22)
        c = chunk(s * 1.3, s * 0.6, s, rnd, cuts=6)
        m.merge(c, lambda p, q=(rnd.uniform(-1.8, 1.8), s * 0.2, rnd.uniform(-0.7, 0.7)), a=rnd.uniform(0, 6): add(rot_y(p, a), q))
    return weather(m, 0.0, 0.6)

def pedestal(rnd, w=0.75, h=1.0, d=None):
    """A broken pedestal: a chipped foot slab, a cracked die and a cap stone knocked askew."""
    m = Mesh()
    d = d or w
    foot = chunk(w * 1.35, 0.22, d * 1.35, rnd, cuts=7, depth=(0.05, 0.3), rough=0.03, flat_bottom=True)
    m.merge(foot, lambda p: (p[0], p[1] + 0.11, p[2]))
    die_h = h - 0.22 - 0.18
    die = chunk(w, die_h, d, rnd, cuts=8, depth=(0.04, 0.26), rough=0.03)
    tilt = rnd.uniform(-0.05, 0.05)
    m.merge(die, lambda p: add(rot_z(p, tilt), (0, 0.22 + die_h * 0.5, 0)))
    cap = chunk(w * 1.2, 0.2, d * 1.2, rnd, cuts=8, depth=(0.05, 0.32), rough=0.03)
    a, t = rnd.uniform(-0.3, 0.3), (rnd.uniform(-0.07, 0.07), rnd.uniform(-0.07, 0.07))
    m.merge(cap, lambda p: add(rot_y(rot_x(rot_z(p, t[0]), t[1]), a), (rnd.uniform(-0.02, 0.02), h - 0.09, 0)))
    for _ in range(6):
        s = rnd.uniform(0.06, 0.16)
        c = chunk(s * 1.4, s * 0.7, s, rnd, cuts=6)
        ang = rnd.uniform(0, 6.3)
        rr = w * 0.75 + rnd.uniform(0.05, 0.35)
        m.merge(c, lambda p, ang=ang, rr=rr, s=s: add(rot_y(p, ang * 3), (math.cos(ang) * rr, s * 0.25, math.sin(ang) * rr)))
    return weather(m, 0.0, 0.5)

def rubble_heap(rnd, radius=1.2, height=0.5, count=40, col=(0.86, 0.88, 0.86), big=0.45):
    """A mound of broken stones: bigger ones at the bottom, smaller on top."""
    m = Mesh()
    for i in range(count):
        a = rnd.uniform(0, 2 * math.pi)
        d = radius * math.sqrt(rnd.random())
        hh = height * max(0.0, 1 - (d / radius) ** 2)
        s = big * rnd.uniform(0.25, 1.0) * (1.0 - 0.5 * i / count)
        c = chunk(s * rnd.uniform(0.9, 1.6), s * rnd.uniform(0.45, 0.85), s * rnd.uniform(0.7, 1.2), rnd, cuts=rnd.randint(4, 8), col=rock_col(rnd, col))
        y = hh * rnd.uniform(0.5, 1.0) + s * 0.1
        m.merge(c, lambda p, a=a, d=d, y=y, t=(rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), rnd.uniform(0, 6.3)): add(rot_y(rot_z(rot_x(p, t[0]), t[1]), t[2]), (math.cos(a) * d, y, math.sin(a) * d)))
    return weather(m, 0.0, 0.7)
