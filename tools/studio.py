"""Claude's side of the Studio editor plugin (addons/studio): read and answer what the person left in it.

    python -I tools/studio.py inbox                         # open AI requests (+ scenes marked "확인 필요")
    python -I tools/studio.py show <node>                   # that node's work state (status, notes, todos, requests, log)
    python -I tools/studio.py reply <node> <req> "text" [--open]   # answer a request (marks it done unless --open)
    python -I tools/studio.py log <node> "text"             # add a history entry
    python -I tools/studio.py status <node> todo|wip|review|done|none

Work state is one JSON file per scene node in studio/items/ (the plugin reads/writes the same files and
refreshes within ~2 s). Node ids come from the game adapter (project setting studio/adapter), e.g.
level/first-split, story/ch1, music/title, screen/title, menu/pause.
"""
import argparse
import json
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ITEMS = os.path.join(ROOT, "studio", "items")
STATUSES = ["none", "todo", "wip", "review", "done"]


def safe(node_id):
    return "".join(c if c.isascii() and (c.isalnum() or c in "-_.") else "__" if c == "/" else "_" for c in node_id)


def now():
    return time.strftime("%Y-%m-%dT%H:%M:%S")


def get_item(node_id):
    try:
        with open(os.path.join(ITEMS, safe(node_id) + ".json"), encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        d = {}
    d["id"] = node_id
    for k, v in (("status", "none"), ("notes", ""), ("todos", []), ("requests", []), ("log", [])):
        d.setdefault(k, v)
    return d


def put_item(d):
    os.makedirs(ITEMS, exist_ok=True)
    p = os.path.join(ITEMS, safe(d["id"]) + ".json")
    with open(p + ".tmp", "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
        f.write("\n")
    os.replace(p + ".tmp", p)


def all_items():
    out = {}
    if os.path.isdir(ITEMS):
        for n in sorted(os.listdir(ITEMS)):
            if n.endswith(".json"):
                try:
                    with open(os.path.join(ITEMS, n), encoding="utf-8") as f:
                        d = json.load(f)
                    out[d["id"]] = d
                except (OSError, ValueError, KeyError):
                    pass
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["inbox", "show", "reply", "log", "status"])
    ap.add_argument("rest", nargs="*")
    ap.add_argument("--open", action="store_true", help="reply: keep the request open")
    a = ap.parse_args()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")

    if a.cmd == "inbox":
        n = 0
        review = []
        for nid, d in all_items().items():
            for r in d.get("requests", []):
                if r.get("status") == "open":
                    n += 1
                    print("[%s] #%d (%s) %s" % (nid, r["id"], r.get("at", ""), r["text"]))
            if d.get("status") == "review":
                review.append(nid)
        print("open requests: %d" % n)
        if review:
            print("확인 필요: " + ", ".join(review))
        return
    nid = a.rest[0] if a.rest else sys.exit("node id required")
    d = get_item(nid)
    if a.cmd == "show":
        print(json.dumps(d, ensure_ascii=False, indent=1))
        return
    if a.cmd == "reply":
        rid, text = int(a.rest[1]), " ".join(a.rest[2:])
        req = next((r for r in d["requests"] if int(r["id"]) == rid), None)
        if req is None:
            sys.exit("no request #%d on %s (see: inbox)" % (rid, nid))
        req.update(reply=text, status="open" if a.open else "done", replied_at=now())
        d["log"].append({"at": now(), "who": "ai", "text": "요청 #%d 답변: %s" % (rid, text)})
    elif a.cmd == "log":
        d["log"].append({"at": now(), "who": "ai", "text": " ".join(a.rest[1:])})
    elif a.cmd == "status":
        st = a.rest[1]
        if st not in STATUSES:
            sys.exit("status must be one of " + ", ".join(STATUSES))
        d["log"].append({"at": now(), "who": "ai", "text": "상태: %s → %s" % (d["status"], st)})
        d["status"] = st
    d["log"] = d["log"][-200:]
    put_item(d)
    print("ok")


if __name__ == "__main__":
    main()
