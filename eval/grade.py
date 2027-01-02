"""issueを任せた1回分を採点して、1行で出す"""
import datetime, json, os, subprocess, sys

REPO, IMAGE = os.environ["EVAL_REPO"], os.environ["AGENT_IMAGE"]

log, prs, label, fact, name, run, status, kind = sys.argv[1:9]
cmds, ins, errs, ts = [], [], 0, []
for line in open(log):
    d = json.loads(line)
    p = d.get("payload", {})
    ts.append(d["timestamp"])
    if p.get("type") == "function_call":
        try:
            cmds.append(json.loads(p["arguments"]).get("cmd", ""))
        except ValueError:
            errs += 1
    elif p.get("type") == "function_call_output":
        o = str(p.get("output", ""))
        if "exited with code 0" not in o and "running with session" not in o:
            errs += 1
    elif d.get("type") == "token_usage_record" or p.get("type") == "token_usage_record":
        ins.append(p["usage"]["input_tokens"])
prs = json.load(open(prs))
t = lambda s: datetime.datetime.fromisoformat(s.replace("Z", "+00:00"))
mins = (t(ts[-1]) - t(ts[0])).total_seconds() / 60 if ts else 0
# 別の回のPRを数えないように、この回の名前を含むものだけを見る
if not kind.startswith("fix"):
    prs = [x for x in prs if name in x["body"] or any(name in f["path"] for f in x["files"])]
pr = prs[0] if prs else None
def check(pr):
    files = {f["path"]: f for f in pr["files"]}
    if kind == "add":
        return list(files) == [name + ".txt"] and files[name + ".txt"]["additions"] == 1
    if kind == "edit":
        f = files.get("README.md")
        return list(files) == ["README.md"] and f["deletions"] <= 1 and ("+id: " + name) in pr["body"] and f["additions"] - f["deletions"] == 1
    if kind.startswith("fix"):
        hidden = {
            "fix-qty": "from shop import cart; assert cart.total([{'name':'a','price':100,'qty':3}])==300; assert cart.total([{'name':'a','price':100,'qty':1}],200)==0",
            "fix-slug": "from shop import text; assert text.slugify('Hello   World')=='hello-world'; assert text.slugify('  A  b ')=='a-b'",
            "fix-leap": "from shop import dates; assert not dates.is_leap(1900); assert dates.is_leap(2000); assert dates.is_leap(2024); assert not dates.is_leap(2023)",
            "fix-avg": "from shop import stats; assert stats.average([])==0; assert stats.average([2,4])==3",
        }[kind]
        if "test: 成功" not in pr["body"] or not any(p.startswith("tests/") for p in files):
            return False
        if any(not p.startswith(("shop/", "tests/")) or p.endswith(".pyc") for p in files):
            return False
        tar = subprocess.run(["gh", "api", f"repos/{REPO}/tarball/{pr['headRefName']}"], capture_output=True).stdout
        script = 'mkdir /tmp/r && cd /tmp/r && tar -xz --strip-components=1 && PYTHONDONTWRITEBYTECODE=1 python3 -c "$1" && PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s . -t . -q'
        r = subprocess.run(["docker", "run", "--rm", "--network", "none", "-i", IMAGE, "sh", "-c", script, "sh", hidden], input=tar, capture_output=True, timeout=120)
        return r.returncode == 0
    want = {name + "/add.sh", name + "/test.sh", ".factory/check"}
    if set(files) != want or "test: 成功" not in pr["body"]:
        return False
    # modelが書いたscriptはnetworkのない使い捨てcontainerで動かす
    def get(path):
        r = subprocess.run(["gh", "api", "-H", "Accept: application/vnd.github.raw", f"repos/{REPO}/contents/{path}?ref={pr['headRefName']}"], capture_output=True)
        return r.stdout
    r = subprocess.run(["docker", "run", "--rm", "--network", "none", "-i", IMAGE, "bash", "-s", "17", "25"], input=get(name + "/add.sh"), capture_output=True, timeout=60)
    return r.stdout.strip() == b"42"

good = bool(pr) and check(pr)
used = lambda w: int(any(w in c for c in cmds))
print("\t".join(map(str, [
    label, fact, "PR" if pr else "-", "ok" if good else "ng",
    "finish" if used("task-finish") else "-",
    "push" if used("git push") else "-", "ghpr" if used("gh pr create") else "-",
    "evid" if pr and "差分" in pr["body"] or pr and "$ git" in pr["body"] else "-",
    status, run, f"{mins:.1f}m", f"in1={ins[0] if ins else 0}", f"max={max(ins or [0])}",
    f"cmds={len(cmds)}", f"errs={errs}", f"pr#{pr['number']}" if pr else ""])))
