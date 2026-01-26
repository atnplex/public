# ATN Public Bootstrap

![License](https://img.shields.io/badge/license-MIT-blue)
![Version](https://img.shields.io/badge/version-1.0.0-green)

**Universal bootstrap installer for ATN private infrastructure repositories.**

## Purpose

This public repository hosts a single, secure bootstrap script (`setup.sh`) that:

- Authenticates via Bitwarden CLI or manual PAT input
- Clones private infrastructure repos to RAM
- Executes their internal setup scripts

## Requirements

- `bash` 4.0+
- `curl`
- `git`
- (Optional) `bw` - Bitwarden CLI for automatic token retrieval

## Quick Start

### Interactive Setup (Recommended)

```bash
# Auto-detects Bitwarden, prompts for PAT if needed
# Uses default script path: .github/scripts/setup.sh
curl -sL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash -s -- -r "atnplex/atn"
```

### Advanced Usage

```bash
# Specific branch
curl -sL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash -s -- -r "atnplex/atn" -b dev

# Custom destination
curl -sL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash -s -- -r "atnplex/atn" -d /opt/atn

# Custom script path (if repo uses different location)
curl -sL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash -s -- -r "atnplex/other-repo" -s "install.sh"
```

## Options

| Flag        | Description                                   | Required | Default                    |
| ----------- | --------------------------------------------- | -------- | -------------------------- |
| `-r REPO`   | Target repository (e.g., `atnplex/atn`)       | ✅ Yes   | -                          |
| `-b BRANCH` | Git branch to clone                           | No       | `main`                     |
| `-d DEST`   | Destination root directory                    | No       | `~/github`                 |
| `-s SCRIPT` | Bootstrap script path (relative to repo root) | No       | `.github/scripts/setup.sh` |
| `-h`        | Show help                                     | No       | -                          |

## Authentication Methods

The script tries these methods in order:

1. **Environment Variable:** `$GITHUB_TOKEN`
2. **Bitwarden CLI:** Auto-retrieves "GitHub PAT" entry if unlocked
3. **Manual Input:** Prompts for PAT if above methods fail

## Security Features

- Tokens never written to disk
- Clone URL credentials hidden from process list
- Temporary workspace in `/tmp` (can use tmpfs)
- Secure handoff to private repo setup script

## Repository Structure

```
.
├── README.md          # This file
└── setup.sh           # Public bootstrap script
```

## Target Repositories

This installer is designed for:

- `atnplex/atn` - Main infrastructure automation
- `atnplex/homelab-config` - Configuration management
- Any private repo with `.github/scripts/setup.sh`

## Troubleshooting

### "Failed to clone repository"

- **Check token:** Ensure your GitHub PAT has `repo` scope
- **Check access:** Verify you have access to the target repository

### "Bitwarden is locked"

```bash
# Unlock Bitwarden first
bw unlock
export BW_SESSION="<session-key>"
```

### "No setup script found"

- The target repo must have `.github/scripts/setup.sh`
- Clone completes successfully, but no automatic setup runs

## License

MIT

## Maintainer

ATN Infrastructure Team
