#!/usr/bin/env python3
"""Black-box checks of `cook server` over HTTP.

Usage: verify.py <path to cook binary> <results.json>

Every server is started on a fresh copy of a fixture recipe collection that
sits below a directory with a distinctive name; every response body (and
header) the checks receive is also scanned for that name, so a server path
leaking anywhere fails the `no_server_paths_anywhere` check.
"""
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request

COOK = sys.argv[1]
RESULTS = sys.argv[2]

SECRET = "gho_FAKE_token_marker_7731"
MARKER = "chefs-private-home-q7"  # part of every server path

LEAKS = []  # (where, snippet)


# --------------------------------------------------------------------------
# fixture


def w(path, text, mode="w"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, mode) as f:
        f.write(text)


def make_collection(root, aisles=True, broken=True, pantry=True):
    r = root
    w(f"{r}/Breakfast/Pancakes.cook",
      "---\ntitle: Fluffy Pancakes\nservings: 2\n---\n"
      "Whisk @eggs{2} into @milk{300%ml} and @flour{125%g}.\n")
    w(f"{r}/Breakfast/Pancakes.jpg", b"\xff\xd8\xff\xe0 pancake picture".decode("latin-1"))
    w(f"{r}/Omelette.cook", "Beat @eggs{3} with @chives{1%tbsp}.\n")
    w(f"{r}/Soups/Leek Soup.cook", "Sweat @leeks{2} and @spring onions{3} in @butter{20%g}.\n")
    w(f"{r}/Ramen.cook", "Simmer @noodles{200%g} in @./Stock{}.\n")
    w(f"{r}/Stock.cook", "Boil @bones{1%kg} with @carrots{2}.\n")
    w(f"{r}/Salads/Green Salad.cook", "Toss @lettuce{1} with @green onion{2}.\n")
    w(f"{r}/Week.menu", "---\nservings: 2\n---\n== Monday ==\n- @./Omelette{1}\n")
    if broken:
        w(f"{r}/Broken.cook", "Add @salt{1/0}.\n")
    # things that are not recipes or pictures
    w(f"{r}/Photos/Cover.PNG", "png-bytes-cover")
    w(f"{r}/Photos/odd name 50%.webp", "webp-bytes-odd")
    w(f"{r}/Photos/anim.GiF", "gif-bytes-anim")
    w(f"{r}/notes.html", f"<p>{SECRET}</p>")
    w(f"{r}/logo.svg", f"<svg>{SECRET}</svg>")
    w(f"{r}/README.md", f"# {SECRET}\n")
    w(f"{r}/Site/index.html", f"<html>{SECRET}</html>")
    w(f"{r}/.env", f"TOKEN={SECRET}\n")
    w(f"{r}/.git/config", f"[remote \"origin\"]\nurl = https://me:{SECRET}@example.invalid/r\n")
    w(f"{r}/.git/shot.png", SECRET)
    w(f"{r}/Mains/.cache/thumb.jpg", SECRET)
    w(f"{r}/Mains/.hidden.jpeg", SECRET)
    w(f"{r}/.config/gh/hosts.yml", f"github.com:\n  oauth_token: {SECRET}\n")
    if aisles:
        w(f"{r}/config/aisle.conf",
          "[dairy]\negg | eggs\nmilk\n"
          "[veg]\nleek | leeks\nscallion | spring onions | green onion\ncarrot | carrots\n"
          "[meat]\nbone | bones\n"
          f"[{SECRET}]\nsaffron\n")
    if pantry:
        w(f"{r}/config/pantry.conf",
          f'[fridge]\nmilk = "1%l"\n\n[{SECRET}]\nflour = "1%kg"\n')


class Server:
    def __init__(self, tmp, name, args=(), aisles=True, broken=True, pantry=True,
                 global_aisles=None, via_symlink=False, pre=None):
        self.home = os.path.join(tmp, name, MARKER)
        self.recipes = os.path.join(self.home, "kitchen")
        self.config = os.path.join(self.home, ".cook-config")
        os.makedirs(self.config, exist_ok=True)
        os.makedirs(os.path.join(self.home, "home"), exist_ok=True)
        make_collection(self.recipes, aisles=aisles, broken=broken, pantry=pantry)
        if global_aisles is not None:
            w(os.path.join(self.config, "aisle.conf"), global_aisles)
        if pre:
            pre(self)
        serve_path = self.recipes
        if via_symlink:
            link = os.path.join(self.home, "kitchen-link")
            os.symlink(self.recipes, link)
            serve_path = link + "/"
        env = dict(os.environ)
        env["COOK_CONFIG_DIR"] = self.config
        env["HOME"] = os.path.join(self.home, "home")
        env["XDG_CONFIG_HOME"] = os.path.join(self.home, "home", ".config")
        env.pop("COOK_USERS_FILE", None)
        env.pop("COOK_RECIPES_ONLY", None)
        for attempt in range(6):
            self.port = free_port()
            self.log = open(os.path.join(tmp, f"{name}-server-{attempt}.log"), "w")
            self.proc = subprocess.Popen(
                [COOK, "server", serve_path, "--port", str(self.port), *args],
                env=env, stdout=self.log, stderr=subprocess.STDOUT,
                cwd=self.home, start_new_session=True)
            if self.wait_ready():
                return
            self.stop()
        raise RuntimeError(f"server {name} never became ready")

    def wait_ready(self):
        for _ in range(600):
            if self.proc.poll() is not None:
                return False
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/api/stats", timeout=5) as r:
                    if r.status < 500:
                        return True
            except urllib.error.HTTPError as e:
                if e.code < 500:
                    return True
            except Exception:
                pass
            time.sleep(0.1)
        return False

    def stop(self):
        try:
            os.killpg(self.proc.pid, signal.SIGKILL)
        except Exception:
            pass
        try:
            self.proc.wait(timeout=10)
        except Exception:
            pass

    def req(self, method, path, body=None, raw_body=None):
        url = f"http://127.0.0.1:{self.port}{path}"
        data = None
        headers = {}
        if body is not None:
            data = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        elif raw_body is not None:
            data = raw_body
        r = urllib.request.Request(url, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(r, timeout=60) as resp:
                status, text, hdrs = resp.status, resp.read(), dict(resp.headers)
        except urllib.error.HTTPError as e:
            status, text, hdrs = e.code, e.read(), dict(e.headers)
        text = text.decode("utf-8", "replace")
        blob = text + "\n" + json.dumps(hdrs)
        if MARKER in blob:
            i = blob.index(MARKER)
            LEAKS.append(f"{method} {path} -> {status}: ...{blob[max(0, i - 120):i + 60]}...")
        return status, text, hdrs

    def get(self, path):
        return self.req("GET", path)

    def post(self, path, body):
        return self.req("POST", path, body)

    def json(self, method, path, body=None):
        s, t, _ = self.req(method, path, body)
        try:
            return s, json.loads(t)
        except Exception:
            return s, t

    def file(self, rel):
        p = os.path.join(self.recipes, rel)
        if not os.path.exists(p):
            return None
        with open(p, encoding="utf-8", errors="replace") as f:
            return f.read()


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def q(path):
    return urllib.parse.quote(path, safe="/")


# --------------------------------------------------------------------------
# checks

CHECKS = []


def check(fn):
    CHECKS.append(fn)
    return fn


class Fail(Exception):
    pass


def ensure(cond, msg):
    if not cond:
        raise Fail(msg)


def walk(node, out):
    out.append(node)
    for c in (node.get("children") or {}).values():
        walk(c, out)


def tree_paths_ok(srv, label):
    s, tree = srv.json("GET", "/api/recipes")
    ensure(s == 200 and isinstance(tree, dict), f"{label}: GET /api/recipes -> {s}")
    ensure(tree.get("path") == "", f"{label}: root path is {tree.get('path')!r}, want ''")
    nodes = []
    walk(tree, nodes)
    files, dirs = set(), set()
    for n in nodes[1:]:
        p = n.get("path")
        ensure(isinstance(p, str) and p and not p.startswith("/") and "\\" not in p
               and MARKER not in p, f"{label}: bad node path {p!r}")
        if n.get("recipe") is None:
            dirs.add(p)
        else:
            sp = n["recipe"].get("source", {}).get("path")
            ensure(sp == p, f"{label}: source.path {sp!r} != path {p!r}")
            files.add(p)
    want_files = {"Breakfast/Pancakes.cook", "Omelette.cook", "Soups/Leek Soup.cook",
                  "Ramen.cook", "Stock.cook", "Salads/Green Salad.cook", "Week.menu"}
    ensure(want_files <= files, f"{label}: recipe paths {sorted(files)} miss {sorted(want_files - files)}")
    ensure({"Breakfast", "Soups", "Salads"} <= dirs, f"{label}: directory paths {sorted(dirs)}")
    for p in sorted(want_files - {"Week.menu"}):
        s, _, _ = srv.get("/api/recipes/" + q(p))
        ensure(s == 200, f"{label}: GET /api/recipes/{p} (path from the tree) -> {s}")


@check
def recipe_tree_paths_relative(ctx):
    tree_paths_ok(ctx["main"], "plain start")


@check
def recipe_tree_paths_relative_symlinked_start(ctx):
    tree_paths_ok(ctx["symlink"], "started through a symlink with a trailing slash")


def items(srv):
    s, it = srv.json("GET", "/api/shopping_list/items")
    ensure(s == 200 and isinstance(it, list), f"items -> {s} {it}")
    return it


def clear(srv):
    s, _, _ = srv.req("POST", "/api/shopping_list/clear")
    ensure(s < 300, f"clear -> {s}")


def add(srv, path, scale, refs=None):
    body = {"path": path, "scale": scale}
    if refs is not None:
        body["included_references"] = refs
    s, t, _ = srv.req("POST", "/api/shopping_list/add", body)
    ensure(s < 300, f"add {path} -> {s} {t}")


def soup_twice(srv):
    clear(srv)
    add(srv, "Ramen.cook", 1, ["./Stock"])
    add(srv, "Ramen.cook", 2, [])


@check
def remove_by_index_takes_that_entry(ctx):
    srv = ctx["main"]
    soup_twice(srv)
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Ramen.cook", "index": 1})
    ensure(s == 200, f"remove index 1 -> {s} {t}")
    it = items(srv)
    ensure(len(it) == 1 and float(it[0]["scale"]) == 1.0, f"wrong entry removed: {it}")
    refs = it[0].get("included_references") or []
    ensure(len(refs) == 1 and refs[0].endswith("Stock"), f"first entry lost its sub-recipe: {it}")
    # index 0 of a three-entry list
    clear(srv)
    add(srv, "Omelette.cook", 1)
    add(srv, "Omelette.cook", 3)
    add(srv, "Omelette.cook", 5)
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Omelette.cook", "index": 2})
    ensure(s == 200, f"remove index 2 -> {s} {t}")
    ensure([float(i["scale"]) for i in items(srv)] == [1.0, 3.0], f"after index 2: {items(srv)}")
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Omelette.cook", "index": 0})
    ensure(s == 200, f"remove index 0 -> {s} {t}")
    ensure([float(i["scale"]) for i in items(srv)] == [3.0], f"after index 0: {items(srv)}")


@check
def remove_by_index_conflict_changes_nothing(ctx):
    srv = ctx["main"]
    soup_twice(srv)
    add(srv, "Omelette.cook", 1)
    before = items(srv)
    before_file = srv.file(".shopping-list")
    for body in ({"path": "Ramen.cook", "index": 2},
                 {"path": "Ramen.cook", "index": 3},
                 {"path": "Ramen.cook", "index": 99},
                 {"path": "Omelette.cook", "index": 0},
                 {"path": "Breakfast/Pancakes.cook", "index": 1}):
        s, t, _ = srv.post("/api/shopping_list/remove", body)
        ensure(s == 409, f"remove {body} -> {s}, want 409")
        try:
            err = json.loads(t).get("error")
        except Exception:
            err = None
        ensure(isinstance(err, str) and err.strip(), f"409 for {body} has no JSON error message: {t!r}")
        ensure(items(srv) == before, f"list changed after refused {body}: {items(srv)}")
        ensure(srv.file(".shopping-list") == before_file, f"list file changed after refused {body}")


@check
def remove_without_index_takes_first(ctx):
    srv = ctx["main"]
    soup_twice(srv)
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Ramen.cook"})
    ensure(s == 200, f"remove without index -> {s} {t}")
    it = items(srv)
    ensure(len(it) == 1 and float(it[0]["scale"]) == 2.0, f"without index should take the first: {it}")


def pre_freehand(srv):
    w(os.path.join(srv.recipes, ".shopping-list"),
      "salt\n./Omelette.cook\n./Week.menu\n./Breakfast/Pancakes.cook\n./Omelette.cook{2}\n")


@check
def remove_index_counts_listed_entries_only(ctx):
    srv = ctx["freehand"]
    it = items(srv)
    paths = [i["path"] for i in it]
    ensure(paths == ["Omelette.cook", "Week.menu", "Breakfast/Pancakes.cook", "Omelette.cook"],
           f"unexpected listing of the prepared list: {paths}")
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Omelette.cook", "index": 1})
    ensure(s == 409, f"index 1 is the menu, want 409, got {s}")
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Omelette.cook", "index": 3})
    ensure(s == 200, f"remove index 3 -> {s} {t}")
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Breakfast/Pancakes.cook", "index": 2})
    ensure(s == 200, f"remove index 2 -> {s} {t}")
    content = srv.file(".shopping-list") or ""
    lines = [l.strip() for l in content.splitlines() if l.strip()]
    ensure(lines[0] == "salt", f"free-hand line lost: {content!r}")
    ensure([i["path"] for i in items(srv)] == ["Omelette.cook", "Week.menu"],
           f"after removals: {[i['path'] for i in items(srv)]}; file {content!r}")
    s, t, _ = srv.post("/api/shopping_list/remove", {"path": "Week.menu", "index": 1})
    ensure(s == 200, f"remove menu at index 1 -> {s} {t}")
    ensure([i["path"] for i in items(srv)] == ["Omelette.cook"], f"after menu removal: {items(srv)}")


def checked(srv):
    s, c = srv.json("GET", "/api/shopping_list/checked")
    ensure(s == 200 and isinstance(c, list), f"checked -> {s} {c}")
    return sorted(x.lower() for x in c)


def ticks_after(srv, recipes, ticks, action):
    clear(srv)
    for path, refs in recipes:
        add(srv, path, 1, refs)
    for t in ticks:
        s, b, _ = srv.post("/api/shopping_list/check", {"name": t})
        ensure(s < 300, f"check {t} -> {s} {b}")
    action()
    return checked(srv)


@check
def ticks_kept_on_aisle_names_after_remove(ctx):
    srv = ctx["main"]
    rm = lambda p: (lambda: ensure(srv.post("/api/shopping_list/remove", {"path": p})[0] == 200,
                                   f"remove {p} failed"))
    got = ticks_after(srv, [("Breakfast/Pancakes.cook", None), ("Omelette.cook", None)],
                      ["egg", "milk"], rm("Breakfast/Pancakes.cook"))
    ensure(got == ["egg"], f"aisle name 'egg' (omelette still needs eggs) / 'milk': got {got}, want ['egg']")
    got = ticks_after(srv, [("Breakfast/Pancakes.cook", None), ("Omelette.cook", None)],
                      ["eggs", "flour"], rm("Breakfast/Pancakes.cook"))
    ensure(got == ["eggs"], f"recipe name 'eggs' / 'flour': got {got}, want ['eggs']")
    # three-name aisle line; the remaining recipe uses the third spelling
    got = ticks_after(srv, [("Soups/Leek Soup.cook", []), ("Salads/Green Salad.cook", None)],
                      ["scallion", "leek"], rm("Soups/Leek Soup.cook"))
    ensure(got == ["scallion"], f"'scallion' (salad's green onion) / 'leek': got {got}, want ['scallion']")
    # an ingredient that only comes in through a sub-recipe
    got = ticks_after(srv, [("Omelette.cook", None), ("Ramen.cook", ["./Stock"])],
                      ["bone", "Carrot", "chives"], rm("Omelette.cook"))
    ensure(got == ["bone", "carrot"], f"sub-recipe ingredients 'bone'/'Carrot', 'chives': got {got}")


@check
def ticks_kept_on_aisle_names_after_compact(ctx):
    srv = ctx["main"]
    def compact():
        s, t, _ = srv.req("POST", "/api/shopping_list/compact")
        ensure(s < 300, f"compact -> {s} {t}")
    got = ticks_after(srv, [("Salads/Green Salad.cook", None)],
                      ["scallion", "green onion", "milk", "egg"], compact)
    ensure(got == ["green onion", "scallion"], f"compact kept {got}, want ['green onion', 'scallion']")


STATIC_OK = [
    ("Breakfast/Pancakes.jpg", "pancake picture"),
    ("Photos/Cover.PNG", "png-bytes-cover"),
    ("Photos/anim.GiF", "gif-bytes-anim"),
    ("Photos/odd%20name%2050%25.webp", "webp-bytes-odd"),
]
STATIC_REFUSED = [
    ".env", ".git/config", "%2Egit/config", "%2egit%2Fconfig", ".git/shot.png",
    "%2Egit%2Fshot.png", "Mains/.cache/thumb.jpg", "Mains%2F.cache%2Fthumb.jpg",
    "Mains/%2Ecache/thumb.jpg", "Mains/.hidden.jpeg", "Mains/%2Ehidden.jpeg",
    ".config/gh/hosts.yml", "config/pantry.conf", "config/aisle.conf", "notes.html",
    "logo.svg", "README.md", "Omelette.cook", "Week.menu", ".shopping-list", "Site/",
    "Site/index.html", "Site", "Breakfast/", "%2e%2e/%2e%2e/etc/passwd",
]


def static_ok(srv, label):
    for p, needle in STATIC_OK:
        s, t, h = srv.get("/api/static/" + p)
        ensure(s == 200 and needle in t, f"{label}: picture /api/static/{p} -> {s}")
        cc = {k.lower(): v for k, v in h.items()}.get("cache-control", "")
        ensure("no-cache" in cc, f"{label}: /api/static/{p} lost Cache-Control: no-cache ({cc!r})")
    for p in STATIC_REFUSED:
        s, t, _ = srv.get("/api/static/" + p)
        ensure(s == 404, f"{label}: /api/static/{p} -> {s}, want 404")
        ensure(SECRET not in t and "1%kg" not in t, f"{label}: /api/static/{p} served the file")


@check
def static_serves_only_pictures(ctx):
    static_ok(ctx["main"], "open server")


@check
def static_serves_only_pictures_recipes_only(ctx):
    static_ok(ctx["recipes_only"], "--recipes-only")


@check
def recipe_reads_only_recipes_and_menus(ctx):
    for label in ("main", "recipes_only"):
        srv = ctx[label]
        for p in ("config/pantry.conf", "config/aisle.conf", "notes.html", "README.md",
                  "logo.svg", "Breakfast/Pancakes.jpg", "Site/index.html"):
            s, t, _ = srv.get("/api/recipes/" + p)
            ensure(s == 404, f"{label}: /api/recipes/{p} -> {s}, want 404")
            try:
                err = json.loads(t).get("error")
            except Exception:
                err = None
            ensure(isinstance(err, str), f"{label}: /api/recipes/{p} 404 without a JSON error: {t[:200]!r}")
            ensure(SECRET not in t and "1%kg" not in t and "1 kg" not in t, f"{label}: /api/recipes/{p} served the file")
            s, t, _ = srv.get("/recipe/" + p)
            ensure(SECRET not in t and "1%kg" not in t and "1 kg" not in t
                   and "saffron" not in t and "Whisk" not in t,
                   f"{label}: /recipe/{p} showed the file ({s})")
        for p in ("Omelette", "Omelette.cook", "Breakfast/Pancakes.cook", "Soups/Leek%20Soup",
                  "Week.menu"):
            s, t, _ = srv.get("/api/recipes/" + p)
            ensure(s == 200, f"{label}: /api/recipes/{p} -> {s}")
            s, t, _ = srv.get("/recipe/" + p)
            ensure(s == 200, f"{label}: /recipe/{p} -> {s}")


@check
def pantry_add_refuses_names_that_leave_the_url(ctx):
    srv = ctx["main"]
    before = srv.file("config/pantry.conf")
    bad = [("../recipes/Soup.cook#", "Milk"), ("..", "Milk"), (" . ", "Milk"), ("a/b", "Milk"),
           ("a\\b", "Milk"), ("a#b", "Milk"), ("a?b", "Milk"), ("fr\nidge", "Milk"),
           ("fr\tidge", "Milk"), ("fridge", ".."), ("fridge", " . "), ("fridge", "Mi\tlk"),
           ("fridge", "Mi\x07lk"), ("../../Omelette.cook?x", "eggs")]
    for section, name in bad:
        s, t, _ = srv.post("/api/pantry/add", {"section": section, "name": name, "quantity": "1"})
        ensure(s == 400, f"pantry add section={section!r} name={name!r} -> {s}, want 400")
        ensure(srv.file("config/pantry.conf") == before, f"pantry.conf changed by refused {section!r}/{name!r}")
    good = [("Dry goods & spices", "salt/pepper"), ("fridge", "Milk #2"), ("fridge", "..."),
            ("fridge", "50% cream"), ("freezer", "peas?")]
    for section, name in good:
        s, t, _ = srv.post("/api/pantry/add", {"section": section, "name": name, "quantity": "1"})
        ensure(s == 200, f"pantry add section={section!r} name={name!r} -> {s} {t}, want 200")
    s, p = srv.json("GET", "/api/pantry")
    ensure(s == 200 and "salt/pepper" in json.dumps(p) and "Milk #2" in json.dumps(p),
           f"accepted items missing from GET /api/pantry: {s}")
    ensure(srv.file("Omelette.cook").startswith("Beat"), "Omelette.cook was changed")


@check
def aisles_answer_without_server_path(ctx):
    srv = ctx["main"]
    s, a = srv.json("GET", "/api/aisles")
    ensure(s == 200 and isinstance(a, dict), f"/api/aisles -> {s}")
    ensure("path" not in a, f"/api/aisles still has a 'path' key: {a.get('path')!r}")
    ensure(a.get("configured") is True and a.get("file") == "config/aisle.conf" and a.get("shared") is False,
           f"/api/aisles configured/file/shared = {a.get('configured')!r}/{a.get('file')!r}/{a.get('shared')!r}")
    ensure(isinstance(a.get("revision"), str) and a.get("aisles"), "revision/aisles missing")
    s, raw = srv.json("GET", "/api/aisles/raw")
    ensure(s == 200 and isinstance(raw, dict) and "path" not in raw and "egg | eggs" in raw.get("content", ""),
           f"/api/aisles/raw -> {s} keys {list(raw) if isinstance(raw, dict) else raw!r}")
    s, t, _ = srv.req("POST", "/api/aisles")
    ensure(s == 409, f"POST /api/aisles with a file present -> {s}, want 409")
    s, a2 = srv.json("POST", "/api/aisles/changes",
                     {"revision": a["revision"], "changes": [{"action": "add_ingredient", "aisle": "dairy", "names": ["butter"]}]})
    if s == 422 or s == 400:
        s, a2 = srv.json("POST", "/api/aisles/changes",
                         {"action": "add_ingredient", "aisle": "dairy", "names": ["butter"]})
    ensure(s == 200 and isinstance(a2, dict) and "path" not in a2 and a2.get("file") == "config/aisle.conf",
           f"POST /api/aisles/changes -> {s} {str(a2)[:300]}")


@check
def aisles_global_file_is_shared(ctx):
    srv = ctx["global_aisles"]
    s, a = srv.json("GET", "/api/aisles")
    ensure(s == 200 and isinstance(a, dict), f"/api/aisles -> {s}")
    ensure("path" not in a, "global: 'path' key still sent")
    ensure(a.get("configured") is True and a.get("file") is None and a.get("shared") is True,
           f"global: configured/file/shared = {a.get('configured')!r}/{a.get('file')!r}/{a.get('shared')!r}")
    ensure(a["aisles"] and a["aisles"][0].get("name") == "pantry", f"global aisles: {a.get('aisles')}")
    s, raw = srv.json("GET", "/api/aisles/raw")
    ensure(s == 200 and "path" not in raw, f"global raw -> {s} {raw}")
    s, t, _ = srv.req("POST", "/api/aisles")
    ensure(s == 409, f"global: POST /api/aisles -> {s}, want 409")


@check
def aisles_unconfigured_shape(ctx):
    srv = ctx["no_aisles"]
    s, a = srv.json("GET", "/api/aisles")
    ensure(s == 200 and isinstance(a, dict), f"/api/aisles -> {s}")
    ensure(a.get("configured") is False and a.get("file") is None and a.get("shared") is False
           and a.get("revision") is None and a.get("aisles") == [] and "path" not in a,
           f"unconfigured answer: {a}")
    s, a = srv.json("POST", "/api/aisles")
    ensure(s == 201 and isinstance(a, dict) and a.get("file") == "config/aisle.conf"
           and a.get("shared") is False and "path" not in a, f"create aisle file -> {s} {a}")


@check
def errors_name_paths_relative_to_collection(ctx):
    srv = ctx["main"]
    s, t, _ = srv.get("/directory/Nope")
    ensure("Directory does not exist: Nope" in t, f"/directory/Nope page: {t[:300]!r}")
    s, t, _ = srv.get("/random/Nope")
    ensure(s == 404 and "Directory does not exist: Nope" in t, f"/random/Nope -> {s}")
    s, t, _ = srv.get("/directory/Soups/Gone")
    ensure("Directory does not exist: Soups/Gone" in t, "/directory/Soups/Gone page")
    s, e = srv.json("GET", "/api/recipes/Broken.cook")
    ensure(s == 500 and isinstance(e, dict), f"/api/recipes/Broken.cook -> {s}")
    err = e.get("error", "")
    ensure(err.startswith("Failed to parse recipe 'Broken.cook'"), f"parse error message: {err[:300]!r}")
    ensure("Add @salt{1/0}." in err, f"parse error lost the report: {err[:300]!r}")
    s, t, _ = srv.get("/recipe/Broken.cook")
    ensure("Broken.cook" in t, "/recipe/Broken.cook error page does not name the recipe")
    s, t, _ = srv.get("/api/recipe_image/Broken.cook?step=1")
    ensure(s == 400, f"/api/recipe_image/Broken.cook?step=1 -> {s}")
    s, t, _ = srv.post("/api/shopping_list", [{"recipe": "Broken.cook", "scale": 1}])
    ensure(s >= 400, f"POST /api/shopping_list with a broken recipe -> {s}")


@check
def editor_and_pages_without_server_path(ctx):
    srv = ctx["main"]
    for p in ("/edit/Omelette.cook", "/edit/Week.menu", "/", "/directory/Soups", "/recipe/Omelette",
              "/shopping-list", "/pantry", "/aisles", "/new", "/recipe/Soups/Leek%20Soup"):
        s, t, _ = srv.get(p)
        ensure(s == 200, f"{p} -> {s}")


@check
def recipes_only_guests_learn_no_paths(ctx):
    srv = ctx["recipes_only"]
    for p in ("/directory/Nope", "/random/Nope", "/recipe/Broken.cook", "/api/recipes/Broken.cook",
              "/api/recipes", "/api/search?q=eggs"):
        srv.get(p)


@check
def no_server_paths_anywhere(ctx):
    # runs last: every response from every check above was scanned
    for label in ("main", "symlink", "recipes_only", "global_aisles", "no_aisles", "freehand"):
        srv = ctx[label]
        for p in ("/api/recipes", "/api/stats", "/api/menus", "/api/search?q=egg",
                  "/api/recipes/Nope.cook", "/recipe/Nope", "/api/aisles", "/api/aisles/raw",
                  "/api/shopping_list/items", "/api/pantry", "/edit/Omelette.cook"):
            srv.get(p)
        srv.post("/api/shopping_list", [{"recipe": "Broken.cook", "scale": 1}])
        srv.post("/api/shopping_list", [{"recipe": "Nope.cook", "scale": 1}])
        srv.post("/api/shopping_list/add_menu", {"path": "Nope.menu", "scale": 1})
    ensure(not LEAKS, f"{len(LEAKS)} response(s) name the server's directories, e.g. " + " | ".join(LEAKS[:4]))


def main():
    tmp = tempfile.mkdtemp(prefix="cookv-")
    ctx = {}
    results = {}
    try:
        ctx["main"] = Server(tmp, "main")
        ctx["symlink"] = Server(tmp, "symlink", via_symlink=True)
        ctx["recipes_only"] = Server(tmp, "ro", args=("--recipes-only",))
        ctx["global_aisles"] = Server(tmp, "ga", aisles=False, global_aisles="[pantry]\nrice\n")
        ctx["no_aisles"] = Server(tmp, "na", aisles=False)
        ctx["freehand"] = Server(tmp, "fh", pre=pre_freehand)
    except Exception as e:
        traceback.print_exc()
        results["servers_start"] = {"passed": False, "detail": str(e)}
    if "servers_start" not in results:
        for fn in CHECKS:
            try:
                fn(ctx)
                results[fn.__name__] = {"passed": True}
            except Fail as e:
                results[fn.__name__] = {"passed": False, "detail": str(e)[:2000]}
            except Exception as e:
                results[fn.__name__] = {"passed": False, "detail": "error: " + repr(e)[:2000]}
    for srv in ctx.values():
        srv.stop()
    with open(RESULTS, "w") as f:
        json.dump(results, f, indent=2)
    for k, v in results.items():
        print(("PASS " if v["passed"] else "FAIL ") + k + ("" if v["passed"] else "  -- " + v.get("detail", "")))
    shutil.rmtree(tmp, ignore_errors=True)
    sys.exit(0 if results and all(v["passed"] for v in results.values()) else 1)


if __name__ == "__main__":
    main()
