SHELL := /bin/bash
.DEFAULT_GOAL := help
.PHONY: help start login agents protect stop status check logs code backup restore k8s-push

help:    ## コマンド一覧
	@grep -hE '^[a-z0-9-]+: +##' $(MAKEFILE_LIST) | sed -E 's/: +## /	/' | expand -t 14

start:   ## 全体を起動する（初回は準備とbuildも行う）
	@./scripts/start.sh

login:   ## 機械アカウントのtokenを登録し、agentを動かす
	@./scripts/login.sh

agents:  ## agents/*.md の指示をMulticaへ反映する
	@./scripts/agents.sh

protect: ## 人の承認とCI通過をmergeの条件にする
	@./scripts/protect.sh

stop:    ## 止める（データは残る）
	@source scripts/lib.sh; dc stop

status:  ## containerの状態を見る
	@source scripts/lib.sh; dc ps

check:   ## serverとagentが動いていれば成功する（監視用）
	@source scripts/lib.sh; ready && [ -n "$$(dc ps -q --status running agent)" ] && echo ok

logs:    ## logを流し続ける
	@source scripts/lib.sh; dc logs -f --tail 100

code:    ## ログイン用の確認コードを見る
	@source scripts/lib.sh; dc logs backend | grep "Verification code" | tail -3

backup:  ## DBと.envをbackups/へ保存する
	@./scripts/backup.sh

restore: ## DBをbackupから戻す（FILE=で指定、省略時は最新）
	@./scripts/restore.sh

k8s-push: ## agentのimageをregistryへ送る（IMAGE=registry/name:tag）
	@source scripts/lib.sh; docker buildx build --platform $${PLATFORM:-linux/amd64} \
	  --build-arg MULTICA_VERSION --build-arg CODEX_VERSION -t "$${IMAGE:?IMAGE=registry/name:tag を指定}" --push agent
