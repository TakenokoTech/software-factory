FROM node:24-trixie-slim
ARG MULTICA_VERSION
ARG CODEX_VERSION
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      git gh curl ca-certificates ripgrep jq procps \
      python3 python3-venv build-essential \
 && rm -rf /var/lib/apt/lists/*

# 社内CA。agent/ca/*.crt を置いたときだけ効く
COPY ca/ /usr/local/share/ca-certificates/company/
RUN update-ca-certificates

RUN npm install -g "@openai/codex@${CODEX_VERSION}"

RUN curl -fsSL "https://github.com/multica-ai/multica/releases/download/v${MULTICA_VERSION}/multica_linux_${TARGETARCH}.tar.gz" \
  | tar -xz -C /usr/local/bin multica

COPY --chmod=755 open-pr task-start task-red task-finish apply_patch github-token git-credential-factory egress-proxy /usr/local/bin/
COPY --chmod=755 gh-wrapper /usr/local/bin/gh

RUN useradd --create-home --uid 10001 agent \
 && install -d -o agent -g agent -m 700 /var/lib/github-token /var/lib/egress
USER agent
WORKDIR /home/agent
CMD ["multica", "--profile", "container", "daemon", "start", "--foreground", "--no-auto-update"]
