FROM node:24-trixie-slim
COPY --chmod=755 jq multica codex gh git /usr/local/bin/
RUN useradd --create-home --uid 10001 agent
USER agent
WORKDIR /home/agent
CMD ["multica", "--profile", "container", "daemon", "start"]
