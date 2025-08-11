[CmdletBinding()] param()

function Ask($prompt, $default="") {
  if ($default -ne "") {
    $answer = Read-Host "$prompt [$default]"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default } else { return $answer }
  } else { return Read-Host $prompt }
}

Write-Host "`n=== New Python Project Bootstrap ===`n"

$baseDir   = Ask "Project parent folder" "C:\Users"
$projName  = Ask "Project name (folder/repo name)"
if ([string]::IsNullOrWhiteSpace($projName)) { Write-Error "Project name required."; exit 1 }
$projPath  = Join-Path $baseDir $projName

$pyVersion   = Ask "Python version to pin with pyenv (blank to skip)" "3.12.6"
$wantJupyter = (Ask "Add Jupyter kernel? (y/n)" "y") -match '^(y|Y)'
$wantRemote  = (Ask "Add a GitHub remote & push main? (y/n)" "n") -match '^(y|Y)'
if ($wantRemote) { $remoteUrl = Ask "SSH remote (e.g., git@github.com:<you>/$projName.git)" }

New-Item -ItemType Directory -Path $projPath -Force | Out-Null
Set-Location $projPath

# pyenv local
try {
  if ($pyVersion -and (Get-Command pyenv -ErrorAction SilentlyContinue)) {
    if (-not (pyenv versions | Select-String $pyVersion)) {
      Write-Host "Installing Python $pyVersion via pyenv..."
      pyenv install $pyVersion
    }
    pyenv local $pyVersion
  } elseif ($pyVersion) {
    Write-Warning "pyenv not found on PATH; skipping .python-version pin."
  }
} catch { Write-Warning "pyenv step skipped: $($_.Exception.Message)" }

git init | Out-Null

@"
# $projName

Bootstrap created on $(Get-Date -Format s).
"@ | Set-Content README.md

@"
.venv/
__pycache__/
*.pyc
.ipynb_checkpoints/
.env
.DS_Store
.history
"@ | Set-Content .gitignore

New-Item -ItemType Directory -Path .vscode -Force | Out-Null
@"
{
  "python.defaultInterpreterPath": "\${workspaceFolder}\\.venv\\Scripts\\python.exe",
  "python.terminal.activateEnvironment": true,
  "editor.formatOnSave": true,
  "ruff.enable": true
}
"@ | Set-Content .vscode\settings.json

# venv
$venvPath = Join-Path $projPath ".venv"
$uvOK = (Get-Command uv -ErrorAction SilentlyContinue)
if ($uvOK) { uv venv $venvPath | Out-Null } else { py -m venv $venvPath }

# activate
$activate = Join-Path $venvPath "Scripts\Activate.ps1"
if (-not (Test-Path $activate)) { Write-Error "Venv activation script not found at $activate"; exit 1 }
. $activate

# deps
"numpy`npandas`nmatplotlib" | Set-Content requirements.in
if ($uvOK) {
  uv pip install -U pip wheel setuptools pip-tools pytest ruff pre-commit | Out-Null
  uv pip compile -q -o requirements.txt requirements.in
  uv pip sync -q requirements.txt
} else {
  python -m pip install -U pip wheel setuptools pip-tools pytest ruff pre-commit | Out-Null
  pip-compile -q -o requirements.txt requirements.in
  pip-sync -q requirements.txt
}

@"
repos:
- repo: https://github.com/astral-sh/ruff-pre-commit
  rev: v0.6.9
  hooks:
    - id: ruff
    - id: ruff-format
- repo: https://github.com/pre-commit/pre-commit-hooks
  rev: v4.6.0
  hooks:
    - id: end-of-file-fixer
    - id: trailing-whitespace
"@ | Set-Content .pre-commit-config.yaml
python -m pre_commit install | Out-Null

New-Item -ItemType Directory tests -Force | Out-Null
'def test_ok(): assert 2+2==4' | Set-Content tests\test_smoke.py

if ($wantJupyter) {
  if ($uvOK) { uv pip install -U jupyterlab ipykernel | Out-Null }
  else { python -m pip install -U jupyterlab ipykernel | Out-Null }
  $kernelName = ($projName -replace '\s+', '-')
  python -m ipykernel install --user --name $kernelName --display-name "Python ($projName)" | Out-Null
}

git add .
git commit -m "bootstrap: scaffold, venv, deps, tooling" | Out-Null
git branch -M main

if ($wantRemote -and $remoteUrl) {
  git remote add origin $remoteUrl
  try { git push -u origin main } catch { Write-Warning "Push failed: $($_.Exception.Message)" }
}

Write-Host "`n Done!"
Write-Host "Project: $projPath"
Write-Host "Activate env: `n  $($venvPath)\Scripts\Activate.ps1"
Write-Host "Open in VS Code: `n  code $projPath"
