# orders-api

A small web API for a product catalog, price quotes and orders (Python, FastAPI), hosted on Azure
App Service.

## Quick start

PowerShell, from the clone's root:

```powershell
py -3.13 -m venv .venv
.venv\Scripts\python -m pip install --require-hashes -r requirements-dev.lock
.venv\Scripts\python -m pytest -q
.venv\Scripts\python -m uvicorn orders_api.main:app --app-dir src --port 8000
```

## How it ships

| Workflow | When | Does |
|---|---|---|
| `ci.yml` | Pull request, push to `main` | Ruff, pytest, Bicep build |
| `deploy-infra.yml` | By hand | What-if, then deploy `infra/main.bicep` |
| `deploy-app.yml` | Push to `main` (app paths), by hand | Package, deploy to the `staging` slot, smoke test, swap into production |

Deploys run through the `production` environment, signed in to Azure with OIDC; the version of the
running build is at `/version`.
