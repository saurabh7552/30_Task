#!/usr/bin/env python3
"""Generates the hidden scenario corpus (tests/corpus/*.json) for headscale-magicdns.

Every scenario is a dnsprobe scenario (see environment/probe/README.txt). The expected results are
recorded from the reference binary (tests/mk_expected.sh), never written by hand.

    python3 gen_corpus.py OUTDIR
"""
import itertools
import json
import os
import random
import sys

out = sys.argv[1] if len(sys.argv) > 1 else "corpus"
os.makedirs(out, exist_ok=True)
SC = {}
rnd = random.Random(20261014)


def dns(body):
    return "dns:\n" + "".join("  " + l + "\n" for l in body.strip().splitlines())


def ct(cfg, **kw):
    d = {"mode": "configtest", "config": cfg}
    d.update(kw)
    return d


def sv(cfg, nodes, users=("alice", "bob", "carol"), steps=(), mask=False, files=None, tail=True, **kw):
    s = [{"op": "register", "user": u, "hostname": h, "os": o} for (u, h, o) in nodes]
    s += [{"op": "map", "node": i} for i in range(len(nodes))] if tail else []
    s += list(steps)
    if tail:
        s += [{"op": "list"}]
    d = {"config": cfg, "users": list(users), "steps": s}
    if mask:
        d["mask_suffix"] = True
    if files:
        d["files"] = files
    d.update(kw)
    return d


G1 = "nameservers:\n  global: [1.1.1.1]"
G2 = "nameservers:\n  global: [1.1.1.1, 2606:4700:4700::1111, 'https://dns.example.net/dns-query']"
GN = "nameservers:\n  global: ['https://dns.nextdns.io/abc123', 8.8.8.8]"
SPLIT = "nameservers:\n  split:\n    corp.example: [10.0.0.1, 10.0.0.2]\n    lab.example: [10.0.1.1]"
BOTH = "nameservers:\n  global: [9.9.9.9]\n  split:\n    corp.example: [10.0.0.1]"

# ---------------------------------------------------------------------------------------------
# cfg.override: the DNS switch matrix (configtest)
# ---------------------------------------------------------------------------------------------
magics = [True, False]
bases = ["ts.example", ""]
overrides = [None, True, False]
globals_ = {"none": "", "one": "nameservers:\n  global: [1.1.1.1]", "two": "nameservers:\n  global: [1.1.1.1, 9.9.9.9]",
            "empty": "nameservers:\n  global: []", "split": SPLIT}
for m, b, o, (gk, g) in itertools.product(magics, bases, overrides, globals_.items()):
    body = f"magic_dns: {str(m).lower()}\nbase_domain: '{b}'\n"
    if o is not None:
        body += f"override_local_dns: {str(o).lower()}\n"
    body += g
    SC[f"cfg.ov.{'m' if m else 'n'}_{'b' if b else 'x'}_{'u' if o is None else ('t' if o else 'f')}_{gk}"] = ct(dns(body))

# ---------------------------------------------------------------------------------------------
# cfg.removed: use_username_in_magic_dns
# ---------------------------------------------------------------------------------------------
for k, v in itertools.product(["dns.use_username_in_magic_dns", "dns_config.use_username_in_magic_dns"], ["true", "false"]):
    if k.startswith("dns."):
        cfg = dns(f"base_domain: ts.example\nuse_username_in_magic_dns: {v}\n{G1}")
    else:
        cfg = f"dns_config:\n  use_username_in_magic_dns: {v}\n" + dns(f"base_domain: ts.example\n{G1}")
    SC[f"cfg.user.{k.split('.')[0]}_{v}"] = ct(cfg)
SC["cfg.user.legacy_block"] = ct("dns_config:\n  magic_dns: true\n  base_domain: ts.example\n  nameservers: [1.1.1.1]\n  use_username_in_magic_dns: true\n")
SC["cfg.user.with_no_nameservers"] = ct(dns("base_domain: ts.example\nuse_username_in_magic_dns: true"))
SC["cfg.user.with_bad_server_url"] = ct("server_url: https://hs.ts.example\n" + dns(f"base_domain: ts.example\nuse_username_in_magic_dns: true\n{G1}"))
SC["cfg.user.with_extra_conflict"] = ct(dns(f"base_domain: ts.example\nuse_username_in_magic_dns: true\nextra_records: [{{name: a.ts.example, type: A, value: 1.2.3.4}}]\nextra_records_path: x.json\n{G1}"), files={"x.json": "[]"})
SC["cfg.user.env"] = ct(dns(f"base_domain: ts.example\n{G1}"), env={"HEADSCALE_DNS_USE_USERNAME_IN_MAGIC_DNS": "true"})
SC["cfg.user.env_false"] = ct(dns(f"base_domain: ts.example\n{G1}"), env={"HEADSCALE_DNS_USE_USERNAME_IN_MAGIC_DNS": "false"})
SC["cfg.user.server_runs"] = {"config": dns(f"base_domain: ts.example\nuse_username_in_magic_dns: true\n{G1}"), "users": [], "steps": []}

# ---------------------------------------------------------------------------------------------
# cfg.srv: server_url against base_domain
# ---------------------------------------------------------------------------------------------
pairs = [
    ("https://example.com", "example.com"), ("https://hs.example.com", "example.com"), ("https://a.b.example.com", "example.com"),
    ("https://notexample.com", "example.com"), ("https://example.com.evil.net", "example.com"), ("https://example.hs.net", "example"),
    ("https://example.com", "hs.example.com"), ("https://b.example.com", "a.example.com"), ("https://hs.example.com:8443", "example.com"),
    ("https://example.com:8443", "example.com"), ("https://hs.example.com/headscale", "example.com"), ("https://HS.Example.COM", "example.com"),
    ("https://hs.example.com", "EXAMPLE.COM"), ("http://hs.example.com", "example.com"), ("http://192.0.2.10:8080", "example.com"),
    ("http://192.0.2.10", "2.10"), ("http://[2001:db8::1]:8080", "example.com"), ("https://hs.example.com", "com"), ("https://example.com", "com"),
    ("https://hs.example.com", "example.com."), ("https://hs.example.com.", "example.com"), ("https://hs.example.com.", "example.com."),
    ("https://u@hs.example.com", "example.com"), ("https://u:p@hs.example.com:444", "example.com"), ("https://hs.exa mple.com", "example.com"),
    ("https://hs.example.com:abc", "example.com"), ("https://a.b.c.example", "c.example"), ("https://a.b.c.example", "b.c.example"),
    ("https://a.b.c.example", "a.b.c.example"), ("https://c.example", "a.b.c.example"), ("https://hsts.example", "ts.example"),
    ("https://hs.ts.example", "ts.example"), ("https://ts.example", "ts.example"), ("https://localhost:8080", "localhost"),
    ("https://hs.localhost:8080", "localhost"), ("https://hs.tailnet.example", "tailnet.example"), ("https://tailnet.example", "tailnet.example"),
    ("https://a-b.example.com", "b.example.com"), ("https://hs.example.com?x=1", "example.com"), ("https://hs.example.com#frag", "example.com"),
    ("https://xn--bcher-kva.example", "example"), ("https://hs.example", "example"), ("https://my.hs.example", "hs.example"),
]
for i, (u, b) in enumerate(pairs):
    SC[f"cfg.srv.{i:02d}"] = ct(f"server_url: '{u}'\n" + dns(f"magic_dns: true\nbase_domain: '{b}'\n{G1}"))
for i, (u, b) in enumerate([("https://hs.example.com", "example.com"), ("https://example.com", "example.com"), ("https://hs.example.com:8443", "example.com")]):
    SC[f"cfg.srv.nomagic.{i}"] = ct(f"server_url: '{u}'\n" + dns(f"magic_dns: false\nbase_domain: '{b}'\n{G1}"))
    SC[f"cfg.srv.fallback.{i}"] = ct(f"server_url: '{u}'\n" + dns(f"magic_dns: true\nbase_domain: '{b}'\noverride_local_dns: false"))
    SC[f"cfg.srv.nons.{i}"] = ct(f"server_url: '{u}'\n" + dns(f"magic_dns: true\nbase_domain: '{b}'"))
SC["cfg.srv.nobase"] = ct("server_url: https://hs.example.com\n" + dns(f"magic_dns: false\nbase_domain: ''\n{G1}"))
SC["cfg.srv.env_base"] = ct("server_url: https://hs.ts.example\n" + dns(f"base_domain: other.example\n{G1}"), env={"HEADSCALE_DNS_BASE_DOMAIN": "ts.example"})
SC["cfg.srv.env_url"] = ct("server_url: https://hs.other.example\n" + dns(f"base_domain: ts.example\n{G1}"), env={"HEADSCALE_SERVER_URL": "https://hs.ts.example"})

# ---------------------------------------------------------------------------------------------
# cfg.prec: several problems at once, which one is reported
# ---------------------------------------------------------------------------------------------
SC["cfg.prec.nons_srv"] = ct("server_url: https://hs.ts.example\n" + dns("base_domain: ts.example"))
SC["cfg.prec.nons_nobase"] = ct(dns("magic_dns: true\nbase_domain: ''"))
SC["cfg.prec.nons_letsencrypt"] = ct("tls_letsencrypt_hostname: hs.example.org\ntls_cert_path: a.pem\n" + dns("base_domain: ts.example"))
SC["cfg.prec.extra_srv"] = ct("server_url: https://hs.ts.example\n" + dns(f"base_domain: ts.example\nextra_records_path: x.json\nextra_records: [{{name: a.ts.example, type: A, value: 1.2.3.4}}]\n{G1}"), files={"x.json": "[]"})
SC["cfg.prec.extra_nons"] = ct(dns("base_domain: ts.example\nextra_records_path: x.json\nextra_records: [{name: a.ts.example, type: A, value: 1.2.3.4}]"), files={"x.json": "[]"})
SC["cfg.prec.srv_badurl_nons"] = ct("server_url: 'https://hs.ts.example:abc'\n" + dns("base_domain: ts.example"))
SC["cfg.prec.env_override"] = ct(dns("base_domain: ts.example"), env={"HEADSCALE_DNS_OVERRIDE_LOCAL_DNS": "false"})
SC["cfg.prec.env_override_true"] = ct(dns("base_domain: ts.example\noverride_local_dns: false"), env={"HEADSCALE_DNS_OVERRIDE_LOCAL_DNS": "true"})
SC["cfg.prec.srv_scheme"] = ct("server_url: ftp://hs.ts.example\n" + dns("base_domain: ts.example"))
SC["cfg.prec.nons_nomagic_nobase"] = ct(dns("magic_dns: false\nbase_domain: ''"))

# legacy dns_config block
SC["cfg.legacy.all"] = ct("dns_config:\n  magic_dns: true\n  base_domain: ts.example\n  nameservers: [1.1.1.1]\n  domains: [a.example]\n  restricted_nameservers:\n    corp.example: [10.0.0.1]\n")
SC["cfg.legacy.no_ns"] = ct("dns_config:\n  magic_dns: true\n  base_domain: ts.example\n")
SC["cfg.legacy.no_ns_override_f"] = ct("dns_config:\n  magic_dns: true\n  base_domain: ts.example\n  override_local_dns: false\n")
SC["cfg.legacy.no_ns_override_t"] = ct("dns_config:\n  magic_dns: true\n  base_domain: ts.example\n  override_local_dns: true\n")
SC["cfg.legacy.mixed"] = ct("dns_config:\n  override_local_dns: false\n  base_domain: ts.example\n" + dns("magic_dns: true"))
SC["cfg.legacy.new_ns_old_override"] = ct("dns_config:\n  override_local_dns: false\n" + dns(f"base_domain: ts.example\n{G1}"))

# plain and unchanged settings that must keep working
SC["cfg.ok.default"] = ct("")
SC["cfg.ok.google"] = ct(dns("magic_dns: true\nbase_domain: ts.example\nnameservers:\n  global: [8.8.8.8, 8.8.4.4]\nsearch_domains: [a.example, b.example]"))
SC["cfg.ok.split"] = ct(dns(f"magic_dns: true\nbase_domain: ts.example\n{BOTH}\nsearch_domains: [corp.example]"))
SC["cfg.ok.extra_inline"] = ct(dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records:\n  - {{name: a.ts.example, type: A, value: 100.64.0.9}}"))
SC["cfg.ok.extra_path"] = ct(dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: x.json"), files={"x.json": "[]"})
SC["cfg.ok.extra_path_missing_configtest"] = ct(dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: missing.json"))
SC["cfg.ok.bad_extra_inline"] = ct(dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records: 5"))
SC["cfg.ok.bad_nameserver_type"] = ct(dns("magic_dns: true\nbase_domain: ts.example\nnameservers:\n  global: 5"))

# ---------------------------------------------------------------------------------------------
# cfg.extra (serve mode: the file is read at start)
# ---------------------------------------------------------------------------------------------
EXC = dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: extra.json")
rec = lambda n, t, v: {"name": n, "type": t, "value": v}
A = json.dumps([rec("a.ts.example", "A", "100.64.0.9")])
B = json.dumps([rec("b.ts.example", "A", "100.64.0.8"), rec("c.ts.example", "AAAA", "fd7a:115c:a1e0::8")])
ONE = [("alice", "laptop", "linux")]


def start_with(content, name):
    SC[f"net.extra.start_{name}"] = {"config": EXC, "users": ["alice"], "files": {"extra.json": content},
                                      "steps": [{"op": "register", "user": "alice", "hostname": "laptop", "os": "linux"}, {"op": "map", "node": 0}]}


start_with(A, "one")
start_with(B, "two")
start_with("[]", "empty_list")
start_with("", "empty_file")
start_with("null", "null")
start_with("{bad", "invalid")
start_with(json.dumps({"name": "a", "type": "A", "value": "1.2.3.4"}), "object")
start_with(json.dumps([rec("a.ts.example", "A", "100.64.0.9")] * 3), "dups")
start_with(json.dumps([rec("a.ts.example", "TXT", "hello world"), rec("a.ts.example", "A", "1.1.1.1")]), "mixed_types")
start_with(json.dumps([{"name": "a.ts.example", "type": "A", "value": "1.2.3.4", "ttl": 5}]), "unknown_field")
start_with(json.dumps([rec(f"h{i}.ts.example", "A", f"100.64.1.{i}") for i in range(12)]), "twelve")
start_with(json.dumps([rec("z.ts.example", "A", "1.1.1.1"), rec("a.ts.example", "A", "2.2.2.2")]), "unordered")
SC["net.extra.start_missing"] = {"config": EXC, "users": [], "steps": []}
SC["net.extra.start_dir"] = {"config": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: sub"), "files": {"sub/x": "1"}, "users": [], "steps": []}
SC["net.extra.both"] = {"config": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: extra.json\nextra_records: [{{name: a.ts.example, type: A, value: 1.2.3.4}}]"), "files": {"extra.json": A}, "users": [], "steps": []}
SC["net.extra.inline"] = sv(dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records:\n  - {{name: z.ts.example, type: A, value: 100.64.0.9}}\n  - {{name: a.ts.example, type: AAAA, value: 'fd7a:115c:a1e0::9'}}"), ONE)
SC["net.extra.subdir_path"] = {"config": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records_path: records/extra.json"), "files": {"records/extra.json": A}, "users": ["alice"],
                               "steps": [{"op": "register", "user": "alice", "hostname": "laptop", "os": "linux"}, {"op": "map", "node": 0}]}


def live(first, steps, name, nodes=1):
    pre = [{"op": "register", "user": "alice", "hostname": "laptop", "os": "linux"}]
    if nodes == 2:
        pre.append({"op": "register", "user": "bob", "hostname": "phone", "os": "iOS"})
    maps = [{"op": "map", "node": i} for i in range(nodes)]
    SC[f"net.live.{name}"] = {"config": EXC, "users": ["alice", "bob"], "files": {"extra.json": first}, "steps": pre + maps + steps}


W = lambda c: {"op": "write", "file": "extra.json", "content": c}
CH = lambda n=0: {"op": "map", "node": n, "wait_ms": 5000}
SL = {"op": "sleep", "wait_ms": 1500}
live(A, [W(B), CH()], "replace")
live(A, [W(B), CH(0), CH(1)], "replace_two_nodes", nodes=2)
live(A, [W("[]"), CH()], "to_empty_list")
live(A, [W(""), SL, {"op": "map", "node": 0}], "to_empty_file")
live(A, [W("{not json"), SL, {"op": "map", "node": 0}], "to_invalid")
live(A, [W(A), SL, {"op": "map", "node": 0}], "same_content")
live(A, [W("null"), SL, {"op": "map", "node": 0}], "to_null")
live(A, [W(json.dumps({"name": "a"})), SL, {"op": "map", "node": 0}], "to_object")
live(A, [W("{not json"), SL, W(B), CH()], "invalid_then_valid")
live(A, [W(B), CH(), W(A), CH()], "two_changes")
live("[]", [W(A), CH()], "from_empty_list")
live(A, [W(json.dumps([rec("a.ts.example", "A", "100.64.0.9")] * 2 + [rec("b.ts.example", "A", "1.1.1.1")])), CH()], "to_dups")
live(A, [W(A + "\n"), SL, {"op": "map", "node": 0}], "same_whitespace")
live(A, [{"op": "register", "user": "bob", "hostname": "late", "os": "linux"}, W(B), CH(0), {"op": "map", "node": 1, "wait_ms": 100}], "late_joiner")

# atomic replacement, removal and re-creation of the watched file
RP = lambda c: {"op": "replace", "file": "extra.json", "content": c}
RM = {"op": "remove", "file": "extra.json"}
live(A, [RP(B), CH()], "atomic_replace")
live(A, [RP(B), CH(), RP(A), CH()], "atomic_replace_twice")
live(A, [RP(B), CH(), W(A), CH()], "atomic_then_write")
live(A, [W(B), CH(), RP(A), CH()], "write_then_atomic")
live(A, [RP("{bad"), SL, {"op": "map", "node": 0}], "atomic_invalid")
live(A, [RP(""), SL, {"op": "map", "node": 0}], "atomic_empty_file")
live(A, [RP("[]"), CH()], "atomic_empty_list")
live(A, [RM, SL, {"op": "map", "node": 0}], "removed")
live(A, [RM, SL, W(B), CH()], "removed_then_written")
live(A, [RM, SL, RP(B), CH()], "removed_then_replaced")
live(A, [W(B), CH(), W("[]"), CH(), W(A), CH()], "three_writes")
live(A, [RP(B), CH(0), CH(1)], "atomic_two_nodes", nodes=2)

# ---------------------------------------------------------------------------------------------
# net.dns: what nodes receive
# ---------------------------------------------------------------------------------------------
N2 = [("alice", "laptop", "linux"), ("bob", "phone", "iOS")]
N3 = [("alice", "laptop", "linux"), ("bob", "phone", "iOS"), ("carol", "nas", "freebsd")]
cases = {
    "plain": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}"),
    "two_ns": dns(f"magic_dns: true\nbase_domain: ts.example\n{G2}"),
    "fallback": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\n{G2}"),
    "fallback_nextdns": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\n{GN}"),
    "nextdns": dns(f"magic_dns: true\nbase_domain: ts.example\n{GN}"),
    "nextdns_explicit": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: true\n{GN}"),
    "no_ns_fallback": dns("magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false"),
    "no_ns_fallback_search": dns("magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\nsearch_domains: [a.example, b.example]"),
    "split_fallback": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\n{SPLIT}"),
    "split_global": dns(f"magic_dns: true\nbase_domain: ts.example\n{BOTH}"),
    "split_global_fallback": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\n{BOTH}"),
    "nomagic": dns(f"magic_dns: false\nbase_domain: ts.example\n{G1}"),
    "nomagic_fallback": dns("magic_dns: false\nbase_domain: ts.example\noverride_local_dns: false"),
    "nomagic_search": dns(f"magic_dns: false\nbase_domain: ts.example\n{G1}\nsearch_domains: [a.example]"),
    "nomagic_nobase": dns(f"magic_dns: false\nbase_domain: ''\n{G1}"),
    "nomagic_nobase_fallback": dns("magic_dns: false\nbase_domain: ''\noverride_local_dns: false\nsearch_domains: [a.example]"),
    "search_dup": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nsearch_domains: [ts.example, a.example, a.example]"),
    "extra_inline": dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}\nextra_records:\n  - {{name: z.ts.example, type: A, value: 100.64.0.9}}\n  - {{name: a.ts.example, type: AAAA, value: 'fd7a:115c:a1e0::9'}}"),
    "extra_inline_fallback": dns("magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\nextra_records:\n  - {name: a.ts.example, type: A, value: 100.64.0.9}"),
    "everything": dns(f"magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false\n{GN.replace('global: [', 'global: [10.9.9.9, ')}\nsearch_domains: [a.example]\nextra_records:\n  - {{name: a.ts.example, type: A, value: 100.64.0.9}}"),
    "base_upper": dns(f"magic_dns: true\nbase_domain: TS.Example\n{G1}"),
    "base_deep": dns(f"magic_dns: true\nbase_domain: a.b.c.ts.example\n{G1}"),
}
for k, c in cases.items():
    SC[f"net.dns.{k}"] = sv(c, N2 if k != "everything" else N3)

for i, u in enumerate(["https://hs.corp.net", "https://hs.corp.net:8443", "https://HS.Corp.Net", "http://192.0.2.10:8080", "http://[2001:db8::1]:8080",
                       "https://hs.corp.net/prefix/", "https://hs.corp.net.", "https://corp.net", "https://hs.ts.example.org", "http://localhost:8080",
                       "https://user@hs.corp.net", "https://ts.example.net", "https://hs.example.com:443/x?y=1"]):
    SC[f"net.srvdomain.{i:02d}"] = sv(f"server_url: '{u}'\n" + dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}"), N2[:1])
SC["net.srvdomain.nomagic_nobase"] = sv("server_url: https://hs.corp.net\n" + dns(f"magic_dns: false\nbase_domain: ''\n{G1}"), N2[:1])
SC["net.srvdomain.nomagic"] = sv("server_url: https://hs.corp.net\n" + dns(f"magic_dns: false\nbase_domain: ts.example\n{G1}"), N2[:1])
SC["net.srvdomain.fallback"] = sv("server_url: https://hs.corp.net\n" + dns("magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false"), N2[:1])

# ---------------------------------------------------------------------------------------------
# net.names: node names from reported hostnames
# ---------------------------------------------------------------------------------------------
BASE = dns(f"magic_dns: true\nbase_domain: ts.example\n{G1}")
groups = [
    ["laptop", "Server-01", "DESKTOP-ABC123", "web.prod", "db_primary", "Alice's iPhone"],
    ["my host", "MiXeD-CaSe", "x1", "a-b-c", "node.with.dots", "Ünïcode-Host"],
    ["host@example", "123numeric", "under_score_name", "pi4", "build-agent_7", "NAS (main)"],
    ["emoji-\U0001F600-pc", "UPPER", "Tab\tName", "semi;colon", "plus+sign", "ok-name"],
    ["a" * 63, "B" * 40 + "_" * 5 + "c" * 10, "-leading", "trailing-", "dash--dash", "dot.-dash"],
    ["a" * 62 + "_" + "b", "r" * 63 + "_", "k" * 30 + "." + "m" * 30, "x" * 20 + "@" + "y" * 20, "q", "ab"],
    ["host.", ".host", "a..b", "1.2", "localhost", "WIN-5QK3J2"],
]
for gi, hs in enumerate(groups):
    users = ["alice", "bob", "carol"]
    nodes = [(users[i % 3], h, ["linux", "windows", "iOS"][i % 3]) for i, h in enumerate(hs)]
    SC[f"net.names.g{gi}"] = sv(BASE, nodes)
for k, h in {"long64": "a" * 64, "long70": "b" * 70, "long64_bad1": "c" * 63 + "_" + "d", "long63_dots": "e" * 31 + "." + "f" * 31}.items():
    SC[f"net.names.single_{k}"] = sv(BASE, [("alice", h, "linux")])
for k, c in {"nomagic": dns(f"magic_dns: false\nbase_domain: ts.example\n{G1}"), "nobase": dns(f"magic_dns: false\nbase_domain: ''\n{G1}"),
             "base_deep": dns(f"magic_dns: true\nbase_domain: a.b.ts.example\n{G1}"), "base_upper": dns(f"magic_dns: true\nbase_domain: TS.Example\n{G1}"),
             "fallback": dns("magic_dns: true\nbase_domain: ts.example\noverride_local_dns: false")}.items():
    SC[f"net.names.cfg_{k}"] = sv(c, [("alice", "Box_1", "linux"), ("bob", "other.Host", "linux")])

# uniqueness
dup = lambda hosts, users=("alice", "alice", "alice", "alice"): [(users[i], h, "linux") for i, h in enumerate(hosts)]
SC["net.dup.same"] = sv(BASE, dup(["pc", "pc"]), mask=True)
SC["net.dup.three"] = sv(BASE, dup(["pc", "pc", "pc"]), mask=True)
SC["net.dup.users"] = sv(BASE, [("alice", "pc", "linux"), ("bob", "pc", "linux")], mask=True)
SC["net.dup.case"] = sv(BASE, dup(["PC", "pc"]), mask=True)
SC["net.dup.normalised"] = sv(BASE, [("alice", "My_PC", "linux"), ("bob", "MyPC", "linux")], mask=True)
SC["net.dup.normalised2"] = sv(BASE, dup(["my pc", "mypc", "MY.PC"]), mask=True)
SC["net.dup.long"] = sv(BASE, dup(["a" * 63, "a" * 63]), mask=True)
SC["net.dup.long_after"] = sv(BASE, dup(["a" * 62 + "_" + "a", "a" * 63]), mask=True)
SC["net.dup.distinct_ok"] = sv(BASE, dup(["pc1", "pc2", "pc-1"]))
SC["net.dup.after_rename"] = sv(BASE, dup(["pc", "pc"]), mask=True, steps=[{"op": "rename", "node": 1, "name": "other"}, {"op": "map", "node": 0}, {"op": "map", "node": 1}])

# ---------------------------------------------------------------------------------------------
# net.rehost / net.rename
# ---------------------------------------------------------------------------------------------
two = lambda extra, hosts=("alpha", "beta"): sv(BASE, [("alice", hosts[0], "linux"), ("bob", hosts[1], "linux")], steps=extra + [{"op": "map", "node": 0}, {"op": "map", "node": 1}, {"op": "list"}], tail=False,
                                                  mask=True)
M = lambda i: {"op": "map", "node": i}
H = lambda i, h: {"op": "hostname", "node": i, "hostname": h}
R = lambda i, n: {"op": "rename", "node": i, "name": n}
SC["net.rehost.simple"] = two([H(1, "Gamma")])
SC["net.rehost.underscore"] = two([H(1, "New_Name 2")])
SC["net.rehost.dots"] = two([H(1, "Foo.Bar")])
SC["net.rehost.unicode"] = two([H(1, "häst")])
SC["net.rehost.long_ok"] = two([H(1, "z" * 63)])
SC["net.rehost.one_char"] = two([H(1, "q")])
SC["net.rehost.twice"] = two([H(1, "Gamma"), H(1, "Delta_9"), H(1, "epsilon")])
SC["net.rehost.back_and_forth"] = two([H(1, "Gamma"), H(1, "Beta")])
SC["net.rehost.same_given"] = two([H(1, "BETA")])
SC["net.rehost.after_rename"] = two([R(1, "fixed"), H(1, "Other")])
SC["net.rehost.after_rename_twice"] = two([R(1, "fixed"), H(1, "Other"), H(1, "More")])
SC["net.rehost.rename_to_hostname"] = two([R(1, "fixed"), R(1, "beta"), H(1, "Gamma")])
SC["net.rehost.rename_to_normalised"] = two([H(1, "My_Box"), R(1, "fixed"), R(1, "mybox"), H(1, "Third")])
SC["net.rehost.first_node"] = two([H(0, "Renamed_Alpha")])
SC["net.rehost.both"] = two([H(0, "A_1"), H(1, "B_2")])
SC["net.rehost.colon"] = two([H(1, "ho:st")])
for k, nm in {"ok": "custom-name", "digits": "42", "dots": "x.y", "two": "ab", "len63": "n" * 63, "upper": "Custom", "one": "x", "underscore": "a_b", "len64": "n" * 64,
              "lead_dash": "-x", "unicode": "häst", "space": "a b", "empty": "", "collide": "alpha", "self": "beta"}.items():
    SC[f"net.rename.{k}"] = two([R(1, nm)])
SC["net.rename.twice"] = two([R(1, "first"), R(1, "second")])
SC["net.rename.then_other"] = two([R(1, "first"), R(0, "second")])
SC["net.rename.swap_name"] = two([R(1, "tmp-name"), R(0, "beta"), R(1, "alpha")])
SC["net.rename.reuse_old"] = two([R(1, "first"), R(0, "beta")])

# re-registration of an existing node (same keys, new pre-auth key)
RR = lambda i, h="": {"op": "reregister", "node": i, "hostname": h}
one = lambda steps: sv(BASE, [("alice", "Laptop", "linux")], steps=steps + [M(0), {"op": "list"}], tail=False)
SC["net.rereg.same"] = one([RR(0)])
SC["net.rereg.new_host"] = one([RR(0, "Desktop_2")])
SC["net.rereg.new_host_long_ok"] = one([RR(0, "d" * 63)])
SC["net.rereg.after_rename"] = one([R(0, "custom"), RR(0, "Other")])
SC["net.rereg.after_rehost"] = one([H(0, "Moved_1"), RR(0)])
SC["net.rereg.after_rehost_new"] = one([H(0, "Moved_1"), RR(0, "Final.Name")])
SC["net.rereg.rename_to_hostname"] = one([R(0, "custom"), R(0, "laptop"), RR(0, "Again_1")])
SC["net.rereg.twice"] = one([RR(0, "First_2"), RR(0, "Second_3")])
SC["net.rereg.peer_view"] = sv(BASE, [("alice", "Laptop", "linux"), ("bob", "Phone", "iOS")], steps=[RR(0, "Laptop_New"), M(1), {"op": "list"}], tail=False)

# ---------------------------------------------------------------------------------------------
# net.mix: random combinations of configuration, nodes and operations
# ---------------------------------------------------------------------------------------------
HOSTS = ["laptop", "Server-01", "DESKTOP-ABC123", "web.prod", "db_primary", "Alice's iPhone", "my host", "MiXeD-CaSe", "x1", "a-b-c", "node.with.dots",
         "Ünïcode-Host", "host@example", "123numeric", "under_score_name", "pi4", "build-agent_7", "NAS (main)", "UPPER", "ok-name", "WIN-5QK3J2", "k8s.node_3"]
OSES = ["linux", "windows", "iOS", "macOS", "android", "freebsd"]
URLS = [None, None, "https://hs.corp.net", "https://hs.corp.net:8443", "http://192.0.2.10:8080", "https://HS.Corp.Net/", "https://corp.net"]
BASES = ["ts.example", "ts.example", "tailnet.corp.net", "a.b.ts.example", "TS.Example", ""]
for i in range(44):
    magic = rnd.random() < 0.8
    base = rnd.choice(BASES)
    if magic and base == "":
        base = "ts.example"
    override = rnd.choice([None, None, True, False, False])
    ns = rnd.choice(["none", "one", "two", "next", "split", "both"])
    if override is not False and ns in ("none", "split"):
        ns = "one"
    body = f"magic_dns: {str(magic).lower()}\nbase_domain: '{base}'\n"
    if override is not None:
        body += f"override_local_dns: {str(override).lower()}\n"
    body += {"none": "", "one": G1, "two": G2, "next": GN, "split": SPLIT, "both": BOTH}[ns]
    if rnd.random() < 0.4:
        body += "\nsearch_domains: [" + ", ".join(rnd.sample(["a.example", "b.example", "corp.example", "ts.example"], rnd.randint(1, 3))) + "]"
    if rnd.random() < 0.25:
        body += "\nextra_records:\n  - {name: x.%s, type: A, value: 100.64.9.9}" % (base or "ts.example")
    url = rnd.choice(URLS)
    cfg = (f"server_url: '{url}'\n" if url else "") + dns(body)
    n = rnd.randint(2, 4)
    hs = rnd.sample(HOSTS, n)
    users = ["alice", "bob", "carol"]
    nodes = [(users[j % 3], hs[j], rnd.choice(OSES)) for j in range(n)]
    steps = []
    for _ in range(rnd.randint(0, 3)):
        kind = rnd.choice(["host", "host", "rename"])
        j = rnd.randrange(n)
        if kind == "host":
            steps.append(H(j, rnd.choice(["Fresh_Name", "ren.amed", "UPPER-2", "z" * 40, "sp ace"]) + str(j)))
        else:
            steps.append(R(j, rnd.choice(["fixed-1", "Bad_Name", "x", "ok.name", "n" * 63, "n" * 64, "", "zz"])))
    steps += [M(j) for j in range(n)] + [{"op": "list"}]
    SC[f"net.mix.{i:02d}"] = sv(cfg, nodes, steps=steps, mask=True, tail=False)

# ---------------------------------------------------------------------------------------------
# regress: behaviour that does not change between the releases
# ---------------------------------------------------------------------------------------------
SC["reg.nextdns_meta"] = sv(dns(f"magic_dns: true\nbase_domain: ts.example\n{GN}"), [("alice", "Box", "linux"), ("bob", "Phone", "android")])
SC["reg.three_users"] = sv(BASE, N3)
SC["reg.nameserver_forms"] = sv(dns("magic_dns: true\nbase_domain: ts.example\nnameservers:\n  global: [1.1.1.1, 'tls://dns.example:853', '[2001:db8::53]:5353', 'https://dns.example/q', 'quad9.example']"), N2[:1])

for k, v in SC.items():
    with open(os.path.join(out, k + ".json"), "w") as f:
        json.dump(v, f, indent=1, ensure_ascii=False, sort_keys=True)
print(len(SC), "scenarios")
