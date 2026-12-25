import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = r"D:\antigravity spacework\AI娘化3D格斗\game\assets\props"
os.makedirs(OUT, exist_ok=True)

# Deep vibrant sapphire blue whale with aqua belly & bright neural cyan markings
W, H = 1024, 512
y = np.linspace(0, 1, H)[:, None]
x = np.linspace(0, 1, W)[None, :]
r = np.clip(0.02 + 0.36 * np.power(y, 2.3), 0, 1)
g = np.clip(0.11 + 0.56 * np.power(y, 1.55) + 0.06 * np.sin(x * 22) * np.exp(-((y-0.48)*6)**2), 0, 1)
b = np.clip(0.46 + 0.48 * np.power(y, 0.95), 0, 1)
pleats = (np.sin(y * 170) > 0.3).astype(np.float32) * np.exp(-((x - 0.28) / 0.24)**2) * np.clip((y - 0.62) / 0.16, 0, 1)
r = r * (1 - 0.28 * pleats); g = g * (1 - 0.22 * pleats); b = b * (1 - 0.10 * pleats)
Image.fromarray((np.stack([r, g, b], axis=-1) * 255).astype(np.uint8), "RGB").save(os.path.join(OUT, "whale_base.png"))

em = Image.new("RGB", (W, H), (0, 0, 0))
draw = ImageDraw.Draw(em)
for k in range(18):
    xx = int(100 + k * 48)
    yy = int(170 + math.sin(k * 0.72) * 52)
    draw.ellipse([xx-18, yy-5, xx+18, yy+5], fill=(20, 215, 255))
for k in range(4):
    pts = [(int(110 + i*105), int(230 + math.sin(i*0.95 + k)*38 + (k-1.5)*22)) for i in range(9)]
    draw.line(pts, fill=(10, 225, 255), width=5)
em = em.filter(ImageFilter.GaussianBlur(radius=5))
d2 = ImageDraw.Draw(em)
d2.ellipse([160, 206, 204, 246], fill=(120, 250, 255))
d2.ellipse([174, 217, 192, 235], fill=(255, 255, 255))
em.save(os.path.join(OUT, "whale_emit.png"))

# Rich high-contrast warning stripe texture for Fengjin stamp frame
SW, SH = 512, 64
sx = np.arange(SW)[None, :]; sy = np.arange(SH)[:, None]
stripe = (((sx + sy) // 24) % 2 == 0).astype(np.float32)
sr = stripe * 0.96 + (1 - stripe) * 0.06
sg = stripe * 0.14 + (1 - stripe) * 0.03
sb = stripe * 0.08 + (1 - stripe) * 0.04
Image.fromarray((np.stack([sr, sg, sb], axis=-1) * 255).astype(np.uint8), "RGB").save(os.path.join(OUT, "fengjin_stripe.png"))

# High-saturation Gemini star gradient: electric royal blue -> vivid violet -> bright magenta
S = 256
yy, xx = np.mgrid[0:S, 0:S]
u = xx / (S - 1); v = yy / (S - 1)
# radial brightness + diagonal hue sweep
dist = np.sqrt((u - 0.5)**2 + (v - 0.5)**2)
t = np.clip(0.55 * u + 0.45 * v, 0, 1)
r = np.clip(0.18 + 0.78 * t + 0.18 * (1 - dist*2), 0, 1)
g = np.clip(0.32 * (1 - t) + 0.12 + 0.16 * (1 - dist*2.2), 0, 1)
b = np.clip(1.00 - 0.10 * t, 0, 1)
Image.fromarray((np.stack([r, g, b], axis=-1) * 255).astype(np.uint8), "RGB").save(os.path.join(OUT, "gemini_star_grad.png"))
print("Rich textures v2 done!")
