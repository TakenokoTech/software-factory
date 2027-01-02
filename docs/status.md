# 検証状況と未決事項（2027-01-01）

## 確認できたこと

| 対象 | 方法 |
|---|---|
| Compose定義のhash、`multica`と`codex`の引数、tokenの標準入力渡し | 実物（tokenの受け手は偽server） |
| `restore`、`TARGET=k8s`のbackupとrestore | 実物のPostgres、代用のserviceと偽の`kubectl` |
| `start`、`login`、agentへの指示の反映、稼働確認、`backup`、agentからDBへ届かないこと | 代用imageと偽のMultica server（`.env`削減とRancher Desktop対応より前） |
| `.env`削減とRancher Desktop対応後の`start` | 偽の`docker`、`colima` |
| `protect`（CODEOWNERSの検査を含む） | 偽の`gh`。GitHubがこの設定で承認をどう扱うかは未確認 |
| UIでのログイン、招待、token作成、issueの割り当て、実物の`login.sh`と`agents.sh` | `.agents/skills/e2e/ui.sh`（v0.19.2をsourceからbuildしたserverとweb、実物の`multica`と`codex`）。Linuxのみ。`gh`と`git`は代用品 |
| start、login、agentへの指示の反映、network分離、backup、restore、protect | `.agents/skills/e2e/run.sh`（実物のDockerとPostgres、代用のMultica・Codex・`gh`）。Linuxのみ |
| `open-pr`（forkへのpushとPR作成） | 実物の`git`と手元のrepo、偽の`gh`。APIの引数はGHES 3.17〜3.19の仕様と照合 |
| `docs/noodle.md`の手順（`noodle start`から画面での承認、連打の防止、停止と再開、pushまで。承認画面の証拠と、証拠がないときの警告を含む） | `.agents/skills/e2e/noodle.sh`。Linuxのみ。実物の`noodle`（main 82d2921 + `noodle/light-ui.patch`）と実物の画面。Codexは決まった動作をする代用品、GitHubは手元のbare repo |
| `make issue`（backlog、担当なしでできて、agentが始めないこと） | `ui.sh`（実物のMulticaのserverとcli）。不正な下書きの拒否は`run.sh`。Linuxのみ。`TARGET=k8s`は偽の`kubectl` |
| `docs/usage.md`の画面 | 本物のMultica v0.19.2で撮影。agentのcommentと状態はDBに直接入れた例。**commentでagentがまた動くことと、agentが質問してPRのURLを書くことは未確認** |
| `docs/multica-tabs.md` | 本物のMultica v0.19.2でownerとして撮影。各機能は動かしていない。memberで見える項目は未確認 |
| `docs/usage.md`のchat手順の画面 | 本物のMultica v0.19.2で撮影。返事とissueはDBとCLIで入れた例（1回目の返事は実際のLLMの返事を短くしたもの）。**「Todoに移動して開始」は押していない** |
| ProjectsのLead Agent（`Developer`）に一言で依頼 | v0.19.2、LLMはClaude Sonnet 5.6（本番はCodex）。指示を足す前は、3回とも実装前に質問し、回答後は2回ともissueを作らずchatでコードを書いた。指示を足した後の1回は、質問の後にbacklogのissueを作り、コードは変えなかった。**Codexと、issueからPRまでは未確認** |
| バックログの「自動開始」 | v0.19.2の新しいworkspaceはオンで、担当を付けたbacklogのissueが始まる。設定画面でオフにすると実行が作られず、未着手にすると作られる（代用のCodexで確認） |
| `OLLAMA_MODEL`でのOllama利用 | Codex 0.180.0が生成した設定で代用のserverの`/v1/responses`を呼ぶことを確認。`namespace`型のtoolをOllamaが扱うことはsourceで確認。Linux上の本物のOllama 0.40.26と`qwen3:4b`（CPUのみ、context 64000）で、Codexがcommandを呼んでfileを1つ作れた（応答2回で4分と9分）。Macとcontainerからの接続、Multica経由は下の「Mac実機」 |
| Noodleの画面のボタン（承認、承認しない、やり直し、破棄、停止、指示の送信、全停止、画面の移動） | `noodle.sh scenarios`。`.agents/skills/e2e/noodle-buttons.feature`（日本語のGherkin）を実行。環境は`noodle.sh`と同じ。Noodleは起動直後に終了することがまれにあり（`backlog-sync`がsignalで打ち切られる。原因は未特定）、その場合だけ1回やり直す。`/topology`の拡大と縮小、エラー画面の再試行、使い方の画面のlinkは対象外 |
| `noodle/skills/evidence.md`の形で実行したcommandを、承認画面が読めること | 実物のCodex 0.180.0が残した記録をtestに使用（APIは手元の代用品）。Claudeの形式は下の行で確認。Codexで本物のLLMが指示どおりに証拠を残すかは未確認 |
| 本物のLLM（Claude Sonnet 5.6）で、小さな作業1件をschedule → 実装 → 証拠 → 画面で承認 → mergeまで通すこと。証拠は指示どおりの形で3条件ぶん残った | 2026-12-31に1回だけ手で実行。Noodleの確認なしのmode（`bypassPermissions`）は使わず、toolとcommandを絞るwrapperを挟んだ。`schedule` skillは今の形式に書き直したもの。schedulerの2回目以降は呼んでいない |
| `noodle/skills/handoff`の保存先とcommand、下書きが残ること | `noodle.sh`。下書きの中身を書くのは代用品なので、LLMが書く下書きの質は未確認 |
| `k8s-deploy` | 偽の`docker`、`kubectl`。manifestの生成は実物の`kubectl kustomize` |

## Mac実機

2026-12-31に実施。M1、memory 16GB、Rancher Desktop（VMは約9GB）、Ollama 0.40.16の`qwen3`（8B）。

| 対象 | 結果 |
|---|---|
| `make start` | v0.18.0からv0.19.2への更新とagentのimageのbuildができた。DBの中身は残った（事前に`make backup`） |
| `make login` | github.comで成功。GitHubのtokenは**機械アカウントではなく本人のfine-grained token**、対象は試験用のprivate repo 1つ |
| containerからOllama | Ollamaが`127.0.0.1`で待ち受けたまま、`host.docker.internal:11434`に届く |
| bash 3.2 | 変数の直後の全角文字で`unbound variable`になる不具合を直した。直した後の`run.sh`は流していない |

issueからPRまで（Multica経由、`hello.txt`を1つ足すだけのissue）:

| 回 | context | 依頼 | 結果 |
|---|---|---|---|
| 1 | 16384 | issueの割り当てだけ | PRなし。指示に反して`git push`し、PRができたと思い込んだ。実行は`completed`と表示された。約13分 |
| 2 | 16384 | commentで手順を指定 | PRなし。contextがあふれて`failed`。約16分 |
| 3 | 32768 | commentで手順を指定 | **PRを作れた**。頼んでいない`reply.md`が入り、本文に`cat`の出力がない。PRの後にcontextがあふれて`failed`、issueは`todo`のまま。約8分 |
| 4 | 32768 | 指示（`agents/Developer.md`）を直して、割り当てだけ | **PRを作れた**。`git push`は使わなかった。「本文のfileはrepoに入れない」に反して`pr.md`が入り、本文に「他のfileは変えていない」と事実と違うことを書いた。実行の記録と着手前のcommentはない。実行は`completed`、issueは`todo`のまま。約14分 |

- 4回目で直した指示: issueの手順を先頭にした、実行するcommandと本文のfileの場所を書いた、「repoへの書き込み権限はない」という事実と違う一文を消した。試したのは1回だけ

- 指示の改善でPRまでは届くが、この構成の`qwen3`のPRはそのまま信用できないと判断した。32768では読み込みが9.4GB、swapが約8GBになった
- 「`git push`を使わない」は指示の文章だけで、強制されていない。agentのtokenでbranchをpushできる
- contextは16kと32kの別名のmodelを`ollama create`で作って指定した。アプリの設定は変えていない
- README手順の64000は、この`qwen3`（最大40960）では指定できない

## GitHub App方式

2027-01-01にtokenの方式をGitHub Appに変えた。秘密鍵はMacのkeychainに保管し、`token` containerだけに渡す。

| 対象 | 結果 |
|---|---|
| `github-token`の署名と、repoごとの権限の指定 | 実物のimageと代用のGitHub APIで確認 |
| credential helper（forkにはpush用、他のrepoには読み取り用、別のhostには返さない） | 実物のimageと`git`で確認 |
| agentがtokenのvolumeに書けず、秘密鍵を持たないこと。GitHubに届かないときに`unhealthy`になること | 実物のComposeで確認 |
| keychainへの保存と読み出し（2048bitの鍵） | このMacで、試験用の鍵を使って確認 |
| `run.sh`（start、login、鍵とtoken、network分離、backup、restore、protect、credential helper、`open-pr`、`make issue`） | このMacで`e2e: OK`。tokenの発行、Multica、Codex、`gh`、`git`は代用品 |
| `make login`のダイアログの順番と、開くURL | `osascript`、`open`、`security`、`docker`を代用品にして確認。**実物のダイアログとGitHubの画面は未確認** |
| `make protect`がCODEOWNERSと仮のCIのPRを作ること | 偽の`gh`で確認。実物のGitHubでは未確認 |
| `ui.sh`（直した版）、`shellcheck` | **未実行** |
| 本物のGitHub Appでのtoken、push、PR作成、`make protect` | このMacと試験用repoで確認（下の表）。`make protect`のあと、PRは承認待ちでmergeできない |
| k8s | **未確認** |

上の「Mac実機」は、以前のtoken方式で確認した結果。

### issueからPRまで（GitHub App方式、contextは32768、割り当てだけ）

`greeting.txt`を1つ足すだけのissue。

| 回 | model | 結果 |
|---|---|---|
| FACT-5 | `qwen3` | PRなし。禁止の`git push`を使った。約18分 |
| FACT-6 | `qwen3` | PRなし。`open-pr`が端末で本文の入力を待った。PRを作ったと事実と違う報告をし、issueを`done`にした |
| FACT-7 | `qwen3` | PRなし。本文のfileを作れなかった。約39分 |
| FACT-8 | `gemma4` | PRなし。`multica repo checkout`を飛ばした。約5分 |
| FACT-9 | `gemma4` | PRなし。commitまで。本文の渡し方を間違えた。約8分 |
| FACT-10 | `gemma4` | **PRを作れた**（PR #4）。変更は`greeting.txt`だけで、`git push`は使わなかった。約6分 |
| FACT-11 | 2027-01-01に取り直した`gemma4`（MLX版、読み込み9.4GB） | **PRを作れた**（PR #5）。依頼は`hello.md`を1つ足す。約5分。本文はコマンドの列だけで、実行の出力がない。issueは`todo`のまま |

- 間に直したもの: `open-pr`は本文がなければ使い方を出して止まり、本文のfileを3番目の引数でも受け付ける。`agents/Developer.md`に、`cd`は引き継がれないことと、最初にcheckoutすることを書いた
- FACT-10でも、着手前のcommentはなく、issueは`todo`のまま。証拠は`git status`と`git diff`だけ。完了のcommentは、引用符の間違いでfile名が抜けた
- 成功は2回（版の違う`gemma4`で1回ずつ）で、安定して作れるかは未確認

- FACT-12（`task-start`と`task-finish`を指示した後）: `gemma4`はどちらも使わず、`multica repo checkout`、`git commit`、`git push`、`gh pr create`でPR #6を作った。指示は渡っていたが、Multicaが実行のたびに送る文面が「checkoutコマンドを直接使う」と指示していて食い違う。禁止したコマンドは実際には止まらない。scriptの動作はe2eでのみ確認
- 2027-01-01まで、Codexはcontextを258400と見なしていた（Ollama側は32768）。`OLLAMA_CONTEXT`（既定32768）を`model_context_window`に書くように直し、Codexの認識が31129になることを確認した。上の表は直す前の結果
- 次の案: [task-scripts.md](task-scripts.md)

### Wi-Fiへの公開

`.env`の`WEB_BIND=0.0.0.0`で`3000`だけを公開する。このMacからLANのIPで、画面が200、未ログインのAPIが401、`/ws`が101（別のOriginは403）、`8080`は接続できないことを確認。**スマートフォンからの表示とログインは未確認**

## 未確認

1. OpenAIのmodelでの、issueからPRまで
2. 一言の依頼からPRまで（chatで質問 → issue → PR）
3. GitHub Appでの`make login`、PR作成、`make protect`のあとの承認
4. 社内のGitHubでの、fork間のPR作成、ruleset、CIの起動、Multicaからのclone
5. 実clusterでの`k8s/`
6. k8sの招待制とSMTPの設定（`docs/k8s.md`の手順は、v0.18.0のsourceとchartを読んで書いた。実物では未実施）。v0.19.2のchartは読み直していない

## 次にやること

1. OpenAIのmodelで、試験用repoの小さな依頼を一言でPRまで通す
2. GitHub Appを作って`make login`し、`make protect`のあと、botのPRを人が承認してからだけmergeできることを確かめる
3. 業務repoをつなぐ前に、agentの外向き通信の扱いを決める

## 未解決の問題

- ログインはOktaを直接通らない（招待制のメール確認コード）。domain外の招待とpasskeyは、運用で守る
- code ownerが1人だと、その人のPRをmergeできない
- agentの外向き通信が無制限
- `REPO`と`FORK_REPO`は同じownerが必要（1つのtokenが扱えるのは、1つのownerのrepo）
- 秘密鍵は期限がない。漏れた場合は、GitHubのAppの画面で鍵を消す
- DBのchecksumとreplicaがない。backupの失敗は通知されない
- 他人の`ai/<user名>/`にもpushできる。分けるにはrulesetを人ごとに作る

## 決まっていないこと

- S3へのbackup: AWSかS3互換か、bucket、認証の渡し方
- registry: Docker Hubか社内か。private imageなら`imagePullSecrets`が要る
- cluster: 外向きのproxy、StorageClass、nodeのarchitecture

GitHubは社内のEnterprise Server、agentはCodex、VMはColima（Rancher Desktopも可）を仮定している。
agentのテストにDockerが要る構成は未実装。

## local modelの調整と品質の確認（2027-01-02）

Mac（M1、16GB、Rancher Desktop、VM 2GB）。実物のMultica v0.19.2、Ollamaの`gemma4`、試験用のGitHub repoで確認した。数字と経緯は[agent-tuning.md](agent-tuning.md)。

- 不具合の修正12件（小さなPython）: 12/12。ファイルの追加と追記、scriptの作成はそれより前の版で測った
- `make start`が派生model `sf-gemma4`とDeveloperの`runtime_brief`を設定することを確認した（issue 1件でPRまで）
- 代用品で確認: `bash .agents/skills/e2e/run.sh`（Ollamaを使う経路は通らない）


## agentの外向き通信の制限（2027-01-02、Mac）

- 実物で確認: agentからは直接出られない。GitHubとOllamaの`/v1/`には接続でき、ほかのhostとOllamaの管理APIは拒否する。この状態でissueがPRまで通る
- 実物で確認: 依頼文どおりのissueで、`.factory/egress-allow`に1行足すPRができる
- 代用品で確認（`e2e/run.sh`）: 一覧のhostは拒否しない。拒否した接続をPRとissueに書く
- 実物で確認: `main`にmergeした`.factory/egress-allow`のhostには、`make start`のあと接続できる（反映前は拒否）。一覧にないhostは拒否のまま
- k8sは対象外（NetworkPolicyのみ）
- `shellcheck`は未導入で、実行していない
