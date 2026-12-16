# Shared by New-DemoRepo.ps1, Start-Fault.ps1 and Reset-Demo.ps1: working on the demo repository
# without leaving a word in it about the kit or the fault.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$kit = Split-Path -Parent $PSScriptRoot

# Words that would tell a reader of the demo repository (the agent included) that the failure is staged.
$leakPattern = '\bdemo\b|demo-repository|sre-agent|\bfault\b|docs/plan|handover'

function Invoke-Native {
    <# .SYNOPSIS Runs a native command and throws when it fails. #>
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command $($Arguments[0..1] -join ' ') failed (exit $LASTEXITCODE)" }
}

function Get-LeakPattern {
    <# .SYNOPSIS The regular expression nothing in the demo repository may match. #>
    $leakPattern
}

function Get-Fault {
    <# .SYNOPSIS The fault patch and the text of its two pull requests, checked against the leak pattern. #>
    $text = Get-Content -Raw (Join-Path $kit 'fault/next-discount.json')
    $patch = Join-Path $kit 'fault/next-discount.patch'
    foreach ($content in $text, (Get-Content -Raw $patch)) {
        if ($content -match $leakPattern) { throw "The fault's files say '$($Matches[0])', which would end up in the demo repository" }
    }
    $fault = $text | ConvertFrom-Json
    $fault | Add-Member -NotePropertyName patch -NotePropertyValue $patch
    $fault
}

function Assert-DemoRepository {
    <# .SYNOPSIS Throws unless the repository is a private one: the fault never goes to a public repository. #>
    param([string]$Repository)
    $info = Invoke-Native gh @('repo', 'view', $Repository, '--json', 'isPrivate') | ConvertFrom-Json
    if (-not $info.isPrivate) { throw "$Repository is public: give the private demo repository" }
}

function Get-PullRequest {
    <# .SYNOPSIS Every pull request opened from a branch, whatever its state, newest first. #>
    param([string]$Repository, [string]$Branch)
    $found = Invoke-Native gh @('pr', 'list', '--repo', $Repository, '--head', $Branch, '--state', 'all', '--limit', '100',
        '--json', 'number,state,url,mergedAt,mergeCommit') | ConvertFrom-Json
    @($found) | Where-Object { $_ } | Sort-Object number -Descending
}

function New-Clone {
    <# .SYNOPSIS A fresh clone of the demo repository's main in a temporary folder; returns its path. #>
    param([string]$Repository)
    $path = Join-Path ([IO.Path]::GetTempPath()) "$(($Repository -split '/')[1])-$(Get-Date -Format yyyyMMddHHmmssfff)"
    Invoke-Native gh @('repo', 'clone', $Repository, $path, '--', '--quiet', '--branch', 'main') | Out-Null
    $path
}

function New-PullRequest {
    <#
    .SYNOPSIS
        Pushes the clone's current branch and opens its pull request; returns its address.
    .DESCRIPTION
        An earlier run leaves its branch behind when its pull request is merged or closed: it is
        deleted first. The caller has checked that no pull request is open from it.
    #>
    param([string]$Repository, [string]$Path, [psobject]$Text)
    if (Invoke-Native git @('-C', $Path, 'ls-remote', '--heads', 'origin', "refs/heads/$($Text.branch)")) {
        Write-Host "Deleting the branch $($Text.branch) left by an earlier run"
        Invoke-Native git @('-C', $Path, 'push', '--quiet', 'origin', '--delete', $Text.branch) | Out-Null
    }
    Invoke-Native git @('-C', $Path, 'push', '--quiet', 'origin', "HEAD:refs/heads/$($Text.branch)") | Out-Null
    Invoke-Native gh @('pr', 'create', '--repo', $Repository, '--base', 'main', '--head', $Text.branch,
        '--title', $Text.title, '--body', $Text.body)
}

Export-ModuleMember -Function Invoke-Native, Get-LeakPattern, Get-Fault, Assert-DemoRepository, Get-PullRequest, New-Clone, New-PullRequest
