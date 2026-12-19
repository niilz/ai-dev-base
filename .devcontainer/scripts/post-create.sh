#!/usr/bin/env bash
set -euo pipefail

# Install Herdr's built-in agent integrations so pi and antigravity-cli report
# live session state without requiring interactive onboarding.
# Because ~/.gemini/config/hooks.json is a read-only symlink managed by dotbot
# (and already registers the herdr PreInvocation hook), we generate the
# antigravity-cli hook script in a temporary HOME and install only the script.
install_herdr_integrations() {
    herdr integration install pi

    (
        local herdr_tmp
        herdr_tmp="$(mktemp -d)"
        trap 'rm -rf "${herdr_tmp}"' EXIT

        mkdir -p "${herdr_tmp}/.gemini/config"
        HOME="${herdr_tmp}" herdr integration install antigravity-cli

        mkdir -p "${HOME}/.gemini/config/hooks"
        install -m 0755 \
            "${herdr_tmp}/.gemini/config/hooks/herdr-agent-state.sh" \
            "${HOME}/.gemini/config/hooks/herdr-agent-state.sh"
    )
}

main() {
    # Set fish as the default login shell before revoking sudo access,
    # as chsh requires elevated privileges to modify /etc/passwd without a password prompt.
    sudo chsh -s /usr/bin/fish vscode

    # Permanently revoke sudo privileges so the runtime environment and AI agents
    # cannot alter system-level packages or firewall rules after initialization.
    sudo rm -f /etc/sudoers.d/vscode

    # Symlink dotfiles from the image-baked /opt/dev-configs repository into $HOME.
    dotbot -c /opt/dotbot.yaml -d /opt/dev-configs

    # Keep Herdr's pi and antigravity-cli integrations installed and up to date.
    install_herdr_integrations

    # Install pi-coding-agent into user-scoped PNPM_HOME (/home/vscode/.local/share/pnpm).
    # --ignore-scripts prevents arbitrary postinstall script execution.
    pnpm add -g --ignore-scripts @earendil-works/pi-coding-agent rea-agents
    pi install git:github.com/niilz/pi-agy-voice

    # Install shared agent skills globally into ~/.agents/skills (and symlinked into ~/.claude/skills).
    # dotbot links ~/.gemini/config/skills and ~/.config/opencode/skills to ~/.agents/skills so all agents share them.
    npx --yes skills add herdrdev/herdr --skill herdr -g -a opencode -a pi -a claude-code -y
    npx --yes skills add typesafe-ai/skills --skill typesafe-ai -g -a pi -y
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
