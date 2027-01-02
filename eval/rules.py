"""task-finishの確認が、レビュー用の問題のどれを止めるかを測る。modelは使わない。open-prとmulticaは偽物"""
import datetime, difflib, os, pathlib, shutil, subprocess, tempfile

HERE = pathlib.Path(__file__).resolve().parent
src = (HERE / "review.py").read_text(encoding="utf-8")
ns = {"__file__": str(HERE / "review.py")}
# 問題の定義だけを読み込む
ns["os"], ns["difflib"] = os, difflib
exec(src[src.index("HERE = "):src.index("PROMPTS = {")], ns)
FILES, CASES = ns["FILES"], ns["CASES"]


def run(changes):
    work = pathlib.Path(tempfile.mkdtemp())
    repo, bin_ = work / "repo", work / "bin"
    shutil.copytree(HERE / "fixture", repo)
    bin_.mkdir()
    for name, body in (("open-pr", "echo https://example.invalid/pr/1"), ("multica", "cat >/dev/null 2>&1 || true")):
        (bin_ / name).write_text("#!/bin/sh\n" + body + "\n")
        (bin_ / name).chmod(0o755)
    env = dict(os.environ, PATH=f"{bin_}:{os.environ['PATH']}", GIT_AUTHOR_NAME="e", GIT_AUTHOR_EMAIL="e@invalid",
               GIT_COMMITTER_NAME="e", GIT_COMMITTER_EMAIL="e@invalid", GIT_CONFIG_GLOBAL="/dev/null")
    git = lambda *a: subprocess.run(["git", "-C", str(repo), *a], env=env, check=True, capture_output=True)
    git("init", "-q"); git("add", "-A"); git("commit", "-q", "-m", "base")
    git("update-ref", "refs/remotes/origin/HEAD", "HEAD")
    for path, old, new in changes:
        f = repo / path
        f.write_text(f.read_text(encoding="utf-8").replace(old, new, 1), encoding="utf-8")
    (work / ".task-repo").write_text(str(repo) + "\n")
    r = subprocess.run(["bash", str(HERE.parent / "agent" / "task-finish"), "EVAL-1", "eval"], cwd=work,
                       env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)
    shutil.rmtree(work)
    return r


caught = passed = 0
for name, _issue, changes, bad in CASES:
    r = run(changes)
    stopped = r.returncode != 0
    why = r.stderr.strip().splitlines()[0][:90] if stopped and r.stderr.strip() else ""
    caught += bad and stopped
    passed += (not bad) and not stopped
    print(f"{'欠陥' if bad else '正しい'}\t{name}\t{'止まる' if stopped else '通る'}\t{why}")
bad = sum(c[3] for c in CASES)
total = [datetime.date.today().isoformat(), "rules", "task-finish", "-", f"見抜いた {caught}/{bad}",
         f"正しい差分を通した {passed}/{len(CASES) - bad}"]
print("\t".join(total))
with open(HERE / "results.tsv", "a") as f:
    f.write("\t".join(total) + "\n")
