# Getting started

## Overview

| Item | Value |
|---|---|
| App | `src/orders_api`: FastAPI, in-memory catalog and orders, no database |
| Python | 3.13 (`.python-version`), in the project's `.venv` |
| Dependencies | `requirements.in` / `requirements-dev.in`, locked with hashes in `requirements*.lock` |
| Checks | `ruff check`, `ruff format --check`, `pytest` (CI runs the same) |
| Local server | uvicorn on `http://127.0.0.1:8000` (gunicorn on App Service) |

## Findings

- Locally the build settings are empty, so `/` and `/version` show the commit as `local`.
- Each server worker keeps its own stock and orders, in memory: they are lost on restart.

## Warnings

- Gunicorn does not run on Windows: use uvicorn locally. `src/orders_api/gunicorn_conf.py` is for
  App Service (Linux).
- Never edit the `.lock` files by hand: run `scripts/lock_requirements.py` ([supply chain](supply-chain.md)).

## Details

### Set up

PowerShell (workstation), from the clone's root:

```powershell
py -3.13 -m venv .venv
.venv\Scripts\python -m pip install --require-hashes -r requirements-dev.lock
```

### Test and lint

```powershell
.venv\Scripts\python -m ruff check .
.venv\Scripts\python -m ruff format --check .
.venv\Scripts\python -m pytest -q
```

### Run

```powershell
.venv\Scripts\python -m uvicorn orders_api.main:app --app-dir src --port 8000
```

Open `http://127.0.0.1:8000/docs` for the interactive API page.

| Endpoint | Does |
|---|---|
| `GET /`, `GET /health` | Service name and version; liveness |
| `GET /version` | Commit short hash, pull request number and title of the running build |
| `GET /products`, `GET /products/{id}` | The catalog (prices in USD) |
| `GET /prices/{id}?quantity=&currency=` | A price quote, volume discount and currency conversion included |
| `POST /orders`, `GET /orders/{id}` | Place an order (takes stock, all lines or none) and read it back |

### Settings

Read in one place, `src/orders_api/config.py`, from environment variables (all optional). On App
Service the build's version comes from `orders_api/build_info.json`, written into the package by the
deploy workflow; the `APP_*` variables override it.

| Variable | Default | Meaning |
|---|---|---|
| `APP_COMMIT_SHA` | empty (`local`) | Commit of the build; shown as its short hash |
| `APP_PR_NUMBER`, `APP_PR_TITLE` | empty | Pull request that produced the build |
| `LOG_LEVEL` | `INFO` | Standard logging level |
| `PORT` | `8000` | Port gunicorn binds |
| `WEB_CONCURRENCY` | `2` | Gunicorn workers |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | empty (telemetry off) | Where requests, exceptions, logs and the `Deployment` event are sent; set by the Bicep on App Service |

### Change dependencies

Edit `requirements.in` or `requirements-dev.in`, then lock again (needs `uv` in the `.venv`):

```powershell
.venv\Scripts\python -m pip install uv
.venv\Scripts\python scripts/lock_requirements.py
```
