# atnplex/public

Public setup scripts for onboarding a new machine to the atnplex ecosystem.

## Usage

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/atnplex/public/main/setup.ps1 | iex
```

**Linux / macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/atnplex/public/main/setup.sh | bash
```

## What This Does

1. Installs git and GitHub CLI
2. Generates an SSH key if one does not exist
3. Guides you through adding the key to GitHub
4. Authenticates gh CLI
5. Installs chezmoi
6. Prints the next command to run

## What This Does NOT Do

This script only establishes access to the private atnplex/chezmoi repository.
All tool installs, dotfile application, and machine configuration happen after
`chezmoi init --apply` runs from within the private repo.

For full documentation: https://github.com/atnplex/docs
