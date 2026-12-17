"""Minimal ComfyUI HTTP client shared by the AI asset generators (gen_bgm_ai, gen_sprites_ai, gen_sfx_ai).

    from comfy_client import run, check
    check(url)                          # exits with a clear message if ComfyUI isn't reachable
    run(url, workflow, dst, "images")   # queue an API-format workflow, wait, download the first output to dst
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

DEFAULT_URL = "http://127.0.0.1:8188"


def http_json(url, data=None, timeout=30):
    req = urllib.request.Request(url, data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def check(base):
    try:
        http_json(base + "/system_stats", timeout=5)
    except (urllib.error.URLError, OSError) as e:
        sys.exit("ComfyUI is not reachable at %s (%s). Start ComfyUI (Comfy Desktop) and try again." % (base, e))


def run(base, wf, dst, kind="images", timeout=900):
    """kind: output key in the history ("images" or "audio"). Returns seconds taken."""
    try:
        pid = http_json(base + "/prompt", {"prompt": wf, "client_id": str(uuid.uuid4())})["prompt_id"]
    except urllib.error.HTTPError as e:
        sys.exit("ComfyUI rejected the workflow: " + e.read().decode("utf-8", "replace")[:2000])
    t0 = time.time()
    while True:
        time.sleep(1)
        h = http_json(base + "/history/" + pid).get(pid)
        if not h:
            if time.time() - t0 > timeout:
                sys.exit("timed out waiting for ComfyUI prompt " + pid)
            continue
        st = h.get("status", {})
        if st.get("status_str") == "error":
            sys.exit("ComfyUI error: " + json.dumps(st.get("messages", []))[:2000])
        for out in h.get("outputs", {}).values():
            for f in out.get(kind, []):
                q = urllib.parse.urlencode({"filename": f["filename"], "subfolder": f.get("subfolder", ""), "type": f.get("type", "output")})
                with urllib.request.urlopen(base + "/view?" + q, timeout=60) as r:
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    with open(dst, "wb") as fh:
                        fh.write(r.read())
                return time.time() - t0
        if st.get("completed"):
            sys.exit("ComfyUI finished without %s output" % kind)
