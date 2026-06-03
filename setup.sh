#!/usr/bin/env bash
set -euo pipefail

echo -e "\033[1;36matnplex — New Machine Setup\033[0m"

# Install git
if ! command -v git &>/dev/null; then
    echo "Git not found. Installing..."
    if command -v apt-get &>/dev/null; then
        sudo apt-get update && sudo apt-get install -y git
    elif command -v brew &>/dev/null; then
        brew install git
    else
        echo "Could not find apt-get or brew. Please install git manually."
        exit 1
    fi
fi

# Install gh
if ! command -v gh &>/dev/null; then
    echo "GitHub CLI not found. Installing..."
    if command -v apt-get &>/dev/null; then
        # Use official GitHub CLI repo for apt
        type -p curl >/dev/null || (sudo apt update && sudo apt install curl -y)
        curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
        sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
        sudo apt update
        sudo apt install gh -y
    elif command -v brew &>/dev/null; then
        brew install gh
    else
        echo "Could not install gh automatically. See https://cli.github.com/manual/installation"
        exit 1
    fi
fi

# Check SSH key
SSH_KEY="$HOME/.ssh/id_ed25519"
if [ ! -f "$SSH_KEY" ]; then
    read -p "Enter your email for SSH key: " email
    if [ -z "$email" ]; then
        echo "Email cannot be empty."
        exit 1
    fi
    echo "Generating SSH key..."
    ssh-keygen -t ed25519 -C "$email" -f "$SSH_KEY" -N ""
fi

echo -e "\nYour SSH Public Key:\n"
cat "${SSH_KEY}.pub"
echo ""

echo "Add this key to GitHub: https://github.com/settings/keys"
read -p "Press Enter when you have added the key..."

echo "Authenticating with GitHub..."
gh auth login --web --git-protocol https

echo "Verifying access to private repositories..."
if ! gh repo view atnplex/chezmoi --json name >/dev/null; then
    echo "Could not access atnplex/chezmoi. Please ensure you have access and your SSH key is added."
    exit 1
fi

if ! command -v chezmoi &>/dev/null; then
    echo "chezmoi not found. Installing..."
    curl -fsLS get.chezmoi.io | sh -s -- -b "$HOME/.local/bin"
    export PATH="$HOME/.local/bin:$PATH"
fi

echo -e "\n\033[1;32mSetup complete. Run this command to apply your dotfiles:\033[0m"
echo -e "  \033[1;36mchezmoi init --apply https://github.com/atnplex/chezmoi.git\033[0m"
