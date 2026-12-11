#!/usr/bin/env python3
"""Generates the hidden differential corpus for oasdiff-parity.

Authoring-time tool (not run by the verifier). Writes spec files under
corpus/specs/ and the case list corpus/cases.txt. Each case line is

    <id>\t<reps>\t<arg> <arg> ...

The verifier runs `oasdiff <args>` from inside corpus/ (so file names in the
output are relative), compares stdout and the exit code with the reference,
and requires every one of <reps> runs to match.

Usage: gen_corpus.py <old-repo-dir> <new-repo-dir>
  old-repo-dir: oasdiff at the base commit (regression fixtures)
  new-repo-dir: oasdiff at the target commit (upstream fixtures for the new behaviour)
"""
import copy
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORPUS = os.path.join(HERE, "corpus")
SPECS = os.path.join(CORPUS, "specs")

cases = []

# Shapes left out of the corpus (0.1.2). items_k4_req_required: for a required-flag change in a
# shared schema reached through array items, the reference lists the parent path with a stray
# trailing slash ("alpha/items/") in "also at" and sharedSchema.properties. That is an unstated
# upstream quirk, not one of the behaviour changes the instruction describes.
DROPPED_SHARED = {"items_k4_req_required"}


def case(cid, args, reps=1):
    assert "\t" not in args
    cases.append((cid, reps, args))


def write(rel, doc):
    path = os.path.join(SPECS, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        if isinstance(doc, str):
            f.write(doc)
        elif rel.endswith(".json"):
            json.dump(doc, f, indent=2)
            f.write("\n")
        else:
            f.write(to_yaml(doc))
    return "specs/" + rel


def to_yaml(obj, indent=0):
    """Tiny YAML emitter (block style; strings JSON-quoted when needed)."""
    pad = "  " * indent
    out = []
    if isinstance(obj, dict):
        if not obj:
            return pad + "{}\n"
        for k, v in obj.items():
            key = scalar(k)
            if isinstance(v, (dict, list)) and v:
                out.append(f"{pad}{key}:\n{to_yaml(v, indent + 1)}")
            else:
                out.append(f"{pad}{key}: {inline(v)}\n")
    elif isinstance(obj, list):
        if not obj:
            return pad + "[]\n"
        for v in obj:
            if isinstance(v, dict) and v:
                sub = to_yaml(v, indent + 1)
                out.append(pad + "- " + sub.lstrip())
            elif isinstance(v, list) and v:
                out.append(pad + "-\n" + to_yaml(v, indent + 1))
            else:
                out.append(f"{pad}- {inline(v)}\n")
    return "".join(out)


def inline(v):
    if isinstance(v, dict):
        return "{}" if not v else json.dumps(v)
    if isinstance(v, list):
        return "[]" if not v else json.dumps(v)
    return scalar(v)


def scalar(v):
    if v is True:
        return "true"
    if v is False:
        return "false"
    if v is None:
        return "null"
    if isinstance(v, (int, float)):
        return str(v)
    s = str(v)
    plain = s and all(c.isalnum() or c in "_-./ " for c in s) and not s[0].isdigit() \
        and s.lower() not in ("true", "false", "null", "yes", "no", "on", "off", "y", "n") \
        and not s.startswith(("-", " ")) and not s.endswith(" ")
    return s if plain else json.dumps(s)


def ref(name):
    return {"$ref": "#/components/schemas/" + name}


def doc(paths, schemas=None, version="3.1.0", title="parity", api_version="1.0.0"):
    d = {"openapi": version, "info": {"title": title, "version": api_version}, "paths": paths}
    if schemas:
        d["components"] = {"schemas": schemas}
    return d


def json_resp(schema, status="200", media=("application/json",)):
    return {status: {"description": "ok", "content": {m: {"schema": copy.deepcopy(schema)} for m in media}}}


def json_body(schema, media=("application/json",)):
    return {"content": {m: {"schema": copy.deepcopy(schema)} for m in media}}


# ---------------------------------------------------------------- shared schemas

NAMES = ["zeta", "alpha", "mid", "beta", "omega", "delta", "kappa"]


def shared_base():
    return {
        "type": "object",
        "required": ["id"],
        "properties": {
            "id": {"type": "string"},
            "label": {"type": "string", "maxLength": 50},
            "kind": {"type": "string", "enum": ["a", "b", "c"]},
            "when": {"type": "string", "format": "date"},
        },
    }


def apply_change(s, change):
    p = s["properties"]
    if change == "add_opt":
        p["extra"] = {"type": "string"}
    elif change == "add_req":
        p["extra"] = {"type": "string"}
        s["required"] = s["required"] + ["extra"]
    elif change == "type":
        p["id"] = {"type": "integer"}
    elif change == "pattern":
        p["id"] = {"type": "string", "pattern": "^[0-9]+$"}
    elif change == "enum_rm":
        p["kind"]["enum"] = ["a", "b"]
    elif change == "enum_add":
        p["kind"]["enum"] = ["a", "b", "c", "d"]
    elif change == "maxlen":
        p["label"]["maxLength"] = 20
    elif change == "required_add":
        s["required"] = s["required"] + ["label"]
    elif change == "required_rm":
        s["required"] = []
    elif change == "delete":
        del p["label"]
    elif change == "deprecated":
        p["label"]["deprecated"] = True
    elif change == "format":
        p["when"]["format"] = "date-time"
    elif change == "multi":
        p["extra"] = {"type": "string"}
        p["label"]["maxLength"] = 20
        p["kind"]["enum"] = ["a", "b"]
    else:
        raise ValueError(change)
    return s


def payload(k, wrap, comp="Shared", names=NAMES):
    props = {}
    for i in range(k):
        n = names[i]
        r = ref(comp)
        if wrap == "items" or (wrap == "mixed" and i % 3 == 1):
            props[n] = {"type": "array", "items": r}
        elif wrap == "allof_prop" or (wrap == "mixed" and i % 3 == 2):
            props[n] = {"allOf": [r]}
        elif wrap == "override":
            props[n] = {"$ref": r["$ref"], "description": f"the {n} one"}
        else:
            props[n] = r
    if wrap == "allof_root":
        half = (k + 1) // 2
        a = dict(list(props.items())[:half])
        b = dict(list(props.items())[half:])
        return {"allOf": [{"type": "object", "properties": a}, {"type": "object", "properties": b}]}
    return {"type": "object", "properties": props}


def shared_pair(cid, k, change, where="response", wrap="plain", version="3.1.0", rename=False):
    sides = []
    for rev in (False, True):
        s = shared_base()
        if rev:
            apply_change(s, change)
        comp = "SharedV2" if (rev and rename) else "Shared"
        body = payload(k, wrap, comp)
        op = {}
        paths = {}
        if where in ("response", "both"):
            paths.setdefault("/things", {})["get"] = {"operationId": "getThings", "responses": json_resp(body)}
        if where in ("request", "both"):
            paths.setdefault("/things", {})["post"] = {
                "operationId": "postThings",
                "requestBody": json_body(body),
                "responses": {"201": {"description": "created"}},
            }
        if where == "header":
            paths["/things"] = {"get": {
                "operationId": "getThings",
                "parameters": [{"name": "X-Thing", "in": "header", "schema": body}],
                "responses": {"204": {"description": "none"}},
            }}
        if where == "two_status":
            paths["/things"] = {"get": {"operationId": "getThings", "responses": {
                **json_resp(body, "200"), **json_resp(payload(1, wrap, comp, names=["solo"]), "201")}}}
        if where == "two_media":
            paths["/things"] = {"post": {
                "operationId": "postThings",
                "requestBody": json_body(body, media=("application/xml", "application/json")),
                "responses": json_resp(body, "200", media=("application/xml", "application/json", "text/plain")),
            }}
        sides.append(doc(paths, {comp: s}, version=version))
    b = write(f"shared/{cid}_base.yaml", sides[0])
    r = write(f"shared/{cid}_revision.yaml", sides[1])
    return b, r


def nested_pair(cid, outer_k, inner_k, change):
    sides = []
    for rev in (False, True):
        inner = shared_base()
        if rev:
            apply_change(inner, change)
        outer = {"type": "object", "properties": {NAMES[::-1][i]: ref("Inner") for i in range(inner_k)}}
        body = {"type": "object", "properties": {["p", "r", "q", "s"][i]: ref("Outer") for i in range(outer_k)}}
        sides.append(doc({"/nest": {"get": {"responses": json_resp(body)}}}, {"Outer": outer, "Inner": inner}))
    return write(f"nested/{cid}_base.yaml", sides[0]), write(f"nested/{cid}_revision.yaml", sides[1])


def cyclic_pair(cid, change, shared_leaf=False, where="response"):
    sides = []
    for rev in (False, True):
        node = {"type": "object", "properties": {
            "name": {"type": "string", "maxLength": 40},
            "children": {"type": "array", "items": ref("Node")},
            "parent": ref("Node"),
        }}
        tag = shared_base()
        if shared_leaf:
            node["properties"]["tag"] = ref("Tag")
            node["properties"]["altTag"] = ref("Tag")
        if rev:
            if change == "node":
                node["properties"]["name"]["maxLength"] = 10
                node["properties"]["note"] = {"type": "string"}
            else:
                apply_change(tag, change)
        schemas = {"Node": node}
        if shared_leaf:
            schemas["Tag"] = tag
        body = {"type": "object", "properties": {"root": ref("Node"), "extra": ref("Node")}}
        if where == "response":
            paths = {"/tree": {"get": {"responses": json_resp(body)}}}
        else:
            paths = {"/tree": {"put": {"requestBody": json_body(body), "responses": {"204": {"description": "none"}}}}}
        sides.append(doc(paths, schemas))
    return write(f"cyclic/{cid}_base.yaml", sides[0]), write(f"cyclic/{cid}_revision.yaml", sides[1])


def ref_into_pair(cid, change):
    sides = []
    for rev in (False, True):
        inner = shared_base()
        if rev:
            apply_change(inner, change)
        holder = {"type": "object", "properties": {"inner": inner, "other": {"type": "string"}}}
        body = {"type": "object", "properties": {
            "left": {"$ref": "#/components/schemas/Holder/properties/inner"},
            "right": {"$ref": "#/components/schemas/Holder/properties/inner"},
        }}
        sides.append(doc({"/holder": {"get": {"responses": json_resp(body)}}}, {"Holder": holder}))
    return write(f"refinto/{cid}_base.yaml", sides[0]), write(f"refinto/{cid}_revision.yaml", sides[1])


FORMATS_ROT = [
    ["changelog", "-f", "json"],
    ["changelog", "-f", "singleline"],
    ["changelog"],
    ["changelog", "-f", "yaml"],
    ["breaking"],
    ["changelog", "-f", "markdown"],
    ["breaking", "-f", "json", "--fail-on", "ERR"],
]


def add_pair_cases(cid, b, r, n_formats=2, start=0, reverse=False, extra=()):
    for j in range(n_formats):
        f = FORMATS_ROT[(start + j) % len(FORMATS_ROT)]
        case(f"{cid}.{'_'.join(x.strip('-') for x in f)}", " ".join(f + [b, r]))
    if reverse:
        case(f"{cid}.rev.changelog_json", " ".join(["changelog", "-f", "json", r, b]))
    for e in extra:
        case(f"{cid}.{e[0]}", " ".join(e[1] + [b, r]))


def gen_shared():
    rot = 0
    plan = [
        # cid, k, change, where, wrap, extra kwargs
        ("resp_k2_addopt", 2, "add_opt", "response", "plain", {}),
        ("resp_k3_type", 3, "type", "response", "plain", {}),
        ("resp_k4_pattern", 4, "pattern", "response", "plain", {}),
        ("resp_k5_enumadd", 5, "enum_add", "response", "plain", {}),
        ("resp_k6_delete", 6, "delete", "response", "plain", {}),
        ("resp_k7_multi", 7, "multi", "response", "plain", {}),
        ("resp_k3_required_rm", 3, "required_rm", "response", "plain", {}),
        ("resp_k2_deprecated", 2, "deprecated", "response", "plain", {}),
        ("resp_k3_addreq", 3, "add_req", "response", "plain", {}),
        ("resp_k1_addopt", 1, "add_opt", "response", "plain", {}),
        ("req_k2_required_add", 2, "required_add", "request", "plain", {}),
        ("req_k3_required_rm", 3, "required_rm", "request", "plain", {}),
        ("req_k4_enum_rm", 4, "enum_rm", "request", "plain", {}),
        ("req_k3_maxlen", 3, "maxlen", "request", "plain", {}),
        ("req_k5_addreq", 5, "add_req", "request", "plain", {}),
        ("req_k2_type", 2, "type", "request", "plain", {}),
        ("req_k3_delete", 3, "delete", "request", "plain", {}),
        ("both_k3_multi", 3, "multi", "both", "plain", {}),
        ("both_k4_format", 4, "format", "both", "plain", {}),
        ("items_k3_addopt", 3, "add_opt", "response", "items", {}),
        ("items_k4_req_required", 4, "required_add", "request", "items", {}),
        ("mixed_k5_type", 5, "type", "response", "mixed", {}),
        ("mixed_k6_req_maxlen", 6, "maxlen", "request", "mixed", {}),
        ("allofprop_k3_addopt", 3, "add_opt", "response", "allof_prop", {}),
        ("allofroot_k4_pattern", 4, "pattern", "response", "allof_root", {}),
        ("allofroot_k3_req_required", 3, "required_add", "request", "allof_root", {}),
        ("override_k2_pattern", 2, "pattern", "response", "override", {}),
        ("override_k4_req_addreq", 4, "add_req", "request", "override", {}),
        ("override_k3_enum_rm", 3, "enum_rm", "response", "override", {}),
        ("rename_k3_addopt", 3, "add_opt", "response", "plain", {"rename": True}),
        ("rename_k2_req_type", 2, "type", "request", "plain", {"rename": True}),
        ("header_k2_type", 2, "type", "header", "plain", {}),
        ("header_k3_enum_rm", 3, "enum_rm", "header", "plain", {}),
        ("header_k2_required_add", 2, "required_add", "header", "plain", {}),
        ("header_k4_addreq", 4, "add_req", "header", "plain", {}),
        ("twostatus_k2_addopt", 2, "add_opt", "two_status", "plain", {}),
        ("twomedia_k3_type", 3, "type", "two_media", "plain", {}),
        ("twomedia_k2_req_required", 2, "required_add", "two_media", "plain", {}),
        ("v30_k3_maxlen", 3, "maxlen", "response", "plain", {"version": "3.0.3"}),
        ("v30_k2_req_enum_rm", 2, "enum_rm", "request", "items", {"version": "3.0.3"}),
    ]
    for cid, k, change, where, wrap, kw in plan:
        if cid in DROPPED_SHARED:
            rot += 1  # keep the format rotation of every later case unchanged
            continue
        b, r = shared_pair(cid, k, change, where, wrap, **kw)
        add_pair_cases("shared." + cid, b, r, n_formats=2, start=rot, reverse=(rot % 4 == 0))
        rot += 1

    for cid, ok, ik, change in [
        ("o2i2_pattern", 2, 2, "pattern"),
        ("o3i2_addopt", 3, 2, "add_opt"),
        ("o2i3_type", 2, 3, "type"),
        ("o4i3_delete", 4, 3, "delete"),
        ("o1i3_enum_add", 1, 3, "enum_add"),
        ("o3i1_maxlen", 3, 1, "maxlen"),
    ]:
        b, r = nested_pair(cid, ok, ik, change)
        add_pair_cases("nested." + cid, b, r, n_formats=2, start=rot)
        rot += 1

    for cid, change, leaf, where in [
        ("node_resp", "node", False, "response"),
        ("node_req", "node", False, "request"),
        ("tag_resp_addopt", "add_opt", True, "response"),
        ("tag_req_required", "required_add", True, "request"),
        ("tag_resp_type", "type", True, "response"),
    ]:
        b, r = cyclic_pair(cid, change, leaf, where)
        add_pair_cases("cyclic." + cid, b, r, n_formats=2, start=rot)
        rot += 1

    for cid, change in [("addopt", "add_opt"), ("pattern", "pattern")]:
        b, r = ref_into_pair(cid, change)
        add_pair_cases("refinto." + cid, b, r, n_formats=2, start=rot)
        rot += 1

    # localized output of the shared-schema detail
    b, r = "specs/shared/resp_k5_enumadd_base.yaml", "specs/shared/resp_k5_enumadd_revision.yaml"
    for lang in ("ru", "es", "pt-br"):
        case(f"lang.{lang}.k5", f"changelog --lang {lang} {b} {r}")
    b, r = "specs/cyclic/tag_resp_addopt_base.yaml", "specs/cyclic/tag_resp_addopt_revision.yaml"
    for lang in ("ru", "pt-br"):
        case(f"lang.{lang}.cyclic", f"changelog --lang {lang} -f singleline {b} {r}")
    b, r = "specs/shared/resp_k2_addopt_base.yaml", "specs/shared/resp_k2_addopt_revision.yaml"
    case("lang.es.k2", f"changelog --lang es {b} {r}")


# ---------------------------------------------------------------- date / time formats

def gen_formats():
    combos = [("date", "date-time"), ("time", "date-time"), ("date-time", "date"), ("date", "time"),
              ("int32", "int64")]
    for i, (f1, f2) in enumerate(combos):
        sides = []
        for f in (f1, f2):
            t = "integer" if f.startswith("int") else "string"
            s = {"type": t, "format": f}
            sides.append(doc({"/fmt/{id}": {"put": {
                "parameters": [
                    {"name": "id", "in": "path", "required": True, "schema": s},
                    {"name": "since", "in": "query", "schema": s},
                    {"name": "X-At", "in": "header", "schema": s},
                ],
                "requestBody": json_body({"type": "object", "properties": {"at": s, "nested": {"type": "object", "properties": {"at": s}}}}),
                "responses": {"200": {"description": "ok",
                                      "headers": {"X-Until": {"schema": s}},
                                      "content": {"application/json": {"schema": {"type": "object", "properties": {"at": s}}}}}},
            }}}))
        b = write(f"formats/{f1}_to_{f2}_base.yaml", sides[0])
        r = write(f"formats/{f1}_to_{f2}_revision.yaml", sides[1])
        case(f"formats.{f1}_{f2}.singleline", f"changelog -f singleline {b} {r}")
        case(f"formats.{f1}_{f2}.breaking_failon", f"breaking --fail-on ERR {b} {r}")
        if i < 2:
            case(f"formats.{f1}_{f2}.json", f"changelog -f json {b} {r}")


# ---------------------------------------------------------------- list-of-types order

def gen_list_of_types():
    variants = [
        ("widen5", [{"type": "string"}], [{"type": t} for t in ["string", "integer", "boolean", "array", "object", "number"]]),
        ("narrow5", [{"type": t} for t in ["object", "string", "number", "integer", "boolean", "array"]], [{"type": "string"}]),
        ("swap", [{"type": t} for t in ["boolean", "integer", "array"]], [{"type": t} for t in ["object", "string", "number"]]),
    ]
    for cid, base_list, rev_list in variants:
        sides = []
        for lst in (base_list, rev_list):
            prop = {"oneOf": lst} if len(lst) > 1 else lst[0]
            body = {"type": "object", "properties": {"value": prop, "other": {"anyOf": lst} if len(lst) > 1 else lst[0]}}
            sides.append(doc({"/lot": {"post": {
                "requestBody": json_body(body),
                "parameters": [{"name": "q", "in": "query", "schema": prop}],
                "responses": json_resp(body)}}}))
        b = write(f"listoftypes/{cid}_base.yaml", sides[0])
        r = write(f"listoftypes/{cid}_revision.yaml", sides[1])
        case(f"lot.{cid}.singleline", f"changelog -f singleline {b} {r}", reps=6)
        case(f"lot.{cid}.diff_yaml", f"diff -f yaml {b} {r}", reps=6)
        case(f"lot.{cid}.json", f"changelog -f json {b} {r}", reps=4)


# ---------------------------------------------------------------- media type ordering

def gen_media_types():
    media = ("application/xml", "application/json", "application/vnd.a+json", "text/plain", "application/x-yaml")
    for cid, n in (("m3", 3), ("m5", 5)):
        sides = []
        for rev in (False, True):
            branches = [{"type": "string"}, {"type": "integer"}] + ([{"type": "boolean"}] if rev else [])
            body = {"type": "object", "properties": {"v": {"anyOf": branches}, "w": {"type": "string", "maxLength": 9 if rev else 10}}}
            sides.append(doc({"/media": {"post": {
                "requestBody": json_body(body, media=media[:n]),
                "responses": json_resp(body, media=media[:n])}}}))
        b = write(f"media/{cid}_base.yaml", sides[0])
        r = write(f"media/{cid}_revision.yaml", sides[1])
        case(f"media.{cid}.singleline", f"changelog -f singleline {b} {r}", reps=6)
        case(f"media.{cid}.json", f"changelog -f json {b} {r}", reps=4)


# ---------------------------------------------------------------- header property findings under a nullable wrapper

def gen_header_nullable(newrepo):
    src = os.path.join(newrepo, "data/checker")
    b = write("upstream/nullable_wrap_header_property_base.yaml", open(os.path.join(src, "nullable_wrap_header_property_base.yaml")).read())
    r = write("upstream/nullable_wrap_header_property_revision.yaml", open(os.path.join(src, "nullable_wrap_header_property_revision.yaml")).read())
    case("hdrnull.upstream.rev.singleline", f"changelog -f singleline {r} {b}")
    case("hdrnull.upstream.rev.json", f"changelog -f json {r} {b}")
    case("hdrnull.upstream.fwd.text", f"changelog {b} {r}")
    # variants: other names, cookie/query not affected, deeper object
    for cid, pin in (("hdr", "header"), ("query", "query")):
        sides = []
        for wrapped in (True, False):
            def maybe(s):
                return {"oneOf": [{"type": "null"}, s]} if wrapped else s
            sides.append(doc({"/n": {"post": {
                "parameters": [
                    {"name": "X-Account" if pin == "header" else "account", "in": pin, "schema": {"type": "object", "properties": {
                        "region": maybe({"type": "string", "enum": ["eu", "us"]}),
                        "owner": maybe({"type": "object", "required": ["id", "kind"], "properties": {"id": {"type": "string"}, "kind": {"type": "string"}}}),
                        "plain": {"type": "string"},
                    }}},
                    {"name": "X-Tier" if pin == "header" else "tier", "in": pin, "schema": maybe({"type": "string", "enum": ["gold", "silver"]})},
                    {"name": "X-Who" if pin == "header" else "who", "in": pin, "schema": maybe({"type": "object", "required": ["id"], "properties": {"id": {"type": "string"}}})},
                ],
                "responses": {"204": {"description": "none"}}}}}))
        b = write(f"hdrnull/{cid}_wrapped.yaml", sides[0])
        r = write(f"hdrnull/{cid}_unwrapped.yaml", sides[1])
        case(f"hdrnull.{cid}.unwrap.singleline", f"changelog -f singleline {b} {r}")
        case(f"hdrnull.{cid}.unwrap.json", f"breaking -f json {b} {r}")
        case(f"hdrnull.{cid}.wrap.singleline", f"changelog -f singleline {r} {b}")


# ---------------------------------------------------------------- flatten determinism

def gen_flatten(newrepo):
    src = open(os.path.join(newrepo, "data/allof/cycle-through-oneof.yaml")).read()
    p = write("flatten/cycle-through-oneof.yaml", src)
    case("flatten.cycle.yaml", f"flatten -f yaml {p}", reps=10)
    case("flatten.cycle.json", f"flatten -f json {p}", reps=10)
    case("flatten.cycle.diff_self", f"diff --flatten-allof -f yaml {p} {p}", reps=5)
    # variants: renamed components and extra properties so map order differs
    v1 = (src.replace("PeriodZones", "PZList").replace("PeriodZone", "PZItem")
             .replace("ZoneBase", "AreaBase").replace("Zone'", "Area'").replace("    Zone:", "    Area:"))
    p1 = write("flatten/cycle-variant-a.yaml", v1)
    case("flatten.varA.yaml", f"flatten -f yaml {p1}", reps=10)
    v2 = src.replace("    Page:\n      type: object\n",
                     "    Page:\n      type: object\n      properties:\n        size: {type: integer}\n        cursor: {type: string}\n")
    v2 = v2.replace("          currentPeriod:\n", "          nextPeriod:\n            allOf:\n            - $ref: '#/components/schemas/Period'\n          currentPeriod:\n")
    p2 = write("flatten/cycle-variant-b.yaml", v2)
    case("flatten.varB.yaml", f"flatten -f yaml {p2}", reps=10)
    case("flatten.varB.changelog_flat", f"changelog --flatten-allof -f singleline {p} {p2}", reps=4)


# ---------------------------------------------------------------- upstream fixtures for the new behaviour

def gen_upstream(newrepo):
    src = os.path.join(newrepo, "data/checker")
    names = sorted(f for f in os.listdir(src) if f.startswith("shared_schema") and f.endswith("_base.yaml"))
    for i, f in enumerate(names):
        stem = f[: -len("_base.yaml")]
        b = write(f"upstream/{f}", open(os.path.join(src, f)).read())
        r = write(f"upstream/{stem}_revision.yaml", open(os.path.join(src, stem + "_revision.yaml")).read())
        add_pair_cases("upstream." + stem, b, r, n_formats=3, start=i, reverse=True)
    for stem in ("request_body_any_of_media_type",):
        b = write(f"upstream/{stem}_base.yaml", open(os.path.join(src, stem + "_base.yaml")).read())
        r = write(f"upstream/{stem}_revision.yaml", open(os.path.join(src, stem + "_revision.yaml")).read())
        case(f"upstream.{stem}.json", f"changelog -f json {b} {r}", reps=5)
        case(f"upstream.{stem}.singleline", f"changelog -f singleline {b} {r}", reps=5)
    lot = os.path.join(newrepo, "data/list-of-types")
    for stem in ("list-to-list", "list-to-single", "body-test"):
        b = write(f"upstream/lot-{stem}-base.yaml", open(os.path.join(lot, stem + "-base.yaml")).read())
        r = write(f"upstream/lot-{stem}-revision.yaml", open(os.path.join(lot, stem + "-revision.yaml")).read())
        case(f"upstream.lot.{stem}.singleline", f"changelog -f singleline {b} {r}", reps=5)


# ---------------------------------------------------------------- regressions: repo fixtures whose output did not change

REGRESS = [
    ("data/openapi-test1.yaml", "data/openapi-test3.yaml"),
    ("data/openapi-test1.yaml", "data/openapi-test2.yaml"),
    ("data/openapi-test4.yaml", "data/openapi-test2.yaml"),
    ("data/simple1.yaml", "data/simple2.yaml"),
    ("data/home-iot-api-1.yaml", "data/home-iot-api-2.yaml"),
    ("data/list-of-types/body-narrowing-base.yaml", "data/list-of-types/body-narrowing-revision.yaml"),
    ("data/list-of-types/edge-cases-base.yaml", "data/list-of-types/edge-cases-revision.yaml"),
]


def regress_pairs(oldrepo):
    """The fixed pairs above plus every 7th base/revision pair of data/checker."""
    pairs = list(REGRESS)
    d = os.path.join(oldrepo, "data/checker")
    stems = sorted(f[: -len("_base.yaml")] for f in os.listdir(d)
                   if f.endswith("_base.yaml") and os.path.exists(os.path.join(d, f.replace("_base.yaml", "_revision.yaml"))))
    for stem in stems[3::7]:
        pairs.append((f"data/checker/{stem}_base.yaml", f"data/checker/{stem}_revision.yaml"))
    return pairs


def gen_regress(oldrepo):
    for i, (b, r) in enumerate(regress_pairs(oldrepo)):
        bp, rp = os.path.join(oldrepo, b), os.path.join(oldrepo, r)
        if not (os.path.exists(bp) and os.path.exists(rp)):
            print("skip missing", b, r, file=sys.stderr)
            continue
        bb = write("regress/" + b[len("data/"):], open(bp).read())
        rr = write("regress/" + r[len("data/"):], open(rp).read())
        cid = f"regress.{i:02d}." + os.path.basename(b).replace(".yaml", "")
        add_pair_cases(cid, bb, rr, n_formats=2, start=i)
    p = write("regress/openapi-test1.yaml", open(os.path.join(oldrepo, "data/openapi-test1.yaml")).read())
    case("regress.flatten.test1", f"flatten -f yaml {p}")
    case("regress.diff.test1_test3", "diff -f yaml specs/regress/openapi-test1.yaml specs/regress/openapi-test3.yaml")


def prune(ref, runs=int(os.environ.get("PRUNE_RUNS", "30"))):
    """Drop cases on which the reference itself is not deterministic."""
    import subprocess
    keep = []
    for cid, reps, args in cases:
        outs = set()
        for _ in range(runs):
            p = subprocess.run([ref] + args.split(), cwd=CORPUS, capture_output=True, env={**os.environ, "NO_COLOR": "1"})
            outs.add((p.stdout, p.returncode))
        if len(outs) == 1:
            keep.append((cid, reps, args))
        else:
            print("dropped (reference nondeterministic):", cid, file=sys.stderr)
    cases[:] = keep


def main():
    oldrepo, newrepo = sys.argv[1], sys.argv[2]
    if os.path.exists(CORPUS):
        shutil.rmtree(CORPUS)
    os.makedirs(SPECS)
    gen_shared()
    gen_formats()
    gen_list_of_types()
    gen_media_types()
    gen_header_nullable(newrepo)
    gen_flatten(newrepo)
    gen_upstream(newrepo)
    gen_regress(oldrepo)
    ref = os.environ.get("REF")
    if ref:
        prune(ref)
    ids = [c[0] for c in cases]
    assert len(ids) == len(set(ids)), "duplicate case ids"
    with open(os.path.join(CORPUS, "cases.txt"), "w") as f:
        for cid, reps, args in cases:
            f.write(f"{cid}\t{reps}\t{args}\n")
    print(f"{len(cases)} cases", file=sys.stderr)


if __name__ == "__main__":
    main()
