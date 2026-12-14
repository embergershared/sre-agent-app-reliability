# 0001: A public kit repository and a private demo repository

- **Date:** 2026-12-14
- **Status:** accepted
- **Issue:** #5

## Context

The demo connects Azure SRE Agent to the code repository so it can trace an incident to the commit and
the line ([plan](../plan.md), finding 7). Code access reads every branch of the connected repository, so a
separate branch hides nothing: if the plan, the presenter guide or the fault patch sit in the connected
repository, the agent can read that the failure is staged and may say so on stage.

Each rehearsal also leaves traces in the connected repository: the agent's issue, the fix PR and its
regression test. They would hand the agent the answer on the next run, and the regression test would
make the next fault PR fail its CI.

This repository is public, and must stay free of secrets and identifiers.

## Options

| Option | For | Against |
|---|---|---|
| A. One repository for everything, connected to the agent | Simplest: one place, one CI | The agent can read the plan and the fault patch; rehearsal leftovers stay in the history |
| B. Public kit + private demo repository, created fresh per session | The connected repository holds only the app, infrastructure and workflows; every session starts clean | One more script (`New-DemoRepo.ps1`); the deploy workflows must not run in the kit |

## Decision

Option B. This public repository is the kit: plan, presenter guide, scripts, fault patch, and the sources
of the app, infrastructure and workflows. `scripts/New-DemoRepo.ps1` creates a fresh private repository
under `embergershared` from those sources only, with nothing that mentions a demo. Only that repository is
connected to the agent.

## Consequences

- Easier: each customer session and rehearsal starts from a clean history; the kit can be shared publicly.
- Harder: the demo workflows live in the kit at a path GitHub does not run, and are copied into the demo
  repository's `.github/workflows/` (settled in phase 2, #7). The demo repository needs its own
  instruction file for Copilot coding agent.
- Watch: the federated credential and the GitHub environment secrets belong to the demo repository, so
  they are set again for each new copy (`Initialize-Demo.ps1`).
