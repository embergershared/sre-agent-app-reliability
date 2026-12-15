<#
.SYNOPSIS
    Between two runs: takes the defect out of the demo repository and closes what the run left open.

.DESCRIPTION
    Works whatever the run reached: pull request never merged, defect merged, rolled back, or fixed.
      1. Reads the alert rule's name in Azure (read only) to work out the next run suffix.
      2. Opens a pull request that puts src/ and tests/ back as they were just before the defect was
         merged: the defect, the fix and its regression test go, so the next Start-Fault.ps1 applies
         and passes CI. Anything else merged into src/ or tests/ since then goes too: read the list
         of files it prints.
      3. Closes the pull requests and the issues opened since the defect was merged (the agent's issue,
         an unmerged fix), and the defect's own pull request when it was never merged.
      4. Prints the command that replaces the alert rule, for a run with no alert history.

    It shows the list and asks before changing anything. It deploys nothing: merging the pull request
    does, and the alert rule is replaced by the command it prints.

    After a rollback main still has the defect: any push to src/ ships it again until this pull request,
    or the fix, is merged.

    Needs git, gh (signed in, with write access to the demo repository) and az (signed in, Reader on the
    resource group).

.EXAMPLE
    ./scripts/Reset-Demo.ps1 -Repository embergershared/contoso-orders-api -ResourceGroup <resource-group>

.EXAMPLE
    ./scripts/Reset-Demo.ps1 -Repository embergershared/contoso-orders-api -ResourceGroup <resource-group> -LocalOnly   # show it, change nothing
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    # The repository created by New-DemoRepo.ps1, as owner/name.
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$')]
    [string]$Repository,

    # The app's resource group: the alert rule there carries the current run suffix.
    [Parameter(Mandatory)]
    [string]$ResourceGroup,

    # Prepare the change in a local clone and print the list: nothing pushed, opened or closed.
    [switch]$LocalOnly,

    # Skip the confirmation prompt.
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'DemoRepo.psm1') -Force

$code = @('src', 'tests')
$rulePrefix = 'orders-http-5xx-'   # infra/main.bicep

foreach ($tool in 'git', 'gh', 'az') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not installed" }
}

# ---- Read everything before changing anything ----
$fault = Get-Fault
Assert-DemoRepository $Repository

$rules = @(Invoke-Native az @('monitor', 'metrics', 'alert', 'list', '--resource-group', $ResourceGroup, '--query', '[].name', '--output', 'json') |
        ConvertFrom-Json | Where-Object { $_ -like "$rulePrefix*" })
if ($rules.Count -ne 1) { throw "Expected one alert rule named $rulePrefix<suffix> in the resource group, found $($rules.Count)" }
$suffix = $rules[0].Substring($rulePrefix.Length)
$nextSuffix = if ($suffix -match '^(.*?)(\d+)$') { "$($Matches[1])$([long]$Matches[2] + 1)" } else { "${suffix}2" }

$changes = @(Get-PullRequest $Repository $fault.change.branch)
$undos = @(Get-PullRequest $Repository $fault.undo.branch)
$openUndo = $undos | Where-Object state -EQ 'OPEN' | Select-Object -First 1
if ($openUndo) { throw "The reset's pull request is already open: merge it ($($openUndo.url))" }
$merged = $changes | Where-Object state -EQ 'MERGED' | Sort-Object mergedAt -Descending | Select-Object -First 1
$undone = $undos | Where-Object state -EQ 'MERGED' | Sort-Object mergedAt -Descending | Select-Object -First 1

$pullRequests = @($changes | Where-Object state -EQ 'OPEN' | Select-Object number, @{ Name = 'title'; Expression = { $fault.change.title } })
$issues = @()
if ($merged) {
    $fields = 'number,title,createdAt'
    $listed = @($pullRequests | ForEach-Object number)
    $openPullRequests = Invoke-Native gh @('pr', 'list', '--repo', $Repository, '--state', 'open', '--limit', '200', '--json', $fields) | ConvertFrom-Json
    $pullRequests += @($openPullRequests | Where-Object { $_ -and $_.createdAt -gt $merged.mergedAt -and $_.number -notin $listed })
    $openIssues = Invoke-Native gh @('issue', 'list', '--repo', $Repository, '--state', 'open', '--limit', '200', '--json', $fields) | ConvertFrom-Json
    $issues = @($openIssues | Where-Object { $_ -and $_.createdAt -gt $merged.mergedAt })
}

# A reset merged after the defect means the code is already back: never undo what came later.
$path = $null
if ($merged -and -not ($undone -and $undone.mergedAt -gt $merged.mergedAt)) {
    $path = New-Clone $Repository
    # First parent of the merge (or squash) commit: main just before the defect.
    $before = Invoke-Native git @('-C', $path, 'rev-parse', "$($merged.mergeCommit.oid)^1")
    Invoke-Native git @('-C', $path, 'switch', '--quiet', '--create', $fault.undo.branch)
    # restore, not checkout: it also removes the files added since, such as a new regression test.
    Invoke-Native git (@('-C', $path, 'restore', "--source=$before", '--staged', '--worktree', '--') + $code)
    & git -C $path diff --cached --quiet
    if ($LASTEXITCODE -eq 0) {
        Remove-Item -Recurse -Force $path
        $path = $null
    }
    else {
        Invoke-Native git @('-C', $path, 'commit', '--quiet', '--message', $fault.undo.commit)
    }
}

Write-Host ''
if ($path) {
    Write-Host "Code: a pull request puts $($code -join '/ and ')/ back as before the defect (pull request #$($merged.number)):"
    Invoke-Native git @('-C', $path, '--no-pager', 'show', '--stat', '--format=', 'HEAD')
}
else { Write-Host 'Code: main does not have the defect, nothing to undo.' }
foreach ($item in $pullRequests) { Write-Host "Close pull request #$($item.number): $($item.title)" }
foreach ($item in $issues) { Write-Host "Close issue #$($item.number): $($item.title)" }
Write-Host "Run suffix: $suffix now, $nextSuffix next"
Write-Host ''

if ($LocalOnly) {
    if ($path) { Write-Host "Change committed in $path." }
    Write-Host 'Nothing pushed, opened or closed (-LocalOnly).'
    return
}

# ---- Change the demo repository ----
if ($path -or $pullRequests -or $issues) {
    if (-not $Force) {
        $answer = Read-Host "Do this in $Repository? (yes/no)"
        if ($answer -ne 'yes') { throw 'Stopped: nothing changed.' }
    }
    if ($path) {
        $url = New-PullRequest $Repository $path $fault.undo
        Remove-Item -Recurse -Force $path
        Write-Host "Opened $url"
    }
    # One call each: gh closes one pull request or issue at a time.
    foreach ($item in $pullRequests) { Invoke-Native gh @('pr', 'close', "$($item.number)", '--repo', $Repository, '--delete-branch') }
    foreach ($item in $issues) { Invoke-Native gh @('issue', 'close', "$($item.number)", '--repo', $Repository) }
}

Write-Host ''
if ($path) { Write-Host 'Next: wait for CI and merge the pull request; its deploy puts the healthy app in production.' }
Write-Host 'Then replace the alert rule, for a run with no alert history:'
Write-Host "  gh workflow run deploy-infra.yml --repo $Repository -f deploy=true -f alert_suffix=$nextSuffix"
