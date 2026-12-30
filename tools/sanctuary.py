"""Stone masses, mouldings and cut-work of the flooded sanctuary. Coordinates in metres."""
from math import sin, cos, pi, ceil
import random
from meshlib import Mesh, add, mul, rot_x, ring_sweep, sweep_x, tube, lathe, fbm
from ruinlib import stone_prism, weather, rock_col, chunk, rubble_strip, interp

PALE = (.93, .87, .75)
SLATE = (.54, .55, .51)
GOLD = (.9, .66, .36)


def breach(length, rnd, left):
    # Horizontal slices through a continuous mortar core, with a fractured
    # return and a straight footprint. The dressed skin stands 26 mm proud.
    fracture = [(0,0,6.6),(.57,.035,6.54),(.64,.01,6.41),(1.15,.04,6.5),
                (1.21,.09,6.29),(1.57,.04,6.22),(1.66,.08,5.99),(2.14,.13,6.07),
                (2.27,.25,5.74),(2.57,.43,5.63),(2.71,.61,5.19),(2.77,.77,4.21),
                (3.14,.94,3.99),(3.37,1.69,3.91),(3.86,2.08,3.26)] if left else [
                (0,0,4.39),(.51,.04,4.22),(1.1,.27,4.26),(1.39,.23,3.97),
                (1.92,.32,3.72),(2.25,.65,3.68),(2.36,1.31,3.35),(2.87,1.85,3.07)]
    l_edge = [(y,x) for y,x,_ in fracture]
    r_edge = [(y,x) for y,_,x in fracture]
    def height(x):
        return max((y for y,a,b in fracture if a-.04 <= x <= b+.04), default=.18)
    wall = Mesh()
    prev = None
    for h,a,b in fracture:
        ring = []
        for side in [1,-1]:
            for x,z in [(a+.055,.434),(b-.063,.434),(b,.35),(b-.015,.11),
                        (b+.018,-.07),(b-.012,-.37)]:
                x = x if side==1 else a+b-x
                ring.append(wall.add((x,h,z*side),(.34,.31,.27)))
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

    def dress(x0,x1,lo,hi):
        # On broken ends, cut the facing back to the closest part of the return.
        levels = [lo,hi]+[y for y,_,_ in fracture if lo<y<hi]
        a = max(x0,max(interp(l_edge,y) for y in levels)+.039)
        b = min(x1,min(interp(r_edge,y) for y in levels)-.04)
        if b-a < .143: return
        col = rock_col(rnd,PALE)
        # Split corners and short flat spalls along the arris. No displacement
        # of the face or rounding of the silhouette across the stone.
        for side in [1,-1]:
            w,h = b-a-.009,hi-lo-.01
            rim = []
            for u,v,s,t,span in [(0,0,1,0,w),(w,0,0,1,h),(w,h,-1,0,w),(0,h,0,-1,h)]:
                cut = min(.19*span,rnd.choice([.007,.015,.019,.039,.068,.093]))
                rim.append((u+s*cut,v+t*cut))
                if rnd.random()<.49 and span>.36:
                    f = span*rnd.uniform(.32,.68)
                    for off,depth in [(-.064,0),(-.029,.021),(.005,.024),(.075,0)]:
                        rim.append((u+s*(f+off)-t*depth, v+t*(f+off)+s*depth))
                cut = min(span*.19,rnd.uniform(.004,.056))
                rim.append((u+s*(span-cut),v+t*(span-cut)))
            rows = []
            z = rnd.uniform(.456,.464)
            for dz,inset,light in [(.415,0,.43),(z-.014,0,.78),(z,.014,1.)]:
                row = []
                for x,y in rim:
                    px = a+.0045+inset+x*(1-2*inset/w)
                    py = lo+.005+inset+y*(1-2*inset/h)
                    row.append(wall.add((px,py,dz*side),mul(col,light)))
                rows.append(row if side>0 else row[::-1])
            c = wall.add(((a+b)/2,(lo+hi)/2,z*side),col)
            for k in range(len(rim)):
                for outer,inner in zip(rows,rows[1:]):
                    wall.quad(outer[k-1],outer[k],inner[k],inner[k-1])
                wall.tri(c,rows[-1][k-1],rows[-1][k])

    # Bond pattern. Mix squat closers and tall headers instead of one brick pitch.
    courses = [(0,.58,[.8,2.17,3.5,4.64,5.47]),(.58,1.19,[1.34,2.64,3.81,4.93,5.96]),
               (1.19,1.57,[.78,1.73,3.2,4.5,5.55]),(1.57,2.2,[1.21,2.74,3.75,4.96,5.73]),
               (2.2,2.67,[.91,2.29,3.14,4.29,5.24]),(2.67,3.24,[1.72,2.65,3.47]),
               (3.24,3.86,[2.52,3.09])] if left else [
               (0,.52,[.67,1.7,3.06]),(.52,1.34,[1.15,2.3,3.44]),(1.34,1.91,[.71,1.76,2.72]),
               (1.91,2.31,[1.42,2.21,3.05]),(2.31,2.87,[2.61])]
    for lo,hi,joints in courses:
        for a,b in zip([0]+joints,joints+[length]):
            if (a==4.93 or a==3.75 or a==1.15) and hi-lo>.56:
                dress(a,b,lo,lo+.28)
                dress(a,b,lo+.28,hi)
            else:
                dress(a,b,lo,hi)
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
        if x == 23:  # the mask is cut into this blind bay
            self.beam(l-.06,r+.06,lo,h+.02,1.98,.42,(.25,.26,.21),True)
            self.diamond(23,10.13,3.19,.27)
            self.band(l,r,6.35,2.7,1.06)
            return
        # Return the stone into the jamb. Wooden screens stand clear of the
        # light source; the framing actually occludes it as the viewer moves.
        for u in [l+.095,r-.095]:
            self.pier(u,lo,h,z-.33,.214)
        for q in [.22,.78]:
            u = l+w*q
            self.beam(u-.042,u+.042,lo,h,z-.63,z-.8,SLATE,True)
        for y in [lo+.22,lo+.45,h-.71,h-.56]:
            self.beam(l,r,y,y+.061,z-.59,z-.75,GOLD,True)
        self.lights.append((x,lo,w+.03,h-lo,z-1.45))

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
        # Inner threshold and sealed carved doors.
        for side in [-1,1]:
            x = 16+side*.55
            self.beam(x-.514,x+.514,0,3.68,1.1,.49,(.31,.12,.067),True)
            self.beam(x-.38,x+.38,.35,2.54,1.129,1.01,(.52,.24,.103),True)
            for y in [.38,2.49]: self.band(x-.51,x+.51,y,1.14,.19)
            self.diamond(x,1.51,1.22,.248)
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
        # Carved votive shrines: plinths carry the figures up into shadowed hoods.
        for x in [11.6,20.4]:
            self.pier(x,.55,2.51,5.26,.83)
            self.arch(x,2.4,1.55,5.84,5.33,2.12,.49)
            self.band(x-1,x+1,5.79,5.3,.74)
        for x in [7,25]:
            self.beam(x-.88,x+.88,.4,3.34,4.01,3.64,(.36,.34,.28),True)
            self.band(x-1.02,x+1.02,3.46,4.28,.59)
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
        # Continuous rock face behind the water, well back between abutments.
        self.beam(7.88,11.52,5.25,11.01,1.72,-4.42,SLATE)
        self.beam(8.04,11.62,6.0,8.64,2.71,-2.53,SLATE)
        for i in range(56):
            # Water scours the cleft between galleries, breaking over shelves.
            y = self.rnd.choice([6,6,11.1,17.96])+self.rnd.uniform(-.52,.44)
            x = self.rnd.uniform(7.86,11.98)
            z = 3.27 if y<8 else (1.98 if y<14 else -3.91)
            self.mass.merge(chunk(1.31,1.54,1.71,self.rnd,rough=.086),lambda p:add(p,(x,y,z)))
        # A bracket for the hanging lantern and a recessed coffer above it.
        for a,b in [(14.17,14.57),(17.43,17.83)]:
            self.beam(a,b,3.81,7.42,1.97,1.32,SLATE,True)
        self.band(14.34,17.66,7.28,1.84,.97)
        self.cut.merge(tube([(16.56,8.21,4.24),(16.56,8.94,4.24)],.041).paint(GOLD))
        return [('carved_mask',guardian(),None)] + banyan() + [('ashlar_sanctuary',weather(self.mass),None),('carved_sanctuary',weather(self.cut),None)]


def guardian():
    """A votive mask hewn in high relief. Profile the jaw and brow in horizontal
    sections, then model eyelids, nose, lips and tooling in the depth field."""
    from math import exp
    m = Mesh()
    width = [(-1,.12),(-.95,.48),(-.82,.75),(-.45,.96),(-.08,1.05),(.42,1.06),(.77,.94),(1,.63)]
    depth = [(-1,.05),(-.93,.65),(-.8,.94),(-.71,1.02),(-.57,.93),(-.27,1),(.4,1.01),(1,.72)]
    def point(i,j):
        u,v = (i-56)/56,(j-64)/64
        x = 1.46*u*interp(width,v)
        y = v*2.03
        a = abs(x)
        def relief(cx,cy,rx,ry):
            return exp(-((a-cx)/rx)**2-((y-cy)/ry)**2)
        eye = .28 + .17*(a-.59)
        brow = .59-.59*(a-.67)**2
        mouth = -.91+.14*a+.025*sin(a*10)
        z = .21+interp(depth,v)*(1-abs(u)**2.3)**.54
        z += .18*relief(.79,-.18,.42,.33)-.32*relief(.65,eye,.54,.26)
        z += .24*relief(.61,brow,.69,.15)+.19*relief(.62,eye,.39,.14)
        z -= .101*relief(.61,eye-.045+.39*(a-.6)**2,.37,.041)
        z += .087*relief(.61,eye-.115+.33*(a-.6)**2,.36,.052)
        z += .39*relief(0,.025,.21,.61)+.46*relief(0,-.36,.27,.217)
        z += .24*relief(.29,-.43,.141,.129)-.137*relief(.22,-.5,.085,.055)
        z += .16*relief(0,-.89,.72,.42)+.135*relief(.17,mouth+.078,.295,.086)
        z += .182*relief(0,mouth-.105,.45,.109)-.075*relief(0,mouth,.47,.04)
        z += .04*relief(.2,1.33,.8,.21)
        z += .08*(fbm(x*7,y*7,10,3,7)-.5)
        return (23+x,8.87+y,1.72+z)
    m.grid(112,128,point)
    for i,(x,y,z) in enumerate(m.v):
        a = abs(x-23)
        groove = abs(y-(9.105+.17*(a-.59)-.39*(a-.6)**2))<.038 and .19<a<1.06
        lip = y-7.96-.14*a-.025*sin(a*10)
        patina = fbm(x*1.68,y*.63,z*2,3,67)
        tint = (.5,.53,.34) if patina>.64 else (.97,.88,.7)
        m.c[i] = mul(tint,.28 if groove or (abs(lip)<.043 and a<.49) else min(1,(z-1.7)*.92))
    # Stepped diadem, central blade and pendent ear ornaments.
    crown = lathe([(1.52,9.91),(1.6,10.01),(1.6,10.14),(1.48,10.21),(1.55,10.34),
                   (1.58,10.85),(1.67,10.94),(1.63,11.12),(1.31,11.29),(1.1,11.92)],seg=42,flutes=18,flute_depth=.17,flute_range=(10.32,10.93),wobble=.066)
    m.merge(crown.paint(PALE),lambda p:(23+p[0],p[1],1.68+p[2]*.86))
    for side in [-1,1]:
        loop = [(23+side*(1.37+.23*cos(i*pi/12)),8.38+.63*sin(i*pi/12),2.19) for i in range(25)]
        m.merge(tube(loop,.1,8).paint(GOLD))
    return m


def banyan():
    """Wind-pruned skyline tree. Branches fork towards overlapping crowns of
    leaf sprays. Deliberately irregular open spaces between the main limbs."""
    rnd = random.Random(5345)
    leaves, branches = Mesh(),Mesh()
    def wood(path,r):
        branches.merge(tube(path,r,6,.25).paint((.15,.108,.083)))
    wood([(0,-.86,0),(.25,1,0),(-.09,2.33,.1),(-.04,3,.07),(.74,4,.11)],.37)
    for i in range(9):
        u = i*2.4
        root = [(.17,1.55,0),(.33*cos(u),.4,.33*sin(u)),(1.1*cos(u),-.08,1.1*sin(u))]
        wood(root,.185)
        stem = [(.19,1.35,.02),(-.09,2.33,.08),(.11,3.18,.06)][i%3]
        w = 1.64+.84*sin(4*i)
        elbow = add(stem,(w*.53*cos(u),.56,w*.5*sin(u)))
        tip = add(stem,(w*cos(u)+.37,rnd.uniform(1.18,2.28),w*sin(u)))
        wood([stem,elbow,tip],.154)
        for k in range(4):
            apex = add(tip,(rnd.uniform(-.95,.95),rnd.uniform(.25,.88),rnd.uniform(-.83,.83)))
            wood([elbow,add(tip,(0,.06,0)),apex],.06)
            for j in range(127):
                r,ang = rnd.random()**.5, rnd.random()*2*pi
                p = add(apex,(r*cos(ang),rnd.uniform(-.29,.28)+.33-r*r*.58,r*sin(ang)))
                q = rnd.uniform(.08,.20)
                col = mul((.209,.388,.089),rnd.uniform(.34,1.28)*(1.25-.5*r))
                ids = [leaves.add(add(p,(cos(t+ang)*q,q*(.8*sin(t+ang*4)-.5*abs(sin(t))),sin(t+ang)*q)),col) for t in (0,1.41,3.14,4.61)]
                leaves.quad(*ids)
    return [('leaf_banyan',leaves,None),('bark_banyan',branches,None)]
