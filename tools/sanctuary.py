"""Stone masses, mouldings and cut-work of the flooded sanctuary. Coordinates in metres."""
from math import sin, cos, pi, ceil
import random
from meshlib import Mesh, add, mul, rot_x, ring_sweep, sweep_x, tube, lathe, fbm
from ruinlib import stone_prism, weather, rock_col, chunk, rubble_strip, interp

PALE = (.93, .87, .75)
SLATE = (.54, .55, .51)
GOLD = (.9, .66, .36)


def breach(length, rnd, left):
    # One envelope. Sweep a continuous chamfered section through the fracture
    # survey, with extra sampling at the mortar beds. Erode the shared vertices
    # rather than offsetting individual stones (even the returns stay bonded).
    fracture = [(0,0,6.6),(.57,.035,6.54),(.64,.01,6.41),(1.15,.04,6.5),
                (1.21,.09,6.29),(1.57,.04,6.22),(1.66,.08,5.99),(2.14,.13,6.07),
                (2.27,.25,5.74),(2.57,.43,5.63),(2.71,.61,5.19),(2.77,.77,4.21),
                (3.14,.94,3.99),(3.37,1.69,3.91),(3.86,2.08,3.26)] if left else [
                (0,0,4.39),(.51,.04,4.22),(1.1,.27,4.26),(1.39,.23,3.97),
                (1.92,.32,3.72),(2.25,.65,3.68),(2.36,1.31,3.35),(2.87,1.85,3.07)]
    l_edge = [(y,x) for y,x,_ in fracture]
    r_edge = [(y,x) for y,_,x in fracture]
    beds = [-.08,.62,1.18,1.67,2.23,2.75,3.29,3.86] if left else [-.08,.71,1.37,1.94,2.31,2.87]
    def height(x):
        return max((y for y,a,b in fracture if a-.04 <= x <= b+.04), default=.18)
    wall = Mesh()
    prev = None
    nx,nz = round(length/.043),18
    for i,(lo,hi) in enumerate(zip(beds,beds[1:])):
        joints = []
        x = -.14
        while x < length:
            x += rnd.uniform(.61,1.62)
            joints.append((x,rnd.uniform(-.37,.37)))
        for y in [lo,lo+.017,lo+.046]+[lo+.046+(hi-lo-.092)*k/9 for k in range(1,10)]+[hi-.017]:
            a,b = interp(l_edge,y),interp(r_edge,y)
            bed = min(1,min(y-lo,hi-y)/.037)
            ring = []
            for side in [1,-1]:
                for j in range(nx+nz):
                    t = min(j/nx,1)
                    x = a+(b-a)*(t if side>0 else 1-t)
                    z = side*(.46-.92*max(0,(j-nx)/nz))
                    n = fbm(2.1*x,2.7*y,2.1*z,3,42)-.5
                    grit = fbm(10*x,10*y,10*z,2,14)-.5
                    joint = min(abs(x-u-(y-lo)*v+.022*grit) for u,v in joints)
                    f = min(bed, joint/.032) if j<nx else bed
                    # Spall off the arris, leaving the hard bed underneath it intact.
                    dx,dz = min(x-a,b-x),.46-abs(z)
                    radius = .12 + n*.26 + grit*.086
                    chip = max(0,radius-dx-dz)*.52
                    inset = .027*(1-f) + chip + grit*.023 + n*.053
                    tone = (.46+.54*f)*(.89+.19*n+.14*grit)
                    if j>=nx: tone *= .82
                    px = x + (inset+grit*.032)*max(0,1-dx/.23)*(1 if x-a<b-x else -1)
                    py = y+.026*sin(x*2.9)+n*.067+grit*.016
                    pz = z*(1-inset/.46)-.022*y
                    ring.append(wall.add((px,py,pz),mul(PALE,tone)))
            if prev:
                for k in range(len(ring)):
                    wall.quad(prev[k-1],prev[k],ring[k],ring[k-1])
            else:
                bottom = ring
            prev = ring
    for row,flip in [(prev,True),(bottom,False)]:
        c = wall.add(tuple(sum(wall.v[k][i] for k in row)/len(row) for i in range(3)),SLATE)
        for j,k in enumerate(row):
            if flip: wall.tri(row[j-1],k,c)
            else: wall.tri(k,row[j-1],c)
    tops = [((a+b)/2,y-.05,0) for y,a,b in fracture[-1:]]
    strips = round(length/.5)
    dx = length/strips
    boxes = []
    for i in range(strips):
        x = (i+.5)*dx
        h = height(x)
        boxes.append((x,h/2,0,dx,h,.96))
    wall.merge(rubble_strip(length, .91, rnd, height, .48, 1.5, PALE))
    for i in range(17):
        s = rnd.uniform(.09,.4)
        wall.merge(chunk(s*1.3,s,s,rnd),lambda p: add(p,(length-.52+i*.042,s*.22,.45+.21*sin(i))))
    return weather(wall,moss=.96), boxes, tops


class Sanctuary:
    def __init__(self):
        self.rnd = random.Random(718)
        self.mass, self.cut = Mesh(), Mesh()
        self.tops, self.lights = [], []

    def panel(self, poly, front, back, colour=PALE, carved=False, bevel=.04):
        m = stone_prism(poly, front, back, self.rnd, bevel=bevel, chip=.13, rough=.009,
                        bulge=0, detail=0, cut=(.012,.066), col=colour)
        (self.cut if carved else self.mass).merge(m)

    def beam(self, x0,x1,y0,y1,z,back,col=PALE,carved=False):
        self.panel([(x0,y0),(x1,y0),(x1,y1),(x0,y1)], z,back,col,carved)

    def band(self,a,b,h,z,s):
        # Drip, hollow, torus, fillet. Dark undercuts instead of rows of blocks.
        profile = [(-.28,0),(.08,0),(.17,.07),(.17,.14),(.11,.18),(.13,.24),
                   (.26,.33),(.34,.36),(.37,.44),(.32,.48),(-.28,.48)]
        m = sweep_x([(u*s,v*s) for u,v in profile],a,b,ceil((b-a)*3),wear=.034)
        self.cut.merge(m.paint(PALE),lambda p:add(p,(0,h,z)))

    def pier(self,x,b,t,z,w):
        # Single carved and slightly battered shaft, with a stepped capital and sunk panel.
        e = min(w,(t-b)/4)
        prof = [(.21,0),(.21,.34),(.17,.39),(.09,.43),(.17,.5),(.16,.58),(.06,.66),
                (.04,.9),(.1,.96),(.1,1.03),(0,1.08),(-.05,(t-b)/e-.93),
                (.05,(t-b)/e-.87),(.05,(t-b)/e-.8),(-.03,(t-b)/e-.76),
                (.04,(t-b)/e-.54),(.19,(t-b)/e-.4),(.22,(t-b)/e-.29),(.16,(t-b)/e-.24),(.26,(t-b)/e-.16),(.26,(t-b)/e)]
        body = ring_sweep([(o*e,h*e) for o,h in prof],w*.5,.36*e)
        self.cut.merge(body.paint(PALE),lambda p:add(p,(x,b,z-.36*e)))
        lo,hi = b+1.2*e,t-e
        for side in [-1,1]:
            q = x+side*w*.32
            self.panel([(q-.067*e,lo),(q+.067*e,lo),(q+.044*e,hi),(q-.044*e,hi)],z+.046*e,z-.1*e,PALE,True,.02)
        self.panel([(x-.21*w,lo+.2*e),(x,lo),(x+.21*w,lo+.2*e),(x+.17*w,hi-.3*e),
                    (x,hi),(x-.17*w,hi-.3*e)],z+.01,z-.13,SLATE,True,.018)
        for y in [lo+.43*e,hi-.43*e]:
            self.diamond(x,y,z+.04,e*.155)

    def diamond(self,x,y,z,r):
        self.panel([(x-r,y),(x,y-1.6*r),(x+r,y),(x,y+1.6*r)],z,z-.12,GOLD,True,.035)

    def roof(self,a,b,h,z,s=1):
        self.band(a,b,h,z,s)
        # Deep shadow beneath the cornice; tapering carved brackets under the eave.
        self.beam(a-.13,b+.13,h+.45*s,h+1.06*s,z+.39*s,z-1.7,SLATE,True)
        self.band(a-.19,b+.19,h+1.02*s,z+.37*s,s)
        n = round((b-a)/(.58*s))
        for i in range(n):
            x = a+(b-a)*(i+.5)/n
            prof = [(.26,.47),(.43,.47),(.44,.66),(.65,.89),(.68,1.06),(.26,1.06)]
            m = sweep_x([(u*s,v*s) for u,v in prof],x-.11*s,x+.11*s)
            self.cut.merge(m.paint(PALE),lambda p:add(p,(0,h,z)))
            self.diamond(x,h+.92*s,z+.71*s,.081*s)
        # Sloping tiled apron; half-round rolls follow the pitch, with disc end stops.
        m = sweep_x([(-1.65,1.42*s),(.99*s,1.42*s),(.98*s,1.57*s),(.03,1.96*s),(-1.65,1.97*s)],a-.36,b+.36)
        self.cut.merge(m.paint(SLATE),lambda p:add(p,(0,h,z)))
        n = round((b-a+.72)/(.28*s))
        for i in range(n):
            if self.rnd.random()<.06: continue
            x = a-.36+(b-a+.72)*(i+.5)/n
            m = lathe([(.065,0),(.105,.93),(.134,1),(.12,1.09),(.063,1.1),(.046,1.14)],seg=8)
            self.cut.merge(m.paint(rock_col(self.rnd)), lambda p:add(mul(rot_x(p,1.97),s),(x,h+1.95*s,z)))
        for i in range(ceil(b-a)):
            self.tops.append((a+i,h+1.89*s,z+.15*s))

    def arch(self,x,y,w,h,z,depth,s):
        # Splayed octagonal reveal. Nested bands continue right round the mitres.
        r = w/2
        path = [(-r,y),(-r,h-.91*s),(-r+.82*s,h),(r-.82*s,h),(r,h-.91*s),(r,y)]
        dirs = [(-1,0),(-1,.41),(-.44,1),(.44,1),(1,.41),(1,0)]
        rows = []
        for o,d in [(0,-depth),(0,0),(.06,.08),(.18,.08),(.21,.025),(.26,.04),(.33,.18),(.44,.18),(.48,-.05)]:
            rows.append([self.cut.add((x+u+du*o*s,v+dv*o*s,z+d*s), PALE if d>=0 else SLATE)
                         for (u,v),(du,dv) in zip(path,dirs)])
        for a,b in zip(rows,rows[1:]):
            for j in range(5): self.cut.quad(a[j],a[j+1],b[j+1],b[j])
        # Spandrels, separately from the soffit so ashlar runs through to the crown.
        for side in [-1,1]:
            q = x+side*r
            self.panel([(q+side*.05,h-1.02*s),(q-side*.9*s,h+.03),(q+side*.05,h+.03)],z-.02,z-depth*s)
        self.panel([(x-.19*s,h-.15*s),(x+.19*s,h-.15*s),(x+.34*s,h+.55*s),(x-.34*s,h+.55*s)],z+.27*s,z-.13,GOLD,True)

    def bay(self,a,b,y,t,z,x,w,lo,h):
        l,r = x-w*.5,x+w*.5
        self.beam(a,l,y,t,z,z-1.8)
        self.beam(r,b,y,t,z,z-1.8)
        self.beam(l-.03,r+.03,h,t,z-.012,z-1.8)
        self.beam(l-.03,r+.03,y,lo,z-.012,z-1.8)
        self.arch(x,lo,w,h,z+.05,3,.58)
        self.band(l-.41,r+.41,lo-.35,z,.8)
        self.lights.append((x,lo,w,h-lo,z-1.45))

    def build(self):
        # Great gate and shaded vestibule. The inner doorway is four metres behind the archivolt.
        for a,b,x in [(11.46,13.9,12.9),(18.1,20.54,19.1)]:
            self.beam(a,b,0,11.7,4.32,.35)
            self.pier(x,0,10.72,4.91,1.21)
            self.pier(11.73 if x<16 else 20.27,0,10.72,4.57,.58)
        self.beam(13.86,18.14,8.86,11.8,4.30,.35)
        self.arch(16,0,4.21,8.88,4.43,3.35,1.19)
        self.band(11.24,20.76,9.89,4.41,.65)
        self.roof(11.31,20.69,10.61,4.78,1.13)
        self.bay(13.85,18.15,3.42,9.34,1.47,16,1.68,4.42,6.85)
        self.band(13.8,18.2,3.3,1.77,1.25)
        self.arch(16,0,2.05,3.21,1.76,1.7,.61)
        for x in [14.47,17.53]:
            self.beam(x-.55,x+.55,0,3.53,1.55,.31)
            self.pier(x,0,3.53,1.91,.56)
            self.pier(x,3.74,8.67,1.73,.48)
        # Lower cloister and cascade channel, recessed upper galleries.
        self.bay(2.5,8.32,0,5.75,3.66,5.92,1.62,1.36,4.01)
        self.beam(8.24,11.57,0,5.93,3.59,-2.1,SLATE)
        self.bay(20.46,25.34,0,5.88,3.68,22.51,1.86,1.22,4.17)
        for a,b in [(3.64,8.17),(20.56,25.24)]:
            self.roof(a,b,4.79,3.97,.7)
            for x in [a+.35,b-.34]: self.pier(x,0,4.91,4.08,.68)
        self.beam(25.3,29.65,0,2.91,3.63,-2.4)
        for i in range(36):
            s = self.rnd.uniform(.2,.82)
            self.cut.merge(chunk(s,s*.88,s*1.3,self.rnd),lambda p:add(p,(25.5+i*.1,2.85+.14*sin(i),3.35)))
        for x in [7,25]:
            self.arch(x,.18,1.78,3.46,4.26,1.38,.54)
        for a,b,y,t,z,x,w,lo,h in [(1.65,8.18,5.6,13.64,2.31,5.75,2.41,7.36,11.71),
                                (20.46,25.5,5.6,13.5,2.35,23,3.51,6.32,11.97),
                                (26.96,31.52,2.65,10.45,2.13,28.47,1.48,5.55,8.94)]:
            self.bay(a,b,y,t,z,x,w,lo,h)
            self.roof(a,b,t-.95,z+.31,.89)
            for u in [a+.36,b-.36]: self.pier(u,y,t-.88,z+.48,.72)
        self.beam(25.18,27.13,2.6,9.11,2.21,-1.9,SLATE)
        for a,b,t,z in [(.39,4.71,12.5,5.29),(28.39,31.66,8.14,4.95)]:
            self.beam(a,b,0,t,z,1.8)
            self.roof(a,b,t-.9,z+.1,.81)
            self.band(a,b,4.11,z,.92)
            for x in [a+.46,b-.46]: self.pier(x,0,t-.8,z+.34,.78)
        # Water gate, upper sanctum and crumbling skyline beyond the roofs.
        self.beam(7.61,12.01,5.7,18.66,-3.87,-6.52,SLATE)
        self.beam(11.82,22.72,9,16.04,-2.73,-5.6)
        self.roof(11.79,22.72,15.1,-2.5,.97)
        for x in [12.38,15.15,19.35,22.06]: self.pier(x,11.1,15.14,-2.39,.82)
        for x,t,z,r in [(3.5,19,-5,3.67),(13.82,20.1,-7,2.16),(26.1,16.88,-4,2.81),(31.8,13,-4.3,2.68)]:
            drum = lathe([(r,0),(r,t-4),(r+.38,t-3.56),(r+.38,t-3.36),(r-.19,t-3.25),
                           (r-.31,t-.44),(r,t-.28),(r+.07,t+.68)],seg=32,wobble=.22,break_top=1.61)
            self.mass.merge(drum.paint(PALE),lambda p:add(p,(x,0,z)))
            for i in range(9):
                u = pi*i/8
                self.pier(x+(r-.23)*cos(u),t-3.32,t-.78+.48*sin(3*u+x),z+(r-.23)*sin(u)+.14,.43)
            for i in range(26):
                u = i*pi/25
                s = self.rnd.uniform(.37,.95)
                self.cut.merge(chunk(s,s*1.37,s,self.rnd),lambda p:add(p,(x+(r-.43)*cos(u),t-.26+.53*sin(4*u+x),z+(r-.43)*sin(u))))
        return [('ashlar_sanctuary',weather(self.mass),None),('carved_sanctuary',weather(self.cut),None)]
