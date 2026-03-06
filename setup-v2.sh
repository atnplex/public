#!/usr/bin/env bash
# Public Loader (generic) - zero private/SSOT names embedded.
# One-liner:
#   curl -sL https://raw.githubusercontent.com/<you>/<public>/main/setup.sh | bash -s -- -r "owner/private-bootstrap"
#
# Behavior:
# - Create tmp workspace (tmpfs preferred) with timestamp; trap cleanup on EXIT/INT/TERM.
# - Confirm private repo access using cascading auth detection.
# - Clone private repo into temp workspace and exec TARGET_SCRIPT inside it.

set -euo pipefail

# -------------------------
# Defaults (safe / generic)
# -------------------------
TARGET_REPO="${TARGET_REPO:-}"                 # REQUIRED: owner/repo
TARGET_BRANCH="${TARGET_BRANCH:-main}"         # branch in private bootstrap repo
TARGET_SCRIPT="${TARGET_SCRIPT:-setup.sh}"     # script inside private bootstrap repo to exec

# Optional: enable noninteractive runs (skip prompts and fail fast)
NONINTERACTIVE="${NONINTERACTIVE:-0}"

# Colors/UI
COLOR_RED="${COLOR_RED:-\033[0;31m}"
COLOR_GREEN="${COLOR_GREEN:-\033[0;32m}"
COLOR_BLUE="${COLOR_BLUE:-\033[0;34m}"
COLOR_YELLOW="${COLOR_YELLOW:-\033[1;33m}"
COLOR_RESET="${COLOR_RESET:-\033[0m}"

WORK_DIR=""
AUTH_URL=""

log_info(){ echo -e "${COLOR_BLUE}[INFO]${COLOR_RESET} $*" >&2; }
log_ask(){  echo -e "${COLOR_YELLOW}[ASK]${COLOR_RESET} $*" >&2; }
log_err(){  echo -e "${COLOR_RED}[ERROR]${COLOR_RESET} $*" >&2; }
log_ok(){   echo -e "${COLOR_GREEN}[OK]${COLOR_RESET} $*" >&2; }

usage() {
  cat >&2 <<EOF
Usage: $0 -r owner/repo [-b branch] [-s script_path]

Required:
  -r  Private bootstrap repo (owner/repo)

Optional:
  -b  Branch (default: ${TARGET_BRANCH})
  -s  Script path inside private repo to exec (default: ${TARGET_SCRIPT})

Env (optional):
  TARGET_REPO, TARGET_BRANCH, TARGET_SCRIPT
  NONINTERACTIVE=1 (disable prompts)
  GITHUB_TOKEN (PAT), GH_TOKEN (PAT)
  BWS_ACCESS_TOKEN (Bitwarden Secrets Manager), BW_SESSION (Bitwarden CLI)

EOF
}

parse_args() {
  local opt
  while getopts "r:b:s:h" opt; do
    case "$opt" in
      r) TARGET_REPO="$OPTARG" ;;
      b) TARGET_BRANCH="$OPTARG" ;;
      s) TARGET_SCRIPT="$OPTARG" ;;
      h) usage; exit 0 ;;
      *) usage; exit 1 ;;
    esac
  done
}

validate() {
  [[ -n "${BASH_VERSION:-}" ]] || { log_err "This script requires bash."; exit 1; }
  [[ -n "${TARGET_REPO:-}" ]] || { log_err "Missing -r owner/repo"; usage; exit 1; }
  command -v git >/dev/null 2>&1 || { log_err "git is required."; exit 1; }
}

# -------------------------
# Temp workspace (tmpfs)
# -------------------------
find_workspace() {
  local candidates=("/dev/shm" "/run/user/$UID" "/tmp")
  for dir in "${candidates[@]}"; do
    if [[ -d "$dir" && -w "$dir" ]]; then
      WORK_DIR="${dir}/bootstrap_$(date +%Y%m%d_%H%M%S)_$$"
      return 0
    fi
  done
  log_err "Could not find a writable temp directory."
  return 1
}

cleanup() {
  # Best-effort cleanup; never fail cleanup
  if [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR" || true
  fi
}

init_workspace() {
  mkdir -p "$WORK_DIR"
  trap cleanup EXIT INT TERM
  log_info "Workspace: $WORK_DIR"
}

# -------------------------
# Auth probing helpers
# -------------------------
can_access() {
  local url="$1"
  GIT_TERMINAL_PROMPT=0 git ls-remote "$url" HEAD &>/dev/null
}

https_url() { echo "https://github.com/${TARGET_REPO}.git"; }
ssh_url()   { echo "git@github.com:${TARGET_REPO}.git"; }

try_public_https() {
  local url; url="$(https_url)"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (public HTTPS)."
    return 0
  fi
  return 1
}

try_ssh() {
  local url; url="$(ssh_url)"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (SSH)."
    return 0
  fi
  return 1
}

try_gh_cli() {
  command -v gh >/dev/null 2>&1 || return 1
  gh auth status &>/dev/null || return 1

  # If gh is authenticated, git may work via credential helper on HTTPS.
  local url; url="$(https_url)"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (gh auth + HTTPS)."
    return 0
  fi

  # Or via SSH if configured.
  url="$(ssh_url)"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (gh auth + SSH)."
    return 0
  fi

  return 1
}

try_env_token() {
  local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  [[ -n "${token:-}" ]] || return 1

  local url="https://${token}@github.com/${TARGET_REPO}.git"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (env token)."
    return 0
  fi
  return 1
}

try_bws_token() {
  # “bws” (Bitwarden Secrets Manager CLI) token presence is a signal;
  # actual secret retrieval is environment-specific, so we keep it generic:
  # - If you have a known secret ID or a wrapper, do it in the PRIVATE repo.
  command -v bws >/dev/null 2>&1 || return 1
  [[ -n "${BWS_ACCESS_TOKEN:-}" ]] || return 1
  # If you *do* have a plaintext token already in env, env-token path handles it.
  return 1
}

try_bw_cli_prompt() {
  command -v bw >/dev/null 2>&1 || return 1
  [[ "$NONINTERACTIVE" == "1" ]] && return 1

  log_ask "Bitwarden CLI detected. Try to unlock and fetch a GitHub token? [y/N]"
  read -r use_bw < /dev/tty
  [[ "$use_bw" =~ ^[Yy]$ ]] || return 1

  log_info "Unlocking Bitwarden..."
  local bw_session token
  bw_session="$(bw unlock --raw)"
  # Keep the item name generic-ish; if you want org-specific lookup, do it privately.
  token="$(BW_SESSION="$bw_session" bw get password "github_pat" 2>/dev/null || true)"
  [[ -n "${token:-}" ]] || return 1

  local url="https://${token}@github.com/${TARGET_REPO}.git"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (Bitwarden token)."
    return 0
  fi
  return 1
}

oauth_device_flow() {
  command -v gh >/dev/null 2>&1 || return 1
  [[ "$NONINTERACTIVE" == "1" ]] && return 1

  log_info "Starting GitHub device flow (gh auth login --git-protocol https)."
  # This prints the device code and URL; that’s not sensitive.
  gh auth login --git-protocol https --hostname github.com
  gh auth status &>/dev/null || return 1

  # Re-test access after login
  local url; url="$(https_url)"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (OAuth device flow via gh)."
    return 0
  fi
  return 1
}

prompt_pat() {
  [[ "$NONINTERACTIVE" == "1" ]] && return 1
  log_ask "Paste a GitHub PAT (used only for this run)."
  local token=""
  read -rsp "Token: " token < /dev/tty || true
  echo "" >&2
  [[ -n "${token:-}" ]] || return 1

  local url="https://${token}@github.com/${TARGET_REPO}.git"
  if can_access "$url"; then
    AUTH_URL="$url"
    log_ok "Access confirmed (manual PAT)."
    return 0
  fi
  return 1
}

resolve_auth() {
  # Cascading priority:
  # 1) public https (no creds)
  # 2) ssh (agent/keys)
  # 3) gh cli (credential helper)
  # 4) env token
  # 5) bw/bws options (prompted where applicable)
  # 6) oauth device flow (gh)
  # 7) manual PAT
  try_public_https && return 0
  try_ssh && return 0
  try_gh_cli && return 0
  try_env_token && return 0
  try_bws_token && true  # placeholder signal; do real retrieval in private repo
  try_bw_cli_prompt && return 0
  oauth_device_flow && return 0
  prompt_pat && return 0

  log_err "Could not confirm access to the private repo."
  exit 2
}

# -------------------------
# Handoff: clone to temp + exec
# -------------------------
handoff() {
  local dest="${WORK_DIR}/repo"
  log_info "Cloning private repo into workspace..."
  git clone --branch "$TARGET_BRANCH" --depth 1 "$AUTH_URL" "$dest"

  local exec_path="${dest}/${TARGET_SCRIPT}"
  if [[ ! -f "$exec_path" ]]; then
    log_err "Private setup script not found at: ${TARGET_SCRIPT}"
    exit 1
  fi

  chmod +x "$exec_path"
  cd "$dest"

  log_ok "Handing off to private bootstrap."
  exec "./${TARGET_SCRIPT}"
}

main() {
  parse_args "$@"
  validate
  find_workspace
  init_workspace
  resolve_auth
  handoff
}

main "$@"
