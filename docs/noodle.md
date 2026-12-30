# 個人の試行錯誤にNoodleを使う

[Noodle](https://github.com/poteto/noodle)で複数の作業をAI操作向けforkのbranchに集め、最後に人がPRを出します。このrepoのscriptは使いません。全体の流れは[architecture.md](architecture.md)を参照してください。

**Noodleはagentを、確認もsandboxもなしで、自分のuserの権限のまま起動します**（v0.1.5の`dispatcher/command.go`）。本番のcredentialがない環境（専用のVMなど）で使ってください。

## branchを用意する

topicごとに、新しいcloneで行います。Noodleは`origin/HEAD`が指すbranchにmergeするので、向き先を変えます。

```bash
git clone https://<host>/<AI操作向けfork>.git && cd <repo>
git remote add review https://<host>/<人間レビュー向けrepo>.git && git fetch review
topic=ai/<user名>/<topic>
git push origin "review/main:refs/heads/$topic" && git fetch origin
git remote set-head origin "$topic"
git switch "$topic"
noodle start
```

`.noodle.toml`の`mode`は`supervised`（mergeの前に人が確認する）のままにします。`sprites` runtimeはcodeを社外のVMへ送るので使いません。

## PRにする

```bash
git push origin HEAD
```

画面で、人間レビュー向けrepoへのPRを作ります。merge後はbranchを消し、次のtopicは最新のmainから作り直します。

- Multicaのissueになっている仕事は、`todos.md`に入れない（二重に着手しないため）
- 効果のあった検証の手順は、`.agents/skills/`に足すPRを人間レビュー向けrepoに出す
