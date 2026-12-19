ARG BASE_IMAGE="mcr.microsoft.com/devcontainers/rust:trixie"
#ARG BASE_IMAGE=ubuntu:26.04
FROM ${BASE_IMAGE}

# The umbrella issue (Optional Cisco root certificate)
RUN --mount=type=bind,target=/tmp/build-context \
    bash /tmp/build-context/scripts/setup-cisco-cert.sh /tmp/build-context

# Remove untrusted eMudhra certs
RUN apt-get update && \
    apt-get install -y --no-install-recommends --only-upgrade ca-certificates && \
    rm -f /usr/share/ca-certificates/mozilla/emSign_ECC_Root_CA_-_G3.crt \
          /usr/share/ca-certificates/mozilla/AAA_Certificate_Services.crt && \
    sed -i '/emSign_ECC_Root_CA_-_G3/d; /AAA_Certificate_Services/d' /etc/ca-certificates.conf && \
    update-ca-certificates --fresh && \
    rm -rf /var/lib/apt/lists/*

# Install prerequisites
RUN apt-get update \
    && apt-get install -y --no-install-recommends adb fish fzf pipx unzip pulseaudio-utils ffmpeg libasound2t64 trash-cli \
    && rm -rf /var/lib/apt/lists/* \
    && (curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 https://starship.rs/install.sh -o /tmp/starship-install.sh \
        || { echo "ERROR: Failed to download Starship installer" >&2; exit 1; }) \
    && sh /tmp/starship-install.sh -y \
    && rm -f /tmp/starship-install.sh \
    && (curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 https://herdr.dev/install.sh -o /tmp/herdr-install.sh \
        || { echo "ERROR: Failed to download Herdr installer" >&2; exit 1; }) \
    && HERDR_INSTALL_DIR=/usr/local/bin sh /tmp/herdr-install.sh \
    && rm -f /tmp/herdr-install.sh \
    && PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin pipx install dotbot

# Install Neovim natively (supports arm64 and x86_64)
ARG NVIM_VERSION=stable
RUN ARCH=$(uname -m) && \
    if [ "$ARCH" = "aarch64" ]; then NVIM_ARCH="arm64"; else NVIM_ARCH="x86_64"; fi && \
    URL="https://github.com/neovim/neovim/releases/download/${NVIM_VERSION}/nvim-linux-${NVIM_ARCH}.tar.gz" && \
    (curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 "$URL" -o nvim.tar.gz \
        || { echo "ERROR: Failed to download Neovim from $URL" >&2; exit 1; }) && \
    mkdir -p /opt/nvim && \
    tar -xzf nvim.tar.gz -C /opt/nvim --strip-components=1 && \
    ln -sf /opt/nvim/bin/nvim /usr/local/bin/nvim && \
    rm nvim.tar.gz

# Install Lua Language Server natively (supports arm64 and x64)
ARG LUA_LS_VERSION=3.18.2
RUN ARCH=$(uname -m) && \
    if [ "$ARCH" = "aarch64" ]; then LUA_LS_ARCH="arm64"; else LUA_LS_ARCH="x64"; fi && \
    URL="https://github.com/LuaLS/lua-language-server/releases/download/${LUA_LS_VERSION}/lua-language-server-${LUA_LS_VERSION}-linux-${LUA_LS_ARCH}.tar.gz" && \
    (curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 "$URL" -o lua-language-server.tar.gz \
        || { echo "ERROR: Failed to download Lua Language Server from $URL" >&2; exit 1; }) && \
    mkdir -p /opt/lua-language-server && \
    tar -xzf lua-language-server.tar.gz -C /opt/lua-language-server && \
    ln -sf /opt/lua-language-server/bin/lua-language-server /usr/local/bin/lua-language-server && \
    rm lua-language-server.tar.gz

# Install Java 21 from official Eclipse Temurin image (cached locally in Docker daemon)
COPY --from=eclipse-temurin:21-jdk /opt/java/openjdk /opt/java/openjdk
ENV JAVA_HOME=/opt/java/openjdk
ENV PATH="${JAVA_HOME}/bin:${PATH}"

# Install JADX Headless MCP
ARG JADX_MCP_VERSION=0.7.1
RUN mkdir -p /opt/jadx && \
    URL="https://github.com/1013503897/jadx-headless-mcp/releases/download/v${JADX_MCP_VERSION}/jadx-headless-mcp-${JADX_MCP_VERSION}-all.jar" && \
    (curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 "$URL" -o /opt/jadx/jadx-headless-mcp.jar \
        || { echo "ERROR: Failed to download JADX Headless MCP from $URL" >&2; exit 1; }) && \
    chmod 644 /opt/jadx/jadx-headless-mcp.jar

# Clone dev-configs using build secret as root
RUN --mount=type=secret,id=gitlab_key \
    mkdir -p -m 0700 ~/.ssh && ssh-keyscan gitlab.com >> ~/.ssh/known_hosts && \
    GIT_SSH_COMMAND="ssh -i /run/secrets/gitlab_key -o IdentitiesOnly=yes" \
    git clone git@gitlab.com:niilz/dev-configs.git /opt/dev-configs && \
    rm -rf ~/.ssh

# Build combined read-only global rule files for agy (GEMINI.md) and Claude Code
# (CLAUDE.md) by appending shared AGENTS.md instructions. This guarantees every
# agent loads the global rules in any workspace without placing symlinks inside
# project repositories or conflicting with project-specific AGENTS.md files.
RUN mkdir -p /opt/agent-rules && \
    { cat /opt/dev-configs/agentic/.gemini/GEMINI.md; printf '\n\n'; cat /opt/dev-configs/agentic/AGENTS.md; } > /opt/agent-rules/GEMINI.md && \
    { cat /opt/dev-configs/agentic/.claude/CLAUDE.md; printf '\n\n'; cat /opt/dev-configs/agentic/AGENTS.md; } > /opt/agent-rules/CLAUDE.md && \
    chmod 0644 /opt/agent-rules/GEMINI.md /opt/agent-rules/CLAUDE.md

# Install sanitized fish prompt hook for firewall verbose notifications
# (upstream firewall feature only hooks bash and zsh via /etc/profile.d).
COPY --chown=root:root --chmod=0644 scripts/firewall-verbose.fish /etc/fish/conf.d/firewall-verbose.fish

# Switch to the vscode user
USER vscode
WORKDIR /home/vscode

# Ensure directory is created with vscode ownership before bind mounts attach
RUN mkdir -p /home/vscode/.local/share

# herdr keeps its session state (session.json, snapshots) next to its Unix
# sockets in ~/.config/herdr. We persist it via a named Docker volume rather
# than a host bind mount, because sockets on macOS bind mounts are unreliable.
# Docker copies the ownership of an existing image directory into a fresh
# volume, so pre-creating it here keeps the volume writable for vscode
# (otherwise it would be owned by root).
RUN mkdir -p /home/vscode/.config/herdr
ENV PNPM_HOME="/home/vscode/.local/share/pnpm"
ENV PATH="$PNPM_HOME/bin:$PATH"

# Copy dotbot config and post-create script to /opt so they are available
# when starting the container via aidev.fish (--config) in projects without .devcontainer/
COPY --chown=vscode:vscode dotbot.yaml /opt/dotbot.yaml
COPY --chown=vscode:vscode --chmod=0755 scripts/post-create.sh /opt/post-create.sh
