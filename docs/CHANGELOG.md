# Changelog

What changed for users of sre-agent-app-reliability, newest first. Each merged PR adds its line under
**Unreleased** (with its issue number); a release moves them under a dated version.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- Orders API (`src/orders_api`): a small FastAPI app with products, price quotes and orders, its tests, locked dependencies, the demo plan and the kit/demo repository decision (#6).
- Repository created from [embergershared/repo-template](https://github.com/embergershared/repo-template).

### Changed
- CI installs Python packages from the approved feed only, with no PyPI fallback (#6).
- Workflows are named after the project in the Actions list: `sre-agent-app-reliability: 1.CI (lint and test)` and `sre-agent-app-reliability: PR rules (branch, issue, commits)` (#3).
