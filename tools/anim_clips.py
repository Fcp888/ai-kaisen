"""30 fps combat keys. All rotations are XYZ world deltas in degrees."""
from math import cos, sin, tau

LOOP_CLIPS = {"Idle", "Run", "Jump_Air", "Victory", "Wall_Climb"}
CLIPS_ORDER = [
    "Idle", "Run", "Jump_Rise", "Jump_Air", "Jump_Land",
    "Dodge", "Dodge_Back", "Dodge_Left", "Dodge_Right",
    "Hit_Light", "Hit_Heavy", "KO_Death", "Victory",
    "Melee_1", "Melee_2", "Melee_3", "Melee_4",
    "Skill_Q", "Skill_E", "Skill_R", "Domain_Pose", "Cast_Forward",
    "Wall_Climb", "Ledge_Mantle", "Wall_Jump",
]

_SCALES = {"short": (0.74, 0.90), "medium": (0.72, 0.78), "long": (0.72, 0.58)}

# Arm = upper pitch, forearm pitch, outward spread, aim away from center,
# wrist pitch offset. Aim is mirrored for the right arm.
_G = (-28, -90, 9, -15)
_PUSH = (-86, -92, 0, -6, -14)
_DRAW = (25, -65, 24, -18)
_WIDE = (0, 0, 82, 0)
_HIGH = (-118, -126, 0, 0)
_CROSS = (-53, -104, 6, -49)
_HIP = (9, -48, 36, -69)
_TRAIL = (46, 28, 48, 12)
_KNEES = ((-46, 30, 12), (-40, 36, 14))
_FLOAT = ((-21, 19, 8), (5, 32, 10))


class _Animator:
    def __init__(self, char, style):
        self.char = char
        self.amp, self.leg = _SCALES[style]
        self.clips = {}
        self.guard = self.idle(0)

    def pose(self, x=5, y=0, z=0, dz=-.02, left=_G, right=_G,
             legs=((-17, 6, 9), (3, 14, 10)), *, hip=None, head=None,
             turn=0, wave=0, lash=0, floor=False):
        """Chest pitch, roll, yaw, height, arms and legs. Turn rotates all bones."""
        a, k = self.amp, self.leg
        hip = .48*z if hip is None else hip
        hx, hy = head or (.28*x, .55*y)
        bones = {
            "pelvis": (x if floor else .52*x, .52*y, hip),
            "spine": (.82*x if not floor else x, .78*y, (hip+z)/2),
            "chest": (x, y, z),
            "neck": ((x+hx)/2, (y+hy)/2, .55*z),
            "head": (hx, hy, .18*z),
        }
        for i, (side, arm) in enumerate(((".L", left), (".R", right))):
            s = 1 - 2*i
            u, f, spread, aim, wrist = (*arm, 0)[:5]
            # Preserve target directions (forward, horizontal, overhead).
            # Dampen backswing and excess elbow flare for long sleeves.
            if u > 0:
                u *= a
            if spread < 75:
                spread *= a
            shrug = min(15, abs(u)*.065 + spread*.09)
            bones["clavicle"+side] = (x*.3, -s*shrug, z-s*max(0, -u)*.07)
            bones["upper_arm"+side] = (u, -s*spread, s*aim*.72)
            bones["forearm"+side] = (f, -s*spread*.94, s*aim)
            bones["hand"+side] = (f+wrist*a, -s*spread, s*(aim+4*sin(wave+s)))
            t, b, out = legs[i]
            # A rigid fall rotates the entire body, including the feet.
            scale = 1 if floor else k
            toe = b if floor else max(-12, min(38, b*.55))*k
            bones["thigh"+side] = (t*scale, -s*out*scale, hip*.65)
            bones["shin"+side] = (b*scale, -s*out*scale*.58, hip*.45)
            bones["foot"+side] = (toe, -s*out*.25, hip*.42+s*8)
            bones["skirt"+side] = (
                t*.34*scale+6*a*sin(wave-s*.6), -s*(5+out*.38)*a, hip*.8)
        for i in range(3):
            phase = wave-i*.68
            bones[f"tail.{i+1:02}"] = (
                9+(8+4*i)*sin(phase)+abs(lash)*.25,
                3*cos(phase), hip+(14+6*i)*cos(phase)+lash*(.6+.2*i))
        return {b: (float(rx), float(ry), float(rz+turn))
                for b, (rx, ry, rz) in bones.items()}, float(dz)

    def add(self, name, end, *beats, start=None, finish=None):
        """Delay secondary bones by a fraction of one authored beat."""
        keys = [(0, start or self.guard), *beats, (end, finish or self.guard)]
        result = []
        for i, (frame, (pose, height)) in enumerate(keys):
            bones = pose.copy()
            # Repeated end poses are deliberate holds, including the KO.
            moving = 0 < i < len(keys)-1 and pose != keys[-1][1][0]
            if moving or name in LOOP_CLIPS:
                prev = keys[i-1 if i else -2][1][0]
                for bone, v in pose.items():
                    lag = {"spine": .08, "neck": .14, "clavicle": .09,
                           "hand": .16, "skirt": .32}.get(bone.split(".")[0], 0)
                    if bone.startswith("tail"):
                        lag = .18*int(bone[-1])
                    if lag:
                        # Keep full-body spin yaw continuous across 360.
                        bones[bone] = tuple(n+lag*((old-n+180)%360-180)
                                            for n, old in zip(v, prev[bone]))
            result.append((frame, bones, height))
        self.clips[name] = result

    def idle(self, w):
        b, c = sin(w), cos(w)
        x, y, z, l, r = {
            "whale": (9, 5, -15, (-35, -84, 17, -8), _G),
            "claude": (2, -3, 21, (-12, -68, 16, -35), (-32, -109, 8, -14)),
            "chatgpt": (-3, 2, -12, _HIP, (-26, -97, 11, -12)),
            "gemini": (6, -8, 14, (-19, -110, 26, -11), (-36, -79, 12, -7)),
        }[self.char]
        def breathe(arm, d):
            u, f, spread, aim = arm
            return u+d, f+1.5*d, spread+2*b, aim
        return self.pose(x+2*b, y+2*c, z+3*b, -.022+.012*b,
                         breathe(l, 3*c), breathe(r, -3*c), wave=w, hip=0,
                         head=(x*.4-b*3, y*.65+2*b))

    def cycle(self, name, end, step, sample):
        first = sample(0)
        beats = [(f, sample(tau*f/end)) for f in range(step, end, step)]
        self.add(name, end, *beats, start=first, finish=first)

    def run(self, w):
        c = cos(w)
        def arm(d):
            return -17+60*d, -79+55*d, 12, -9
        def stride(d, lift):
            return -13-49*d, 25-34*d+52*max(0, lift), 6
        return self.pose(25+3*cos(2*w), -5*c, 24*c, -.025+.036*cos(2*w),
                         arm(c), arm(-c), (stride(c, sin(w)), stride(-c, -sin(w))),
                         hip=-17*c, head=(6, -2*c), wave=w)

    def air(self, w):
        b = sin(w)
        return self.pose(11+4*b, 7, -18+5*b, .014*b,
                         (-48, -78, 42+8*b, 12), (17, -34, 51-7*b, 6),
                         ((-61+8*b, 12, 16), (13, 62-8*b, 9)), wave=w)

    def victory(self, w):
        b, c = sin(w), cos(w)
        l, r, tilt, lift = {
            "whale": ((-141+25*b, -165+15*c, 22, 4), _HIP, 12, .08),
            "claude": ((0, -16+12*b, 67, 0), _CROSS, -5, .018),
            "chatgpt": (_HIP, (-58+8*c, -139+12*b, 17, -10), 4, .042),
            "gemini": ((-145+26*b, -159, 21, 16), (-145-26*b, -159, 21, 16), -13, .13),
        }[self.char]
        return self.pose(-7+4*c, tilt*b, 19*c, lift*(1-c)/2, l, r,
                         ((-8, 5, 8), (4, 16+lift*230*(1-c), 9)),
                         head=(-9+4*b, tilt*c), wave=2*w)

    def movement(self):
        p = self.pose
        self.cycle("Idle", 48, 6, self.idle)
        # Use the settled loop boundary for transitions into and out of guard.
        self.guard = self.clips["Idle"][0][1:]
        self.cycle("Run", 24, 3, self.run)
        self.cycle("Jump_Air", 28, 4, self.air)
        self.cycle("Victory", 40, 5, self.victory)
        crouch = p(39, 0, 5, -.17*self.leg, _TRAIL, _TRAIL, _KNEES)
        self.add("Jump_Rise", 12, (3, crouch),
                 (6, p(15, 0, -6, .01, _PUSH, _PUSH, wave=2)),
                 (9, p(-6, 3, -15, .057, _HIGH, (-108, -132, 15, 0), _FLOAT, wave=3)),
                 finish=self.air(0))
        self.add("Jump_Land", 14,
                 (2, p(24, 0, -8, -.08, _WIDE, _WIDE, _KNEES)),
                 (4, crouch), (8, p(17, 4, 5, -.055, _G, _DRAW, wave=4)),
                 (11, p(2, 0, 0, .008)), start=self.air(0))
        self.add("Dodge", 18, (3, crouch),
                 (6, p(64, 6, -18, -.19, _TRAIL, _TRAIL,
                       ((-63, 14, 12), (42, 55, 8)), wave=2)),
                 (11, p(52, -3, 12, -.14, _DRAW, _TRAIL,
                        ((24, 53, 6), (-58, 23, 10)), wave=4)),
                 (15, p(21, 0, 4, -.07, legs=_KNEES)))
        self.add("Dodge_Back", 16, (3, p(18, dz=-.09, legs=_KNEES)),
                 (6, p(-28, -5, 19, .092, _CROSS, _G, _FLOAT, wave=2)),
                 (9, p(-19, 3, 12, .055, _G, _CROSS,
                       ((-36, -12, 6), (19, 32, 7)), wave=3)),
                 (12, p(14, dz=-.085, legs=_KNEES, wave=5)))
        for side, s in (("Left", 1), ("Right", -1)):
            arms = (_G, _TRAIL)[::s]
            legs = ((-19, 6, 38), (11, 39, 12))[::s]
            self.add("Dodge_"+side, 16, (3, p(16, -10*s, 8*s, -.07, legs=_KNEES)),
                     (6, p(22, 34*s, -21*s, .024, *arms, legs, wave=2)),
                     (9, p(14, 24*s, -9*s, -.035, *arms, legs, wave=3)),
                     (12, p(18, -6*s, 14*s, -.086, legs=_KNEES, wave=4)))
        snap = p(-21, -10, 24, -.01, _DRAW, _G, head=(-41, -17))
        arch = p(-43, 12, -27, -.068, _TRAIL, _WIDE, _FLOAT, head=(-54, 19), wave=2)
        slump = p(36, -13, 12, -.14, (6, -24, 11, 0), _DRAW, _KNEES,
                  head=(47, -14), wave=4)
        self.add("Hit_Light", 12, (2, snap), (4, p(-12, -8, 17, head=(-29, -11))),
                 (8, p(13, 5, -5, -.047)))
        self.add("Hit_Heavy", 26, (2, snap), (5, arch),
                 (9, p(-26, 15, -23, -.11, _WIDE, _TRAIL, _KNEES, wave=3)),
                 (15, slump), (21, p(15, -4, 11, -.05)))
        def down(angle, h, knee):
            return p(angle, 0, 0, h, (-89, -87, 0, 43), (-91, -88, 0, 62),
                     ((-96, knee, 9), (-91, knee-4, 13)), floor=True,
                     head=(angle+4, 10), wave=5)
        resting = down(-89, -.72, -86)
        self.add("KO_Death", 36, (3, arch), (9, slump),
                 (15, p(-23, -9, 8, -.33, _WIDE, _DRAW,
                        ((-78, 42, 8), (-69, 37, 12)), floor=True)),
                 (21, down(-66, -.61, -34)), (25, down(-91, -.73, -74)),
                 (28, down(-83, -.69, -65)), (33, resting), finish=resting)

    def melee(self):
        p, c = self.pose, self.char
        def hit(n, wind, impact, follow, f, end):
            self.add(f"Melee_{n}", end, (f-3, wind), (f, impact),
                     (f+3, follow), (end-4, p(12, 0, -6, -.044, wave=5)))

        load = p(15, -7, -32, -.075, _G, _DRAW, _KNEES, lash=-36)
        if c == "claude":
            hit(1, p(4, -8, -36, -.04, _G, _WIDE),
                p(13, 6, 19, -.03, _DRAW, (-80, -90, 16, 7)),
                p(9, 9, 44, -.025, _G, (-67, -92, 8, -48)), 8, 21)
        else:
            jab = {"whale": 5, "chatgpt": 7, "gemini": 6}[c]
            hit(1, p(8, 4, 22, -.05, _DRAW, _G),
                p(19, -4, -29, -.03, (-87, -91, 0, -3), _G),
                p(14, -3, -23, -.02, (-73, -95, 6, -7), _G), jab, jab+11)

        if c == "whale":
            hit(2, p(22, 0, 0, -.105, _DRAW, _DRAW, _KNEES),
                p(26, 0, 0, .012, _PUSH, _PUSH, lash=36),
                p(18, 0, 0, -.04, (-75, -94, 12, 12), (-75, -94, 12, 12)), 7, 20)
        elif c == "gemini":
            hit(2, p(9, 7, -22, -.05, legs=((-12, 5, 9), (-51, 47, 14))),
                p(-14, 13, 29, .032, _PUSH, _TRAIL, ((2, 8, 6), (-64, -59, 9))),
                p(-7, 9, 18, .01, _G, _DRAW, ((-6, 6, 6), (-52, 8, 12))), 7, 19)
        else:
            heavy = c == "chatgpt"
            hit(2, load, p(31 if heavy else 17, 6, 39, -.05, _DRAW, _PUSH),
                p(23 if heavy else 12, 8, 46, -.06, _G, (-77, -90, 4, -19)),
                10 if heavy else 7, 25 if heavy else 20)

        if c == "whale":
            hit(3, p(17, -14, -49, -.08, _G, _WIDE, lash=-68),
                p(21, 12, 38, -.03, _DRAW, (-69, -91, 32, -31), lash=79),
                p(13, 16, 59, -.05, _G, _CROSS, lash=57, wave=3), 9, 23)
        elif c == "gemini":
            hit(3, p(24, 0, -21, -.104, _CROSS, _CROSS, _KNEES),
                p(5, 8, 14, .08, (-111, -120, 9, 38), (-74, -88, 8, 41)),
                p(-9, 11, 24, .055, _WIDE, _WIDE), 8, 22)
        else:
            soar = c == "chatgpt"
            hit(3, load, p(-9, 8, 28, .14 if soar else .022, _DRAW,
                           (-103, -148, 8, -9), _FLOAT),
                p(-16, 6, 37, .19 if soar else .032, _G, _HIGH, _FLOAT), 9, 26)

        spin = c == "gemini"
        height = {"whale": .17, "claude": .012, "chatgpt": .23, "gemini": .26}[c]
        # Keep the supporting leg long. Drive the kick from a folded knee.
        turn = 360 if spin else 0
        # For high kicks scale only the extension above horizontal.
        reach = 90/self.leg + 22 if c in ("claude", "chatgpt") else 98
        kick = ((7, 13, 7), (-reach, -reach+4, 14))
        chamber = ((-7, 9, 6), (-81, 28, 26))
        self.add("Melee_4", 32,
                 (4, p(22, -6, -33, -.105, _G, _DRAW, _KNEES, hip=0 if spin else -16)),
                 (7, p(9, 13, -24, height*.35, _G, _WIDE, chamber, turn=turn*.22)),
                 (10, p(-5, 19, -14, height*.75, _CROSS, _DRAW, chamber, turn=turn*.5)),
                 (13, p(-13, 24, 7, height, _WIDE, _TRAIL, chamber, turn=turn*.78)),
                 (16, p(-21, 26, 23, height, _WIDE, _TRAIL, kick, hip=0 if spin else 13, turn=turn, lash=68)),
                 (19, p(-15, 19, 41, height*.68, _G, _WIDE, kick, hip=0 if spin else 20, turn=turn, lash=41)),
                 (23, p(9, 8, 18, .005, _G, _DRAW, chamber, hip=0 if spin else 9, turn=turn)),
                 (26, p(24, 0, 8, -.1, legs=_KNEES, hip=0 if spin else 4, turn=turn)),
                 finish=({b: (x, y, z+turn) for b, (x, y, z) in self.guard[0].items()},
                         self.guard[1]))

    def skills(self):
        p, c = self.pose, self.char
        coil = p(29, 0, -9, -.14, _DRAW, _DRAW, _KNEES, lash=-48)
        blast = p(27, 0, 0, .028, _PUSH, _PUSH, lash=64, wave=2)
        open_arms = p(-8, 0, 0, .05, _WIDE, _WIDE, _FLOAT, wave=4)
        settle = p(14, 0, 3, -.065, _G, _DRAW, wave=5)
        cross = p(14, 0, -5, -.05, _CROSS, _CROSS)
        self.add("Cast_Forward", 30, (5, cross), (10, coil), (13, blast),
                 (17, p(21, 0, 0, -.01, _PUSH, _PUSH, wave=3)), (24, settle))

        if c in ("whale", "gemini"):
            stars = c == "gemini"
            flick = (-82, -98, 5, 9, -28) if stars else _PUSH
            def bolt(s):
                arms = (flick, _DRAW)[::s]
                return p(14, -6*s, -24*s, .026 if stars else -.03,
                         *arms, lash=32*s, wave=2*s)
            s = 1 if stars else -1
            volley = [(7+4*i, bolt(s*(-1)**i)) for i in range(4 if stars else 2)]
            self.add("Skill_Q", 28, (4, cross), *volley, (22 if stars else 17, settle))
        elif c == "claude":
            self.add("Skill_Q", 26, (5, cross),
                     (8, p(11, 0, 0, .01, (-85, -92, 4, 39, -23),
                           (-85, -92, 4, 39, -23))), (12, open_arms), (19, settle))
        else:
            self.add("Skill_Q", 29, (5, p(-6, 4, -21, 0, _HIP, (-31, -132, 5, -8))),
                     (9, p(8, 3, 21, .02, _HIP, (-88, -91, 0, -4))),
                     (15, p(6, 2, 18, .012, _HIP, _PUSH)), (23, settle))

        if c == "whale":
            heavy = [(5, cross), (10, coil),
                     (13, p(-16, 0, -12, -.09, _TRAIL, _TRAIL, _KNEES, lash=-78)),
                     (16, blast), (19, p(32, 0, 0, -.035, _PUSH, _PUSH, lash=89)),
                     (23, p(19, 0, 0, -.05, _WIDE, _WIDE, lash=-37))]
            tactic = [(5, p(39, -18, -51, -.13, _DRAW, (-26, -43, 8, 38), _KNEES)),
                      (10, p(33, 13, 34, -.11, (-45, -58, 9, 26), _CROSS, lash=54)),
                      (15, open_arms), (19, p(-11, 7, -26, .09, _HIGH, _HIGH, _FLOAT)),
                      (24, p(9, 0, 0, .04, _CROSS, _CROSS, lash=-52))]
        elif c == "claude":
            heavy = [(6, cross), (10, p(-11, 7, -24, .024, _G, _HIGH)),
                     (14, p(-17, 9, -29, .04, _WIDE, _HIGH)),
                     (17, p(21, 0, 14, -.04, _DRAW, _PUSH)),
                     (19, p(48, -8, 29, -.17, _TRAIL, (-33, -39, 4, -4), _KNEES)),
                     (24, p(29, -6, 22, -.09, _DRAW, (-44, -52, 4, -4)))]
            tactic = [(6, p(5, 0, -54, -.04, _CROSS, _G)),
                      (11, p(3, -6, -61, -.065, _G, _DRAW)),
                      (14, p(12, 4, 31, -.02, _HIP, _PUSH)),
                      (21, p(6, 2, 29, 0, _HIP, _PUSH))]
        elif c == "chatgpt":
            heavy = [(6, open_arms), (10, coil),
                     (13, p(66, -6, -15, -.156, _TRAIL, _TRAIL,
                            ((-62, 17, 11), (37, 52, 9)))),
                     (21, p(58, 6, 12, -.11, (55, 37, 59, 0), _TRAIL,
                            ((26, 43, 7), (-54, 19, 8)), wave=4)), (25, settle)]
            def prayer(h, f):
                arm = (-32, f, 9, -41, -10)
                return p(-4, 0, 0, h, arm, arm, _FLOAT, head=(7, 0), wave=h*21)
            tactic = [(5, cross), (9, prayer(.02, -87)), (15, prayer(.13, -114)),
                      (21, prayer(.15, -119)), (25, prayer(.08, -106))]
        else:
            heavy = [(5, coil), (10, p(-31, 8, -16, .18, _CROSS, _CROSS, _FLOAT)),
                     (13, p(-25, 3, 0, .24, _HIGH, _HIGH, _FLOAT)),
                     (16, p(-12, 0, 0, .22, _WIDE, _WIDE, _FLOAT)),
                     (21, open_arms), (24, coil)]
            tactic = [(5, p(14, -9, -21, -.06, _HIP, _CROSS)),
                      (9, p(-5, 14, 11, .03, _HIP, _PUSH)),
                      (12, p(-12, 9, 17, .09, _HIP, (-124, -132, 8, 0), head=(-28, 9))),
                      (22, p(-8, 6, 14, .06, _HIP, _HIGH, head=(-24, 5)))]
        self.add("Skill_E", 35, *heavy, (29, settle))
        self.add("Skill_R", 32, *tactic, (28, settle))
        self.add("Domain_Pose", 46, (6, cross), (10, self.domain(.42, 0)),
                 *((f, self.domain(1, (f-14)/16)) for f in range(14, 31, 4)),
                 (36, self.domain(.52, 1)), (41, settle))

    def domain(self, lift, t):
        w = tau*t
        h = lift*(1+.065*sin(w))
        def float_pose(height, l, r, yaw, chin, tilt):
            return self.pose(-5, tilt*.4, yaw, height*h, l, r, _FLOAT,
                             head=(chin, tilt), wave=w)
        if self.char == "whale":
            flick = (1-cos(2*w))/2
            return float_pose(.16, (-37, -88, 13, -29, 25),
                              (-43-32*flick, -125+35*flick, 7, -16, 24*flick),
                              12+6*sin(w), 9, -7)
        if self.char == "claude":
            return float_pose(.21, _WIDE, _WIDE, 0, -12+2*sin(w), 0)
        if self.char == "chatgpt":
            return float_pose(.24, (3, -26, 17, 0), (-39, -151, 6, -24, -17),
                              13+3*sin(w), -4, 8)
        arc = (-104-16*t, -112-16*t, 28, 42-22*t)
        return float_pose(.31+.09*t, arc, arc, -28+56*t, -18, 6*cos(w))

    def climb(self, w):
        b, c = sin(w), cos(w)
        def arm(d, recovery):
            # Fold the elbow on the way up, then pull through the planted hand.
            fold = max(0, recovery)
            return (_HIGH[0]+45*(1-d)+15*fold, _HIGH[1]+22*(1-d)-10*fold*fold,
                    6*(1-d)+9*fold, -3*(1-d))
        def knee(d, lift):
            return -48-42*d, 20+14*d+16*max(0, lift), 13+6*d
        bones, dz = self.pose(16+3*cos(2*w), -5*c, -9*c, -.032*cos(2*w),
                              arm(c, -b), arm(-c, b), (knee(-c, b), knee(c, -b)),
                              hip=7*c, head=(-8, -2*c), wave=w)
        # Lower the trailing tail while retaining its lateral wave and lag.
        for bone in ("tail.01", "tail.02", "tail.03"):
            x, y, z = bones[bone]
            bones[bone] = (.5*x-15, y, z)
        return bones, dz

    def traversal(self):
        p = self.pose
        self.cycle("Wall_Climb", 24, 3, self.climb)
        grip = self.clips["Wall_Climb"][0][1:]
        press = (-12, -42, 14, -5, -18)
        self.add("Ledge_Mantle", 20,
                 (3, p(25, -3, -5, -.075, _HIGH, _HIGH,
                       ((-53, 38, 12), (-82, 41, 18)), head=(-6, 0), wave=1)),
                 (6, p(32, 0, 0, .25, _PUSH, _PUSH,
                       ((-14, 12, 9), (-73, 24, 21)), wave=2)),
                 (9, p(46, 7, 10, .45, press, press,
                       ((4, 15, 8), (-108, 8, 32)), hip=14, wave=3)),
                 (11, p(41, 9, 13, .52, press, (4, -27, 27, 5),
                        ((12, 26, 10), (-102, -38, 25)), hip=16, wave=3.6)),
                 (14, p(31, 5, 7, .32, (-21, -49, 31, 7), _DRAW,
                        ((-23, 44, 11), (-66, 13, 17)), wave=4.5)),
                 (17, p(15, 1, 2, .07, _G, _G, _KNEES, wave=5.5)),
                 start=grip, finish=self.guard)

        self.add("Wall_Jump", 18,
                 (3, p(31, -4, -7, -.09, _PUSH, _PUSH,
                       ((-76, 36, 13), (-94, 32, 17)), wave=1)),
                 (5, p(-12, -2, -3, .015, (-63, -73, 28, 5), (-61, -72, 30, 5),
                       ((-35, -28, 9), (-43, -34, 11)), wave=1.7)),
                 (7, p(-23, 1, -5, .105, (-24, -31, 62, 9), (-18, -25, 65, 9),
                       ((-9, -7, 10), (-15, -12, 12)), wave=2.4)),
                 (10, p(-7, 5, -10, .15, _WIDE, _WIDE,
                        ((-19, 9, 13), (9, 21, 11)), wave=3.5)),
                 (14, p(7, 8, -16, .075, (-36, -65, 54, 12), (21, -18, 58, 7),
                        ((-54, 21, 16), (11, 39, 10)), wave=5)),
                 start=grip, finish=self.clips["Jump_Air"][0][1:])


def build_clips_for(char_id: str, skirt_style: str = "medium") -> dict:
    """Return fresh ordered lists of (frame, world XYZ degrees, pelvis meters)."""
    if char_id not in ("whale", "claude", "chatgpt", "gemini"):
        raise ValueError(f"Unknown fighter: {char_id!r}")
    if skirt_style not in _SCALES:
        raise ValueError(f"Unknown skirt style: {skirt_style!r}")
    animator = _Animator(char_id, skirt_style)
    animator.movement()
    animator.melee()
    animator.skills()
    animator.traversal()
    return {name: animator.clips[name] for name in CLIPS_ORDER}
