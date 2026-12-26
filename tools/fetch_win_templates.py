"""Fetch ONLY Windows x86_64 export templates (+ version.txt) from Godot 4.4.1 .tpz via HTTP Range."""
import os, struct, urllib.request, zlib

URL = "https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_export_templates.tpz"
PROXY = "http://127.0.0.1:7897"
WANT = {
    "templates/version.txt",
    "templates/windows_release_x86_64.exe",
    "templates/windows_release_x86_64_console.exe",
    "templates/windows_debug_x86_64.exe",
    "templates/windows_debug_x86_64_console.exe",
}
OUT_DIRS = [
    r"D:\antigravity spacework\AI娘化3D格斗\tools\godot_templates",
    os.path.join(os.environ.get("APPDATA", ""), r"Godot\export_templates\4.4.1.stable"),
]

opener = urllib.request.build_opener(urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}))

def fetch(s, e):
    req = urllib.request.Request(URL, headers={"Range": f"bytes={s}-{e}", "User-Agent": "Mozilla/5.0"})
    with opener.open(req, timeout=60) as resp:
        return resp.read()

def main():
    head = urllib.request.Request(URL, method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
    with opener.open(head, timeout=30) as r:
        total = int(r.headers["Content-Length"])
    print(f"Remote .tpz total: {total/1048576:.2f} MB", flush=True)
    tail = fetch(total - 65536, total - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    cd_size, cd_off = struct.unpack_from("<II", tail, eocd + 12)
    cd = fetch(cd_off, cd_off + cd_size - 1)
    for d in OUT_DIRS:
        os.makedirs(d, exist_ok=True)
    pos = 0
    while pos < len(cd) and cd[pos:pos+4] == b"PK\x01\x02":
        method = struct.unpack_from("<H", cd, pos + 10)[0]
        csz, usz, fnl, exl, cml = struct.unpack_from("<IIHHH", cd, pos + 20)
        lfh_off = struct.unpack_from("<I", cd, pos + 42)[0]
        name = cd[pos+46:pos+46+fnl].decode("utf-8", "replace")
        pos += 46 + fnl + exl + cml
        if name not in WANT:
            continue
        base = os.path.basename(name)
        print(f"Fetching {base}: method={method} comp={csz/1048576:.2f}MB uncomp={usz/1048576:.2f}MB", flush=True)
        lfh = fetch(lfh_off, lfh_off + 29)
        l_fnl, l_exl = struct.unpack_from("<HH", lfh, 26)
        data_off = lfh_off + 30 + l_fnl + l_exl
        # Download compressed stream in 2 MB chunks with retries for robustness
        buf = bytearray()
        cur = data_off
        end = data_off + csz - 1
        while cur <= end:
            ce = min(end, cur + 4 * 1024 * 1024 - 1)
            for att in range(5):
                try:
                    part = fetch(cur, ce)
                    buf.extend(part)
                    cur += len(part)
                    break
                except Exception as exc:
                    if att == 4:
                        raise
                    print(f"  retry {att+1} on {base}: {exc}", flush=True)
            print(f"  {base}: {len(buf)*100/max(csz,1):.0f}%", flush=True)
        raw = bytes(buf) if method == 0 else zlib.decompress(bytes(buf), -zlib.MAX_WBITS)
        assert len(raw) == usz, f"size mismatch {len(raw)} != {usz}"
        for d in OUT_DIRS:
            with open(os.path.join(d, base), "wb") as f:
                f.write(raw)
        print(f"  SAVED {base} ({len(raw)} bytes)", flush=True)
    print("ALL_WIN_TEMPLATES_OK", flush=True)

if __name__ == "__main__":
    main()
