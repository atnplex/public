#Requires -Version 5.1

[CmdletBinding()]
param(
    [Alias('n')]
    [switch]$NonInteractive,

    [Alias('d')]
    [switch]$DryRun,

    [Alias('q')]
    [switch]$Quiet,

    [Alias('h', 'help')]
    [switch]$ShowHelp
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($ShowHelp) {
    Write-Host "Usage: setup.ps1 [-NonInteractive] [-DryRun] [-Quiet] [-ShowHelp]"
    exit 0
}

function Write-Info {
    param([string]$Message)
    if (-not $Quiet) {
        Write-Host $Message -ForegroundColor Cyan
    }
}

function Write-Err {
    param([string]$Message)
    Write-Error $Message
    exit 1
}

if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Err "PowerShell 7+ required. Install: winget install Microsoft.PowerShell"
}

Write-Info "atnplex — New Machine Setup"

$ghAuth = $false
if (Get-Command gh -ErrorAction SilentlyContinue) {
    gh auth status 2>$null
    if ($LASTEXITCODE -eq 0) { $ghAuth = $true }
}

# allow-hardcoded-path: Base path required for initial bootstrap clone
$basePath = "$env:SYSTEMDRIVE\src\github\atnplex"
$repoPath = "$basePath\bootstrap"
$venvPython = "$repoPath\.venv\Scripts\python.exe"

$bootstrapInstalled = $false
if (Test-Path $venvPython) {
    & $venvPython -c "import bootstrap" 2>$null
    if ($LASTEXITCODE -eq 0) { $bootstrapInstalled = $true }
}

if ($ghAuth -and $bootstrapInstalled) {
    Write-Info "Already authenticated and bootstrapped. Running drift correction..."
    if ($DryRun) { exit 0 }
    Set-Location $repoPath
    & $venvPython -m bootstrap.profiles.machine
    exit $LASTEXITCODE
}

function Install-Pkg {
    param([string]$Id)
    if ($DryRun) {
        Write-Info "[DRY RUN] Would install $Id"
        return
    }
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install $Id --silent --accept-source-agreements --accept-package-agreements
        $env:PATH = [System.Environment]::GetEnvironmentVariable('PATH','Machine') + ';' + [System.Environment]::GetEnvironmentVariable('PATH','User')
    } else {
        Write-Err "winget is not installed. Please install App Installer from the Microsoft Store."
    }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Info "Installing git..."
    Install-Pkg "Git.Git"
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Info "Installing GitHub CLI..."
    Install-Pkg "GitHub.cli"
}

if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) {
    Write-Info "Installing Python 3..."
    Install-Pkg "Python.Python.3.11"
}

if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Info "Installing uv (fast python package manager)..."
    Install-Pkg "astral-sh.uv"
}

if (-not $ghAuth) {
    gh auth status 2>$null
    if ($LASTEXITCODE -ne 0) {
        if ($NonInteractive) {
            Write-Err "gh is not authenticated. Cannot run interactive login in non-interactive mode."
        }
        Write-Info "Authenticating with GitHub..."
        if (-not $DryRun) {
            gh auth login --web --git-protocol ssh --scopes repo,read:org --skip-ssh-key
            if ($LASTEXITCODE -ne 0) { Write-Err "gh auth login failed." }
        }
    }
}

Write-Info "Checking Git configuration..."
if (-not $DryRun) {
    $email = git config --global user.email
    $name = git config --global user.name
    if ([string]::IsNullOrWhiteSpace($email) -or [string]::IsNullOrWhiteSpace($name)) {
        if ($NonInteractive) {
            Write-Err "Git identity not configured. Cannot prompt in non-interactive mode."
        }
        $email = Read-Host "Enter your email for Git config and SSH key"
        if ([string]::IsNullOrWhiteSpace($email)) { Write-Err "Email cannot be empty." }
        
        $name = Read-Host "Enter your full name for Git config"
        if ([string]::IsNullOrWhiteSpace($name)) { Write-Err "Name cannot be empty." }
        
        git config --global user.email "$email"
        git config --global user.name "$name"
    }
}

$sshKeyPath = "$env:USERPROFILE\.ssh\id_ed25519"
if (-not (Test-Path $sshKeyPath)) {
    Write-Info "Generating SSH key..."
    if (-not $DryRun) {
        ssh-keygen -t ed25519 -C $email -f $sshKeyPath -N ""
    }
}

Write-Info "Verifying access to private repositories..."
if (-not $DryRun) {
    $repoInfo = gh repo view atnplex/bootstrap --json name 2>$null | ConvertFrom-Json
    if (-not $repoInfo.name) {
        Write-Info "SSH access to atnplex/bootstrap failed. Attempting to add local SSH key to GitHub..."
        $pubKeyPath = "${sshKeyPath}.pub"
        if (Test-Path $pubKeyPath) {
            gh ssh-key add $pubKeyPath --title "$env:COMPUTERNAME" 2>$null
        }
        $repoInfo = gh repo view atnplex/bootstrap --json name 2>$null | ConvertFrom-Json
        if (-not $repoInfo.name) {
            Write-Err "Could not access atnplex/bootstrap. Ensure you have access and your SSH key is added."
        }
    }
}

Write-Info "Establishing local expected path for atnplex/bootstrap..."
# allow-hardcoded-path: Base path required for initial bootstrap clone
$basePath = "$env:SYSTEMDRIVE\src\github\atnplex"
$repoPath = "$basePath\bootstrap"

if (-not $DryRun) {
    if (-not (Test-Path $repoPath)) {
        New-Item -ItemType Directory -Force -Path $basePath | Out-Null
        Write-Info "Cloning atnplex/bootstrap to $repoPath..."
        git clone "git@github.com:atnplex/bootstrap.git" $repoPath
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to clone atnplex/bootstrap." }
    }
    
    Set-Location $repoPath
    Write-Info "Setting up Python virtual environment via uv..."
    if (-not (Test-Path ".venv")) {
        uv venv .venv
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to create virtual environment." }
    }
    
    Write-Info "Installing atnplex/bootstrap package from local clone via uv..."
    uv pip install --quiet --upgrade -e .
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to install bootstrap package." }
}

Write-Info "Executing machine profile..."
if (-not $DryRun) {
    uv run -m bootstrap.profiles.machine
    exit $LASTEXITCODE
}
