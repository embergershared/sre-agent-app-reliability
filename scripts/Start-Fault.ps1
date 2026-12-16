<#
.SYNOPSIS
    Opens the pull request that brings the defect into the demo repository.

.DESCRIPTION
    Applies the fault patch (fault/ in the kit) to a fresh clone of the demo repository's main, commits
    it as the presenter, pushes the branch and opens the pull request with gh: a pull request opened
    with the workflow token would not run CI.

    It deploys nothing: merging the pull request does. CI is green, the smoke test passes, and
    price quotes for 50 units or more then answer HTTP 500 in production.

    It stops when the pull request is already open, or when main already has the defect: run
    Reset-Demo.ps1 first.

    Needs git and gh (signed in, with write access to the demo repository).

.EXAMPLE
    ./scripts/Start-Fault.ps1 -Repository embergershared/contoso-orders-api

.EXAMPLE
    ./scripts/Start-Fault.ps1 -Repository embergershared/contoso-orders-api -LocalOnly   # commit in a local clone, push nothing
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    # The repository created by New-DemoRepo.ps1, as owner/name.
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$')]
    [string]$Repository,

    # Prepare and check the change in a local clone only: no push, no pull request.
    [switch]$LocalOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'DemoRepo.psm1') -Force

foreach ($tool in 'git', 'gh') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not installed" }
}

$fault = Get-Fault
Assert-DemoRepository $Repository
foreach ($text in $fault.change, $fault.undo) {
    $open = Get-PullRequest $Repository $text.branch | Where-Object state -EQ 'OPEN' | Select-Object -First 1
    if ($open) { throw "A pull request is already open from $($text.branch): $($open.url)" }
}

$path = New-Clone $Repository
& git -C $path apply --check --reverse $fault.patch 2>$null
if ($LASTEXITCODE -eq 0) {
    Remove-Item -Recurse -Force $path
    throw "main of $Repository already has the defect: run Reset-Demo.ps1 and merge its pull request first"
}

Invoke-Native git @('-C', $path, 'switch', '--quiet', '--create', $fault.change.branch)
Invoke-Native git @('-C', $path, 'apply', '--index', $fault.patch)
Invoke-Native git @('-C', $path, 'commit', '--quiet', '--message', $fault.change.commit)
Invoke-Native git @('-C', $path, '--no-pager', 'show', '--stat', '--format=%h %s', 'HEAD')

if ($LocalOnly) {
    Write-Host "Change committed in $path; nothing pushed (-LocalOnly)."
    return
}

$url = New-PullRequest $Repository $path $fault.change
Remove-Item -Recurse -Force $path
Write-Host ''
Write-Host "Opened $url"
Write-Host 'Next: start Send-Traffic.ps1, wait for CI, then merge it. Merging ships the defect to production.'
