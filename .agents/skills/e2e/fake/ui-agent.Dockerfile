FROM node:24-trixie-slim
COPY --chmod=755 multica jq git github-token /usr/local/bin/
COPY codex /opt/codex
RUN ln -s /opt/codex/node_modules/.bin/codex /usr/local/bin/codex && useradd --create-home --uid 10001 agent && install -d -o agent -g agent /var/lib/github-token
USER agent
WORKDIR /home/agent
CMD ["multica", "--profile", "container", "daemon", "start", "--foreground", "--no-auto-update"]
