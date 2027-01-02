#!/bin/bash
source "$(dirname "$0")/lib.sh"
[ -f .env ] || (umask 077; : > .env)

want K8S_CONTEXT "deploy先のkubectl context" '^[^ ]+$'
want K8S_IMAGE "agentのimageの送り先（例: registry.example.com/team/factory-agent）" '^[a-z0-9._:/-]+$'
want WORKSPACE "workspaceのslug" '^[a-z0-9-]+$'
want BOT_EMAIL "機械アカウントのメールアドレス" '^[^@, ]+@[^@, ]+$'
want_github
want GITHUB_APP_ID "GitHub AppのApp ID（Client IDでも可）" '^[A-Za-z0-9.]+$'
want GH_CIDR "GitHubのIP（CIDR。例: 10.1.2.3/32）" '^[0-9.]+/[0-9]+$'
ctx=$(get K8S_CONTEXT) image=$(get K8S_IMAGE)
k() { kubectl --context "$ctx" "$@"; }

[ -z "$(git status --porcelain -- agent k8s versions.env)" ] || die "agent/、k8s/、versions.env に未commitの変更があります"
tag=$(git rev-parse --short=12 HEAD)

mkdir -p .cache/k8s
cat > .cache/k8s/kustomization.yaml <<YAML
resources: [../../k8s, github.yaml]
images:
  - { name: factory-agent, newName: "$image", newTag: "$tag" }
configMapGenerator:
  - name: factory
    namespace: multica-agents
    literals: ["workspace=$(get WORKSPACE)", "bot-email=$(get BOT_EMAIL)", "gh-host=$GH_HOST", "repo=$REPO", "fork=$FORK_REPO", "github-app-id=$(get GITHUB_APP_ID)"]
YAML
# k8s/agent.yaml はprivate IPへの通信を止めるので、社内のGitHubだけ足す
cat > .cache/k8s/github.yaml <<YAML
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: agents-github, namespace: multica-agents }
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to: [{ ipBlock: { cidr: "$(get GH_CIDR)" } }]
      ports: [{ protocol: TCP, port: 443 }]
YAML

k diff -k .cache/k8s || true
echo "$ctx に $image:$tag をdeployします。"
if [ "${YES:-}" != 1 ]; then read -rp "続けますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

docker buildx build --platform "${PLATFORM:-linux/amd64}" \
  --build-arg MULTICA_VERSION --build-arg CODEX_VERSION -t "$image:$tag" --push agent
k apply -k .cache/k8s

k -n multica-agents get secret agent-dev >/dev/null \
  || die "Secretがありません。docs/k8s.mdの手順で作ると、podが起動します"
k -n multica-agents rollout status statefulset/agent-dev --timeout=5m
TARGET=k8s ./scripts/agents.sh
