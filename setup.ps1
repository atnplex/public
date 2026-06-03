#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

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

$bootstrapInstalled = $false
if (Get-Command python3 -ErrorAction SilentlyContinue) {
    python3 -c "import bootstrap" 2>$null
    if ($LASTEXITCODE -eq 0) { $bootstrapInstalled = $true }
}

if ($ghAuth -and $bootstrapInstalled) {
    Write-Info "Already authenticated and bootstrapped. Re-running machine profile..."
    if ($DryRun) { exit 0 }
    python3 -m bootstrap.profiles.machine
    exit $LASTEXITCODE
}

function Install-Pkg {
    param([string]$Id)
    if ($DryRun) {
        Write-Info "[DRY RUN] Would install $Id"
        return
    }
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install $Id --silent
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

$sshKeyPath = "$env:USERPROFILE\.ssh\id_ed25519"
if (-not (Test-Path $sshKeyPath)) {
    if ($NonInteractive) {
        Write-Err "SSH key not found at $sshKeyPath. Cannot prompt in non-interactive mode."
    }
    $email = Read-Host "Enter your email for SSH key"
    if ([string]::IsNullOrWhiteSpace($email)) {
        Write-Err "Email cannot be empty."
    }
    Write-Info "Generating SSH key..."
    if (-not $DryRun) {
        ssh-keygen -t ed25519 -C $email -f $sshKeyPath -N ""
    }
}

if (-not $DryRun) {
    $pubKeyPath = "${sshKeyPath}.pub"
    $pubKeyContent = Get-Content $pubKeyPath -Raw
    Write-Info "`nYour SSH Public Key:`n"
    Write-Host $pubKeyContent -ForegroundColor Yellow
    Write-Info "Add this key to GitHub: https://github.com/settings/keys"
    
    if (-not $NonInteractive) {
        Read-Host "Press Enter when you have added the key..."
    }
}

if (-not $ghAuth) {
    gh auth status 2>$null
    if ($LASTEXITCODE -ne 0) {
        if ($NonInteractive) {
            Write-Err "gh is not authenticated. Cannot run interactive login in non-interactive mode."
        }
        Write-Info "Authenticating with GitHub..."
        if (-not $DryRun) {
            gh auth login --web --git-protocol https
            if ($LASTEXITCODE -ne 0) { Write-Err "gh auth login failed." }
        }
    }
}

Write-Info "Verifying access to private repositories..."
if (-not $DryRun) {
    $repoInfo = gh repo view atnplex/bootstrap --json name | ConvertFrom-Json
    if (-not $repoInfo.name) {
        Write-Err "Could not access atnplex/bootstrap. Ensure you have access and your SSH key is added."
    }
}

Write-Info "Installing atnplex/bootstrap package..."
if (-not $DryRun) {
    python3 -m pip install --quiet --upgrade "git+https://github.com/atnplex/bootstrap.git"
    if ($LASTEXITCODE -ne 0) { Write-Err "Failed to install bootstrap package." }
}

Write-Info "Executing machine profile..."
if (-not $DryRun) {
    python3 -m bootstrap.profiles.machine
    exit $LASTEXITCODE
}
