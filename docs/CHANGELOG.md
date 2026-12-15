# Changelog

What changed for users of sre-agent-app-reliability, newest first. Each merged PR adds its line under
**Unreleased** (with its issue number); a release moves them under a dated version.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- `Start-Fault.ps1` opens the pull request that brings a real defect into the demo repository (price quotes for 50 units or more answer 500), and `Reset-Demo.ps1` takes it out, closes what the run left open and gives the next run suffix; CI checks that the fault patch still works (#9).
- Alert on production's HTTP 5xx (Sev1, resolves by itself), requests, exceptions and a `Deployment` event in Application Insights stamped with the build's commit, and `Send-Traffic.ps1` for steady requests (#8).
- Deploy pipeline (`docs/deploy.md`): Bicep for App Service (Linux, P0v3) with a `staging` slot, Log Analytics and Application Insights; `New-DemoRepo.ps1` creates the private demo repository; `Initialize-Demo.ps1` sets up OIDC, the `production` environment and its secrets; the demo repository's workflows deploy the infrastructure and ship the app through the slot swap, with the build's version in `/version` (#7).
- Orders API (`src/orders_api`): a small FastAPI app with products, price quotes and orders, its tests, locked dependencies, the demo plan and the kit/demo repository decision (#6).
- Repository created from [embergershared/repo-template](https://github.com/embergershared/repo-template).

### Changed
- CI lints the demo repository's workflows (actionlint), checks `startup.sh` (shellcheck) and builds and lints the Bicep (#7).
- CI installs Python packages from the approved feed only, with no PyPI fallback (#6).
- Workflows are named after the project in the Actions list: `sre-agent-app-reliability: 1.CI (lint and test)` and `sre-agent-app-reliability: PR rules (branch, issue, commits)` (#3).

### Fixed
- App deploy: the staging slot is cleaned first, so files of the previous package no longer stop the app from starting (#15).
