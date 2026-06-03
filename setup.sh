#!/usr/bin/env bash
#
# atnplex/public — setup.sh
#

set -euo pipefail

INTERACTIVE=1
DRY_RUN=0
QUIET=0

print_usage() {
    cat <<EOF
Usage: setup.sh [OPTIONS]
Options:
  -n, --non-interactive  Skip prompts and browser authentication
  -d, --dry-run          Print actions without making changes
  -q, --quiet            Suppress informational output
  -h, --help             Print this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--non-interactive) INTERACTIVE=0; shift ;;
        -d|--dry-run)         DRY_RUN=1; shift ;;
        -q|--quiet)           QUIET=1; shift ;;
        -h|--help)            print_usage; exit 0 ;;
        *)                    echo "Unknown option: $1" >&2; print_usage; exit 2 ;;
    esac
done

info() {
    [[ "$QUIET" -eq 0 ]] && echo -e "\033[1;36m$1\033[0m"
}

error() {
    echo -e "\033[1;31mERROR: $1\033[0m" >&2
    exit 1
}

info "atnplex — New Machine Setup"

if command -v gh &>/dev/null && gh auth status &>/dev/null; then
    if command -v python3 &>/dev/null && python3 -c "import bootstrap" &>/dev/null 2>&1; then
        info "Already authenticated and bootstrapped. Re-running machine profile..."
        [[ "$DRY_RUN" -eq 1 ]] && exit 0
        exec python3 -m bootstrap.profiles.machine
    fi
fi

install_pkg() {
    local pkg="$1"
    [[ "$DRY_RUN" -eq 1 ]] && { info "[DRY RUN] Would install $pkg"; return 0; }
    
    if command -v apt-get &>/dev/null; then
        sudo apt-get update -qq && sudo apt-get install -y "$pkg"
    elif command -v brew &>/dev/null; then
        brew install "$pkg"
    else
        error "No supported package manager found (apt-get, brew). Install $pkg manually."
    fi
}

if ! command -v git &>/dev/null; then
    info "Installing git..."
    install_pkg "git"
fi

if ! command -v gh &>/dev/null; then
    info "Installing GitHub CLI..."
    if command -v apt-get &>/dev/null; then
        [[ "$DRY_RUN" -eq 1 ]] && { info "[DRY RUN] Would install gh via apt"; } || {
            type -p curl >/dev/null || install_pkg "curl"
            curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg 2>/dev/null
            sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
            sudo apt-get update -qq
            sudo apt-get install gh -y
        }
    elif command -v brew &>/dev/null; then
        install_pkg "gh"
    else
        error "No supported package manager found. Install gh manually: https://cli.github.com/manual/installation"
    fi
fi

if ! command -v python3 &>/dev/null; then
    info "Installing python3..."
    install_pkg "python3"
fi

SSH_KEY="$HOME/.ssh/id_ed25519"
if [[ ! -f "$SSH_KEY" ]]; then
    if [[ "$INTERACTIVE" -eq 0 ]]; then
        error "SSH key not found at $SSH_KEY. Cannot prompt in non-interactive mode."
    fi
    read -p "Enter your email for SSH key: " email
    [[ -z "$email" ]] && error "Email cannot be empty."
    info "Generating SSH key..."
    [[ "$DRY_RUN" -eq 1 ]] || ssh-keygen -t ed25519 -C "$email" -f "$SSH_KEY" -N ""
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
    info "\nYour SSH Public Key:\n"
    cat "${SSH_KEY}.pub"
    echo ""
    info "Add this key to GitHub: https://github.com/settings/keys"
    [[ "$INTERACTIVE" -eq 1 ]] && read -p "Press Enter when you have added the key..."
fi

if ! gh auth status &>/dev/null; then
    if [[ "$INTERACTIVE" -eq 0 ]]; then
        error "gh is not authenticated. Cannot run interactive login in non-interactive mode."
    fi
    info "Authenticating with GitHub..."
    [[ "$DRY_RUN" -eq 1 ]] || gh auth login --web --git-protocol https
fi

info "Verifying access to private repositories..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    if ! gh repo view atnplex/bootstrap --json name >/dev/null; then
        error "Could not access atnplex/bootstrap. Ensure you have access and your SSH key is added."
    fi
fi

info "Installing atnplex/bootstrap package..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    python3 -m pip install --quiet --upgrade "git+https://github.com/atnplex/bootstrap.git"
fi

info "Executing machine profile..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    exec python3 -m bootstrap.profiles.machine
fi
