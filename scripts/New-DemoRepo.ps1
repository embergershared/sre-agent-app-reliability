<#
.SYNOPSIS
    Creates the private repository that Azure SRE Agent is connected to, from this kit.

.DESCRIPTION
    Copies only the app, its tests, the infrastructure and the workflows into a new private GitHub
    repository, with one initial commit on main: nothing in it mentions the kit, the plan or the
    fault (docs/decisions/0001-kit-and-private-demo-repository.md). Create a fresh one for each
    customer session, so no rehearsal leaves anything behind.

    What is copied:
      - from the kit: src/, tests/, infra/, requirements*.in and .lock, ruff.toml,
        .python-version, .gitignore, .gitattributes, .editorconfig, .github/actions/mask-values/
      - from demo-repository/ (to the root): README.md, .github/copilot-instructions.md,
        .github/workflows/

    Where the owner allows Actions only in selected repositories, it adds the new one to that list.

    Needs git and gh (signed in, allowed to create repositories in the owner; organization admin
    when Actions has to be allowed for the new repository). Run
    Initialize-Demo.ps1 next, for the Azure side and the repository's environment secrets.

.EXAMPLE
    ./scripts/New-DemoRepo.ps1 -Name contoso-orders-api

.EXAMPLE
    ./scripts/New-DemoRepo.ps1 -Name contoso-orders-api -LocalOnly   # check the copy, create nothing
#>
[CmdletBinding()]
param(
    # Repository name: it is visible to the agent and the audience, so make it look like a real app.
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$Name,

    # GitHub organization or user that owns the new repository.
    [string]$Owner = 'embergershared',

    # Folder for the local clone (default: a new temporary folder).
    [string]$Path = (Join-Path ([IO.Path]::GetTempPath()) "$Name-$(Get-Date -Format yyyyMMddHHmmss)"),

    # Build and check the local copy only: no commit, no GitHub repository.
    [switch]$LocalOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$kit = Split-Path -Parent $PSScriptRoot
$repository = "$Owner/$Name"

$fromKit = @(
    'src', 'tests', 'infra',
    'requirements.in', 'requirements.lock', 'requirements-dev.in', 'requirements-dev.lock',
    'ruff.toml', '.python-version', '.gitignore', '.gitattributes', '.editorconfig',
    '.github/actions/mask-values'
)
$overlay = Join-Path $kit 'demo-repository'

# Files that would give the game away or are local only; they never go into the copy.
$excluded = @('__pycache__', '.pytest_cache', '.ruff_cache', 'build_info.json')

function Invoke-Native {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command $($Arguments -join ' ') failed (exit $LASTEXITCODE)" }
}

foreach ($tool in 'git', 'gh') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not installed" }
}
foreach ($item in $fromKit) {
    if (-not (Test-Path (Join-Path $kit $item))) { throw "Missing in the kit: $item" }
}
if (-not (Test-Path (Join-Path $overlay '.github/workflows'))) { throw "Missing: demo-repository/.github/workflows" }

& gh repo view $repository --json name 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) { throw "$repository already exists: pick another name, or delete it first" }
if (Test-Path $Path) { throw "$Path already exists" }

Write-Host "Copying the app, tests, infrastructure and workflows to $Path"
New-Item -ItemType Directory -Path $Path | Out-Null
foreach ($item in $fromKit) {
    $target = Join-Path $Path $item
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    Copy-Item -Path (Join-Path $kit $item) -Destination $target -Recurse
}
Get-ChildItem -Path $overlay -Force | Copy-Item -Destination $Path -Recurse -Force
Get-ChildItem -Path $Path -Recurse -Force |
    Where-Object { $excluded -contains $_.Name } |
    Remove-Item -Recurse -Force

$leaks = Get-ChildItem -Path $Path -Recurse -File -Force |
    Select-String -Pattern '\bdemo\b|demo-repository|sre-agent|\bfault\b|docs/plan|handover' -List
if ($leaks) {
    $leaks | ForEach-Object { Write-Warning "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
    throw 'The copy mentions the kit or the fault: fix the files above in the kit first'
}

if ($LocalOnly) {
    Write-Host "Local copy checked in $Path; no repository created (-LocalOnly)."
    return
}

Push-Location $Path
try {
    Invoke-Native git @('init', '--quiet', '--initial-branch=main')
    Invoke-Native git @('add', '--all')
    Invoke-Native git @('commit', '--quiet', '-m', 'Orders API: catalog, price quotes and orders, deployed to App Service.')
    Invoke-Native gh @('repo', 'create', $repository, '--private', '--disable-wiki',
        '--description', 'Orders API: catalog, price quotes and orders.', '--source', '.', '--push')
}
finally {
    Pop-Location
}

# An organization that allows Actions only in selected repositories leaves a new one with Actions off: its
# workflows then stay queued with no jobs. Add the repository to the organization's list (needs org admin).
$actions = Invoke-Native gh @('api', "repos/$repository/actions/permissions") | ConvertFrom-Json
if (-not $actions.enabled) {
    $policy = Invoke-Native gh @('api', "orgs/$Owner/actions/permissions") | ConvertFrom-Json
    if ($policy.enabled_repositories -ne 'selected') {
        throw "Actions is off in $repository and $Owner allows '$($policy.enabled_repositories)' repositories: turn it on in the organization's Actions settings"
    }
    $repositoryId = Invoke-Native gh @('api', "repos/$repository", '--jq', '.id')
    Write-Host "Allowing Actions in $repository ($Owner allows selected repositories only)"
    Invoke-Native gh @('api', '--method', 'PUT', "orgs/$Owner/actions/permissions/repositories/$repositoryId") | Out-Null
}

Write-Host "Created https://github.com/$repository (clone in $Path)."
Write-Host "Next: ./scripts/Initialize-Demo.ps1 -Repository $repository ..."
