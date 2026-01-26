#!/usr/bin/env bash
#
# atnplex Public Bootstrapper
#
# Usage:
#   curl -sL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash -s -- -r "atnplex/atn"
#
# Core Principles:
#   1. Secure: Auth credentials are kept in memory/tmpfs as much as possible.
#   2. Fast: Downloads to RAM (tmpfs) before touching disk.
#   3. Modular: All logic is broken into single-responsibility functions.
#

set -e

# ==============================================================================
# 1. Configuration & Defaults
# ==============================================================================

# User-overridable defaults.
# We use parameter expansion ${VAR:-default} to allow pre-set environment variables.

# Default base directory for all git repositories
REPO_ROOT="${REPO_ROOT:-$HOME/github}"

# Default branch to clone if not specified
TARGET_BRANCH="${TARGET_BRANCH:-main}"

# Default bootstrap script to run inside the repo
TARGET_SCRIPT="${TARGET_SCRIPT:-.github/scripts/setup.sh}"

# Target Repository (Must be provided via CLI or ENV)
TARGET_REPO="${TARGET_REPO:-}"

# Colors for UI
COLOR_RED="${COLOR_RED:-\033[0;31m}"
COLOR_GREEN="${COLOR_GREEN:-\033[0;32m}"
COLOR_BLUE="${COLOR_BLUE:-\033[0;34m}"
COLOR_YELLOW="${COLOR_YELLOW:-\033[1;33m}"
COLOR_RESET="${COLOR_RESET:-\033[0m}"

# Global State Variables (Initialized empty)
WORK_DIR=""
AUTH_URL=""
FINAL_DEST=""
REPO_NAME=""

# ==============================================================================
# 2. Function Definitions
# ==============================================================================

# --- UI Functions ---

log_info() {
    echo -e "${COLOR_BLUE}[INFO]${COLOR_RESET} $1" >&2
}

log_ask() {
    echo -e "${COLOR_YELLOW}[ASK]${COLOR_RESET} $1" >&2
}

log_err() {
    echo -e "${COLOR_RED}[ERROR]${COLOR_RESET} $1" >&2
}

log_ok() {
    echo -e "${COLOR_GREEN}[OK]${COLOR_RESET} $1" >&2
}

print_usage() {
    echo "Usage: $0 -r user/repo [-s script_path] [-b branch] [-d dest_root]"
    echo ""
    echo "Options:"
    echo "  -r  Target repository (e.g., atnplex/atn)"
    echo "  -s  Bootstrap script relative to repo root (default: .github/scripts/setup.sh)"
    echo "  -b  Branch to clone (default: main)"
    echo "  -d  Root directory for install (default: ~/github)"
    echo "  -h  Show this help message"
}

# --- System & Setup Functions ---

# Finds a writable tmpfs (RAM disk) for high-speed ephemeral storage
find_workspace() {
    local candidates=("/dev/shm" "/run/user/$UID" "/tmp")

    for dir in "${candidates[@]}"; do
        if [[ -d "$dir" && -w "$dir" ]]; then
            # Create a unique namespace for this run
            WORK_DIR="${dir}/atn_bootstrap_$(date +%s)"
            return 0
        fi
    done

    log_err "Could not find a writable temporary directory (tmpfs)."
    return 1
}

# Ensures the workspace is created and registers the cleanup trap
init_workspace() {
    if [[ -n "$WORK_DIR" ]]; then
        mkdir -p "$WORK_DIR"
        log_info "Workspace initialized at RAM: $WORK_DIR"
        trap cleanup_workspace EXIT
    else
        return 1
    fi
}

# Removes the temporary RAM directory
cleanup_workspace() {
    if [[ -d "$WORK_DIR" ]]; then
        # Check if we are in debug mode, maybe skip? For now, always clean.
        rm -rf "$WORK_DIR"
        # We don't log here to keep exit quiet, unless it's an error
    fi
}

parse_arguments() {
    local OPTIND opt
    while getopts "r:s:b:d:h" opt; do
        case $opt in
            r) TARGET_REPO="$OPTARG" ;;
            s) TARGET_SCRIPT="$OPTARG" ;;
            b) TARGET_BRANCH="$OPTARG" ;;
            d) REPO_ROOT="$OPTARG" ;;
            h) print_usage; exit 0 ;;
            *) print_usage; exit 1 ;;
        esac
    done
}

validate_inputs() {
    if [[ -z "$TARGET_REPO" ]]; then
        log_err "Target repository is required."
        print_usage
        exit 1
    fi

    # Derive the repo name (e.g., 'atn' from 'atnplex/atn')
    REPO_NAME=$(basename "$TARGET_REPO")
    FINAL_DEST="$REPO_ROOT/$REPO_NAME"
}

# --- Authentication Functions ---

# Helper to check if a URL is accessible without auth
check_public_access() {
    local url="https://github.com/${TARGET_REPO}.git"
    log_info "Checking public access to ${TARGET_REPO}..."

    # GIT_TERMINAL_PROMPT=0 forces git to fail if auth is needed,
    # preventing an interactive prompt here.
    if GIT_TERMINAL_PROMPT=0 git ls-remote "$url" HEAD &> /dev/null; then
        AUTH_URL="$url"
        return 0
    fi
    return 1
}

# Helper to get token via Bitwarden CLI
get_bitwarden_token() {
    if ! command -v bw &> /dev/null; then
        return 1
    fi

    log_ask "Bitwarden CLI detected. Attempt to unlock and retrieve token? [y/N]"
    read -r use_bw < /dev/tty
    if [[ ! "$use_bw" =~ ^[Yy]$ ]]; then
        return 1
    fi

    # Assuming user has a login item named 'github_pat' or similar
    # This is an example implementation; adjust the 'get' query as needed
    log_info "Unlocking Bitwarden..."
    export BW_SESSION
    BW_SESSION=$(bw unlock --raw)

    log_info "Retrieving 'github_pat'..."
    local token
    token=$(bw get password "github_pat")

    if [[ -n "$token" ]]; then
        echo "$token"
        return 0
    fi
    return 1
}

# Interactive prompt for PAT
prompt_manual_token() {
    log_ask "Please enter a GitHub Personal Access Token (PAT):"
    local token
    read -sp "Token: " token < /dev/tty
    echo "" >&2 # Newline after silent input
    echo "$token"
}

# Main authentication logic controller
resolve_authentication() {
    if check_public_access; then
        log_ok "Repository is public."
        return 0
    fi

    log_ask "Repository is private or inaccessible."

    local token=""

    # Try Bitwarden first
    token=$(get_bitwarden_token || echo "")

    # Fallback to manual prompt
    if [[ -z "$token" ]]; then
        token=$(prompt_manual_token)
    fi

    if [[ -z "$token" ]]; then
        log_err "No authentication token provided."
        exit 1
    fi

    # Construct Authenticated URL
    AUTH_URL="https://${token}@github.com/${TARGET_REPO}.git"

    # Verify the token works
    if GIT_TERMINAL_PROMPT=0 git ls-remote "$AUTH_URL" HEAD &> /dev/null; then
        log_ok "Authentication successful."
    else
        log_err "Authentication failed. Token invalid."
        exit 1
    fi
}

# --- Operation Functions ---

download_repo() {
    local staging_dir="$WORK_DIR/$REPO_NAME"
    log_info "Downloading ${TARGET_REPO} to RAM ($staging_dir)..."

    git clone --branch "$TARGET_BRANCH" --depth 1 "$AUTH_URL" "$staging_dir"

    if [[ ! -d "$staging_dir" ]]; then
        log_err "Download failed."
        exit 1
    fi
}

install_repo() {
    local staging_dir="$WORK_DIR/$REPO_NAME"

    # Ensure parent directory exists
    mkdir -p "$REPO_ROOT"

    if [[ -d "$FINAL_DEST" ]]; then
        log_ask "Destination $FINAL_DEST already exists."
        log_ask "Overwrite? [y/N] (No will attempt to update existing repo)"
        read -r overwrite < /dev/tty

        if [[ "$overwrite" =~ ^[Yy]$ ]]; then
            log_info "Overwriting..."
            rm -rf "$FINAL_DEST"
            mv "$staging_dir" "$FINAL_DEST"
            log_ok "Installed to $FINAL_DEST"
        else
            log_info "Updating existing repository in place..."
            git -C "$FINAL_DEST" remote set-url origin "$AUTH_URL"
            git -C "$FINAL_DEST" fetch origin
            git -C "$FINAL_DEST" reset --hard "origin/$TARGET_BRANCH"
            log_ok "Updated $FINAL_DEST"
        fi
    else
        mv "$staging_dir" "$FINAL_DEST"
        log_ok "Installed to $FINAL_DEST"
    fi
}

handoff_execution() {
    local bootstrap_exec="$FINAL_DEST/$TARGET_SCRIPT"

    if [[ -f "$bootstrap_exec" ]]; then
        log_info "Handing off to internal bootstrap: $bootstrap_exec"
        chmod +x "$bootstrap_exec"

        # Switch context to the repo
        cd "$FINAL_DEST"

        # Exec replaces the current process, cleaning up memory
        # We pass "$@" (original args) just in case, though usually
        # the internal script manages its own args.
        exec ./"$TARGET_SCRIPT"
    else
        log_err "Bootstrap script not found at: $bootstrap_exec"
        log_info "Repository installed, but cannot auto-start."
        exit 1
    fi
}

# ==============================================================================
# 3. Main Execution Block
# ==============================================================================

main() {
    parse_arguments "$@"
    validate_inputs

    find_workspace
    init_workspace

    resolve_authentication
    download_repo
    install_repo

    handoff_execution
}

# Trigger Execution
main "$@"
