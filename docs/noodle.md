# 個人の試行錯誤にNoodleを使う

[Noodle](https://github.com/poteto/noodle)で複数の作業をAI操作向けforkのbranchに集め、最後に人がPRを出します。このrepoから使うのは画面のpatchだけです。全体の流れは[architecture.md](architecture.md)を参照してください。

**Noodleはagentを、確認もsandboxもなしで、自分のuserの権限のまま起動します**（v0.1.5の`dispatcher/command.go`）。本番のcredentialがない環境（専用のVMなど）で使ってください。

## 入れる

release版のv0.1.5は、`mode = "supervised"`でも**承認なしでmergeします**。修正済みのmainをcommitで固定してbuildします（Goとpnpmが必要）。

```bash
git clone https://github.com/poteto/noodle.git && cd noodle
git checkout 82d2921c52370f23f29086de81ccfb600939c037
git apply <software-factory>/noodle/light-ui.patch   # 画面を日本語、light modeのdashboardにする
pnpm install && pnpm build   # bin/noodle ができる。--versionの表示はv0.1.5のまま
```

`light-ui.patch`は画面（`ui/`）だけを変え、動作は変えません。Noodle標準の画面でよければ、その行を飛ばします。Noodleを上げて当たらなくなったら、patchを作り直します。

次のreleaseに修正が入ったら、そのtagに替えます。承認の関門はNoodleの中だけのもので、最後の関門は人間レビュー向けrepoのPRです。

## branchを用意する

topicごとに、新しいcloneで行います。Noodleは`origin/HEAD`が指すbranchにmergeするので、向き先を変えます。

```bash
git clone https://<host>/<AI操作向けfork>.git && cd <repo>
git remote add review https://<host>/<人間レビュー向けrepo>.git && git fetch review
topic=ai/<user名>/<topic>
git push origin "review/main:refs/heads/$topic" && git fetch origin
git remote set-head origin "$topic"
git switch "$topic"
printf '%s\n' .noodle/ .worktrees .noodle.toml todos.md >> .git/info/exclude
```

最後の行は省けません。Noodleは`todos.md`と`.gitignore`を自分で書き換え、checkoutに未commitの変更があるとmergeに失敗します。**失敗した作業は、worktreeとbranchごと消えます。**

続けて[INSTALL.md](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/INSTALL.md)の手順3、5、6で`.noodle.toml`、skill、`todos.md`を作り、手順4（`.gitignore`）は飛ばします。skillはcommitしてから`noodle start`で始めます。

- `mode`は`supervised`のままにし、起動時に開く画面（既定は`http://localhost:3000`）の「レビュー」で差分を見て承認する
- 使わない間は止める。承認を待つ間もschedulerのagentが起動し続け、tokenを使う。止めても承認待ちは残る
- `sprites` runtimeはcodeを社外のVMへ送るので使わない

## PRにする

```bash
git push origin HEAD
```

画面で、人間レビュー向けrepoへのPRを作ります。merge後はbranchを消し、次のtopicは最新のmainから作り直します。

- Multicaのissueになっている仕事は、`todos.md`に入れない（二重に着手しないため）
- 効果のあった検証の手順は、`.agents/skills/`に足すPRを人間レビュー向けrepoに出す
