# Install and initialize Znap, then load the configured Zsh plugins.

# Locate or install the Znap plugin manager.
typeset znap_dir="$HOME/.config/zsh/znap"

if [[ ! -r "$znap_dir/znap.zsh" ]]; then
    print "" # Separate the installation message from the shell prompt.
    print -n "Cloning Znap plugin manager... "
    git clone --depth 1 --quiet -- https://github.com/marlonrichert/zsh-snap.git "$znap_dir" >/dev/null 2>&1
    print "Done!"
fi

source "$znap_dir/znap.zsh"

# Disable zsh-autocomplete's async module before it loads: that module is
# what lists completions in real time as soon as typing pauses (~0.05s if at
# least one character matches), which made the menu pop up unprompted on
# every keystroke. The plugin checks ':autocomplete:<module>' enabled at
# load time (Functions/Init/.autocomplete__main), so this must precede the
# znap loop below. The other modules (compinit, config, widgets,
# key-bindings, recent-dirs) still load, so completion stays available
# synchronously via the Tab/Shift-Tab menu-select bindings at the end of
# this file, and Deja's ghost-text suggestions are unaffected.
zstyle ':autocomplete:async' enabled no

typeset -a plugins=(
    marlonrichert/zsh-autocomplete
    zsh-users/zsh-history-substring-search
    zdharma-continuum/fast-syntax-highlighting
    romkatv/powerlevel10k
)

# Load each plugin once. Znap fetches plugins that are not installed yet.
for plugin in "${plugins[@]}"; do
    znap source "$plugin"
done
# Znap and all configured plugins are now available.

# Load Deja, the predictive autosuggestion engine (drop-in replacement for
# zsh-autosuggestions). The Go binary is downloaded automatically on first
# run; the zsh integration lives in ~/.local/share/deja/init.zsh.
typeset deja_bin="$HOME/.local/bin/deja"
typeset deja_init="$HOME/.local/share/deja/init.zsh"

if [[ ! -x "$deja_bin" ]]; then
    print "" # Separate the installation message from the shell prompt.
    print -n "Installing Deja autosuggestions... "
    # Minimal Debian installs ship wget but not curl, so accept either.
    # _deja_fetch <url> [<file>]: download to <file>, or to stdout if omitted.
    if command -v curl >/dev/null 2>&1; then
        _deja_fetch() { curl -fsSL -o "${2:--}" -- "$1"; }
    elif command -v wget >/dev/null 2>&1; then
        _deja_fetch() { wget -q -O "${2:--}" -- "$1"; }
    fi
    case "$(uname -m)" in
        x86_64|amd64)  typeset deja_arch="amd64" ;;
        arm64|aarch64) typeset deja_arch="arm64" ;;
    esac
    typeset deja_tmp="$(mktemp -d 2>/dev/null || mktemp -d -t deja)"
    typeset deja_base="https://github.com/Giammarco-Ferranti/deja/releases"
    typeset deja_err=""
    if (( ! $+functions[_deja_fetch] )); then
        deja_err="curl or wget is required"
    elif [[ -z "$deja_arch" ]]; then
        deja_err="unsupported architecture $(uname -m)"
    else
        typeset deja_tag="$(_deja_fetch https://api.github.com/repos/Giammarco-Ferranti/deja/releases/latest \
            | command grep '"tag_name":' | command sed 's/.*"tag_name": *"\([^"]*\)".*/\1/')"
        typeset deja_asset="deja_${deja_tag#v}_linux_${deja_arch}.tar.gz"
        if [[ -z "$deja_tag" ]]; then
            deja_err="could not query the latest release"
        elif ! _deja_fetch "$deja_base/download/$deja_tag/$deja_asset" "$deja_tmp/$deja_asset" \
            || ! _deja_fetch "$deja_base/download/$deja_tag/checksums.txt" "$deja_tmp/checksums.txt"; then
            deja_err="download failed"
        elif ! (cd "$deja_tmp" && command grep -F "$deja_asset" checksums.txt | sha256sum -c - >/dev/null 2>&1); then
            deja_err="checksum mismatch"
        elif ! command tar -xzf "$deja_tmp/$deja_asset" -C "$deja_tmp"; then
            deja_err="could not extract $deja_asset"
        else
            typeset deja_file="$(command find "$deja_tmp" -type f -name deja -print -quit)"
            if ! { mkdir -p "$HOME/.local/bin" && mv "$deja_file" "$deja_bin" && chmod +x "$deja_bin"; }; then
                deja_err="could not install to $deja_bin"
            fi
        fi
    fi
    if [[ -z "$deja_err" ]]; then
        print "Done!"
    else
        print "Failed! ($deja_err; see https://github.com/Giammarco-Ferranti/deja)"
    fi
    command rm -rf "$deja_tmp"
    unfunction _deja_fetch 2>/dev/null
    unset deja_arch deja_tmp deja_tag deja_asset deja_base deja_file deja_err
fi

if [[ -x "$deja_bin" ]]; then
    # Deja re-asserts its keybindings on every prompt, which would steal Tab
    # ('^I') from the menu-select completion binding further down. Leave Tab
    # alone (empty key) and put suggestion cycling on Ctrl+N instead (see
    # DEJA_CYCLE_KEY docs in ~/.local/share/deja/init.zsh).
    DEJA_CYCLE_KEY='^N'
    # On first run, import the zsh history and generate the integration script
    # ("deja init zsh" writes it to disk and only prints a source line for it).
    if [[ ! -r "$deja_init" ]]; then
        "$deja_bin" import >/dev/null 2>&1
        "$deja_bin" init zsh >/dev/null 2>&1
    fi
    # Deja's integration script spawns the daemon with `&!` but leaves stdin
    # attached to the terminal. The daemon outlives every shell, so it keeps the
    # pty of whichever shell started it open for the rest of the login session,
    # and Kitty (close_on_child_death defaults to "no") then refuses to close
    # that window once the shell exits. Start the daemon here, detached from the
    # tty, so the generated script finds it already listening and never spawns
    # its own terminal-bound copy.
    if ! "$deja_bin" ping >/dev/null 2>&1; then
        { "$deja_bin" daemon </dev/null >/dev/null 2>&1 &! } 2>/dev/null
        # Wait briefly so the script's own liveness check sees the new daemon.
        typeset -i deja_wait
        for (( deja_wait = 0; deja_wait < 50; deja_wait++ )); do
            "$deja_bin" ping >/dev/null 2>&1 && break
            sleep 0.01 2>/dev/null || break
        done
        unset deja_wait
    fi
    [[ -r "$deja_init" ]] && source "$deja_init"

    # Compatibility shim for zsh-autocomplete: its async completion callback
    # restores the region_highlight snapshot taken when the async cycle
    # started (before Deja's async fetch painted the ghost), then re-applies
    # only zsh-autosuggestions' highlight via _zsh_autosuggest_highlight_apply.
    # Deja defines no such function, so the restore deleted Deja's fg=8 entry
    # and the ghost repainted in the default (white) foreground until the next
    # keystroke. Fill that hook for Deja; the reset first keeps it idempotent
    # when the snapshot already contained the ghost entry. Skipped when real
    # zsh-autosuggestions (or a future Deja) already provides the function.
    if (( ${+functions[_deja_highlight_apply]} && ! ${+functions[_zsh_autosuggest_highlight_apply]} )); then
        _zsh_autosuggest_highlight_apply() {
            _deja_highlight_reset
            _deja_highlight_apply
            return 0
        }
    fi
fi

# Load terminal capability names before using the $terminfo parameter.
zmodload zsh/terminfo

# Insert the unambiguous part of the completion on the first Tab. For a uniquely
# matched directory this adds its trailing slash, so the next Tab starts a fresh
# completion inside it instead of re-offering the directory just completed.
zstyle ':autocomplete:menu-select:*' insert-unambiguous yes

# Make the completion menu available on Tab and Shift-Tab.
bindkey '^I' menu-select
bindkey "$terminfo[kcbt]" menu-select

