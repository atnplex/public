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

# allow-hardcoded-path: Base path required for initial bootstrap clone
BASE_PATH="/src/github/atnplex"
REPO_PATH="${BASE_PATH}/bootstrap"
VENV_PYTHON="${REPO_PATH}/.venv/bin/python"

if command -v gh &>/dev/null && gh auth status &>/dev/null; then
    if [[ -x "$VENV_PYTHON" ]] && "$VENV_PYTHON" -c "import bootstrap" &>/dev/null 2>&1; then
        info "Already authenticated and bootstrapped. Running drift correction..."
        [[ "$DRY_RUN" -eq 1 ]] && exit 0
        cd "$REPO_PATH" || exit 1
        exec "$VENV_PYTHON" -m bootstrap.profiles.machine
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

if ! command -v uv &>/dev/null; then
    info "Installing uv (fast python package manager)..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
fi

if ! gh auth status &>/dev/null; then
    if [[ "$INTERACTIVE" -eq 0 ]]; then
        error "gh is not authenticated. Cannot run interactive login in non-interactive mode."
    fi
    info "Authenticating with GitHub..."
    [[ "$DRY_RUN" -eq 1 ]] || gh auth login --web --git-protocol ssh --scopes repo,read:org --skip-ssh-key
fi

info "Checking Git configuration..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    email=$(git config --global user.email)
    name=$(git config --global user.name)
    if [[ -z "$email" || -z "$name" ]]; then
        if [[ "$INTERACTIVE" -eq 0 ]]; then
            error "Git identity not configured. Cannot prompt in non-interactive mode."
        fi
        read -p "Enter your email for Git config and SSH key: " email
        [[ -z "$email" ]] && error "Email cannot be empty."
        
        read -p "Enter your full name for Git config: " name
        [[ -z "$name" ]] && error "Name cannot be empty."
        
        git config --global user.email "$email"
        git config --global user.name "$name"
    fi
fi

SSH_KEY="$HOME/.ssh/id_ed25519"
if [[ ! -f "$SSH_KEY" ]]; then
    info "Generating SSH key..."
    if [[ "$DRY_RUN" -eq 0 ]]; then
        ssh-keygen -t ed25519 -C "$email" -f "$SSH_KEY" -N ""
    fi
fi

info "Verifying access to private repositories..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    if ! gh repo view atnplex/bootstrap --json name >/dev/null 2>&1; then
        info "SSH access to atnplex/bootstrap failed. Attempting to add local SSH key to GitHub..."
        if [[ -f "${SSH_KEY}.pub" ]]; then
            gh ssh-key add "${SSH_KEY}.pub" --title "$(hostname)" 2>/dev/null || true
        fi
        if ! gh repo view atnplex/bootstrap --json name >/dev/null 2>&1; then
            error "Could not access atnplex/bootstrap. Ensure you have access and your SSH key is added."
        fi
    fi
fi

info "Establishing local expected path for atnplex/bootstrap..."
# allow-hardcoded-path: Base path required for initial bootstrap clone
BASE_PATH="/src/github/atnplex"
REPO_PATH="${BASE_PATH}/bootstrap"

if [[ "$DRY_RUN" -eq 0 ]]; then
    if [[ ! -d "$REPO_PATH" ]]; then
        if [[ ! -d "$BASE_PATH" ]]; then
            info "Creating ${BASE_PATH} (requires sudo)..."
            sudo mkdir -p "$BASE_PATH"
            sudo chown -R "$USER" "/src"
        fi
        info "Cloning atnplex/bootstrap to $REPO_PATH..."
        git clone "git@github.com:atnplex/bootstrap.git" "$REPO_PATH"
    fi
    
    cd "$REPO_PATH" || error "Failed to change directory to $REPO_PATH"
    info "Setting up Python virtual environment via uv..."
    if [[ ! -d ".venv" ]]; then
        uv venv .venv || error "Failed to create virtual environment via uv."
    fi
    
    info "Installing atnplex/bootstrap package from local clone via uv..."
    uv pip install --quiet --upgrade -e .
fi

info "Executing machine profile..."
if [[ "$DRY_RUN" -eq 0 ]]; then
    exec uv run -m bootstrap.profiles.machine
fi
