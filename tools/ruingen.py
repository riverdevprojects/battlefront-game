"""Ruin pieces for the flooded temple: broken walls of fitted irregular stones, eroded columns,
broken pedestals, kerbs and rubble. Writes assets/models/arch/ruins.glb and the collision boxes to
scripts/ruin_shapes.gd. Pure Python 3 standard library: python3 tools/ruingen.py
Every piece is built in its own frame: walls run along +x from 0, centred on z = 0, ground at y = 0."""
import math, os, random, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshlib import Mesh, write_glb, add, rot_y, rot_x, rot_z
from ruinlib import (ruin_wall, ruin_column, fallen_drums, pedestal, rubble_heap, chunk, rock_col, weather,
                     ruin_tower, vault, ruin_cornice, interp, block_heap, stone_prism)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "assets", "models", "arch", "ruins.glb")
SHAPES = os.path.join(ROOT, "scripts", "ruin_shapes.gd")
TOPS = {}  # piece: spots on broken wall tops where moss and weeds grow
GLOWS = []  # lit openings in world space: [x centre, y bottom, width, height, z of the glass]
FRONT = os.path.join(ROOT, "assets", "models", "arch", "front.glb")
UNITS = os.path.join(ROOT, "assets", "models", "arch", "units.glb")

# name: (length, thickness, stone size, top line, lean, bow)
WARM = (0.8, 0.75, 0.66)  # dark mossy warm grey once tinted, like the columns and chambers

WALLS = {
    # name: (length, thickness, top line, breach) -- built coursed masonry, ruined only at the edges.
    # The gate wall left of the start: a stepped broken top, highest at the west, one breach.
    "gate_left": (6.6, 0.9, [(0, 1.6), (0.5, 3.1), (1.6, 3.4), (2.2, 4.1), (3.4, 4.2), (3.8, 3.3), (4.4, 2.0), (4.9, 3.0), (5.6, 2.8), (6.1, 2.1), (6.6, 1.5)]),
    "gate_right": (4.4, 0.9, [(0, 1.2), (0.5, 2.2), (1.4, 2.4), (1.8, 3.0), (2.9, 3.1), (3.3, 2.2), (4.0, 1.8), (4.4, 1.0)]),
    # Low cover in the court.
    "low_a": (2.6, 0.7, [(0, 0.8), (0.6, 1.15), (1.7, 1.25), (2.2, 0.9), (2.6, 0.7)]),
    "low_b": (2.0, 0.7, [(0, 1.0), (0.5, 1.45), (1.4, 1.5), (2.0, 1.0)]),
    "low_c": (2.0, 0.7, [(0, 0.85), (1.0, 1.15), (2.0, 0.8)]),
}

def walls(shapes):
    parts = []
    for i, (name, (ln, th, top)) in enumerate(WALLS.items()):
        rnd = random.Random(100 + i)
        h = max(y for _, y in top)
        m, boxes, tops = ruin_wall(ln, h, th, rnd, top, size=0.4, cols=0.9, col=WARM, loose=0.25)
        parts.append(("ruin_wall_" + name, m, None))
        shapes["wall_" + name] = boxes
        TOPS["wall_" + name] = tops
    return parts

def kerbs():
    """Pool kerbs: a run of low chipped stones, a few missing or knocked askew."""
    parts = []
    for v in range(2):
        rnd = random.Random(200 + v)
        m = Mesh()
        x = -1.6
        while x < 1.55:
            ln = rnd.uniform(0.45, 0.85)
            if rnd.random() < 0.12:
                x += ln
                continue
            h = rnd.uniform(0.14, 0.22)
            c = chunk(min(ln, 1.6 - x) - 0.03, h, rnd.uniform(0.34, 0.42), rnd, cuts=4, depth=(0.03, 0.14), rough=0.025)
            yaw, tilt = rnd.uniform(-0.08, 0.08), rnd.uniform(-0.06, 0.06)
            m.merge(c, lambda p, x=x, ln=ln, h=h, yaw=yaw, tilt=tilt: add(rot_y(rot_x(p, tilt), yaw), (x + ln * 0.5, h * 0.5 - 0.02, rnd.uniform(-0.03, 0.03))))
            x += ln
        # Swap axes: kerbs run along z in the court.
        parts.append(("ruin_kerb_%d" % v, weather(m.transformed(lambda p: (p[2], p[1], p[0])), 0.0, 0.8), None))
    return parts

def columns(shapes):
    parts = []
    specs = [("col_full_a", 5.4, True, 0.0), ("col_full_b", 5.4, True, 0.004), ("col_broken_a", 2.4, False, 0.01),
             ("col_broken_b", 1.9, False, -0.012), ("col_stump", 1.0, False, 0.0)]
    for i, (name, h, full, lean) in enumerate(specs):
        rnd = random.Random(300 + i)
        parts.append(("ruin_" + name, ruin_column(h, rnd, full, lean=lean), None))
    rnd = random.Random(320)
    parts.append(("ruin_col_fallen", fallen_drums(rnd), None))
    return parts

def pedestals():
    parts = []
    for name, w, h, d in (("ped_brazier", 0.62, 1.0, None), ("ped_statue", 1.05, 0.8, None), ("ped_lion", 1.5, 0.9, 1.3)):
        rnd = random.Random(400 + len(parts))
        parts.append(("ruin_" + name, pedestal(rnd, w, h, d), None))
    return parts

def rubble():
    parts = []
    for i, (r, h, n, big) in enumerate(((1.3, 0.55, 46, 0.5), (0.8, 0.35, 26, 0.38), (1.8, 0.4, 55, 0.42), (0.6, 0.2, 14, 0.3))):
        rnd = random.Random(500 + i)
        parts.append(("ruin_rubble_%d" % i, rubble_heap(rnd, r, h, n, big=big), None))
    # Single fallen blocks of a few sizes, for scattering.
    for i in range(6):
        rnd = random.Random(520 + i)
        s = rnd.uniform(0.35, 0.7)
        c = chunk(s * rnd.uniform(1.1, 1.8), s * rnd.uniform(0.6, 0.9), s, rnd, cuts=rnd.randint(5, 9), flat_bottom=True)
        b = c.bounds()
        c = c.transformed(lambda p, y=-b[0][1]: (p[0], p[1] + y - 0.03, p[2]))
        parts.append(("ruin_block_%d" % i, weather(c, 0.0, 0.7), None))
    return parts


# --- the temple front, the court walls and the towers (world space) -------------------------------

def _place(m, origin, yaw=0.0):
    return m.transformed(lambda p: add(rot_y(p, yaw), origin))

def _wall_x(x0, x1, zc, thick, top, rnd, base=0.0, openings=(), glow_z=None, yaw=0.0, **kw):
    """A ruin wall from world x0 to x1 along +x, centred on zc, front to +z. top and openings
    in world x (and world y when base is given). Records lit openings in GLOWS."""
    ln = x1 - x0
    tl = [(x - x0, y - base) for x, y in top]
    ops = [dict(o, x0=o["x0"] - x0, x1=o["x1"] - x0, y0=o["y0"] - base, spring=o["spring"] - base) for o in openings]
    h = max(y for _, y in tl)
    m, boxes, tops = ruin_wall(ln, h, thick, rnd, tl, openings=ops, **kw)
    for o in openings:
        if o.get("glow"):
            top_y = o["spring"] + ((o["x1"] - o["x0"]) * 0.5 if o.get("arch", True) else 0.0)
            GLOWS.append([(o["x0"] + o["x1"]) * 0.5, o["y0"], o["x1"] - o["x0"] + 0.3, top_y - o["y0"] + 0.3, zc - thick * 0.5 + 0.06])
    return _place(m, (x0, base, zc)), [(t[0] + x0, t[1] + base, t[2] + zc) for t in tops]

BIG = dict(course=(0.42, 0.66), long=(0.7, 1.7), col=WARM)

def front():
    rnd = random.Random(700)
    F, M, B = Mesh(), Mesh(), Mesh()
    tops = []
    win = lambda x, y0=1.7, sp=3.1, w=1.0, glow=True: dict(x0=x - w * 0.5, x1=x + w * 0.5, y0=y0, spring=sp, glow=glow)
    # Foreground: the first tier. Left: a tall broken pier at the corner, windows, a slumped run.
    m, t = _wall_x(2.6, 12.0, 3.2, 1.0, [(2.6, 7.4), (3.0, 9.8), (4.4, 10.3), (4.9, 8.2), (5.6, 6.9), (7.4, 6.3), (8.1, 6.3), (11.6, 5.9), (12.0, 6.6)],
                   rnd, openings=[win(6.6), win(9.7)], size=0.44, back=False, rubble=0.9, rubble_side=1, cols=0.9, col=WARM)
    F.merge(m); tops += t
    # Right: high where the guardian head sits, then a breach down to a rubble heap.
    m, t = _wall_x(20.0, 29.4, 3.2, 1.0, [(20.0, 6.7), (21.4, 7.1), (24.4, 6.5), (25.2, 5.2), (26.0, 3.6), (27.0, 2.6), (27.9, 3.4), (28.6, 4.9), (29.4, 5.6)],
                   rnd, openings=[win(22.4), win(25.4)], size=0.44, back=False, rubble=1.4, rubble_side=1, cols=0.9, col=WARM)
    F.merge(m); tops += t
    # The gate pylon: a deep arched portal, its crown broken unevenly.
    m, t = _wall_x(12.0, 20.0, 3.75, 1.2, [(12.0, 7.6), (12.8, 10.2), (14.4, 10.9), (15.4, 10.0), (16.6, 10.5), (17.6, 10.9), (18.4, 9.2), (19.2, 8.0), (20.0, 7.3)],
                   rnd, openings=[dict(x0=13.9, x1=18.1, y0=0.0, spring=3.4, ring=0.62)], size=0.5, back=False, rubble=0.0, cols=0.8, col=WARM, course=(0.4, 0.62), long=(0.6, 1.5))
    F.merge(m); tops += t
    # Tunnel walls and vault behind the portal, the sanctum wall at the back with its lit door.
    for side, x, yaw, z0 in ((-1, 13.9, math.pi * 0.5, 3.15), (1, 18.1, -math.pi * 0.5, 1.5)):
        m, _, _ = ruin_wall(1.65, 3.4, 0.4, rnd, [(0, 3.5), (1.65, 3.5)], size=0.4, rubble=0, back=False, loose=0.0)
        F.merge(_place(m, (x - side * 0.2, 0, z0), yaw))
    F.merge(vault(16.0, 3.4, 2.1, 1.5, 3.15, 0.55, rnd, size=0.46))
    m, _ = _wall_x(13.9, 18.1, 1.25, 0.5, [(13.9, 5.6), (18.1, 5.6)], rnd, openings=[dict(x0=15.0, x1=17.0, y0=0.0, spring=3.0, arch=False)], size=0.4, rubble=0, back=False, loose=0.0)
    F.merge(m)
    # Threshold steps: worn, cracked slabs.
    for i in range(3):
        z = 4.35 + (2 - i) * 0.42 + 0.21
        x = 13.0 - i * 0.3
        while x < 19.0 + i * 0.3 - 0.1:
            ln = min(rnd.uniform(0.7, 1.4), 19.0 + i * 0.3 - x)
            c = chunk(ln - 0.04, 0.12 + i * 0.0, 0.4, rnd, cuts=4, depth=(0.03, 0.14), rough=0.02)
            F.merge(c, lambda p, x=x, ln=ln, z=z: add(rot_y(p, rnd.uniform(-0.03, 0.03)), (x + ln * 0.5, 0.04, z)))
            x += ln
    # Broken cornices and engaged columns on the first tier.
    for x0, x1 in ((4.9, 12.0), (20.0, 25.2)):
        c = ruin_cornice(x1 - x0, rnd, 1.0, keep=0.75)
        F.merge(_place(c, (x0, 5.25, 3.72)))
    for x, h in ((5.3, 5.3), (8.4, 5.3), (11.3, 5.3), (20.7, 5.3), (23.6, 5.3), (27.6, 2.0)):
        col = ruin_column(h, rnd, full=h > 4, r=0.3)
        F.merge(_place(col, (x, 0, 3.62)))
    # Wings stepping forward at both corners: a tall broken tower on the left, a lower one on the right.
    m, t = _wall_x(0.4, 4.8, 4.9, 1.0, [(0.4, 11.2), (1.4, 12.8), (2.6, 12.3), (3.2, 10.6), (4.0, 11.4), (4.8, 9.8)], rnd,
                   openings=[win(2.8, 6.9, 8.3, 0.9), win(2.6, 2.0, 3.4, 0.8)], size=0.5, back=False, rubble=0.8, rubble_side=1, cols=0.9, col=WARM)
    F.merge(m); tops += t
    m, _, t = ruin_wall(2.2, 11.4, 1.0, rnd, [(0, 9.8), (1.0, 10.8), (2.2, 9.4)], size=0.5, back=False, rubble=0.6, rubble_side=1, cols=0.9, col=WARM)
    F.merge(_place(m, (4.3, 0, 5.4), math.pi * 0.5))
    m, t = _wall_x(28.4, 31.6, 4.5, 1.0, [(28.4, 7.6), (29.2, 8.5), (30.3, 7.4), (30.9, 5.8), (31.6, 6.9)], rnd,
                   openings=[win(29.8, 3.2, 4.4, 0.8)], size=0.5, back=False, rubble=0.8, rubble_side=1, cols=0.9, col=WARM)
    F.merge(m); tops += t
    m, _, t = ruin_wall(2.0, 7.8, 1.0, rnd, [(0, 7.0), (2.0, 7.7)], size=0.5, back=False, rubble=0.5, rubble_side=1, cols=0.9, col=WARM)
    F.merge(_place(m, (28.9, 0, 3.0), -math.pi * 0.5))
    F.merge(_place(block_heap(rnd, 1.7, 1.0, 26, WARM), (27.0, 0, 4.1)))
    F.merge(_place(block_heap(rnd, 1.3, 0.8, 16, WARM), (27.0, 2.3, 2.6)))
    # Middle range, set back on the first tier's core: arcades broken at different heights.
    m, t = _wall_x(4.8, 12.6, 1.9, 1.0, [(4.8, 11.2), (6.4, 12.9), (7.8, 12.3), (8.1, 10.4), (8.5, 9.5), (11.3, 9.5), (11.7, 11.4), (12.6, 12.3)], rnd, base=5.6,
                   openings=[win(6.9, 7.2, 9.0, 1.2), win(11.3, 7.0, 8.6, 0.9)], size=0.5, detail=0, back=False, rubble=0.0, cols=0.9, **BIG)
    M.merge(m); tops += t
    m, t = _wall_x(12.6, 19.4, 1.9, 1.0, [(12.6, 10.6), (14.0, 11.6), (15.4, 9.2), (17.0, 9.8), (18.4, 11.4), (19.4, 12.0)], rnd, base=5.6,
                   size=0.5, detail=0, back=False, rubble=0.0, cols=0.9, **BIG)
    M.merge(m)
    m, t = _wall_x(19.4, 27.4, 1.9, 1.0, [(19.4, 12.1), (21.0, 13.5), (22.4, 12.6), (23.8, 10.4), (25.2, 9.1), (26.4, 9.4), (27.4, 8.4)], rnd, base=5.6,
                   openings=[win(21.1, 7.0, 9.2, 1.5), win(25.6, 6.8, 7.9, 0.8)], size=0.5, detail=0, back=False, rubble=0.0, cols=0.9, **BIG)
    M.merge(m); tops += t
    for x0, x1 in ((4.8, 8.4), (19.4, 23.0)):
        M.merge(_place(ruin_cornice(x1 - x0, rnd, 0.8, keep=0.7), (x0, 10.2, 2.42)))
    # Back: a great broken arch and two broken towers against the sky.
    m, t = _wall_x(9.4, 22.6, -4.5, 1.6, [(9.4, 14.6), (11.0, 17.6), (12.6, 17.0), (14.0, 14.2), (15.4, 12.9), (16.4, 14.4), (18.0, 18.0), (19.6, 17.2), (21.0, 15.0), (22.6, 16.2)],
                   rnd, openings=[dict(x0=12.6, x1=19.4, y0=0.0, spring=9.0, ring=0.8)], size=0.62, detail=0, back=False, rubble=0.0, cols=1.0, **BIG)
    B.merge(m)
    for (cx, cz, r, h, prof) in ((4.0, -5.6, 3.0, 19.5, [(0, 19.0), (2.5, 16.6), (4.6, 18.2), (6.5, 14.0), (8.0, 15.4), (10.0, 19.5), (13.0, 17.4), (15.5, 15.0), (18.85, 19.0)]),
                                 (27.4, -6.4, 2.7, 17.0, [(0, 16.0), (2.0, 17.0), (3.5, 15.6), (5.0, 12.2), (6.5, 13.0), (9.0, 16.6), (12.0, 15.4), (16.96, 16.0)])):
        circ = 2 * math.pi * r
        ops = [dict(x0=0.4, x1=1.3, y0=h * 0.55, spring=h * 0.55 + 1.2), dict(x0=circ * 0.8, x1=circ * 0.8 + 0.8, y0=h * 0.35, spring=h * 0.35 + 1.0)]
        m, t = ruin_tower(r, h, 1.0, rnd, prof, size=0.62, openings=ops, **BIG)
        B.merge(_place(m, (cx, 0, cz)))
    parts = [("ruin_front_tier", F, None), ("ruin_front_middle", M, None), ("ruin_front_back", B, None)]
    return parts, tops

def court_walls():
    """The walls round the court and the corner towers, broken at the top, notched where water pours."""
    rnd = random.Random(800)
    parts = []
    tops = []
    sides = {
        # name: (origin, yaw, length, top line along the wall)
        "west": ((-0.1, 0.0, 32.0), math.pi * 0.5, 32.0, [(0, 6.6), (3, 7.2), (6, 6.2), (8.2, 5.7), (9.6, 6.9), (13, 7.4), (16, 6.1), (19, 6.8), (22, 7.0), (24.2, 5.7), (26, 6.5), (29, 7.3), (32, 6.6)]),
        "east": ((32.1, 0.0, 0.0), -math.pi * 0.5, 32.0, [(0, 6.8), (3, 6.2), (6.6, 6.9), (8.0, 5.6), (9.6, 6.6), (13, 7.2), (16, 6.0), (19, 6.6), (23.8, 7.2), (25.0, 5.6), (26.6, 6.8), (29, 6.2), (32, 7.0)]),
        "south": ((32.0, 0.0, 32.1), math.pi, 32.0, [(0, 6.2), (4, 7.0), (7, 5.8), (10, 6.6), (14, 5.4), (17, 6.0), (20, 6.9), (24, 5.6), (28, 6.4), (32, 6.0)]),
        "north_w": ((0.4, 0.0, 0.2), 0.0, 2.4, [(0, 8.6), (1.2, 9.4), (2.4, 8.8)]),
        "north_e": ((29.2, 0.0, 0.2), 0.0, 2.4, [(0, 8.8), (1.2, 9.6), (2.4, 9.0)]),
    }
    for name, (origin, yaw, ln, top) in sides.items():
        h = max(y for _, y in top)
        m, _, t = ruin_wall(ln, h, 1.0, rnd, top, size=0.55, detail=0, back=False, rubble=0.7, rubble_side=1, cols=1.0, col=WARM, course=(0.36, 0.6), long=(0.55, 1.5))
        if ln > 10:
            for x0 in range(2, int(ln) - 3, 9):
                c = ruin_cornice(rnd.uniform(3.0, 6.0), rnd, 0.6, keep=0.7)
                m.merge(_place(c, (x0 + rnd.uniform(0, 2), 3.6 + rnd.uniform(-0.2, 0.3), 0.5)))
        parts.append(("ruin_court_" + name, _place(m, origin, yaw), None))
        tops += [add(rot_y(p, yaw), origin) for p in t]
    towers = Mesh()
    for i, (cx, cz, r, h) in enumerate(((-1.5, -0.5, 3.4, 12.5), (33.5, -0.5, 3.4, 12.0), (-1.5, 21.0, 2.6, 9.4), (33.5, 21.0, 2.6, 9.0))):
        circ = 2 * math.pi * r
        prof = [(0, h)] + [(circ * k / 7, h - rnd.uniform(0, 3.2)) for k in range(1, 7)] + [(circ, h)]
        m, _ = ruin_tower(r, h, 1.0, rnd, prof, size=0.6, openings=[dict(x0=circ * 0.25, x1=circ * 0.25 + 0.8, y0=h * 0.5, spring=h * 0.5 + 1.0)], **BIG)
        towers.merge(_place(m, (cx, 0, cz), rnd.uniform(0, 6.3)))
    parts.append(("ruin_court_towers", towers, None))
    return parts, tops

def units():
    """Unit pieces that scripts/wall.gd scales and merges into breakable walls and their frames:
    stone face slabs (0.6 x 0.4, 0.08 proud), broken chips (0.2 cell), planks (0.2 x 1.6), rough-hewn
    beams (1.0 x 0.2 x 0.2) and dressed frame stones (0.3 x 0.4 x 0.4). All centred on the origin."""
    parts = []
    rnd = random.Random(900)
    rect = lambda w, h: [(-w * 0.5, -h * 0.5), (w * 0.5, -h * 0.5), (w * 0.5, h * 0.5), (-w * 0.5, h * 0.5)]
    for i in range(6):
        st = stone_prism(rect(0.6, 0.4), 0.04, -0.04, rnd, bevel=0.028, bulge=0.008, rough=0.008, chip=0.3, col=rock_col(rnd, WARM), back=False, cut=(0.006, 0.02))
        parts.append(("unit_slab_%d" % i, weather(st, -0.4, 0.5, wet=0.8), None))
    for i in range(4):
        c = chunk(0.2, 0.2, 0.08, rnd, cuts=6, depth=(0.1, 0.35), rough=0.06, col=rock_col(rnd, (0.6, 0.57, 0.52)))
        parts.append(("unit_chip_%d" % i, c, None))
    for i in range(4):
        wood = (0.5 * rnd.uniform(0.8, 1.15), 0.36 * rnd.uniform(0.8, 1.1), 0.26 * rnd.uniform(0.8, 1.1))
        st = stone_prism(rect(0.2, 1.6), 0.015, -0.015, rnd, bevel=0.008, bulge=0.002, rough=0.003, chip=0.25, col=wood, back=False, cut=(0.003, 0.01))
        parts.append(("unit_plank_%d" % i, st, None))
    for i in range(3):
        wood = (0.36 * rnd.uniform(0.85, 1.1), 0.25 * rnd.uniform(0.85, 1.1), 0.17)
        st = stone_prism(rect(1.0, 0.2), 0.1, -0.1, rnd, bevel=0.022, bulge=0.004, rough=0.008, chip=0.5, col=wood, cut=(0.01, 0.035))
        parts.append(("unit_beam_%d" % i, st, None))
    for i in range(4):
        st = stone_prism(rect(0.3, 0.4), 0.2, -0.2, rnd, bevel=0.035, bulge=0.006, rough=0.008, chip=0.4, col=rock_col(rnd, (0.86, 0.82, 0.74)), cut=(0.01, 0.04))
        parts.append(("unit_dressed_%d" % i, weather(st, -0.6, 0.4, wet=1.0), None))
    return parts

def write_shapes(shapes):
    lines = ['extends RefCounted', '## Collision boxes for the ruin pieces, written by tools/ruingen.py. Do not edit by hand.',
             '## piece: [[centre x, y, z, size x, y, z], ...] in the piece\'s own frame.', 'const BOXES := {']
    for k, boxes in shapes.items():
        lines.append('\t"%s": [%s],' % (k, ", ".join("[%s]" % ", ".join("%.3f" % v for v in b) for b in boxes)))
    lines.append('}')
    lines.append('## piece: [[x, y, z], ...] spots on the broken tops where weeds take root.')
    lines.append('const TOPS := {')
    for k, pts in TOPS.items():
        lines.append('\t"%s": [%s],' % (k, ", ".join("[%.2f, %.2f, %.2f]" % p for p in pts)))
    lines.append('}')
    lines.append('## Lit openings in world space: [x centre, y bottom, width, height, z of the glass].')
    lines.append('const GLOWS := [%s]' % ", ".join("[%s]" % ", ".join("%.2f" % v for v in g) for g in GLOWS))
    open(SHAPES, "w").write("\n".join(lines) + "\n")

if __name__ == "__main__":
    t = time.time()
    shapes = {}
    parts = walls(shapes) + kerbs() + columns(shapes) + pedestals() + rubble()
    tris = write_glb(OUT, parts, angle=70.0)
    fparts, ftops = front()
    cparts, ctops = court_walls()
    TOPS["front"] = ftops + ctops
    tris += write_glb(FRONT, fparts + cparts, angle=70.0)
    parts += fparts + cparts
    uparts = units()
    tris += write_glb(UNITS, uparts, angle=70.0)
    parts += uparts
    write_shapes(shapes)
    for name, m, _ in parts:
        print("%-24s %6d tris" % (name, len(m.f)))
    print("ruins: %d tris, %.1fs" % (tris, time.time() - t))
