"""SWE-EVO-50 grader. Runs as root in a fresh task container whose /workspace/repo is the agent's repository.

1. Restores the target release's test files (tests/hidden) over the repository, deletes test files the
   target release removed, and deletes conftest.py files the target release does not have.
2. Runs pytest on the target's test roots and reads the per-test outcome from JUnit XML.
3. With tests/expected.json present: reward 1 only if every FAIL_TO_PASS and PASS_TO_PASS test passed.
   Without it (validation runs) it only records outcomes.
"""
import json
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

TESTS = Path(os.environ.get('SWE_EVO_TESTS', '/tests'))
REPO = Path(os.environ.get('SWE_EVO_REPO', '/workspace/repo'))
LOGS = Path(os.environ.get('SWE_EVO_LOGS', '/logs/verifier'))
TIMEOUT = int(os.environ.get('SWE_EVO_PYTEST_TIMEOUT', '2400'))


def restore(meta):
    hidden = TESTS / 'hidden'
    keep = set(meta['hidden_files'])
    for root in meta['test_roots']:
        target = REPO / root
        if target.is_dir():
            for conf in target.rglob('conftest.py'):
                if str(conf.relative_to(REPO)) not in keep:
                    conf.unlink()
    for f in meta['removed_test_files']:
        (REPO / f).unlink(missing_ok=True)
    for f in meta['hidden_files']:
        dest = REPO / f
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(hidden / f, dest)


def run(meta):
    xml = Path('/tmp/swe-evo-junit.xml')
    xml.unlink(missing_ok=True)
    warn = []
    probe = subprocess.run([sys.executable, '-c', 'import pytest; print(hasattr(pytest, "PytestRemovedIn10Warning"))\n'
                            'import importlib.util as u; print(u.find_spec("pytest_timeout") is not None)'],
                           cwd=REPO, capture_output=True, text=True).stdout.split()
    if probe[:1] == ['True']:  # pytest 9 deprecations, which repos with filterwarnings=error turn into errors
        warn = ['-W', 'ignore::pytest.PytestRemovedIn10Warning']
    if probe[1:2] == ['True']:  # a test that hangs fails on its own instead of stalling the whole run
        warn += ['--timeout', os.environ.get('SWE_EVO_TEST_TIMEOUT', '300')]
    cmd = [sys.executable, '-m', 'pytest', '-p', 'no:cacheprovider', '-q', '-rN', '--color=no', '--continue-on-collection-errors',
           '-o', 'junit_family=xunit1', *warn, '--junitxml', str(xml), *meta['test_roots']]
    try:
        p = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, timeout=TIMEOUT)
        log = p.stdout[-20000:] + '\n' + p.stderr[-5000:]
    except subprocess.TimeoutExpired as e:
        log = f'pytest timed out after {TIMEOUT}s\n' + str(e.stdout or '')[-5000:]
    (LOGS / 'pytest.log').write_text(log)
    results = {}
    if xml.exists():
        for case in ET.parse(xml).getroot().iter('testcase'):
            key = f"{case.get('classname', '')}::{case.get('name', '')}"
            tags = {child.tag for child in case}
            status = 'failed' if tags & {'failure', 'error'} else 'skipped' if 'skipped' in tags else 'passed'
            if results.get(key) not in ('failed',):  # a duplicate id that ever failed stays failed
                results[key] = status
    return results


def main():
    LOGS.mkdir(parents=True, exist_ok=True)
    meta = json.loads((TESTS / 'meta.json').read_text())
    restore(meta)
    results = run(meta)
    (LOGS / 'results.json').write_text(json.dumps(results, indent=0, sort_keys=True))
    exp_path = TESTS / 'expected.json'
    if not exp_path.exists():
        print(json.dumps({'collected': len(results)}))
        return
    exp = json.loads(exp_path.read_text())
    summary = {}
    for group in ('FAIL_TO_PASS', 'PASS_TO_PASS'):
        ids = exp[group]
        missed = [t for t in ids if results.get(t) != 'passed']
        summary[group] = {'total': len(ids), 'passed': len(ids) - len(missed), 'failed_examples': missed[:20]}
    reward = int(bool(exp['FAIL_TO_PASS']) and bool(results) and all(summary[g]['passed'] == summary[g]['total'] for g in summary))
    summary['reward'] = reward
    (LOGS / 'summary.json').write_text(json.dumps(summary, indent=1))
    (LOGS / 'reward.txt').write_text(str(reward))
    print(json.dumps({g: (summary[g]['passed'], summary[g]['total']) for g in ('FAIL_TO_PASS', 'PASS_TO_PASS')}),
          'reward', reward)


if __name__ == '__main__':
    main()
