#!/usr/bin/env python3
"""Generate the hidden corpus for nginx-formatter-parity.

    python3 tests/gen_corpus.py [--ref BIN]

Writes tests/corpus/cases.txt and tests/corpus/inputs/. Deterministic (fixed seed).
With --ref, every case is run through tests/run_one.sh twice and cases whose
reference result differs between runs are dropped (the formatter is expected to
be deterministic; this is a guard, not a filter that is expected to fire).

cases.txt: one case per line, tab-separated:
    id  reps  kind  input  args
kind   file   input is copied into a fresh dir under its basename; `format ARGS` runs there;
              compared: exit code + the whole resulting tree (names, bytes, symlinks)
       stdin  input is fed on stdin to `format ARGS`; compared: exit code + stdout
       check  like file, but compared: exit code + stdout + resulting tree
       dir    input is a directory copied (with symlinks) to ./conf; compared like file
"""
import argparse
import os
import random
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE / 'corpus'
INP = OUT / 'inputs'
rng = random.Random(20261012)

# --------------------------------------------------------------------------- building blocks
# Each config is written as clean nginx text with 4-space indentation; variants mess it up.

BASES = {}

BASES['default_nginx'] = r'''user  nginx;
worker_processes  auto;

error_log  /var/log/nginx/error.log notice;
pid        /run/nginx.pid;


events {
    worker_connections  1024;
}


http {
    include       /etc/nginx/mime.types;
    default_type  application/octet-stream;

    log_format  main  '$remote_addr - $remote_user [$time_local] "$request" '
                      '$status $body_bytes_sent "$http_referer" '
                      '"$http_user_agent" "$http_x_forwarded_for"';

    access_log  /var/log/nginx/access.log  main;

    sendfile        on;
    #tcp_nopush     on;

    keepalive_timeout  65;

    #gzip  on;

    include /etc/nginx/conf.d/*.conf;
}
'''

BASES['reverse_proxy'] = r'''upstream app_backend {
    least_conn;
    server 10.0.0.11:8080 max_fails=3 fail_timeout=30s;
    server 10.0.0.12:8080 max_fails=3 fail_timeout=30s;
    keepalive 32;
}

server {
    listen 80;
    server_name example.com www.example.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl http2;
    server_name example.com;

    ssl_certificate     /etc/ssl/example.com.crt;
    ssl_certificate_key /etc/ssl/example.com.key;
    ssl_protocols TLSv1.2 TLSv1.3;

    location / {
        proxy_pass http://app_backend;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_http_version 1.1;
        proxy_set_header Connection "";
    }

    location = /healthz {
        access_log off;
        return 200 ok;
    }
}
'''

BASES['php_fpm'] = r'''server {
    listen 80 default_server;
    root /var/www/html;
    index index.php index.html;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        include fastcgi_params;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    }

    location ~ /\.(?!well-known) {
        deny all;
    }
}
'''

BASES['maps_geo'] = r'''map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

map $request_uri $redirect_target {
    default "";
    ~^/old/(.*)$ /new/$1;
    /legacy /modern;
}

geo $limited {
    default 1;
    10.0.0.0/8 0;
    192.168.0.0/16 0;
}

server {
    listen 8080;
    if ($redirect_target) {
        return 301 $redirect_target;
    }
    location /ws {
        proxy_pass http://127.0.0.1:9000;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
    }
}
'''

BASES['headers_quotes'] = r'''server {
    listen 80;
    add_header Content-Security-Policy "default-src 'self'; img-src 'self' data:" always;
    add_header X-Frame-Options SAMEORIGIN;
    add_header X-Note a#b;
    sub_filter href="/a" href="/b";
    sub_filter_once off;
    set $greeting 'hello "world"';
    set $path_with_space "/srv/my\ files";
    location /static/ {
        alias /srv/static/;
        expires 30d;
        add_header Cache-Control "public, max-age=2592000";
    }
}
'''

BASES['returns'] = r'''server {
    listen 80;
    location /a { return 200 $host; }
    location /b { return 200 "ok"; }
    location /c { return 204; }
    location /d { return BACKEND; }
    location /e { return "plain"; }
    location /f { return 302 /elsewhere; }
    location /g { return 200 'single quoted'; }
    location /h { return 404 "not found: $uri"; }
    location /i {
        return 200 "multi
line";
    }
    location /j { return https://example.com$request_uri; }
}
'''

BASES['if_conditions'] = r'''server {
    listen 80;
    if ($http_user_agent ~* "(curl|wget)" ) {
        return 403;
    }
    if ( $request_method = POST ) {
        return 405;
    }
    if ($http_x_token = "a b" ) {
        set $ok 1;
    }
    if ($args ~ "^foo=(bar)$") {
        rewrite ^ /bar? last;
    }
    if (-f $request_filename) {
        break;
    }
    if ($host != 'example.com' ) {
        return 444;
    }
}
'''

BASES['lua_blocks'] = r'''http {
    init_by_lua_block {
        require "resty.core"
        local banner = [[
   Welcome
        to the edge

]]
        ngx.log(ngx.NOTICE, banner)
    }

    server {
        listen 80;
        location /lua {
            content_by_lua_block { -- open-line comment
                local s = [==[
  keep   this ]] spacing
    ]==]
                --[[ a long
                     comment   ]]
                ngx.say(s)
                if true then
                    ngx.say("}")
                end
            }
        }

        location /access {
            access_by_lua_block {
                local t = "[[ not a long string"
                ngx.var.x = t
            }
        }
    }
}
'''

BASES['comments'] = r'''# top comment
http { # http opens here
    # inside http
    server { # only a comment in this server
    }

    server {
        listen 80; # trailing
        location / {
        } # after empty block

    } # after server
    # last in http
}
# end of file
'''

BASES['nested_blank'] = r'''http {
    server {
        listen 80;
        location / {
            root /srv;
        }
    }
}
events {}
stream {
    upstream db {
        server 10.0.0.5:5432;
    }
    server {
        listen 5432;
        proxy_pass db;
    }
}
'''

BASES['types_multiline'] = r'''types {
    text/html                             html htm shtml;
    text/css                              css;
    application/javascript                js;
    image/svg+xml                         svg svgz;
}

log_format json escape=json '{'
    '"time":"$time_iso8601",'
    '"status":$status,'
    '"uri":"$request_uri"'
'}';
'''

BASES['unicode'] = '''# 配置文件 — 主服务器
server {
    listen 80;
    server_name 例え.jp;  # 日本語ドメイン
    location / {
        add_header X-Msg "héllo wörld";
        return 200 "ünïcode";
    }
}
'''

BASES['variables'] = r'''server {
    listen 80;
    set $a "${host}_${uri}";
    set $b ${request_id};
    set $c pre${scheme}post;
    rewrite ^/(.*)/$ /$1 permanent;
    location ~ ^/(?<name>[a-z]+)/(?<id>\d+)$ {
        return 200 "$name:$id";
    }
}
'''

ERRORS = {
    'unterminated_dq': 'server {\n    set $a "abc;\n}\n',
    'unterminated_sq': "server {\n    set $a 'abc;\n}\n",
    'unterminated_var': 'server {\n    set $a ${abc;\n}\n',
    'trailing_backslash': 'server {\n    set $a abc\\',
    'missing_semicolon': 'server {\n    listen 80\n}\n',
    'unbalanced_close': 'server {\n    listen 80;\n}\n}\n',
    'unbalanced_open': 'http {\n    server {\n        listen 80;\n    }\n',
    'nul_byte': 'server {\n    listen 80;\x00\n}\n',
    'utf16_like': 's\x00e\x00r\x00v\x00e\x00r\x00 \x00{\x00}\x00\n\x00',
}


def deep(n):
    return ''.join('l%d {\n' % i for i in range(n)) + 'x 1;\n' + '}\n' * n


ERRORS_BYTES = {
    'latin1': b'server {\n    add_header X-A caf\xe9;\n}\n',
    'gbk': b'# \xd6\xd0\xce\xc4\nserver {\n    listen 80;\n}\n',
}

# --------------------------------------------------------------------------- variants

def messy(text, seed):
    """Random indentation / spacing noise on structural lines (never inside multi-line strings)."""
    r = random.Random(seed)
    out = []
    for line in text.split('\n'):
        s = line.strip()
        if not s or s.startswith(('"', "'")) or line.endswith(("'", '"')) and not s.endswith(';'):
            out.append(line)
            continue
        ind = r.choice(['', ' ', '  ', '\t', '      ', '\t  ', '        '])
        tail = r.choice(['', '', '', ' ', '\t', '   '])
        out.append(ind + s + tail)
    return '\n'.join(out)


def crlf(t):
    return t.replace('\n', '\r\n')


def bom(t):
    return '﻿' + t


def no_eol(t):
    return t.rstrip('\n')


def blank_runs(t):
    return t.replace('\n\n', '\n\n\n\n', 3)


def one_line(t):
    """Squash a simple config onto few lines (blocks inline)."""
    return ' '.join(l.strip() for l in t.split('\n') if l.strip() and not l.strip().startswith('#')) + '\n'


VARIANTS = {
    'clean': lambda t, s: t,
    'messy': lambda t, s: messy(t, s),
    'crlf': lambda t, s: crlf(t),
    'messy_crlf': lambda t, s: crlf(messy(t, s)),
    'bom': lambda t, s: bom(t),
    'bom_crlf': lambda t, s: bom(crlf(t)),
    'noeol': lambda t, s: no_eol(t),
    'blanks': lambda t, s: blank_runs(t),
}

# --------------------------------------------------------------------------- emit

cases = []


def write_input(rel, data):
    p = INP / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data if isinstance(data, bytes) else data.encode('utf-8'))
    return rel


def add(cid, kind, inp, args, reps=1):
    cases.append((cid, reps, kind, inp, args))


FILE_MODES = [
    # (tag, args template; NAME = the input's basename)
    ('o', 'format -i NAME -o out.conf'),
    ('inplace', 'format -i NAME'),
    ('n4tab', 'format -i NAME -o out.conf -n 4 -c tab'),
    ('n1s', 'format -i NAME -o out.conf -n 1 -c \\s'),
    ('n3t', 'format -i NAME -o out.conf -n 3 -c \\t'),
    ('outdir', 'format -i NAME -o dist'),
    ('positional', 'format NAME'),
    ('legacy', '-input NAME -output out.conf -indent 2'),
]
STDIN_MODES = [
    ('stdin', 'format -i -'),
    ('stdin_n4', 'format -i - -n 4 -c space'),
    ('stdin_tab', 'format -i - -c tab'),
    ('stdin_q', 'format -i - --quiet'),
]
CHECK_MODES = [
    ('check', 'format -i NAME --check'),
    ('check_stdin', 'format -i - --check'),
]


def emit_text_cases():
    names = sorted(BASES)
    for bi, name in enumerate(names):
        text = BASES[name]
        for vi, (vname, fn) in enumerate(VARIANTS.items()):
            # every base gets clean + 3 other variants; rotate which ones
            if vname != 'clean' and (bi + vi) % 3 != 0:
                continue
            data = fn(text, bi * 100 + vi)
            fname = rng.choice(['nginx.conf', 'site.conf', 'default', 'app.conf', 'proxy.conf'])
            rel = write_input(f'files/{name}.{vname}/{fname}', data)
            # 3 file modes + 1 stdin mode + sometimes check, rotating
            fm = [FILE_MODES[(bi + vi + k) % len(FILE_MODES)] for k in (0, 3, 5)]
            for tag, tmpl in fm:
                add(f'fmt.{name}.{vname}.{tag}', 'file', rel, tmpl.replace('NAME', fname))
            stag, stmpl = STDIN_MODES[(bi + vi) % len(STDIN_MODES)]
            add(f'fmt.{name}.{vname}.{stag}', 'stdin', rel, stmpl)
            if (bi + vi) % 2 == 0:
                ctag, ctmpl = CHECK_MODES[(bi + vi) % 2]
                add(f'fmt.{name}.{vname}.{ctag}', 'check' if 'NAME' in ctmpl else 'stdin', rel,
                    ctmpl.replace('NAME', fname))


def emit_idempotence_cases():
    """Already-formatted inputs (the reference's own output): --check must say nothing, exit 0."""
    for name in ['reverse_proxy', 'php_fpm', 'maps_geo']:
        rel = f'files/{name}.clean/'
        src = next((INP / rel).iterdir())
        add(f'fmt.{name}.twice', 'file', f'{rel}{src.name}',
            f'format -i {src.name} -o pass1.conf -n 2 -c space')


def emit_error_cases():
    for name, text in sorted(ERRORS.items()):
        rel = write_input(f'errors/{name}/bad.conf', text)
        add(f'err.{name}.o', 'file', rel, 'format -i bad.conf -o out.conf')
        add(f'err.{name}.inplace', 'file', rel, 'format -i bad.conf')
        add(f'err.{name}.stdin', 'stdin', rel, 'format -i -')
    for name, data in sorted(ERRORS_BYTES.items()):
        rel = write_input(f'errors/{name}/bad.conf', data)
        add(f'err.{name}.o', 'file', rel, 'format -i bad.conf -o out.conf')
        add(f'err.{name}.stdin', 'stdin', rel, 'format -i -')
    for n in (63, 64, 65, 80):
        rel = write_input(f'errors/deep{n}/deep.conf', deep(n))
        add(f'err.deep{n}.o', 'file', rel, 'format -i deep.conf -o out.conf')
        add(f'err.deep{n}.stdin', 'stdin', rel, 'format -i - -n 1')


def emit_small_cases():
    """Focused one-liners that isolate single rules."""
    small = {
        'empty': '',
        'only_comment': '# nothing here\n',
        'empty_block': 'events {}\n',
        'empty_block_comment_open': 'events { # c\n}\n',
        'empty_block_comment_close': 'events {\n} # c\n',
        'nested_empty_comment': 'http {\n    server { # c\n    }\n}\n',
        'raw_open_comment': 'location / {\n    content_by_lua_block { # c\n        ngx.say(1)\n    }\n}\n',
        'raw_empty': 'location / {\n    content_by_lua_block {\n    }\n}\n',
        'raw_empty_comment': 'location / {\n    content_by_lua_block {\n    } # c\n}\n',
        'raw_blank_runs': 'location / {\n    content_by_lua_block {\n        local a = 1\n\n\n\n        local b = 2\n    }\n}\n',
        'raw_brace_line': 'location / {\n    content_by_lua_block {\n        if x then\n        end\n        }\n    }\n}\n',
        'long_bracket_levels': 'location / {\n    content_by_lua_block {\n        local a = [=[\n  x ]] y  \n]=]\n        local b = 1\n    }\n}\n',
        'long_comment': 'location / {\n    content_by_lua_block {\n        --[==[\n   kept   \n  ]==]\n        local c = 2\n    }\n}\n',
        'quoted_brackets': 'location / {\n    content_by_lua_block {\n        local q = "[[" -- not open\n           local r = 3\n    }\n}\n',
        'if_space_paren': 'if ($a = "x y" ) {\n    return 403;\n}\n',
        'if_regex_paren': 'if ($uri ~ "^/(a|b)$" ) {\n    return 403;\n}\n',
        'if_unquoted': 'if ($a = b ) {\n    return 403;\n}\n',
        'if_single': "if ($a = 'q' ) {\n    return 403;\n}\n",
        'hash_mid_word': 'server {\n    add_header X a#b#c;\n}\n',
        'quote_mid_word': 'server {\n    sub_filter a"b" c\'d\';\n}\n',
        'brace_mid_word': 'server {\n    set $x a}b;\n}\n',
        'escaped_space': 'server {\n    root /srv/a\\ b;\n}\n',
        'trailing_after_last': 'events {\n}\nworker_processes 1;',
        'last_is_block': 'http {\n    server {\n        listen 80;\n    }\n}',
        'block_then_close': 'http {\n    server {\n        listen 80;\n    }\n}\n',
        'block_then_stmt': 'http {\n    server {\n        listen 80;\n    }\n    gzip on;\n}\n',
        'block_blank_then_close': 'http {\n    server {\n        listen 80;\n    }\n\n}\n',
        'return_var': 'return 200 $host;\n',
        'return_url': 'return 301 https://$host$request_uri;\n',
        'return_word': 'return BACKEND;\n',
        'return_quoted': 'return 200 "a b";\n',
        'return_code': 'return 444;\n',
        'return_multi': 'location / {\n    return 200 "a\nb";\n}\n',
        'crlf_comment': 'server {\r\n    listen 80; # c\r\n    # own line\r\n}\r\n',
        'crlf_raw': 'location / {\r\n    content_by_lua_block {\r\n        ngx.say(1)\r\n    }\r\n}\r\n',
        'crlf_multiline_string': 'log_format a \'x\r\n    y\';\r\n',
        'mixed_eol': 'server {\r\n    listen 80;\n}\r\n',
        'bom_only': '﻿',
        'bom_comment': '﻿# c\nevents {}\n',
        'blank_lines_4': 'a 1;\n\n\n\n\nb 2;\n',
        'tabs_inside_args': 'log_format x\t"$a"\t"$b";\n',
    }
    for name, text in sorted(small.items()):
        rel = write_input(f'small/{name}/t.conf', text)
        add(f'small.{name}.o', 'file', rel, 'format -i t.conf -o out.conf')
        add(f'small.{name}.stdin', 'stdin', rel, 'format -i -')
    for name in ['if_space_paren', 'raw_open_comment', 'trailing_after_last', 'bom_comment', 'crlf_comment']:
        add(f'small.{name}.check', 'check', f'small/{name}/t.conf', 'format -i t.conf --check')


def emit_flag_cases():
    rel = 'files/reverse_proxy.clean/' + next((INP / 'files/reverse_proxy.clean').iterdir()).name
    nm = Path(rel).name
    for tag, extra in [('n0', '-n 0'), ('nneg', '-n -3'), ('cbad', '-c x'), ('cspace', '-c space'),
                       ('ctabword', '-c tab -n 1'), ('cs_esc', '-c \\s -n 2'), ('ct_esc', '-c \\t -n 2'),
                       ('n8', '-n 8')]:
        add(f'flags.{tag}', 'file', rel, f'format -i {nm} -o out.conf {extra}')
    add('flags.check_and_diff', 'file', rel, f'format -i {nm} --check --diff')
    add('flags.positional_and_input', 'file', rel, f'format {nm} -i {nm}')
    add('flags.two_positional', 'file', rel, f'format {nm} {nm}')
    add('flags.stdin_check_clean', 'stdin', 'small/block_then_stmt/t.conf', 'format -i - --check -n 4')


def emit_dir_cases():
    trees = {}
    trees['basic'] = {
        'nginx.conf': BASES['default_nginx'],
        'conf.d/app.conf': messy(BASES['reverse_proxy'], 7),
        'conf.d/php.conf': BASES['php_fpm'],
        'conf.d/readme.txt': 'not a config {\n',
        'conf.d/disabled.conf.bak': 'server{listen 80;}\n',
    }
    trees['debian'] = {
        'nginx.conf': BASES['default_nginx'],
        'sites-available/default': messy(BASES['php_fpm'], 3),
        'sites-available/other.conf': BASES['maps_geo'],
        'sites-enabled/default': ('symlink', '../sites-available/default'),
        'sites-enabled/other.conf': ('symlink', '../sites-available/other.conf'),
        'snippets/ssl.conf': 'ssl_protocols TLSv1.2 TLSv1.3;\nssl_ciphers HIGH:!aNULL;',
    }
    trees['mixed'] = {
        'a.conf': crlf(BASES['returns']),
        'b.conf': bom(BASES['if_conditions']),
        'sub/c.conf': BASES['lua_blocks'],
        'sub/deeper/d.conf': BASES['comments'],
        'default': BASES['headers_quotes'],
        'link.conf': ('symlink', 'a.conf'),
        'dangling.conf': ('symlink', 'missing.conf'),
    }
    trees['one_bad'] = {
        'a.conf': BASES['nested_blank'],
        'b.conf': ERRORS['unterminated_dq'],
        'c.conf': BASES['variables'],
    }
    for name, files in trees.items():
        root = INP / 'trees' / name
        for rel, content in files.items():
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            if isinstance(content, tuple):
                if p.is_symlink() or p.exists():
                    p.unlink()
                os.symlink(content[1], p)
            else:
                p.write_bytes(content.encode('utf-8'))
        r = f'trees/{name}'
        add(f'dir.{name}.out', 'dir', r, 'format -i conf -o out')
        add(f'dir.{name}.inplace', 'dir', r, 'format -i conf')
        add(f'dir.{name}.check', 'dir', r, 'format -i conf --check')
        add(f'dir.{name}.positional', 'dir', r, 'format conf -n 4')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', help='reference binary: drop cases on which it is nondeterministic')
    a = ap.parse_args()
    if OUT.exists():
        shutil.rmtree(OUT)
    INP.mkdir(parents=True)
    emit_text_cases()
    emit_idempotence_cases()
    emit_error_cases()
    emit_small_cases()
    emit_flag_cases()
    emit_dir_cases()
    ids = [c[0] for c in cases]
    assert len(ids) == len(set(ids)), 'duplicate case ids'
    kept = cases
    if a.ref:
        kept = []
        for c in cases:
            res = [subprocess.run(['bash', str(HERE / 'run_one.sh'), a.ref, str(OUT), c[2], c[3], c[4]],
                                  capture_output=True).stdout for _ in range(2)]
            if res[0] == res[1]:
                kept.append(c)
            else:
                print('reference nondeterministic, dropped:', c[0], file=sys.stderr)
    with open(OUT / 'cases.txt', 'w', newline='\n') as f:
        for cid, reps, kind, inp, args in kept:
            f.write(f'{cid}\t{reps}\t{kind}\t{inp}\t{args}\n')
    kinds = {}
    for c in kept:
        kinds[c[2]] = kinds.get(c[2], 0) + 1
    print(f'{len(kept)} cases', kinds)


if __name__ == '__main__':
    main()
