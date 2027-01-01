extends RefCounted
## 四角色专属听觉签名单一真源（音高基准、滤波器风格、包络、和声偏移与轻量 PCM 特征音合成）。

const RATE: int = 22050
const PEAK_CEILING: float = 0.90
const SOFT_KNEE: float = 0.82
const GEMINI_ARP: Array[float] = [1046.5, 1318.51, 1567.98, 1975.53]
const GEMINI_SEL: Array[float] = [1046.5, 1567.98, 2093.0]

const PROFILES: Dictionary = {
	"whale": {"pitch_bias": 0.86, "domain_pitch": 0.96, "filter_style": "lowpass_bubble", "env_attack": 0.018, "env_decay": 5.5, "base_hz": 180.0, "harmonic_ratios": [1.0, 1.5, 0.5], "trim_db": -3.5},
	"claude": {"pitch_bias": 1.04, "domain_pitch": 1.02, "filter_style": "highpass_crisp", "env_attack": 0.003, "env_decay": 16.0, "base_hz": 220.0, "harmonic_ratios": [1.0, 1.84, 2.76], "trim_db": -3.0},
	"chatgpt": {"pitch_bias": 0.94, "domain_pitch": 0.98, "filter_style": "bandpass_brass", "env_attack": 0.010, "env_decay": 7.0, "base_hz": 130.0, "harmonic_ratios": [1.0, 1.25, 1.5, 2.0], "trim_db": -2.5},
	"gemini": {"pitch_bias": 1.16, "domain_pitch": 1.05, "filter_style": "shimmer_prism", "env_attack": 0.004, "env_decay": 14.0, "base_hz": 1046.5, "harmonic_ratios": [1.0, 1.2599, 1.4983, 1.8877], "trim_db": -4.0},
}
const KIND_DURATIONS: Dictionary = {"whoosh": 0.14, "hit": 0.16, "cast": 0.28, "domain": 0.42, "select": 0.18}
const KIND_COOLDOWNS_MS: Dictionary = {"whoosh": 45, "hit": 45, "cast": 65, "domain": 120, "select": 55}
const KIND_MAP: Dictionary = {
	"whoosh": {"base": "whoosh", "pitch": 1.00, "db": -2.5, "jitter": 0.04},
	"melee": {"base": "whoosh", "pitch": 1.02, "db": -3.0, "jitter": 0.045},
	"hit": {"base": "hit", "pitch": 1.00, "db": -1.5, "jitter": 0.035},
	"cast": {"base": "cast", "pitch": 1.00, "db": -1.0, "jitter": 0.03},
	"q": {"base": "cast", "pitch": 1.08, "db": -2.0, "jitter": 0.03},
	"e": {"base": "cast", "pitch": 0.96, "db": -0.5, "jitter": 0.025},
	"r": {"base": "domain", "pitch": 1.06, "db": -0.5, "jitter": 0.02},
	"domain": {"base": "domain", "pitch": 1.00, "db": 0.0, "jitter": 0.0},
	"clash": {"base": "domain", "pitch": 1.14, "db": 0.5, "jitter": 0.0},
	"select": {"base": "select", "pitch": 1.00, "db": -2.5, "jitter": 0.0},
	"ready": {"base": "select", "pitch": 1.12, "db": -4.0, "jitter": 0.0},
}

static func normalize_char_id(char_id: String) -> String:
	var cid: String = char_id.strip_edges().to_lower()
	return cid if PROFILES.has(cid) else ""

static func get_profile(char_id: String) -> Dictionary:
	var cid: String = normalize_char_id(char_id)
	return PROFILES[cid] if not cid.is_empty() else {}

static func get_pitch_bias(char_id: String) -> float:
	var cid: String = normalize_char_id(char_id)
	return float(PROFILES[cid]["pitch_bias"]) if not cid.is_empty() else 1.0

static func get_harmonic_ratios(char_id: String) -> Array:
	var cid: String = normalize_char_id(char_id)
	return PROFILES[cid]["harmonic_ratios"] if not cid.is_empty() else [1.0]

static func resolve_kind(kind: String) -> Dictionary:
	var k: String = kind.strip_edges().to_lower()
	return KIND_MAP[k] if KIND_MAP.has(k) else KIND_MAP["cast"]

static func stream_key(char_id: String, base_kind: String) -> String:
	return "sig_%s_%s" % [char_id, base_kind]

static func get_cooldown_ms(sfx_key: String) -> int:
	if not sfx_key.begins_with("sig_"):
		return 0
	var parts: PackedStringArray = sfx_key.split("_")
	return int(KIND_COOLDOWNS_MS.get(parts[parts.size() - 1] if parts.size() >= 3 else "", 55))

static func get_trim_db(sfx_key: String) -> float:
	if not sfx_key.begins_with("sig_"):
		return 0.0
	var parts: PackedStringArray = sfx_key.split("_")
	var cid: String = parts[1] if parts.size() >= 3 else ""
	return float(PROFILES[cid]["trim_db"]) if PROFILES.has(cid) else -3.0

static func ensure_stream(streams: Dictionary, char_id: String, base_kind: String) -> String:
	var cid: String = normalize_char_id(char_id)
	if cid.is_empty():
		return ""
	var bk: String = base_kind if KIND_DURATIONS.has(base_kind) else "cast"
	var key: String = stream_key(cid, bk)
	if not (streams.get(key) is AudioStreamWAV):
		streams[key] = build_wave(cid, bk)
	return key

static func build_wave(char_id: String, base_kind: String) -> AudioStreamWAV:
	var cid: String = normalize_char_id(char_id)
	var bk: String = base_kind if KIND_DURATIONS.has(base_kind) else "cast"
	var dur: float = float(KIND_DURATIONS.get(bk, 0.24))
	var frames: int = maxi(1, roundi(dur * RATE))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(frames)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(cid + "_" + bk)
	var st: Array[float] = [0.0, 0.0]
	var dc_sum: float = 0.0
	for i: int in range(frames):
		var t: float = float(i) / float(RATE)
		var u: float = t / dur
		var s: float = _synth_sample(cid, bk, t, u, rng.randf_range(-1.0, 1.0), st)
		s *= smoothstep(0.0, 0.004, t) * (1.0 - smoothstep(0.86, 1.0, u))
		samples[i] = s
		dc_sum += s
	return _encode_wav(samples, frames, dur, dc_sum / float(frames))

static func _synth_sample(cid: String, bk: String, t: float, u: float, white: float, st: Array[float]) -> float:
	match cid:
		"whale": return _sample_whale(bk, t, u, white, st)
		"claude": return _sample_claude(bk, t, u, white, st)
		"chatgpt": return _sample_chatgpt(bk, t, u, white, st)
		"gemini": return _sample_gemini(bk, t, u, white)
	return 0.0

static func _sample_whale(bk: String, t: float, u: float, white: float, st: Array[float]) -> float:
	var lp: float = lerpf(st[0], white, 0.10 + 0.14 * u)
	st[0] = lp
	if bk == "whoosh":
		return (lp * 0.55 + 0.45 * sin(TAU * (115.0 * t + 140.0 * t * t))) * sin(PI * u)
	if bk == "hit":
		return 0.62 * sin(TAU * (220.0 * t + 625.0 * t * t)) * exp(-14.0 * t) + 0.38 * sin(TAU * 92.0 * t) * exp(-20.0 * t)
	var glide_hz: float = lerpf(lerpf(180.0, 310.0, smoothstep(0.0, 0.45, u)), 138.0, smoothstep(0.45, 1.0, u))
	var phase: float = TAU * glide_hz * t
	var whale_call: float = sin(phase + 0.32 * sin(phase * 1.5)) * sin(PI * u)
	if bk == "select":
		return 0.55 * sin(TAU * (210.0 * t + 510.0 * t * t)) * exp(-11.0 * t) + 0.35 * whale_call
	var bubble: float = sin(TAU * (250.0 * t + 520.0 * t * t)) * exp(-16.0 * maxf(0.0, t - 0.12))
	var sub_dive: float = 0.34 * sin(TAU * (74.0 - 18.0 * u) * t) if bk == "domain" else 0.18 * lp
	return 0.62 * whale_call + 0.24 * bubble + sub_dive

static func _sample_claude(bk: String, t: float, u: float, white: float, st: Array[float]) -> float:
	var lp: float = lerpf(st[0], white, 0.18)
	st[0] = lp
	var hp: float = white - lp
	if bk == "whoosh":
		return (0.62 * hp + 0.38 * sin(TAU * (2300.0 * t - 2600.0 * t * t))) * exp(-16.0 * t)
	var tap_t: float = t if (bk != "domain" or t < 0.15) else (t - 0.15)
	var thump: float = sin(TAU * (115.0 * tap_t - 90.0 * tap_t * tap_t)) * exp(-28.0 * tap_t)
	var ring: float = (0.55 * sin(TAU * 1850.0 * tap_t) + 0.35 * sin(TAU * 3400.0 * tap_t)) * exp(-20.0 * tap_t)
	if bk == "hit" or bk == "select":
		return 0.48 * thump + 0.58 * ring
	var bronze: float = 0.26 * sin(TAU * 2775.0 * tap_t) * exp(-11.0 * tap_t) if bk == "domain" else 0.0
	return 0.44 * thump + 0.50 * ring + 0.36 * hp * exp(-24.0 * t) + bronze

static func _sample_chatgpt(bk: String, t: float, u: float, white: float, st: Array[float]) -> float:
	var air: float = lerpf(st[0], white, 0.26)
	var low: float = lerpf(st[1], air, 0.08)
	st[0] = air
	st[1] = low
	var fifth: float = 0.46 * sin(TAU * 261.63 * t) + 0.38 * sin(TAU * 392.00 * t) + 0.22 * sin(TAU * 523.25 * t)
	if bk == "whoosh":
		return ((air - low) * 0.65 + 0.40 * sin(TAU * (135.0 - 30.0 * u) * t)) * sin(PI * u)
	if bk == "hit" or bk == "select":
		return fifth * exp(-11.0 * t) + 0.20 * sin(TAU * 130.81 * t) * exp(-16.0 * t)
	var f0: float = lerpf(132.0, 92.0, u)
	var roar: float = 0.52 * sin(TAU * f0 * t) + 0.28 * sin(TAU * f0 * 2.0 * t) + 0.16 * sin(TAU * f0 * 3.0 * t) + 0.18 * (air - low)
	var majestic: float = 0.22 * sin(TAU * 329.63 * t) if bk == "domain" else 0.0
	return 0.60 * roar * smoothstep(0.0, 0.03, u) * exp(-3.4 * t) + (0.44 * fifth + majestic) * exp(-4.8 * t)

static func _sample_gemini(bk: String, t: float, u: float, white: float) -> float:
	if bk == "whoosh":
		return 0.40 * white * exp(-14.0 * t) + 0.55 * sin(TAU * (2700.0 * t + 2400.0 * t * t)) * sin(PI * u)
	if bk == "hit":
		var hz: float = 1760.0 if t < 0.048 else 2637.02
		var lt: float = t if t < 0.048 else (t - 0.048)
		return (0.68 * sin(TAU * hz * lt) + 0.26 * sin(TAU * hz * 2.0 * lt)) * exp(-20.0 * lt)
	var notes: Array[float] = GEMINI_SEL if bk == "select" else GEMINI_ARP
	var step_sec: float = 0.038 if bk == "select" else 0.032
	var idx: int = mini(int(t / step_sec), notes.size() - 1)
	var nt: float = t - float(idx) * step_sec
	var bell: float = (0.62 * sin(TAU * notes[idx] * nt) + 0.28 * sin(TAU * notes[idx] * 1.004 * nt)) * exp(-17.0 * nt)
	if bk == "domain":
		var tail: float = (0.28 * sin(TAU * 2093.0 * t) + 0.24 * sin(TAU * 2102.0 * t) + 0.18 * sin(TAU * 3136.0 * t))
		return bell + tail * smoothstep(0.20, 0.55, u) * exp(-5.0 * t)
	return bell

static func _encode_wav(samples: PackedFloat32Array, frames: int, dur: float, dc: float) -> AudioStreamWAV:
	var peak: float = 0.0
	for i: int in range(frames):
		var t: float = float(i) / float(RATE)
		var v: float = (samples[i] - dc) * smoothstep(0.0, 0.002, t) * (1.0 - smoothstep(0.985, 1.0, t / dur))
		samples[i] = v
		peak = maxf(peak, absf(v))
	var gain: float = PEAK_CEILING / peak if peak > PEAK_CEILING else 1.0
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(frames * 2)
	for i: int in range(frames):
		var v: float = samples[i] * gain
		var av: float = absf(v)
		if av > SOFT_KNEE:
			var span: float = PEAK_CEILING - SOFT_KNEE
			v = signf(v) * (SOFT_KNEE + span * tanh((av - SOFT_KNEE) / span))
		pcm.encode_s16(i * 2, roundi(clampf(v, -0.95, 0.95) * 30000.0))
	var wave: AudioStreamWAV = AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.stereo = false
	wave.data = pcm
	return wave
