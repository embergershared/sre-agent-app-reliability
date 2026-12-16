# Demo plan: Azure SRE Agent finds a bad deploy in the code

Status: **version 2, approved** on 2026-12-14 (written 2026-12-13). Version 2 takes in the owner's
answers (Python, full chain, code under `embergershared`, own subscription for rehearsal) and the findings
of an independent review. Work is tracked in umbrella issue #5 and its phase issues #6 to #12.

## Overview

One story, told live: *an innocent-looking pull request is merged, the pipeline ships it, the app starts
failing, and Azure SRE Agent goes from the alert to the deployment, the file and the line, files a GitHub
issue with the evidence, rolls production back on approval, and a coding agent opens the fix.*

| Item | Choice | Why |
|---|---|---|
| App | One small Python web API (FastAPI), in-memory data, no database | Deploys in minutes; Python tracebacks carry file and line |
| Hosting | Azure App Service (Linux, P0v3), production + `staging` slot | The slot gives a real rollback; P0v3 has slots and starts faster than S1 |
| Telemetry | Application Insights + Log Analytics (OpenTelemetry distro) | The agent reads the exception and its traceback there |
| Detection | Azure Monitor metric alert on HTTP 5xx (Sev1) | Azure Monitor is the agent's built-in incident platform, scanned every minute |
| Fault | A **real code defect**, merged through a PR and shipped by the repo's own workflow | The root cause is in the code, so the code connection is what solves it |
| Layer 1 (core) | Root cause with deployment, commit short hash, `file:line`; GitHub issue | Works with read-only Azure access |
| Layer 2 | Agent proposes a slot swap back, presenter clicks **Approve** | Restores the last good build while the fix is pending |
| Layer 3 | Issue assigned to GitHub Copilot coding agent, which opens the fix PR with a regression test | Merging it redeploys and the alert resolves |
| App infrastructure | Bicep, deployed by GitHub Actions with OIDC (no stored credential) | Asked for; nothing sensitive in the repository |
| Agent | Created and configured outside Bicep: portal checklist first, `az sre` script second | The agent's Bicep type is a preview that still needs a second step and two sign-ins |

Each layer can be skipped live without breaking the one before it.

Expected clock from "merge" to "issue created": **15 to 25 minutes** (estimate, to be measured in rehearsal).
The Copilot fix adds 10 minutes or more on top.

| Step | Estimate |
|---|---|
| Merge, build, deploy to `staging`, warm-up, swap | 5 to 8 min |
| Errors accumulate, metric alert fires | 3 to 5 min |
| Agent picks the alert up | up to 1 min |
| Investigation, root cause, issue | 5 to 15 min |

Because of that clock, the session is run as a "cooking show": the defect is merged at the start (or just
before), the presenter explains the setup while it ships, and a finished run from rehearsal stays open in
a tab as the fallback.

## Findings

From the research (Microsoft Learn, the `microsoft/sre-agent` repository, Tech Community posts, the
Ignite 2026 update):

1. **No official sample tells this story.** The App Service tutorial and the `caldova-retail-ops` lab both
   break the app with an app setting, so the root cause is configuration and the repository adds little.
   A real defect shipped by the pipeline is the gap this repo fills.
2. **GitHub is connected in two places.** *Code access* reads and searches the code, on any branch.
   The *GitHub connector* creates issues and pull requests. Both need an interactive sign-in on
   `github.com`. Neither documents listing commits or reading a diff; the GitHub MCP server does.
3. **Azure Monitor alerts need no webhook.** The agent scans fired alerts every minute with its managed
   identity. A response plan filters on severity and alert title, routes to a subagent and sets Review or
   Autonomous. Autonomous is the default; this demo sets Review.
4. **Rollback needs no standing write access.** With the Reader level, the agent asks an SRE Agent
   Administrator to authorize the action with their own rights (on-behalf-of), in chat and in incident
   threads alike. Only work or school accounts can authorize, not personal Microsoft accounts.
5. **The handoff to a coding agent is a shown pattern** (Azure Friday, Tech Community): the agent files
   the issue, the issue is assigned to Copilot coding agent, a pull request follows.

From the review (what changed in version 2):

6. **The agent must be told what was deployed, in Azure.** It sees a slot swap in the activity log and may
   stop at "the swap caused it". The deploy workflow now writes the commit, PR number and title into the
   package (`build_info.json`, decided in phase 2 instead of app settings, so an infrastructure deploy
   can't reset them and they swap with the code); the app sends a `Deployment` event at startup and stamps all telemetry with the commit. The
   subagent's instructions say to open the failing file at that commit.
7. **The agent must not be able to read that the failure is staged.** A separate branch hides nothing:
   code access reads any branch. So there are two repositories. This one is the **kit**: plan, presenter
   guide, scripts, fault patch. The **demo repository** is a private copy holding only the app, the
   infrastructure and the workflows, with nothing that mentions a demo; it is the only one connected to
   the agent. See warning 1.
8. **The tests must let the defect through.** The existing tests don't cover the failing case, and the
   smoke test doesn't call the failing path; otherwise the PR is red or the swap is aborted. The fix PR
   adds the missing test.
9. **Pull requests are opened by the presenter, not by a workflow.** A PR opened with the workflow token
   doesn't run CI. Inject and reset are local PowerShell scripts using `gh`.
10. **The pipeline identity gets Contributor on the demo resource group only.** Role assignments are
    written by the bootstrap script, run once by an Owner.

## Warnings

1. **Two repositories (decided 2026-12-14,
   [decision 0001](decisions/0001-kit-and-private-demo-repository.md)).** This public repository is the kit, and a script
   creates a fresh private demo repository under `embergershared` from its `src/`, `tests/`, `infra/` and
   workflows. A fresh copy per customer session also removes what rehearsals leave behind (the agent's
   issue, the fix PR and its regression test), which would otherwise hand the agent the answer and make
   the next fault PR fail. The alternative, one repository for everything, is simpler but the agent will
   probably say on stage that the failure is a planted one.
2. **The pipeline deploys across organizations.** A repository under `embergershared` deploys into the
   customer's subscription: the customer must accept a federated credential that trusts that repository,
   and the bootstrap needs Owner (or Contributor + User Access Administrator) there.
3. **Alert role.** The docs assign the agent Monitoring Contributor at **subscription** scope, and list its
   absence as the first cause of "no incidents". The demo starts with that; resource-group scope is tested
   in rehearsal and used only if it works.
4. **Region.** The docs disagree (3 regions or 22). The truth is the Region dropdown at `sre.azure.com`
   for the customer's subscription. The app can be in any region.
5. **Cost.** The agent bills from creation until it is **deleted** (stopping is not enough); a 30-day
   evaluation waives the fixed part for new users. The P0v3 plan also bills. Teardown is scripted.
6. **Customer blockers to check before the visit.** Azure Policy (denied SKUs, regions, public access,
   local auth on Application Insights), plan quota, `*.azuresre.ai` and `sre.azure.com` reachable, popups
   allowed, the `Microsoft.App` provider registered.
7. **GitHub blockers.** `embergershared` is an organization: an owner must approve the Azure SRE Agent
   OAuth app if third-party app restrictions are on, and Copilot coding agent must be enabled by the
   organization's Copilot policy for the demo repository. Both to check before phase 5.
8. **Rehearsal leaves traces.** Firings of one alert rule merge into one thread for 7 days and the agent
   remembers past incidents. The alert rule name carries a run suffix, changed for each run.
9. **After a rollback, `main` is still broken.** Any push redeploys the defect until the fix or the reset
   PR merges. The runbook says so.
10. **Model output varies** from run to run; three rehearsals are compared before the visit.
11. **No identifiers in the repository or its logs.** Subscription, tenant and client ids are GitHub
    environment secrets (variables are printed in logs). Workflows have minimal `permissions`, deploy only
    from `main` or by hand, through a `production` environment (named so the demo repository says nothing of a demo), never from a pull request.
12. **Package feed.** Python packages come from the approved feed only. They are resolved once, in CI, and
    the app is deployed as a prebuilt package (no build on App Service). To confirm: that feed is reachable
    from GitHub-hosted runners and from Copilot coding agent's sandbox. If it is not, the build stops
    there and the question comes back to the owner; no fallback to PyPI.

## Details

### Scenario, as the audience sees it

1. **Healthy.** The app is up; the agent is connected to the resource group and the repository. One chat
   question ("What do you know about this app?") shows it has read the code.
2. **The change.** The presenter opens and merges a small pull request with a plausible title. CI is
   green. The deploy workflow ships it to `staging` and swaps it into production.
3. **The failure.** Part of the requests now returns HTTP 500. A traffic script keeps a steady request
   rate so the alert has data.
4. **The agent.** The alert fires; the response plan routes it; the agent reads the failed requests, the
   exception and traceback, the deployment event, then the file at that commit. It answers with the root
   cause, the commit short hash, the file and line, and a suggested fix.
5. **The issue.** The agent asks to create the GitHub issue; the presenter approves.
6. **Rollback.** The agent proposes swapping the slots back; the presenter approves; the app recovers.
7. **The fix.** The presenter assigns the issue to Copilot coding agent (the agent doing it itself is
   unverified); it opens a pull request with the fix and a regression test. Its CI run waits for the
   presenter's "Approve and run workflows". Merging redeploys and the alert resolves.

### The app

- `src/orders_api`: FastAPI, served by gunicorn with uvicorn workers. Endpoints `/`, `/health`,
  `/version`, products, prices, orders. In-memory catalog. Business logic in named functions of a small
  service module, so tracebacks point at a meaningful file and line.
- Telemetry: `azure-monitor-opentelemetry`, initialized in each gunicorn worker; `service.version` =
  commit short hash; a `Deployment` event at startup with commit, PR number and title, read from
  `build_info.json` in one config module. Checked in phase 3: the event arrives once per worker start, in both
  slots (so the newest one can name the previous build: [deploy.md](deploy.md)), and the exception
  lands in `exceptions` with its traceback.
- `tests/`: pytest, with the gap described in finding 8. Ruff for lint, as part of the scaffold.
- Dependencies from the approved package feed only, each version at least 7 days old.

### Azure resources (Bicep, `infra/`)

| Resource | Notes |
|---|---|
| App Service plan (Linux, P0v3), web app, `staging` slot | HTTPS only, basic auth off, system-assigned identity; the build's version travels inside the package (`build_info.json`) |
| Log Analytics workspace + Application Insights | Workspace-based; diagnostic settings on the web app |
| Metric alert rule, HTTP 5xx, Sev1 | Production site; more than 5 in 5 minutes, checked every minute; name ends with the run suffix (required parameter). The infrastructure workflow deletes the rules of earlier suffixes |

Not in Bicep: the resource group, the pipeline identity, its federated credential and all role
assignments (bootstrap script, run by an Owner), and the agent.

### GitHub Actions (demo repository's `.github/workflows/`)

Kept in the kit under `demo-repository/.github/workflows/`, where GitHub doesn't run them; `New-DemoRepo.ps1`
copies them into the demo repository. Steps in [deploy.md](deploy.md).

| Workflow | Trigger | Does |
|---|---|---|
| `ci.yml` | Pull request, push | Lint, tests, Bicep build |
| `deploy-infra.yml` | Manual | `what-if`, then deploy the Bicep |
| `deploy-app.yml` | Push to `main` (app paths), manual | Package with `build_info.json`, deploy to `staging`, smoke test, swap; the commit short hash in the job summary |

### Scripts (`scripts/`, PowerShell)

| Script | Does |
|---|---|
| `Initialize-Demo.ps1` | Resource group, pipeline identity, federated credential, role assignments, GitHub environment secrets |
| `New-DemoRepo.ps1` | Creates the private demo repository from the kit (app, infra, workflows only) |
| `Start-Fault.ps1` | Applies the fault patch from the kit (`fault/`) to the demo repository, opens the pull request as the presenter |
| `check_fault.py` | Run by the kit's CI: the fault patch still applies, passes lint and tests, and breaks only price quotes for 50 units or more |
| `Send-Traffic.ps1` | Steady requests to the app for a set duration |
| `Reset-Demo.ps1` | Between rehearsals: reverts the defect and the fix's regression test through a pull request, closes the demo issue, prints the next run suffix |
| `Remove-Demo.ps1` | Deletes the agent, its role assignments and the resource group |

### Agent setup (`docs/setup.md`, `sre-agent/`)

1. Create the agent at `sre.azure.com`: scope = the demo resource group, Reader level, Review mode.
2. Connect logs (Application Insights, Log Analytics) and Azure Monitor as the incident platform.
3. Delete the quickstart response plan.
4. Create the subagent `app-reliability-investigator` from `sre-agent/subagents/`, and upload the HTTP 5xx
   runbook from `sre-agent/knowledge/`.
5. Create the response plan: Sev1, title contains the alert rule name, Review, cooldown on.
6. Code access: sign in to GitHub, pick the repository. GitHub connector: sign in again.
7. Check: ask for the resources in the group and for a summary of the repository; wait 10 to 15 minutes
   for context to build.

Steps 1 to 5 also as `scripts/Set-SreAgent.ps1` with the preview `az sre` extension, once the portal path
is proven. The GitHub MCP server is added only if rehearsal shows the agent needs the diff.

### Build phases (one issue and one PR each, under one umbrella issue)

| Phase | Content | Done when |
|---|---|---|
| 1 (#6) | Scaffold, app, tests, CI, project instruction file | CI green; app runs locally |
| 2 (#7) | Bicep, bootstrap script, demo repository script, infra and app deploy workflows | A push to `main` reaches production through the slot |
| 3 (#8) | Alert, deployment event, traffic script | Alert fires and resolves on a hand-made failure; traceback with file and line seen in `exceptions` |
| 4 (#9) | Fault patch, start and reset scripts | Start, merge, alert; reset, green |
| 5 (#10) | Agent setup guide, subagent, runbook, response plan | Agent investigates the alert, names the deployment and the line, files the issue |
| 6 (#11) | Rollback approval and Copilot fix | Both shown once end to end |
| 7 (#12) | Demo script, timings from three rehearsals, troubleshooting, teardown | A full run by the written steps only |

Left out of the first version: a second (latency) fault, an agent Bicep module, Teams notifications.

### To measure in rehearsal

- Minutes from merge to first 5xx, alert fired, thread opened, root cause, issue.
- Whether the agent names the commit and line unaided, or blames the swap.
- How long code access takes to see a merge.
- The smallest role set with which incidents still arrive.
- Swap-back time, and when the alert resolves by itself.
- Whether a new run suffix gives a clean thread.

### Sources

- [Azure SRE Agent overview](https://learn.microsoft.com/azure/sre-agent/overview)
- [Create and set up Azure SRE Agent](https://learn.microsoft.com/azure/sre-agent/create-and-set-up)
- [Connect source code](https://learn.microsoft.com/azure/sre-agent/connect-source-code) and
  [GitHub connector](https://learn.microsoft.com/azure/sre-agent/github-connector)
- [Azure Monitor alerts in Azure SRE Agent](https://learn.microsoft.com/azure/sre-agent/azure-monitor-alerts) and
  [Automate incident response](https://learn.microsoft.com/azure/sre-agent/automate-incidents)
- [Permissions](https://learn.microsoft.com/azure/sre-agent/permissions)
- [Deploy with infrastructure as code](https://learn.microsoft.com/azure/sre-agent/deploy-iac) and
  [the `sre` Azure CLI extension](https://learn.microsoft.com/azure/sre-agent/get-started-cli)
- [Supported regions](https://learn.microsoft.com/azure/sre-agent/supported-regions) and
  [Pricing and billing](https://learn.microsoft.com/azure/sre-agent/pricing-billing)
- [Tutorial: troubleshoot an App Service app with SRE Agent](https://learn.microsoft.com/azure/app-service/tutorial-sre-agent)
- [microsoft/sre-agent](https://github.com/microsoft/sre-agent) (labs `caldova-retail-ops`, `starter-lab`,
  `deployment-guard`; `sreagent-templates`)
- [From vibe coding to working app](https://techcommunity.microsoft.com/blog/appsonazureblog/from-vibe-coding-to-working-app-how-sre-agent-completes-the-developer-loop/4482000)
- [Fix it before they feel it](https://techcommunity.microsoft.com/blog/appsonazureblog/fix-it-before-they-feel-it-higher-reliability-with-proactive-mitigation/4480444)
- [What's new in Azure SRE Agent at Microsoft Ignite 2026](https://techcommunity.microsoft.com/blog/appsonazureblog/what%E2%80%99s-new-in-azure-sre-agent-at-microsoft-ignite-2026/4573607)
- [An hour with Azure SRE Agent](https://www.russrimmerman.com/blog/azure-sre-agent-first-look/)
