dnsprobe - observe what a headscale binary tells its nodes about DNS
====================================================================

    /opt/probe/dnsprobe [-keep] BIN SCENARIO.json

BIN is any headscale binary built from the cmd/headscale package (the reference at
/opt/reference/headscale, or one you built from /workspace/repo, e.g.
`go build -o /tmp/hs ./cmd/headscale`). The probe makes a private temp directory (SQLite
database, keys, a stub DERP map), writes a config file there, starts `BIN serve` on loopback
ports, creates users and pre-auth keys with the binary's own CLI, registers test nodes through
the real Noise control protocol (capability version 106), fetches their network map and prints
one JSON document on stdout. Nothing leaves the machine.

Scenario file (all keys optional):

  config      YAML text. It is deep-merged over generated infrastructure settings (listen
              addresses, key files, SQLite, a stub DERP map, log.format=json, an empty policy and
              dns: {magic_dns: true, base_domain: tailnet.example, nameservers.global: [1.1.1.1]}).
              If your YAML has a top-level `dns:` key it REPLACES the default dns block entirely.
              `server_url` defaults to http://127.0.0.1:<port>; you may override it (it does not
              have to be reachable).
  raw_config  complete config file text, used verbatim instead of the above.
  files       {"name": "content"}: files written into the working directory before the start
              (relative paths in the config, e.g. dns.extra_records_path, are relative to it).
  env         extra environment variables for every headscale process.
  mode        "serve" (default) or "configtest" (runs `BIN configtest`, prints exit code and logs).
  users       user names created after the server is up.
  steps       a list, run in order:
                {"op":"register","user":U,"hostname":H,"os":OS}   register a node with a new pre-auth key; prints
                      {"accepted": true|false} (only whether the server let the node in)
                {"op":"reregister","node":N,"hostname":H}          the same node (same keys) registers again with a new
                      pre-auth key, optionally reporting another hostname
                {"op":"map","node":N}                              N = index in registration order.
                      Asks for the node's full network map and prints the DNS-related part:
                      Domain, DNSConfig (extra records sorted), the node's own Name, peers' Names.
                      Optional "wait_ms": poll until the printed part differs from this node's
                      previous map (at most wait_ms); "settle_ms": sleep first.
                {"op":"hostname","node":N,"hostname":H}            the client reports a new hostname
                {"op":"rename","node":N,"name":X}                  `BIN nodes rename`
                {"op":"write","file":F,"content":C}                (re)write a file in the working dir, in place
                {"op":"replace","file":F,"content":C}              write F.swap, then rename it over F (atomic replace)
                {"op":"remove","file":F}                           delete a file in the working dir
                {"op":"list"}                                      `BIN nodes list` (name, given_name, user)
                {"op":"sleep","wait_ms":MS}

  mask_suffix true: node names that end in the random uniqueness suffix headscale appends when
              two nodes would get the same name are printed with the suffix replaced by -XXXX.

Output (serve mode): {"start": {"ok","exit","logs"}, "steps": [...]}; (configtest mode):
{"exit": N, "logs": [...]}. `logs` holds only the error- and fatal-level log records (level,
message and error text; no timestamps, call sites or "failed to load configuration" wrappers;
multi-line notices are sorted line by line). If the server does not come up, "start.ok" is false and
"steps" is absent. `DNSPROBE_DEBUG=1` adds the server's error records after the steps.

  dnsprobe -batch DIR -record FILE BIN / -expected FILE BIN
              runs every DIR/*.json scenario and records / compares the results (used by the verifier).

Example:

  {"config": "dns:\n  magic_dns: true\n  base_domain: ts.example.net\n  search_domains: [corp.example]\n",
   "users": ["alice"],
   "steps": [{"op":"register","user":"alice","hostname":"Laptop","os":"linux"},
             {"op":"map","node":0}]}
