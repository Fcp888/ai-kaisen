import os, sys, time, urllib.request, ssl
from concurrent.futures import ThreadPoolExecutor, as_completed

PROXY = "http://127.0.0.1:7897"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}))
urllib.request.install_opener(opener)

def get_info(url):
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
    try:
        with opener.open(req, timeout=20) as r:
            cl = int(r.headers.get("Content-Length", "0"))
            ar = r.headers.get("Accept-Ranges", "")
            return cl, r.geturl(), ("bytes" in ar.lower())
    except Exception:
        req2 = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Range": "bytes=0-1"})
        with opener.open(req2, timeout=25) as r:
            cr = r.headers.get("Content-Range", "")
            cl = int(cr.split("/")[-1]) if "/" in cr else int(r.headers.get("Content-Length", "0"))
            return cl, r.geturl(), ("bytes" in cr.lower() or cl > 0)

def dl_chunk(url, start, end, part_path):
    if os.path.exists(part_path) and os.path.getsize(part_path) == (end - start + 1):
        return end - start + 1
    for attempt in range(5):
        try:
            have = os.path.getsize(part_path) if os.path.exists(part_path) else 0
            s = start + have
            if s > end:
                return end - start + 1
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Range": f"bytes={s}-{end}"})
            with opener.open(req, timeout=30) as r:
                mode = "ab" if have > 0 else "wb"
                with open(part_path, mode) as f:
                    while True:
                        buf = r.read(65536)
                        if not buf:
                            break
                        f.write(buf)
            if os.path.getsize(part_path) == (end - start + 1):
                return end - start + 1
        except Exception as e:
            time.sleep(0.8 * (attempt + 1))
    raise RuntimeError(f"Chunk failed {start}-{end}")

def download(url, dest, threads=10):
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if os.path.exists(dest) and os.path.getsize(dest) > 100000:
        print(f"SKIP {os.path.basename(dest)} already {os.path.getsize(dest)} B")
        return
    t0 = time.time()
    total, final_url, ok = get_info(url)
    print(f"DL {os.path.basename(dest)}: {total/1048576:.2f} MB (range={ok}, threads={threads})", flush=True)
    if not ok or total < 500000:
        req = urllib.request.Request(final_url, headers={"User-Agent": "Mozilla/5.0"})
        with opener.open(req, timeout=60) as r, open(dest, "wb") as f:
            while True:
                b = r.read(65536)
                if not b: break
                f.write(b)
        print(f"DONE {os.path.basename(dest)}: {os.path.getsize(dest)/1048576:.2f} MB in {time.time()-t0:.1f}s", flush=True)
        return
    part_dir = dest + ".parts"
    os.makedirs(part_dir, exist_ok=True)
    chunk_sz = max(512 * 1024, (total + threads - 1) // threads)
    tasks = []
    idx = 0
    for s in range(0, total, chunk_sz):
        e = min(total - 1, s + chunk_sz - 1)
        tasks.append((s, e, os.path.join(part_dir, f"p{idx:03d}")))
        idx += 1
    done = 0
    with ThreadPoolExecutor(max_workers=threads) as ex:
        futs = [ex.submit(dl_chunk, final_url, s, e, p) for s, e, p in tasks]
        for fut in as_completed(futs):
            done += fut.result()
            spd = (done / 1048576) / max(time.time() - t0, 0.1)
            print(f"  {os.path.basename(dest)}: {done*100/total:.0f}% ({spd:.2f} MB/s)", flush=True)
    with open(dest, "wb") as out:
        for _, _, p in tasks:
            with open(p, "rb") as f:
                out.write(f.read())
    for _, _, p in tasks:
        try: os.remove(p)
        except Exception: pass
    try: os.rmdir(part_dir)
    except Exception: pass
    print(f"DONE {os.path.basename(dest)}: {total/1048576:.2f} MB in {time.time()-t0:.1f}s", flush=True)

if __name__ == "__main__":
    mode = sys.argv[1]
    base = r"D:\antigravity spacework\AI娘化3D格斗"
    if mode == "godot":
        download("https://github.com/Kinemiq/free-game-animations/releases/download/v1.0/KinemIQ_Free_Animations_CC0_GLB.zip",
                 os.path.join(base, r"tools\downloads\KinemIQ_Free_Animations_CC0_GLB.zip"), threads=4)
        download("https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_win64.exe.zip",
                 os.path.join(base, r"tools\downloads\Godot_v4.4.1-stable_win64.exe.zip"), threads=12)
    elif mode == "chars":
        for name in ["whale-adult.zip", "claude-adult.zip", "chatgpt-adult.zip", "gemini.zip"]:
            download(f"https://github.com/ningfangtianwai-pixel/ai-girls-3d/releases/download/v1.0.0/{name}",
                     os.path.join(base, rf"assets\raw_zips\{name}"), threads=10)
    elif mode == "templates":
        download("https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_export_templates.tpz",
                 os.path.join(base, r"tools\downloads\Godot_v4.4.1-stable_export_templates.tpz"), threads=12)
