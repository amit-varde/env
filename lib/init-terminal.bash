#!/usr/bin/env bash
# =============================================================================
# File: lib/init-terminal.bash
# Description: Terminal and shell configuration
# =============================================================================
# This script configures terminal-specific shell options and behaviors.
#
# USAGE: source init-terminal.sh
#
# FUNCTIONS:
#   change_prompt [prefix]   Prompt with a project prefix, e.g. "(myproj) ".
#                            A shim over lib/init-prompt.bash, which owns the
#                            colors and the layout.
#
# SETTINGS:
#   - unsetopt share_history: Disable shared history between shell sessions
#     Each shell session maintains its own independent history.
#   - The prompt itself is configured with the ENV_PROMPT_* settings documented
#     in lib/init-prompt.bash, or with `env-prompt --set`.
#
# =============================================================================

# Disable shared history between shell sessions (zsh only)
if [[ -n "${ZSH_VERSION:-}" ]]; then
    unsetopt share_history
fi

# change_prompt [prefix] -- set the prompt with a project prefix in front of it.
#
# A shim over the engine in lib/init-prompt.bash, which env.sh has already
# sourced by the time this file is read: `init-prompt` sorts before
# `init-terminal` in env.sh's lib/init-*.bash glob, so the dependency direction
# comes out right with no work.
#
# Called by lib/init-go-projects.bash when TERM_PROGRAM=vscode. With no argument
# the prefix is $PROJECT_NAME, or NONE when that is unset -- exactly as before.
#
# Two things this used to get wrong, both fixed here. It set PROMPT, which only
# zsh reads, so under bash it did nothing whatsoever. And it EXPORTED it, which
# is worse than useless: bash imports PS1 from the environment for interactive
# shells, so a zsh-dialect prompt leaked into any bash child as a literal
# %n@%m. It now assigns PS1, in the running shell's own dialect, unexported.
# Its documented `change_prompt <text>` argument is also honoured for the first
# time; it used to be ignored.
change_prompt() {
    local prompt_prefix="${1:-${PROJECT_NAME:-NONE}}"
    # Exported on purpose: this is configuration, not a prompt string. A child
    # shell inheriting "you are in project X" is right, and it means a later
    # `so` -- or any plain env_prompt_apply -- keeps the prefix rather than
    # silently dropping it.
    export ENV_PROMPT_PREFIX="$prompt_prefix"
    if typeset -f env_prompt_apply >/dev/null 2>&1; then
        env_prompt_apply "$prompt_prefix"
    else
        # lib/init-prompt.bash is missing, as in a partial checkout. Never leave
        # the caller with no prompt at all.
        if [[ -n "${ZSH_VERSION:-}" ]]; then
            PS1="($prompt_prefix) %~> "
        else
            PS1="($prompt_prefix) \\w> "
        fi
    fi
    return 0
}
