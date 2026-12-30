"""Ruin pieces for the flooded temple: broken walls of fitted irregular stones, eroded columns,
broken pedestals, kerbs and rubble. Writes assets/models/arch/ruins.glb and the collision boxes to
scripts/ruin_shapes.gd. Pure Python 3 standard library: python3 tools/ruingen.py
Every piece is built in its own frame: walls run along +x from 0, centred on z = 0, ground at y = 0."""
import math, os, random, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sanctuary import Sanctuary, breach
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
    "gate_left": (6.6, 0.9, []),
    "gate_right": (4.4, 0.9, []),
    # Low cover in the court.
    "low_a": (2.6, 0.7, [(0, 0.8), (0.6, 1.15), (1.7, 1.25), (2.2, 0.9), (2.6, 0.7)]),
    "low_b": (2.0, 0.7, [(0, 1.0), (0.5, 1.45), (1.4, 1.5), (2.0, 1.0)]),
    "low_c": (2.0, 0.7, [(0, 0.85), (1.0, 1.15), (2.0, 0.8)]),
}

def walls(shapes):
    parts = []
    for i, (name, (ln, th, top)) in enumerate(WALLS.items()):
        rnd = random.Random(100 + i)
        if name.startswith('gate'):
            m, boxes, tops = breach(ln, rnd, name == 'gate_left')
        else:
            m, boxes, tops = ruin_wall(ln, max(y for _, y in top), th, rnd, top, size=0.4, cols=0.9, col=WARM, loose=0.25)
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

BIG = dict(course=(0.42, 0.66), long=(0.7, 1.7), col=WARM)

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
    temple = Sanctuary()
    fparts, ftops = temple.build(), temple.tops
    GLOWS.extend(temple.lights)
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
