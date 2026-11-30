# Optional integrations for completion, prompts, editors, and command-line tools.

# Load fzf keybindings and completion only when fzf is installed.
if (( $+commands[fzf] )); then
    source <(fzf --zsh)
    # fzf binds Tab to its own completion widget. On a plain Tab it forwards to
    # `zle menu-select`; invoked that way, zsh-autocomplete keeps the previous
    # completion list, so after accepting a directory the menu lists its parent
    # again instead of its contents. Bind Tab straight to menu-select again so
    # fzf's `**` trigger cannot wrap completion (10-plugins.zsh enables
    # insert-unambiguous to make the next Tab descend into the directory).
    # This supersedes fzf's `**` Tab trigger; bind `fzf-completion` to another
    # key if you still want it.
    bindkey '^I' menu-select
    bindkey "$terminfo[kcbt]" menu-select
fi

# Initialize zoxide and replace the default cd completion when available.
if (( $+commands[zoxide] )); then
    eval "$(zoxide init --cmd cd zsh)"
    if (($+functions[_z])); then
        compdef -d cd
        compdef _z cd
    fi
fi

# Load the local Powerlevel10k prompt configuration, if present.
[[ ! -f ~/.config/zsh/.p10k.zsh ]] || source ~/.config/zsh/.p10k.zsh

# Load VS Code's shell integration only inside a VS Code terminal.
if [[ "$TERM_PROGRAM" == "vscode" ]] && (( $+commands[code] )); then
    vscode_shell_integration="$(code --locate-shell-integration-path zsh 2>/dev/null)"
    [[ -r "$vscode_shell_integration" ]] && source "$vscode_shell_integration"
    unset vscode_shell_integration
fi

# Load NVM and its Bash completion helpers when configured.
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

# Add Cargo's tools to the environment when Rust is installed.
# Prefer CARGO_HOME (set in .zshenv), falling back to the default location.
_cargo_home="${CARGO_HOME:-$HOME/.cargo}"
[[ -f "$_cargo_home/env" ]] && . "$_cargo_home/env"
unset _cargo_home

# Load optional machine-specific overrides without changing this module.
[[ ! -f ~/.zshadditions ]] || source ~/.zshadditions
