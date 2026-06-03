#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Write-Host "atnplex — New Machine Setup" -ForegroundColor Cyan

# 2. Check git: if missing → winget install Git.Git --silent
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "Git not found. Installing via winget..."
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Error "winget is not installed. Please install App Installer from the Microsoft Store."
        exit 1
    }
    winget install Git.Git --silent
    $env:PATH = [System.Environment]::GetEnvironmentVariable('PATH','Machine') + ';' + [System.Environment]::GetEnvironmentVariable('PATH','User')
}

# 3. Check gh: if missing → winget install GitHub.cli --silent
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "GitHub CLI not found. Installing via winget..."
    winget install GitHub.cli --silent
    $env:PATH = [System.Environment]::GetEnvironmentVariable('PATH','Machine') + ';' + [System.Environment]::GetEnvironmentVariable('PATH','User')
}

# 4. Check SSH key (~/.ssh/id_ed25519)
$sshKeyPath = "$env:USERPROFILE\.ssh\id_ed25519"
if (-not (Test-Path $sshKeyPath)) {
    $email = Read-Host "Enter your email for SSH key"
    if ([string]::IsNullOrWhiteSpace($email)) {
        Write-Error "Email cannot be empty."
        exit 1
    }
    Write-Host "Generating SSH key..."
    ssh-keygen -t ed25519 -C $email -f $sshKeyPath -N ""
}

# 5. Display public key content
$pubKeyPath = "${sshKeyPath}.pub"
$pubKeyContent = Get-Content $pubKeyPath -Raw
Write-Host "`nYour SSH Public Key:`n"
Write-Host $pubKeyContent -ForegroundColor Yellow

# 6. Print: Add this key to GitHub
Write-Host "Add this key to GitHub: https://github.com/settings/keys"

# 7. Pause: Press Enter
Read-Host "Press Enter when you have added the key..."

# 8. Run: gh auth login --web --git-protocol https
Write-Host "Authenticating with GitHub..."
gh auth login --web --git-protocol https
if ($LASTEXITCODE -ne 0) {
    Write-Error "gh auth login failed."
    exit $LASTEXITCODE
}

# 9. Verify: gh repo view atnplex/chezmoi --json name
Write-Host "Verifying access to private repositories..."
$repoInfo = gh repo view atnplex/chezmoi --json name | ConvertFrom-Json
if (-not $repoInfo.name) {
    Write-Error "Could not access atnplex/chezmoi. Please ensure you have access and your SSH key is added."
    exit 1
}

# 10. Install chezmoi if missing
if (-not (Get-Command chezmoi -ErrorAction SilentlyContinue)) {
    Write-Host "chezmoi not found. Installing via winget..."
    winget install twpayne.chezmoi --silent
    $env:PATH = [System.Environment]::GetEnvironmentVariable('PATH','Machine') + ';' + [System.Environment]::GetEnvironmentVariable('PATH','User')
}

# 11. Print success message
Write-Host "`nSetup complete. Run this command to apply your dotfiles:" -ForegroundColor Green
Write-Host "  chezmoi init --apply https://github.com/atnplex/chezmoi.git" -ForegroundColor Cyan
