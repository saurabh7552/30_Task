#!/usr/bin/env python3
"""Authoring tool: drop scenarios on which the reference crashes or is nondeterministic (3 runs each).
    PYTHONHASHSEED=0 PYTHONPATH=<ref lib> python3 prune.py CORPUS_DIR     (CORPUS_DIR holds runner.py's inputs)
"""
import os, subprocess, sys, tempfile
corpus = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
ids = [l.split("	")[0] for l in open(os.path.join(corpus, "cases.txt")) if l.strip()]
outs = []
for k in range(3):
    d = tempfile.mkdtemp()
    subprocess.run([sys.executable, "-X", "utf8", os.path.join(here, "runner.py"), corpus, d] + ids, stdin=subprocess.DEVNULL,
                   env=dict(os.environ, TZ="UTC", LANG="C.UTF-8", PYTHONHASHSEED="0"), check=True)
    outs.append(d)
keep = []
for sid in ids:
    res = [(open(os.path.join(d, sid + ".out"), "rb").read(), open(os.path.join(d, sid + ".code")).read()) for d in outs]
    if len(set(res)) != 1 or res[0][1].strip() != "0":
        print("drop", sid, "nondeterministic" if len(set(res)) != 1 else "exit " + res[0][1].strip(),
              open(os.path.join(outs[0], sid + ".err"), "rb").read()[-300:])
        os.remove(os.path.join(corpus, sid + ".py"))
    else:
        keep.append(sid)
open(os.path.join(corpus, "cases.txt"), "w").write("".join(s + chr(9) + "1" + chr(10) for s in keep))
print("kept", len(keep), "of", len(ids))
