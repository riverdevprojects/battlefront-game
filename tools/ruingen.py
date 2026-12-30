"""Ruin pieces for the flooded temple: broken walls of fitted irregular stones, eroded columns,
broken pedestals, kerbs and rubble. Writes assets/models/arch/ruins.glb and the collision boxes to
scripts/ruin_shapes.gd. Pure Python 3 standard library: python3 tools/ruingen.py
Every piece is built in its own frame: walls run along +x from 0, centred on z = 0, ground at y = 0."""
import math, os, random, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshlib import Mesh, write_glb, add, rot_y, rot_x, rot_z
from ruinlib import ruin_wall, ruin_column, fallen_drums, pedestal, rubble_heap, chunk, rock_col, weather

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "assets", "models", "arch", "ruins.glb")
SHAPES = os.path.join(ROOT, "scripts", "ruin_shapes.gd")
TOPS = {}  # piece: spots on broken wall tops where moss and weeds grow

# name: (length, thickness, stone size, top line, lean, bow)
WALLS = {
    # The gate wall left of the start: climbs from a low stub to a tall broken shoulder, then
    # slumps to a ragged end beside the gap.
    "gate_left": (6.6, 0.95, 0.46, [(0, 1.1), (0.4, 2.5), (1.1, 2.8), (1.5, 3.9), (2.3, 4.4), (3.5, 4.25), (3.9, 3.4), (4.7, 3.3), (5.2, 2.4), (5.9, 2.1), (6.3, 1.5), (6.6, 1.2)], 0.012, 0.05),
    "gate_right": (4.4, 0.9, 0.44, [(0, 0.9), (0.4, 1.6), (1.2, 1.8), (1.6, 2.9), (2.8, 3.0), (3.2, 2.0), (3.9, 1.6), (4.4, 0.8)], -0.01, -0.04),
    # Low cover in the court.
    "low_a": (2.6, 0.7, 0.36, [(0, 0.55), (0.7, 1.1), (1.7, 1.25), (2.6, 0.65)], 0.0, 0.03),
    "low_b": (2.0, 0.7, 0.36, [(0, 0.85), (1.0, 1.5), (2.0, 0.95)], 0.01, 0.0),
    "low_c": (2.0, 0.7, 0.36, [(0, 0.7), (1.0, 1.15), (2.0, 0.75)], -0.01, 0.0),
}

def walls(shapes):
    parts = []
    for i, (name, (ln, th, size, top, lean, bow)) in enumerate(WALLS.items()):
        rnd = random.Random(100 + i)
        h = max(y for _, y in top)
        m, boxes, tops = ruin_wall(ln, h, th, rnd, top, size=size, lean=lean, bow=bow, cols=0.8)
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
    open(SHAPES, "w").write("\n".join(lines) + "\n")

if __name__ == "__main__":
    t = time.time()
    shapes = {}
    parts = walls(shapes) + kerbs() + columns(shapes) + pedestals() + rubble()
    tris = write_glb(OUT, parts, angle=55.0)
    write_shapes(shapes)
    for name, m, _ in parts:
        print("%-24s %6d tris" % (name, len(m.f)))
    print("ruins: %d tris, %.1fs" % (tris, time.time() - t))
