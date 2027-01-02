FROM node:24-trixie-slim
COPY --chmod=755 jq multica codex git github-token egress-proxy /usr/local/bin/
RUN useradd --create-home --uid 10001 agent && install -d -o agent -g agent /var/lib/github-token /var/lib/egress
USER agent
WORKDIR /home/agent
CMD ["multica", "--profile", "container", "daemon", "start"]
