#!/usr/bin/env python3
"""Teste de fumaça do torrentcapitald: autenticação, recusa de 0.0.0.0, rotas básicas."""
import json, os, socket, subprocess, sys, tempfile, time, urllib.error, urllib.request

binary = sys.argv[1]
token = "t" * 40

_tmp = tempfile.TemporaryDirectory()  # vive até o fim do script

def run(env_extra):
    d = tempfile.mkdtemp(dir=_tmp.name)
    dl, st = os.path.join(d, "dl"), os.path.join(d, "st")
    os.mkdir(dl)
    env = {"TC_DOWNLOAD_DIR": dl, "TC_STATE_DIR": st, "PATH": os.environ["PATH"], **env_extra}
    return subprocess.Popen([binary], env=env, stderr=subprocess.PIPE, text=True), dl

# 1. recusas de configuração
for bad in ({"TC_API_LISTEN": "0.0.0.0:7878", "TC_API_TOKEN": token},
            {"TC_API_LISTEN": "127.0.0.1:7878"},
            {"TC_API_LISTEN": "127.0.0.1:7878", "TC_API_TOKEN": "curto"}):
    p, _ = run(bad)
    p.wait(timeout=20)
    assert p.returncode != 0, f"deveria recusar {bad}"
    print("recusou:", p.stderr.read().strip())

# 2. servidor de verdade
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
base = f"http://127.0.0.1:{port}"
p, dl = run({"TC_API_LISTEN": f"127.0.0.1:{port}", "TC_API_TOKEN": token})

def call(path, method="GET", auth=True, data=None, ctype="application/json"):
    req = urllib.request.Request(base + path, method=method, data=data)
    if auth: req.add_header("Authorization", f"Bearer {token}")
    if data is not None: req.add_header("Content-Type", ctype)
    try:
        with urllib.request.urlopen(req, timeout=10) as r: return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")

try:
    for _ in range(100):
        if p.poll() is not None:
            sys.exit(f"daemon encerrou (código {p.returncode}) antes de responder:\n{p.stderr.read()}")
        try: call("/v1/health"); break
        except Exception: time.sleep(0.2)
    assert call("/v1/health", auth=False)[0] == 401
    code, h = call("/v1/health"); assert code == 200 and h["mode"] == "server", h
    code, l = call("/v1/torrents"); assert code == 200 and l["torrents"] == [], l
    assert l["settings"]["destination"] == dl and l["settings"]["upload_kib"] == 0, l
    assert call("/v1/inspect", "POST", data=b"{}")[0] == 400
    assert call("/v1/inspect", "POST", data=b"x", ctype="text/plain")[0] == 415
    assert call("/v1/torrents/" + "a" * 40 + "/pause", "POST")[0] == 404
    code, _ = call("/v1/settings", "PUT", data=json.dumps({"max_active": 2, "upload_kib": 999}).encode())
    assert code == 200
    assert call("/v1/settings")[1]["upload_kib"] == 0, "upload não pode ser alterado"
    assert call("/v1/settings")[1]["max_active"] == 2
    print("daemon_smoke: ok")
finally:
    p.terminate(); p.wait(timeout=30)
