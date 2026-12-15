<#
.SYNOPSIS
    Bootstrap, run once by an Owner: the resource group, the pipeline identity and its rights in
    Azure, and the demo repository's production environment and secrets in GitHub.

.DESCRIPTION
    Idempotent: each step checks what exists and only creates what is missing.

    Azure (the signed-in az account, which must hold Owner, or Contributor + User Access
    Administrator, on the subscription):
      1. resource providers the app needs (Microsoft.Web, Microsoft.OperationalInsights,
         Microsoft.Insights, Microsoft.ManagedIdentity);
      2. the resource group;
      3. a user-assigned managed identity for the pipeline, in that resource group;
      4. its federated credential, trusting only the repository's "production" environment
         (subject <prefix>:environment:production, with the prefix GitHub reports for the repository:
         repo:<owner>/<name>, or repo:<owner>@<id>/<name>@<id> where immutable subjects are on);
      5. Contributor on the resource group only.

    GitHub (gh, signed in with admin rights on the repository):
      6. the "production" environment, deployable from main only;
      7. its secrets AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID, AZURE_RESOURCE_GROUP
         (identifiers are secrets, never variables: variables are printed in logs). Values go
         through standard input, never on a command line;
      8. the repository variable DEPLOY_ENABLED=true, the deploy workflows' on/off switch, and
         AZURE_LOCATION when -AppLocation is given (a region is not an identifier).

    The ids it prints stay on this workstation: never paste them into the repository, an issue or
    a pull request.

.EXAMPLE
    ./scripts/Initialize-Demo.ps1 -SubscriptionId <subscription-id> -Location <region> `
        -ResourceGroup <resource-group> -Repository embergershared/contoso-orders-api
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [guid]$SubscriptionId,

    # Region of the resource group, and of the app unless -AppLocation is given (the agent's region
    # is chosen separately).
    [Parameter(Mandatory)]
    [string]$Location,

    # Region of the app's resources, when the subscription has no App Service quota in -Location.
    # Find one with: az deployment group what-if ... -p location=<region>
    [string]$AppLocation,

    [Parameter(Mandatory)]
    [string]$ResourceGroup,

    # The repository created by New-DemoRepo.ps1, as owner/name.
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$')]
    [string]$Repository,

    [string]$IdentityName = 'id-github-deploy',

    [string]$Environment = 'production',

    # Skip the confirmation prompt.
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$providers = @('Microsoft.Web', 'Microsoft.OperationalInsights', 'Microsoft.Insights', 'Microsoft.ManagedIdentity')
$issuer = 'https://token.actions.githubusercontent.com'
$audience = 'api://AzureADTokenExchange'
$credentialName = 'github-' + ($Repository -replace '[^A-Za-z0-9-]', '-') + "-$Environment"

function Invoke-Native {
    param([string]$Command, [string[]]$Arguments)
    $output = & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command $($Arguments[0..1] -join ' ') failed (exit $LASTEXITCODE)" }
    return $output
}

function Set-GitHubSecret {
    param([string]$Name, [string]$Value)
    # gh reads the value from standard input when --body is not given.
    $Value | & gh secret set $Name --env $Environment --repo $Repository
    if ($LASTEXITCODE -ne 0) { throw "gh secret set $Name failed (exit $LASTEXITCODE)" }
}

foreach ($tool in 'az', 'gh') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not installed" }
}

# ---- Check where this runs before changing anything ----
Invoke-Native az @('account', 'set', '--subscription', "$SubscriptionId") | Out-Null
$account = Invoke-Native az @('account', 'show', '--output', 'json') | ConvertFrom-Json
if ($account.id -ne "$SubscriptionId") { throw "az is on subscription $($account.id), not $SubscriptionId" }
Invoke-Native gh @('repo', 'view', $Repository, '--json', 'name') | Out-Null
# The token's subject depends on the repository's settings (immutable subjects put the owner and repository ids
# in it), so it is read from GitHub rather than built here.
$oidc = Invoke-Native gh @('api', "repos/$Repository/actions/oidc/customization/sub") | ConvertFrom-Json
if (-not $oidc.use_default) { throw "$Repository uses a custom OIDC subject template; this script supports the default one only" }
$prefix = if ($oidc.PSObject.Properties['sub_claim_prefix'] -and $oidc.sub_claim_prefix) { $oidc.sub_claim_prefix } else { "repo:$Repository" }
$subject = "${prefix}:environment:$Environment"
$regions = Invoke-Native az @('account', 'list-locations', '--query', '[].name', '--output', 'json') | ConvertFrom-Json
if ($regions -notcontains $Location) { throw "Unknown region: $Location" }
if ($AppLocation -and $regions -notcontains $AppLocation) { throw "Unknown region: $AppLocation" }

Write-Host ''
Write-Host "Tenant        : $($account.tenantId)"
Write-Host "Subscription  : $($account.name) ($($account.id))"
Write-Host "Signed in as  : $($account.user.name)"
Write-Host "Region        : $Location"
if ($AppLocation) { Write-Host "App region    : $AppLocation" }
Write-Host "Resource group: $ResourceGroup"
Write-Host "Repository    : $Repository (environment $Environment)"
Write-Host ''
if (-not $Force) {
    $answer = Read-Host 'Create or update these in Azure and GitHub? (yes/no)'
    if ($answer -ne 'yes') { throw 'Stopped: nothing changed.' }
}

# ---- Azure ----
foreach ($provider in $providers) {
    $state = Invoke-Native az @('provider', 'show', '--namespace', $provider, '--query', 'registrationState', '--output', 'tsv')
    if ($state -ne 'Registered') {
        Write-Host "Registering $provider ($state)"
        Invoke-Native az @('provider', 'register', '--namespace', $provider, '--wait') | Out-Null
    }
}

$exists = Invoke-Native az @('group', 'exists', '--name', $ResourceGroup)
if ($exists -ne 'true') {
    Write-Host "Creating resource group $ResourceGroup"
    Invoke-Native az @('group', 'create', '--name', $ResourceGroup, '--location', $Location, '--output', 'none') | Out-Null
}
$groupId = Invoke-Native az @('group', 'show', '--name', $ResourceGroup, '--query', 'id', '--output', 'tsv')

$identity = (Invoke-Native az @('identity', 'list', '--resource-group', $ResourceGroup, '--query', "[?name=='$IdentityName']", '--output', 'json') | ConvertFrom-Json) | Select-Object -First 1
if (-not $identity) {
    Write-Host "Creating managed identity $IdentityName"
    $identity = Invoke-Native az @('identity', 'create', '--name', $IdentityName, '--resource-group', $ResourceGroup, '--location', $Location, '--output', 'json') | ConvertFrom-Json
}

$credentials = @(Invoke-Native az @('identity', 'federated-credential', 'list', '--identity-name', $IdentityName, '--resource-group', $ResourceGroup, '--output', 'json') | ConvertFrom-Json)
$credential = $credentials | Where-Object { $_.name -eq $credentialName } | Select-Object -First 1
$credentialArguments = @('--name', $credentialName, '--identity-name', $IdentityName, '--resource-group', $ResourceGroup,
    '--issuer', $issuer, '--subject', $subject, '--audiences', $audience, '--output', 'none')
if (-not $credential) {
    Write-Host "Adding federated credential for $subject"
    Invoke-Native az (@('identity', 'federated-credential', 'create') + $credentialArguments) | Out-Null
}
elseif ($credential.subject -ne $subject) {
    Write-Host "Updating federated credential subject to $subject"
    Invoke-Native az (@('identity', 'federated-credential', 'update') + $credentialArguments) | Out-Null
}

# Counted here, not with JMESPath length(@): the az.cmd wrapper on Windows breaks on parentheses.
$assigned = @(Invoke-Native az @('role', 'assignment', 'list', '--assignee-object-id', $identity.principalId, '--scope', $groupId, '--role', 'Contributor', '--query', '[].id', '--output', 'json') | ConvertFrom-Json)
if ($assigned.Count -eq 0) {
    Write-Host 'Granting Contributor on the resource group'
    Invoke-Native az @('role', 'assignment', 'create', '--assignee-object-id', $identity.principalId,
        '--assignee-principal-type', 'ServicePrincipal', '--role', 'Contributor', '--scope', $groupId, '--output', 'none') | Out-Null
}

# ---- GitHub ----
Write-Host "Setting environment $Environment (deployments from main only)"
'{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' |
    & gh api --method PUT "repos/$Repository/environments/$Environment" --input - | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Creating environment $Environment failed (exit $LASTEXITCODE)" }
$policies = Invoke-Native gh @('api', "repos/$Repository/environments/$Environment/deployment-branch-policies", '--jq', '[.branch_policies[].name]') | ConvertFrom-Json
if ($policies -notcontains 'main') {
    Invoke-Native gh @('api', '--method', 'POST', "repos/$Repository/environments/$Environment/deployment-branch-policies", '-f', 'name=main', '-f', 'type=branch') | Out-Null
}

Write-Host 'Setting environment secrets'
Set-GitHubSecret -Name 'AZURE_CLIENT_ID' -Value $identity.clientId
Set-GitHubSecret -Name 'AZURE_TENANT_ID' -Value $account.tenantId
Set-GitHubSecret -Name 'AZURE_SUBSCRIPTION_ID' -Value $account.id
Set-GitHubSecret -Name 'AZURE_RESOURCE_GROUP' -Value $ResourceGroup

Invoke-Native gh @('variable', 'set', 'DEPLOY_ENABLED', '--body', 'true', '--repo', $Repository) | Out-Null
if ($AppLocation) {
    Invoke-Native gh @('variable', 'set', 'AZURE_LOCATION', '--body', $AppLocation, '--repo', $Repository) | Out-Null
}

Write-Host ''
Write-Host "Done. Next: run '2.Deploy infrastructure' in $Repository (what-if, then deploy), then '3.Deploy app'."
