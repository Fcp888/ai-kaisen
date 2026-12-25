import json, os
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import RecordingPen

# simhei.ttf has ultra sharp bold iconic "封禁" strokes; try msyhbd.ttc (index 0) or simhei.ttf
font_path = r"C:\Windows\Fonts\simhei.ttf"
tt = TTFont(font_path)
cmap = tt.getBestCmap()
glyph_set = tt.getGlyphSet()
upm = tt["head"].unitsPerEm

def flatten_glyph(ch):
    pen = RecordingPen()
    glyph_set[cmap[ord(ch)]].draw(pen)
    contours, cur, last = [], [], (0.0, 0.0)
    def add_pt(x, y):
        nx, ny = round(x / upm, 4), round(y / upm, 4)
        if not cur or (abs(cur[-1][0]-nx) > 1e-4 or abs(cur[-1][1]-ny) > 1e-4):
            cur.append([nx, ny])
    for op, args in pen.value:
        if op == "moveTo":
            if cur: contours.append(cur); cur = []
            last = args[0]; add_pt(*last)
        elif op == "lineTo":
            last = args[0]; add_pt(*last)
        elif op == "qCurveTo":
            pts = list(args)
            if pts[-1] is None: continue
            p0 = last
            for i in range(len(pts)-1):
                c = pts[i]
                end = ((c[0]+pts[i+1][0])*0.5, (c[1]+pts[i+1][1])*0.5) if i < len(pts)-2 else pts[-1]
                for step in range(1, 4):
                    t = step / 3.0; mt = 1 - t
                    add_pt(mt*mt*p0[0]+2*mt*t*c[0]+t*t*end[0], mt*mt*p0[1]+2*mt*t*c[1]+t*t*end[1])
                p0 = end
            last = pts[-1]
        elif op == "curveTo":
            p0 = last; c1, c2, end = args
            for step in range(1, 5):
                t = step / 4.0; mt = 1 - t
                add_pt(mt**3*p0[0]+3*mt**2*t*c1[0]+3*mt*t**2*c2[0]+t**3*end[0],
                       mt**3*p0[1]+3*mt**2*t*c1[1]+3*mt*t**2*c2[1]+t**3*end[1])
            last = end
        elif op in ("closePath", "endPath"):
            if cur: contours.append(cur); cur = []
    if cur: contours.append(cur)
    ax = [p[0] for c in contours for p in c]; ay = [p[1] for c in contours for p in c]
    cx, cy = (min(ax)+max(ax))*0.5, (min(ay)+max(ay))*0.5
    sc = 1.0 / max(max(ax)-min(ax), max(ay)-min(ay))
    return [[[round((p[0]-cx)*sc, 4), round((p[1]-cy)*sc, 4)] for p in c] for c in contours if len(c) >= 3]

out = r"D:\antigravity spacework\AI娘化3D格斗\public\assets\fengjin_paths.json"
with open(out, "w", encoding="utf-8") as f:
    json.dump({"font": "simhei.ttf", "chars": {"封": flatten_glyph("封"), "禁": flatten_glyph("禁")}}, f, ensure_ascii=False)
print("Extracted sharp simhei 封禁:", os.path.getsize(out), "B")
