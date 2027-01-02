# 個人の試行錯誤にNoodleを使う

[Noodle](https://github.com/poteto/noodle)で複数の作業をAI操作向けforkのbranchに集め、最後に人がPRを出すか、issueにしてチームへ渡します。全体の流れは[architecture.md](architecture.md)を参照してください。

**Noodleはagentを、確認もsandboxもなしで、自分のuserの権限のまま起動します**（v0.1.5の`dispatcher/command.go`）。本番のcredentialがない環境（専用のVMなど）で使ってください。

## 入れる

release版のv0.1.5は、`mode = "supervised"`でも**承認なしでmergeします**。修正済みのmainをcommitで固定してbuildします（Goとpnpmが必要）。

```bash
git clone https://github.com/poteto/noodle.git && cd noodle
git checkout 82d2921c52370f23f29086de81ccfb600939c037
git apply <software-factory>/noodle/light-ui.patch   # 画面を日本語、light modeのdashboardにする
pnpm install && pnpm build   # bin/noodle ができる。--versionの表示はv0.1.5のまま
```

`light-ui.patch`は画面（`ui/`と、動きに使う`motion`、`@number-flow/react`の追加）と、実行したcommandの記録を画面に渡す読み取り専用のAPI（`server/evidence.go`）を変えます。実行中の作業を左のメニューから開けない不具合も直します。標準の画面は、承認を連打すると次の作業まで承認してしまうので、切り替わった直後の0.5秒は押せないようにしています。標準の画面にある「作業を完了にする」（Mark Complete）は、変更をmergeせずに作業を終わらせるので外しました。「全体図」（`/topology`）はメニューから外しただけで、URLを開けば見られます。patchを飛ばすとNoodle標準の画面になりますが、承認画面に出るのは差分だけです。Noodleを上げて当たらなくなったら、patchを作り直します。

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

`schedule` skillには、次の形式をそのまま書きます。この版の`noodle schema orders`は失敗し（`schema metadata missing`）、agentへの指示に入るschemaも空です。`examples/`のskillは古い形式（`status`、`task_key`）で、そのままではordersが拒否され、作業が始まりません。

```json
{"orders": [{"id": "1", "title": "項目名", "rationale": "理由",
  "stages": [{"do": "execute", "with": "claude", "model": "<model>", "runtime": "process", "prompt": "項目の全文"}]}]}
```

- `mode`は`supervised`のままにし、起動時に開く画面（既定は`http://localhost:3000`）の「レビュー」で証拠を見て承認する（次の節）
- 使わない間は止める。承認を待つ間もschedulerのagentが起動し続け、tokenを使う。止めても承認待ちは残る
- `sprites` runtimeはcodeを社外のVMへ送るので使わない

## 証拠を見て承認する

差分だけでは、動いたかどうか分かりません。agentに受け入れ条件ごとの確認を実行させ、その記録を見て承認します。`noodle start`の前に、`execute` skillへ指示を足します。

```bash
cat <software-factory>/noodle/skills/evidence.md >> .agents/skills/execute/SKILL.md
git add .agents/skills/execute && git commit -m "Leave evidence for review"
```

「レビュー」には、頼んだこと、証拠（command、出力、成否）、折りたたんだ差分の順に出ます。

1. 頼んだことの条件に、証拠が1つずつあるか
2. commandが本当にその条件を確かめているか。出力の値は正しいか
3. 差分の一覧に、頼んでいないfileや、消したり弱めたりしたtestがないか

- 出力と成否は、agentの報告ではなくNoodleが残した記録です。どのcommandを証拠と呼ぶかはagentが決めるので、2は人が見ます。agentは同じuserで動くので、記録の改ざんまでは防げません
- 証拠がない、commitより前に実行した、commitしていない変更が残っているときは警告が出ます。警告があっても承認はできます
- 承認するときは「承認してmerge」、しないときは「承認しない」を押し、やり直すか破棄するかを選びます。「やり直しを頼む」は続きから直す操作ではありません。worktreeとbranchを消し、schedulerが作り直しを決めます。証拠が足りないだけなら、worktreeで自分で動かして確かめる方が早く済みます
- 画像は出せません。見た目の変更は、worktreeで動かして確かめます

## PRにする

```bash
git push origin HEAD
```

画面で、人間レビュー向けrepoへのPRを作ります。本文には、受け入れ条件ごとの証拠を貼ります。承認する前に「証拠をcopy」を押すとMarkdownで取れます。複数の作業をまとめたときは、merge後のtopicで確認し直した結果を貼ります。merge後はbranchを消し、次のtopicは最新のmainから作り直します。

## チームの仕事にする

方針は固まったが実装は残っているとき、結果をissueの下書きにしてMulticaへ渡します。mergeできる品質まで作ったものは、issueにせずPRにします（issueにすると、agentが同じものをもう一度作ります）。

`noodle start`の前に、下書きを作るskillを足します。

```bash
cp -R <software-factory>/noodle/skills/handoff .agents/skills/
git add .agents/skills/handoff && git commit -m "Add handoff skill"
```

1. `todos.md`に`handoff: <作業名>`の項目を足す。agentが`.noodle/handoff/<名前>.md`に下書きを書く
2. 参考の試作があれば、topicをpushする（`git push origin HEAD`）
3. 下書きを読んで直し、`make`を使うMacへ写して、issueにする

```bash
make issue FILE=<下書き>.md            # clusterへ渡すときは TARGET=k8s を付ける
```

4. Multicaの画面で担当を`Developer`にし、statusを`todo`にすると、agentが始める

- issueは機械アカウントの名前で、backlogに担当なしでできる。`make`を使えない人は、下書きを画面に貼って作る
- **Noodleを動かす環境にMulticaのtokenを置かない。** Noodleのagentが読めてしまい、tokenの権限は絞れない
- issueの本文は、そのままagentへの指示になる。社外の文章を写した箇所は特に確かめる
- 渡した作業は`todos.md`から消す

## 共通の決まり

- Multicaのissueになっている仕事は、`todos.md`に入れない（二重に着手しないため）
- 効果のあった検証の手順は、`.agents/skills/`に足すPRを人間レビュー向けrepoに出す
