SHELL := /bin/bash
.DEFAULT_GOAL := help
.PHONY: help start login protect stop status logs backup restore issue k8s-deploy

help:    ## コマンド一覧
	@grep -hE '^[a-z0-9-]+: +##' $(MAKEFILE_LIST) | sed -E 's/: +## /	/' | expand -t 14

start:   ## 全体を起動する（初回は準備とbuildも行う）
	@./scripts/start.sh

login:   ## tokenとGitHub Appの鍵を登録し、agentを動かす
	@./scripts/login.sh

protect: ## 人の承認とCI通過をmergeの条件にする
	@./scripts/protect.sh

stop:    ## 止める（データは残る）
	@source scripts/lib.sh; dc stop

status:  ## containerの状態を見る（serverかagentが止まっていれば失敗する）
	@source scripts/lib.sh; dc ps; ready && [ -n "$$(dc ps -q --status running agent)" ] && [ "$$(dc ps token --format '{{.Health}}')" = healthy ]

logs:    ## logを流し続ける
	@source scripts/lib.sh; dc logs -f --tail 100

backup:  ## DBと.envをbackups/へ保存する
	@./scripts/backup.sh

restore: ## DBをbackupから戻す（FILE=で指定、省略時は最新）
	@./scripts/restore.sh

issue:   ## 下書きをMulticaのissueにする（FILE=で指定）
	@./scripts/issue.sh

k8s-deploy: ## agentのimageをbuildしてk8sへdeployする
	@./scripts/k8s-deploy.sh
