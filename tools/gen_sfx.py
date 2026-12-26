import os, math, wave
import numpy as np

SR = 44100
OUT = r"D:\antigravity spacework\AI娘化3D格斗\game\assets\audio"
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(42)

def save_wav(name, sig, gain=0.85):
    sig = np.asarray(sig, dtype=np.float32)
    if sig.ndim == 1:
        sig = np.stack([sig, sig], axis=1)
    peak = np.max(np.abs(sig)) + 1e-6
    sig = np.clip(sig * (gain / peak), -1.0, 1.0)
    data = (sig * 32767.0).astype(np.int16)
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(data.tobytes())
    print(f"WAV {name}: {len(sig)/SR:.2f}s ({os.path.getsize(path)} B)")

def env_ad(n, a=0.005, d=0.2, p=2.0):
    t = np.arange(n) / SR
    att = np.clip(t / max(a, 1e-4), 0, 1)
    dec = np.exp(-t / max(d, 1e-4) * p)
    return att * dec

def lp(sig, alpha=0.15):
    out = np.zeros_like(sig)
    y = 0.0
    for i in range(len(sig)):
        y += alpha * (sig[i] - y)
        out[i] = y
    return out

def stereo_spread(mono, delay_ms=9.0, width=0.35):
    d = int(SR * delay_ms / 1000.0)
    r = np.roll(mono, d)
    return np.stack([mono * (1 - width*0.3) + r * (width*0.3), r * (1 - width*0.2) + mono * (width*0.2)], axis=1)

# 1. Punch whoosh
n = int(SR * 0.16); t = np.arange(n) / SR
noise = rng.normal(0, 1, n)
swept = lp(noise, 0.28) * env_ad(n, 0.02, 0.08, 1.8) + np.sin(2*np.pi*(220 - 110*t/0.16)*t) * env_ad(n, 0.01, 0.05, 2.2) * 0.25
save_wav("whoosh_light.wav", stereo_spread(swept, 5), 0.72)

# 2. Heavy kick whoosh
n = int(SR * 0.28); t = np.arange(n) / SR
noise = rng.normal(0, 1, n)
swept = lp(noise, 0.18) * env_ad(n, 0.03, 0.14, 1.6) + np.sin(2*np.pi*(160 - 95*t/0.28)*t) * env_ad(n, 0.015, 0.10, 2.0) * 0.45
save_wav("whoosh_heavy.wav", stereo_spread(swept, 8), 0.85)

# 3. Light punch hit
n = int(SR * 0.18); t = np.arange(n) / SR
f = 180 * np.exp(-t * 28) + 48
body = np.sin(2*np.pi*np.cumsum(f)/SR) * env_ad(n, 0.002, 0.06, 2.2)
crack = lp(rng.normal(0, 1, n), 0.5) * env_ad(n, 0.001, 0.025, 2.8) * 0.7
save_wav("hit_light.wav", stereo_spread(body + crack, 3), 0.9)

# 4. Heavy kick / slam hit
n = int(SR * 0.34); t = np.arange(n) / SR
f = 240 * np.exp(-t * 20) + 34
sub = np.sin(2*np.pi*np.cumsum(f)/SR) * env_ad(n, 0.002, 0.14, 2.0)
crunch = np.tanh(lp(rng.normal(0, 1, n), 0.35) * 3.0) * env_ad(n, 0.001, 0.06, 2.2) * 0.65
save_wav("hit_heavy.wav", stereo_spread(sub + crunch, 6), 0.95)

# 5. DeepSeek Giant Whale Call + Splash Roar (2.0s)
n = int(SR * 2.0); t = np.arange(n) / SR
# Resonant descending/rising whale song + harmonic water roar
f_whale = 410 - 190*np.sin(np.pi * t / 1.4) + 18*np.sin(2*np.pi*5.2*t)
ph = 2*np.pi*np.cumsum(f_whale)/SR
whale = (np.sin(ph) * 0.7 + np.sin(2*ph) * 0.25 + np.sin(3*ph) * 0.12) * np.sin(np.pi * np.clip(t/1.8, 0, 1))**0.8
sub_boom = np.sin(2*np.pi*(72 - 32*t/2.0)*t) * env_ad(n, 0.06, 0.95, 1.5) * 0.9
splash = lp(rng.normal(0, 1, n), 0.12) * env_ad(n, 0.08, 0.85, 1.4) * 0.85
save_wav("skill_whale.wav", stereo_spread(whale * 0.7 + sub_boom + splash, 14, 0.55), 0.95)

# 6. Whale impact tsunami explosion
n = int(SR * 1.1); t = np.arange(n) / SR
boom = np.sin(2*np.pi*(120*np.exp(-t*5)+28)*t) * env_ad(n, 0.005, 0.45, 1.8)
roar = lp(rng.normal(0, 1, n), 0.22) * env_ad(n, 0.01, 0.52, 1.5) * 0.95
save_wav("impact_whale.wav", stereo_spread(boom + roar, 12, 0.5), 0.96)

# 7. Claude "封禁" heavy steel stamp + electric ban buzzer (1.2s)
n = int(SR * 1.2); t = np.arange(n) / SR
gong = (np.sin(2*np.pi*110*t) + 0.6*np.sin(2*np.pi*165*t) + 0.45*np.sin(2*np.pi*277*t) + 0.35*np.sin(2*np.pi*418*t)) * env_ad(n, 0.003, 0.55, 2.0)
slam = np.sin(2*np.pi*(260*np.exp(-t*18)+40)*t) * env_ad(n, 0.002, 0.18, 2.0) * 1.2
buzz = np.sign(np.sin(2*np.pi*92*t)) * env_ad(n, 0.004, 0.25, 2.8) * 0.32
zap = lp(rng.normal(0, 1, n), 0.6) * env_ad(n, 0.001, 0.12, 2.4) * 0.45
save_wav("skill_fengjin.wav", stereo_spread(gong*0.65 + slam + buzz + zap, 10, 0.45), 0.95)

# 8. Claude ban hit / silence seal chime
n = int(SR * 0.9); t = np.arange(n) / SR
seal = (np.sin(2*np.pi*98*t) + 0.5*np.sin(2*np.pi*147*t) + 0.35*np.sin(2*np.pi*440*t)*np.exp(-t*8)) * env_ad(n, 0.002, 0.4, 2.0)
slam = np.tanh(lp(rng.normal(0, 1, n), 0.4) * 2.5) * env_ad(n, 0.001, 0.14, 2.2) * 0.8
save_wav("impact_fengjin.wav", stereo_spread(seal + slam, 8, 0.4), 0.95)

# 9. ChatGPT "算力碾压" Domain Expansion (Unlimited Void vibes, 2.6s)
n = int(SR * 2.6); t = np.arange(n) / SR
bass_drop = np.sin(2*np.pi*np.cumsum(140*np.exp(-t*2.4)+29)/SR) * env_ad(n, 0.02, 1.4, 1.6) * 1.15
glass_shatter = np.zeros(n)
for freq in [880, 1318, 1760, 2349, 3136, 4186]:
    glass_shatter += np.sin(2*np.pi*(freq + 40*np.sin(2*np.pi*9*t))*t) * env_ad(n, 0.04, 0.9, 1.8) * 0.14
void_drone = (np.sin(2*np.pi*55*t) + 0.6*np.sin(2*np.pi*82.4*t) + 0.4*np.sin(2*np.pi*110.5*t)) * np.sin(np.pi*np.clip(t/2.6,0,1)) * 0.55
whoosh_rev = lp(rng.normal(0, 1, n), 0.25) * np.clip(t/0.45, 0, 1) * np.exp(-np.maximum(t-0.45,0)*2.2) * 0.75
save_wav("skill_domain.wav", stereo_spread(bass_drop + glass_shatter + void_drone + whoosh_rev, 18, 0.7), 0.95)

# 10. Domain shatter / white-hole collapse (1.3s)
n = int(SR * 1.3); t = np.arange(n) / SR
boom = np.sin(2*np.pi*np.cumsum(180*np.exp(-t*7)+30)/SR) * env_ad(n, 0.002, 0.6, 1.8) * 1.1
shimmer = (np.sin(2*np.pi*1046*t) + 0.6*np.sin(2*np.pi*1568*t) + 0.4*np.sin(2*np.pi*2093*t)) * env_ad(n, 0.01, 0.55, 2.0) * 0.35
burst = lp(rng.normal(0, 1, n), 0.35) * env_ad(n, 0.002, 0.32, 2.0) * 0.85
save_wav("impact_domain.wav", stereo_spread(boom + shimmer + burst, 12, 0.6), 0.95)

# 11. Gemini Star Volley (sparkling purple cosmic chime)
n = int(SR * 0.42); t = np.arange(n) / SR
ch = (np.sin(2*np.pi*988*t) + 0.7*np.sin(2*np.pi*1480*t) + 0.45*np.sin(2*np.pi*2217*t)) * env_ad(n, 0.004, 0.16, 2.2)
swish = lp(rng.normal(0, 1, n), 0.55) * env_ad(n, 0.004, 0.08, 2.6) * 0.35
save_wav("skill_star.wav", stereo_spread(ch + swish, 9, 0.6), 0.85)

# 12. Gemini Supernova Barrage
n = int(SR * 1.5); t = np.arange(n) / SR
notes = [523, 659, 784, 1046, 1318, 1568, 2093]
arp = np.zeros(n)
for i, fn in enumerate(notes):
    s = int(i * 0.09 * SR)
    m = n - s
    if m > 0:
        tt = np.arange(m) / SR
        arp[s:] += np.sin(2*np.pi*fn*tt) * env_ad(m, 0.005, 0.38, 2.0) * 0.28
bass = np.sin(2*np.pi*(90*np.exp(-t*3)+40)*t) * env_ad(n, 0.01, 0.7, 1.6) * 0.6
save_wav("skill_supernova.wav", stereo_spread(arp + bass, 14, 0.65), 0.92)

# 13. Dodge dash swoosh
n = int(SR * 0.22); t = np.arange(n) / SR
d = lp(rng.normal(0, 1, n), 0.42) * env_ad(n, 0.015, 0.09, 2.0) + np.sin(2*np.pi*(360-200*t/0.22)*t)*env_ad(n,0.01,0.08,2.4)*0.25
save_wav("dodge.wav", stereo_spread(d, 7, 0.45), 0.75)

# 14. Shield activate
n = int(SR * 0.55); t = np.arange(n) / SR
sh = (np.sin(2*np.pi*440*t) + 0.5*np.sin(2*np.pi*660*t) + 0.35*np.sin(2*np.pi*880*t)) * env_ad(n, 0.01, 0.28, 1.8)
save_wav("shield.wav", stereo_spread(sh, 10, 0.5), 0.78)

# 15. Buff / R1 Deep Think charge
n = int(SR * 0.85); t = np.arange(n) / SR
f = 220 + 520 * (t/0.85)**1.5
bf = (np.sin(2*np.pi*np.cumsum(f)/SR) + 0.4*np.sin(2*np.pi*np.cumsum(f*1.5)/SR)) * np.sin(np.pi*np.clip(t/0.85,0,1))
save_wav("buff.wav", stereo_spread(bf, 11, 0.55), 0.8)

# 16. UI Click & KO Bell
n = int(SR * 0.08); t = np.arange(n) / SR
save_wav("ui_click.wav", np.sin(2*np.pi*820*t)*env_ad(n,0.002,0.03,2.5), 0.55)
n = int(SR * 1.8); t = np.arange(n) / SR
ko = (np.sin(2*np.pi*196*t) + 0.8*np.sin(2*np.pi*293.7*t) + 0.55*np.sin(2*np.pi*392*t) + 0.4*np.sin(2*np.pi*587.3*t)) * env_ad(n, 0.005, 0.9, 1.6)
save_wav("ko.wav", stereo_spread(ko, 16, 0.55), 0.95)

# 17. Parkour & Stage interaction SFX
n = int(SR * 0.12); t = np.arange(n) / SR
cs = lp(rng.normal(0, 1, n), 0.35) * env_ad(n, 0.004, 0.04, 2.5) * 0.7 + np.sin(2*np.pi*(140-60*t/0.12)*t)*env_ad(n,0.002,0.05,2.4)*0.4
save_wav("climb_step.wav", stereo_spread(cs, 4, 0.3), 0.65)

n = int(SR * 0.24); t = np.arange(n) / SR
mt = lp(rng.normal(0, 1, n), 0.30) * env_ad(n, 0.015, 0.10, 1.9) * 0.55 + np.sin(2*np.pi*(180+190*t/0.24)*t)*env_ad(n,0.008,0.12,1.8)*0.45
save_wav("mantle.wav", stereo_spread(mt, 6, 0.4), 0.75)

n = int(SR * 0.55); t = np.arange(n) / SR
f_jp = 180 + 780 * (t / 0.55) ** 1.4
jp = np.sin(2*np.pi*np.cumsum(f_jp)/SR) * env_ad(n, 0.01, 0.28, 1.7) * 0.65 + lp(rng.normal(0, 1, n), 0.28) * env_ad(n, 0.02, 0.34, 1.6) * 0.65
save_wav("jump_pad.wav", stereo_spread(jp, 11, 0.55), 0.88)

n = int(SR * 0.68); t = np.arange(n) / SR
pb_sub = np.sin(2*np.pi*np.cumsum(160*np.exp(-t*8)+34)/SR) * env_ad(n, 0.002, 0.30, 1.9) * 1.0
pb_crack = np.tanh(lp(rng.normal(0, 1, n), 0.52) * 2.4) * env_ad(n, 0.002, 0.22, 2.0) * 0.8
pb_sh = (np.sin(2*np.pi*1320*t) + 0.5*np.sin(2*np.pi*1980*t)) * env_ad(n, 0.003, 0.20, 2.4) * 0.28
save_wav("pillar_break.wav", stereo_spread(pb_sub + pb_crack + pb_sh, 10, 0.5), 0.94)

n = int(SR * 0.36); t = np.arange(n) / SR
po = (np.sin(2*np.pi*660*t) * env_ad(n, 0.004, 0.14, 2.2) + np.sin(2*np.pi*990*t) * env_ad(n, 0.04, 0.20, 2.0) * 0.8 + np.sin(2*np.pi*1320*t) * env_ad(n, 0.08, 0.22, 2.0) * 0.6)
save_wav("pickup_orb.wav", stereo_spread(po, 8, 0.55), 0.82)
print("All SFX synthesized!")
