# Deploy: demo repository, Azure bootstrap and pipelines

## Overview

| Step | Run by | Where | Creates |
|---|---|---|---|
| 1. `scripts/New-DemoRepo.ps1` | Presenter | PowerShell (workstation) | Private demo repository under `embergershared`: app, tests, infra, workflows only |
| 2. `scripts/Initialize-Demo.ps1` | An Owner of the subscription | PowerShell (workstation) | Resource group, pipeline identity (OIDC), Contributor on the group; GitHub `production` environment, secrets, `DEPLOY_ENABLED` |
| 3. `2.Deploy infrastructure` | Presenter | GitHub Actions (demo repository) | What-if, then App Service plan (P0v3), web app + `staging` slot, Log Analytics, Application Insights, alert on HTTP 5xx |
| 4. `3.Deploy app` | Push to `main`, or by hand | GitHub Actions (demo repository) | Package → `staging` → smoke test → swap into production |
| 5. `scripts/Send-Traffic.ps1` | Presenter | PowerShell (workstation) | Nothing: steady requests, so the alert has data |

## Findings

- The build's version (commit, pull request number and title) is written into the package as
  `orders_api/build_info.json`, so it swaps with the code and an infrastructure deploy can't reset it.
  `/version` shows it, the commit as its short hash.
- Packages are installed in CI from the approved feed, as Linux wheels for Python 3.13, with their
  hashes; App Service builds nothing (`SCM_DO_BUILD_DURING_DEPLOYMENT=false`) and starts
  `sh startup.sh` (gunicorn with uvicorn workers).
- The pipeline identity is a user-assigned managed identity in the demo resource group: deleting
  the group removes it.
- Telemetry: requests, unhandled exceptions (traceback, file and line) and logs go to Application
  Insights with the commit's short hash as the application version. Each gunicorn worker sends one
  `Deployment` event when it starts (commit, pull request number and title), in both slots.
- The alert fires above 5 HTTP 5xx in 5 minutes on the production site, checked every minute, Sev1.
  It resolves by itself after the errors leave the 5-minute window and 3 checks pass.
- Measured once, on 2026-12-15, with 2 requests per second and about 1 in 5 answering 500:

  | From | To | Time |
  |---|---|---|
  | App deploy started | First 5xx in production | about 2 min 30 s |
  | First 5xx | Alert fired | 3 min 16 s |
  | Last 5xx | Alert resolved | 9 min 15 s |

  All 195 failed requests had their exception in Log Analytics, with the file and line.
- The federated credential's subject is read from GitHub
  (`repos/<owner>/<name>/actions/oidc/customization/sub`), not built by hand: where immutable
  subjects are on (as in `embergershared`), the token's subject is
  `repo:<owner>@<owner-id>/<name>@<repo-id>:environment:production`, and a hand-built
  `repo:<owner>/<name>:…` fails login with `AADSTS700213`.

## Warnings

- **The newest `Deployment` event is not the build in production.** After the swap, `staging` restarts with
  the previous build and sends an event for it, 1 to 2 minutes after the new build's. To know what
  served the failing requests, read the version on the requests themselves (query in step 5).
- **The deploy cleans the slot first** (`--clean true`). Without it, files of the previous package stayed
  on the slot and a package downgrade stopped the app at start with an `ImportError`. The smoke test
  stops such a build before the swap. The `staging` slot sends no logs to Log Analytics: read its
  container logs in the Azure portal (slot → Log stream).
- **Steps 2 to 4 change Azure and bill** (P0v3 plan): ask the owner first. Teardown: delete the
  resource group (scripted in phase 7).
- **App Service quota.** A subscription can have no P0v3 quota in a region: the what-if then fails
  with `InternalSubscriptionIsOverQuotaForSku`. Run the what-if from the workstation first
  (`az deployment group what-if … -p location=<region>`) to find a region that has it, then rerun
  the bootstrap with `-AppLocation <region>`; or request quota (Azure portal → Quotas → App Service).
- **Actions in the organization.** `embergershared` allows Actions only in selected repositories:
  a new repository has Actions off and its runs stay queued with no jobs. `New-DemoRepo.ps1` adds
  it to the list (organization admin needed); its first push's CI doesn't run.
- **No identifier in the kit, the demo repository or a run log.** Ids and names are environment
  secrets; workflows mask what they read at run time and summarize what-if as counts only.
- The demo repository's workflows live in the kit under `demo-repository/.github/workflows/`, where
  GitHub doesn't run them; the kit's CI lints them.
- Deploys run from `main` only, through the `production` environment, and only while the
  repository variable `DEPLOY_ENABLED` is `true`.

## Details

### 1. Create the demo repository

PowerShell (workstation), from the kit's root:

```powershell
./scripts/New-DemoRepo.ps1 -Name contoso-orders-api -LocalOnly
./scripts/New-DemoRepo.ps1 -Name contoso-orders-api
```

The first command builds and checks the copy only (it refuses a copy that mentions the kit, the
plan or the fault); the second creates the repository, pushes `main` and allows Actions in it when
the organization allows selected repositories only. No deploy runs yet (`DEPLOY_ENABLED` is not
set).

### 2. Bootstrap Azure and the repository

PowerShell (workstation), signed in with `az login` (Owner on the subscription) and `gh auth login`
(admin on the demo repository):

```powershell
./scripts/Initialize-Demo.ps1 -SubscriptionId <subscription-id> -Location <region> -ResourceGroup <resource-group> -Repository embergershared/contoso-orders-api
```

It prints the tenant, subscription, region and repository, and asks before changing anything.
Add `-AppLocation <region>` when the subscription has no App Service quota in `-Location`: it sets the
repository variable `AZURE_LOCATION`, and the infrastructure workflow puts the app's resources there
(the resource group and the pipeline identity stay in `-Location`). The first deploy used
`-Location eastus2 -AppLocation westus3`.

### 3. Deploy the infrastructure

Browser, in the demo repository: **Actions → orders-api: 2.Deploy infrastructure → Run workflow**,
first with **Deploy** unticked (what-if only), then ticked. It asks for the end of the alert rule's
name (`r1`, `r2`, …): a new one replaces the rule with a fresh one, with no alert history.

### 4. Deploy the app

Browser: **Actions → orders-api: 3.Deploy app → Run workflow** (later runs start on each push to
`main` that changes `src/` or `requirements.lock`). The job summary names the commit short hash in
production.

| Resource (Bicep) | Notes |
|---|---|
| `asp-orders-<hash>` | Linux, P0v3 |
| `orders-<hash>` + slot `staging` | Python 3.13, HTTPS only, TLS 1.2, FTP and SCM basic auth off, system-assigned identity, health check `/health`, Always On |
| `log-orders-<hash>`, `appi-orders-<hash>` | Workspace-based Application Insights; web app diagnostic settings to the workspace |
| `orders-http-5xx-<suffix>` | Metric alert on the production site's HTTP 5xx, Sev1, resolves by itself |

### 5. Send traffic and read the telemetry

PowerShell (workstation), from the kit's root (the address is an identifier: don't paste it):

```powershell
$app = az webapp list --resource-group <resource-group> --query '[0].defaultHostName' --output tsv
./scripts/Send-Traffic.ps1 -BaseUrl "https://$app" -DurationMinutes 15
```

It prints the responses by status every minute, and the time of the first and last 5xx at the end.
Browser, in the Log Analytics workspace: **Logs**, then:

```kusto
AppEvents | where Name == "Deployment" | project TimeGenerated, AppVersion, Properties
AppExceptions | project TimeGenerated, AppVersion, ExceptionType, OuterMessage, Details
AppRequests | summarize First=min(TimeGenerated), Last=max(TimeGenerated), Requests=count(), Failed=countif(ResultCode startswith "5") by AppVersion
```
