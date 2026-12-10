import json, pathlib, subprocess, tempfile, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
def run(args, **kw):
    return subprocess.run(args, capture_output=True, text=True, timeout=20, cwd=ROOT, **kw)
def report(rows):
    counts = {k: sum(r["outcome"] == k for r in rows) for k in ("TP","TN","FP","FN","ERROR")}
    tp,tn,fp,fn,err = counts.values()
    def ratio(a,b): return a/b if b else None
    data = dict(schema="harvey-detection-v0.1", revision=run(["git","rev-parse","HEAD"]).stdout.strip(), counts=counts, precision=ratio(tp,tp+fp), recall=ratio(tp,tp+fn), f1=ratio(2*tp,2*tp+fp+fn), false_positive_rate=ratio(fp,fp+tn), cases=rows)
    print(json.dumps(data,indent=2))
    return int(bool(fp or fn or err))
def row(id, expected, detected, code, error=False, **extra):
    return dict(id=id, expected=expected, detected=detected, exit_code=code, outcome="ERROR" if error else ("TP" if detected else "FN") if expected else ("FP" if detected else "TN"), **extra)

PAIRS = [
 ("shell-syntax","script","if true; then\n","echo ok\n","Bash syntax check failed"),
 ("strict-json","json",'{"x": Infinity}','{"x": 1}',"Non-standard JSON constant"),
 ("mock-call","py-test","assert mock.assert_called_once\n","mock.assert_called_once()\n","without '()'"),
 ("self-compare","py-test","assert x == x\n","assert x == y\n","Self-comparison"),
 ("url-path","py-silent",'urljoin("https://example.org/v1/", "/items")','urljoin("https://example.org/v1/", "items")',"wipes any base URL"),
 ("bool-string","py-silent",'bool("off")','bool(0)',"evaluates to True"),
 ("pipeline","run-strict","false | true","true | true","Strict pipeline failed"),
 ("empty-all","py-test","assert all([])","assert all(items)","Vacuous"),
]
rows=[]
with tempfile.TemporaryDirectory() as tmp:
    for id, cmd, bad, good, clue in PAIRS:
        for expected, source in ((True,bad),(False,good)):
            path=pathlib.Path(tmp)/"fixture"
            path.write_text(source,encoding="utf-8")
            try:
                p=run(["bash",str(ROOT/"bin/verify-ai.sh"),cmd,source if cmd=="run-strict" else str(path)])
                detected=p.returncode==1 and clue in p.stderr
                error=p.returncode not in (0,1) or (p.returncode==1 and not detected)
                rows.append(row(id+("-bad" if expected else "-good"),expected,detected,p.returncode,error))
            except (OSError,subprocess.TimeoutExpired):
                rows.append(row(id+("-bad" if expected else "-good"),expected,None,None,True))
sys.exit(report(rows))
