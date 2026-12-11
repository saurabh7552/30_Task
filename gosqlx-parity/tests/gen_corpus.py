#!/usr/bin/env python3
"""Generate the hidden corpus for gosqlx-parity.

    python3 tests/gen_corpus.py --testdata <repo>/testdata [--ref BINDIR]

Writes tests/corpus/cases.txt and tests/corpus/inputs/. Deterministic (fixed seed).
With --ref (a dir holding the reference `sqlrt` and `gosqlx`), every case is run twice through
tests/run_one.sh and cases whose reference result differs between runs are dropped.

cases.txt, tab-separated:  id  reps  kind  tool  input  args
  kind  out  exit code + stdout     rc  exit code only
  tool  sqlrt (cmd/sqlrt: library round trip) or gosqlx (the CLI)
"""
import argparse
import random
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE / 'corpus'
INP = OUT / 'inputs'
rng = random.Random(20261012)

DIALECTS = ['postgresql', 'mysql', 'mariadb', 'sqlserver', 'oracle', 'sqlite', 'snowflake', 'clickhouse']
SQLRT_MODES = ['sql', 'format', 'normalize', 'fingerprint', 'tables', 'functions']

# Targeted queries: (name, dialects, sql). Each probes one or more of the changed areas while
# staying ordinary SQL a user would write.
TARGETED = [
    # parenthesized expressions
    ('paren_arith', None, 'SELECT (a + b) * c, a + (b * c), ((x)) FROM t'),
    ('paren_bool', None, 'SELECT * FROM orders WHERE (status = \'open\' OR status = \'held\') AND total > 100'),
    ('paren_nested_bool', None, 'SELECT id FROM u WHERE NOT (a = 1 AND (b = 2 OR c = 3))'),
    ('paren_case', None, 'SELECT CASE WHEN (x > 0) THEN (x * 2) ELSE (0 - x) END AS y FROM t'),
    ('paren_func_arg', None, 'SELECT COALESCE((a + b), 0), SUM((price * qty)) FROM line_items GROUP BY (customer_id)'),
    ('paren_join_on', None, 'SELECT * FROM a JOIN b ON (a.id = b.a_id) WHERE (a.x IS NULL)'),
    ('paren_having', None, 'SELECT k, COUNT(*) FROM t GROUP BY k HAVING (COUNT(*) > 1)'),
    ('paren_in', None, 'SELECT * FROM t WHERE (a, b) IN ((1, 2), (3, 4))'),
    ('paren_between', None, 'SELECT * FROM t WHERE (x BETWEEN 1 AND 10) OR (y NOT BETWEEN (2) AND (3))'),
    ('paren_subquery', None, 'SELECT * FROM t WHERE x > (SELECT AVG(x) FROM t) AND (y IN (SELECT y FROM s))'),
    ('paren_update', None, 'UPDATE accounts SET balance = (balance - 10) * 1.05 WHERE (id = 7)'),
    ('paren_insert_select', None, 'INSERT INTO s (a, b) SELECT (a + 1), (b) FROM t WHERE (a > 0)'),
    ('paren_unary', None, 'SELECT -(a + b), NOT (a = b) FROM t'),
    ('paren_concat', 'postgresql', 'SELECT (first_name || \' \' || last_name) AS full FROM people'),
    ('paren_order', None, 'SELECT * FROM t ORDER BY (a + b) DESC, (c)'),
    # IS [NOT] NULL
    ('isnull_mix', None, 'SELECT * FROM t WHERE a IS NOT NULL AND b IS NULL OR c IS NOT NULL'),
    ('isnull_case', None, 'SELECT CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END FROM users'),
    ('isnull_join', None, 'SELECT * FROM a LEFT JOIN b ON a.id = b.id WHERE b.id IS NULL AND a.flag IS NOT NULL'),
    ('isnull_update', None, 'UPDATE t SET x = 1 WHERE y IS NOT NULL'),
    ('isnull_delete', None, 'DELETE FROM t WHERE y IS NOT NULL AND z IS NULL'),
    ('isnull_paren', None, 'SELECT * FROM t WHERE (a IS NOT NULL) AND NOT (b IS NULL)'),
    # ? placeholders
    ('qmark_simple', ['mysql', 'mariadb', 'sqlite', 'postgresql'], 'SELECT * FROM users WHERE id = ? AND email = ?'),
    ('qmark_insert', ['mysql', 'sqlite', 'mariadb'], 'INSERT INTO t (a, b, c) VALUES (?, ?, ?)'),
    ('qmark_update', ['mysql', 'sqlite'], 'UPDATE t SET a = ?, b = ? WHERE id = ?'),
    ('qmark_in_limit', ['mysql', 'sqlite', 'sqlserver'], 'SELECT * FROM t WHERE id IN (?, ?, ?) LIMIT ?'),
    ('qmark_expr', ['mysql', 'sqlite', 'oracle'], 'SELECT (? + price) * qty FROM items WHERE name LIKE ?'),
    ('dollar_param', ['postgresql', 'mysql'], 'SELECT * FROM t WHERE id = $1 AND name = $2'),
    # ClickHouse
    ('ch_tuple_dot', ['clickhouse', 'postgresql'], 'SELECT d.1, t.2, x.10 FROM events'),
    ('ch_param_agg', ['clickhouse'], 'SELECT quantile(0.9)(latency_ms), topK(10)(url), quantiles(0.5, 0.99)(x) FROM requests'),
    ('ch_param_agg_group', ['clickhouse'], 'SELECT host, quantileExact(0.5)(dur) AS p50 FROM r GROUP BY host ORDER BY p50 DESC'),
    ('ch_sample', ['clickhouse'], 'SELECT count() FROM hits SAMPLE 0.1'),
    ('ch_sample_offset', ['clickhouse'], 'SELECT uid FROM visits SAMPLE 1/10 OFFSET 1/2 WHERE uid > 0'),
    ('ch_sample_rows', ['clickhouse'], 'SELECT * FROM hits SAMPLE 10000'),
    ('ch_fill', ['clickhouse'], 'SELECT day, cnt FROM daily ORDER BY day WITH FILL'),
    ('ch_fill_full', ['clickhouse'], 'SELECT n FROM nums ORDER BY n WITH FILL FROM 1 TO 10 STEP 2'),
    ('ch_fill_multi', ['clickhouse'], 'SELECT a, b FROM t ORDER BY a ASC WITH FILL STEP 1, b DESC'),
    ('ch_sample_fill', ['clickhouse'], 'SELECT ts, v FROM m SAMPLE 0.5 WHERE (v IS NOT NULL) ORDER BY ts WITH FILL FROM 0 TO 100'),
    ('ch_everything', ['clickhouse'], 'SELECT d.1, quantile(0.95)((a + b)) FROM t SAMPLE 0.2 WHERE x IS NOT NULL ORDER BY d.1 WITH FILL'),
    # mixes
    ('mix_cte', None, 'WITH r AS (SELECT (a * 2) AS a2 FROM t WHERE b IS NOT NULL) SELECT (a2 + 1) FROM r'),
    ('mix_union', None, 'SELECT (a) FROM t WHERE x IS NOT NULL UNION ALL SELECT (b) FROM s WHERE (y IS NULL)'),
    ('mix_window', None, 'SELECT SUM((x)) OVER (PARTITION BY k ORDER BY (ts)) FROM t'),
    ('multi_stmt', None, 'SELECT (1 + 2) * 3; SELECT a FROM t WHERE a IS NOT NULL; UPDATE t SET b = (b) WHERE (c)'),
    ('plain', None, 'select a, b from t where x = 1 order by a'),
    ('syntax_error', None, 'SELECT FROM WHERE'),
    ('empty', None, ''),
]

cases = []


def write_input(rel, sql):
    p = INP / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(sql, encoding='utf-8')
    return rel


def add(cid, kind, tool, inp, args, reps=1):
    cases.append((cid, reps, kind, tool, inp, args))


def emit_targeted():
    for i, (name, dial, sql) in enumerate(TARGETED):
        rel = write_input(f'targeted/{name}.sql', sql + '\n')
        dials = dial if isinstance(dial, list) else [dial] if dial else ['postgresql', DIALECTS[i % len(DIALECTS)]]
        dials = list(dict.fromkeys(dials))
        for d in dials:
            add(f't.{name}.{d}.sql', 'out', 'sqlrt', rel, f'-dialect {d}')
        # library helpers (dialect-free) and the CLI, rotating
        for m in (SQLRT_MODES[1 + i % 5], SQLRT_MODES[1 + (i + 2) % 5]):
            add(f't.{name}.{m}', 'out', 'sqlrt', rel, f'-dialect {dials[0]} -mode {m}')
        add(f't.{name}.transpile', 'out', 'sqlrt', rel,
            f'-dialect {dials[0]} -mode transpile -to {["mysql", "postgresql", "sqlite"][i % 3]}')
        d = dials[-1]
        add(f't.{name}.cli_format.{d}', 'out', 'gosqlx', rel, f'format --dialect {d}')
        add(f't.{name}.cli_format_plain', 'out', 'gosqlx', rel, 'format')
        add(f't.{name}.cli_validate.{d}', 'rc', 'gosqlx', rel, f'validate --dialect {d}')


DIALECT_OF_DIR = {'postgresql': 'postgresql', 'mysql': 'mysql', 'mssql': 'sqlserver', 'oracle': 'oracle'}


def emit_testdata(testdata):
    files = sorted(p for p in testdata.rglob('*.sql'))
    for i, p in enumerate(files):
        rel_src = p.relative_to(testdata)
        top = rel_src.parts[0]
        d = DIALECT_OF_DIR.get(top, DIALECTS[i % len(DIALECTS)])
        rel = write_input(f'testdata/{rel_src}', p.read_text(encoding='utf-8', errors='replace'))
        cid = 'td.' + str(rel_src).replace('/', '.').removesuffix('.sql')
        add(f'{cid}.sql', 'out', 'sqlrt', rel, f'-dialect {d}')
        m = SQLRT_MODES[1 + i % 5]
        add(f'{cid}.{m}', 'out', 'sqlrt', rel, f'-dialect {d} -mode {m}')
        if i % 2 == 0:
            add(f'{cid}.cli_format', 'out', 'gosqlx', rel, f'format --dialect {d}')
        if i % 3 == 0:
            add(f'{cid}.cli_validate', 'rc', 'gosqlx', rel, f'validate --dialect {d}')


def emit_flag_cases():
    rel = 'targeted/paren_arith.sql'
    add('flags.cli_bad_dialect', 'rc', 'gosqlx', rel, 'format --dialect klingon')
    add('flags.cli_dialect_upper', 'out', 'gosqlx', rel, 'format --dialect MySQL')
    add('flags.cli_parse_dialect', 'rc', 'gosqlx', 'targeted/qmark_simple.sql', 'parse --dialect sqlite')
    add('flags.cli_lint_dialect', 'rc', 'gosqlx', 'targeted/qmark_simple.sql', 'lint --dialect mysql')
    add('flags.cli_analyze_dialect', 'rc', 'gosqlx', 'targeted/ch_param_agg.sql', 'analyze --dialect clickhouse')
    add('flags.cli_validate_ch', 'rc', 'gosqlx', 'targeted/ch_tuple_dot.sql', 'validate --dialect clickhouse')
    add('flags.cli_validate_ch_default', 'rc', 'gosqlx', 'targeted/ch_tuple_dot.sql', 'validate')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--testdata', required=True)
    ap.add_argument('--ref', help='dir with reference sqlrt and gosqlx: drop nondeterministic cases')
    a = ap.parse_args()
    if OUT.exists():
        shutil.rmtree(OUT)
    INP.mkdir(parents=True)
    emit_targeted()
    emit_testdata(Path(a.testdata))
    emit_flag_cases()
    ids = [c[0] for c in cases]
    dup = {i for i in ids if ids.count(i) > 1}
    assert not dup, dup
    kept = cases
    if a.ref:
        kept = []
        for c in cases:
            res = [subprocess.run(['bash', str(HERE / 'run_one.sh'), a.ref, str(OUT), c[2], c[3], c[4], c[5]],
                                  capture_output=True).stdout for _ in range(2)]
            if res[0] == res[1]:
                kept.append(c)
            else:
                print('reference nondeterministic, dropped:', c[0], file=sys.stderr)
    with open(OUT / 'cases.txt', 'w', newline='\n') as f:
        for c in kept:
            f.write('\t'.join(str(x) for x in c) + '\n')
    tools = {}
    for c in kept:
        k = f'{c[3]}/{c[2]}'
        tools[k] = tools.get(k, 0) + 1
    print(f'{len(kept)} cases', tools)


if __name__ == '__main__':
    main()
